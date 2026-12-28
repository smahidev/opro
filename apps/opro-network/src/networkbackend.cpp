#include "networkbackend.h"

#include <QDir>
#include <QEventLoopLocker>
#include <QFileInfo>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>

#include <algorithm>
#include <memory>
#include <utility>

namespace {
QString formatRunnerError(const NetworkBackend::CommandResult &res) {
    if (!res.stdErr.trimmed().isEmpty())
        return res.stdErr.trimmed();
    if (!res.stdOut.trimmed().isEmpty() && res.exitCode != 0)
        return res.stdOut.trimmed();
    if (!res.errorString.trimmed().isEmpty())
        return res.errorString.trimmed();
    return QStringLiteral("Exit code %1").arg(res.exitCode);
}

QString normalizeConnectivityWord(const QString &raw) {
    const QString lower = raw.trimmed().toLower();
    if (lower == QLatin1String("full") || lower == QLatin1String("connected")
        || lower == QLatin1String("connected (global)"))
        return QStringLiteral("online");
    if (lower == QLatin1String("limited") || lower == QLatin1String("portal")
        || lower == QLatin1String("connected (local only)") || lower == QLatin1String("connected (site only)"))
        return QStringLiteral("limited");
    if (lower == QLatin1String("none") || lower == QLatin1String("unknown") || lower.isEmpty())
        return QStringLiteral("offline");
    return QStringLiteral("offline");
}

int readUfwConfEnabled() {
    QFile f(QStringLiteral("/etc/ufw/ufw.conf"));
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return -1;
    const QString text = QString::fromUtf8(f.readAll());
    const QStringList lines = text.split(QLatin1Char('\n'));
    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        if (line.startsWith(QLatin1Char('#')) || line.isEmpty())
            continue;
        if (line.startsWith(QLatin1String("ENABLED="))) {
            const QString val = line.mid(8).trimmed().toLower();
            if (val == QLatin1String("yes") || val == QLatin1String("true") || val == QLatin1String("1"))
                return 1;
            if (val == QLatin1String("no") || val == QLatin1String("false") || val == QLatin1String("0"))
                return 0;
        }
    }
    return -1;
}
} // namespace

NetworkBackend::Dependencies NetworkBackend::defaultDependencies() {
    Dependencies d;
    d.findExecutable = [](const QString &name) { return QStandardPaths::findExecutable(name); };
    d.autoLoad = true;
    return d;
}

NetworkBackend::NetworkBackend(QObject *parent)
    : NetworkBackend(defaultDependencies(), parent) {
}

NetworkBackend::NetworkBackend(const Dependencies &deps, QObject *parent)
    : QObject(parent)
    , m_deps(deps) {
    if (!m_deps.findExecutable)
        m_deps.findExecutable = [](const QString &name) { return QStandardPaths::findExecutable(name); };

    if (m_deps.autoLoad)
        refreshAll();
}

NetworkBackend::~NetworkBackend() = default;

// =============================================================================
// PROPERTIES & FEEDBACK
// =============================================================================

void NetworkBackend::setActiveTab(const QString &tab) {
    if (tab != QLatin1String("overview") && tab != QLatin1String("wifi")
        && tab != QLatin1String("ethernet") && tab != QLatin1String("vpn")
        && tab != QLatin1String("firewall")) {
        return;
    }
    if (m_activeTab == tab)
        return;
    m_activeTab = tab;
    emit navigationChanged();
}

void NetworkBackend::setLogDrawerOpen(bool open) {
    if (m_logDrawerOpen == open)
        return;
    m_logDrawerOpen = open;
    emit logChanged();
}

void NetworkBackend::setBusy(bool value) {
    const bool was = m_busyCount > 0;
    m_busyCount = qMax(0, m_busyCount + (value ? 1 : -1));
    const bool now = m_busyCount > 0;
    if (was != now)
        emit busyChanged();
}

void NetworkBackend::appendLog(const QString &text) {
    if (text.isEmpty())
        return;
    m_liveLogText.append(text);
    if (!m_liveLogText.endsWith(QLatin1Char('\n')))
        m_liveLogText.append(QLatin1Char('\n'));
    if (m_liveLogText.size() > 65536)
        m_liveLogText = m_liveLogText.right(49152);
    emit logChanged();
}

void NetworkBackend::clearLiveLog() {
    if (m_liveLogText.isEmpty())
        return;
    m_liveLogText.clear();
    emit logChanged();
}

void NetworkBackend::setBanner(const QString &text, bool isError) {
    m_statusBanner = text;
    m_statusBannerError = isError;
    emit bannerChanged();
}

void NetworkBackend::clearBanner() {
    if (m_statusBanner.isEmpty() && !m_statusBannerError)
        return;
    m_statusBanner.clear();
    m_statusBannerError = false;
    emit bannerChanged();
}

void NetworkBackend::showNotice(const QString &message, bool isError) {
    if (!message.trimmed().isEmpty())
        setBanner(message, isError);
}

void NetworkBackend::setWifiFilter(const QString &filter) {
    if (m_wifiFilter == filter)
        return;
    m_wifiFilter = filter;
    rebuildFilteredWifi();
    emit wifiFilterChanged();
}

void NetworkBackend::setFirewallFilter(const QString &filter) {
    if (m_firewallFilter == filter)
        return;
    m_firewallFilter = filter;
    rebuildFilteredRules();
    emit firewallFilterChanged();
}

void NetworkBackend::runCommand(const QString &program,
                                const QStringList &args,
                                bool keepAlive,
                                std::function<void(const QString &)> onOutput,
                                std::function<void(const CommandResult &)> onFinished) {
    const QStringList safeArgs = redactSensitiveArgs(args);
    appendLog(QStringLiteral("$ %1 %2").arg(program, safeArgs.join(QLatin1Char(' '))));

    if (m_deps.runAsync) {
        std::shared_ptr<QEventLoopLocker> locker =
            keepAlive ? std::make_shared<QEventLoopLocker>() : nullptr;
        m_deps.runAsync(program, args, std::move(onOutput),
                        [this, locker, onFinished = std::move(onFinished)](const CommandResult &res) {
                            if (!res.stdErr.trimmed().isEmpty())
                                appendLog(res.stdErr);
                            if (onFinished)
                                onFinished(res);
                        });
        return;
    }

    auto *proc = new QProcess(this);
    auto locker = keepAlive ? std::make_shared<QEventLoopLocker>() : nullptr;
    auto done = std::make_shared<bool>(false);
    auto stdOutBuf = std::make_shared<QString>();
    auto stdErrBuf = std::make_shared<QString>();

    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc, stdOutBuf, onOutput]() {
        const QString chunk = QString::fromUtf8(proc->readAllStandardOutput());
        stdOutBuf->append(chunk);
        if (onOutput)
            onOutput(chunk);
    });
    connect(proc, &QProcess::readyReadStandardError, this, [this, proc, stdErrBuf]() {
        const QString chunk = QString::fromUtf8(proc->readAllStandardError());
        stdErrBuf->append(chunk);
        appendLog(chunk);
    });
    connect(proc, &QProcess::errorOccurred, this,
            [proc, done, locker, onFinished](QProcess::ProcessError err) {
                if (err != QProcess::FailedToStart || *done)
                    return;
                *done = true;
                CommandResult res;
                res.exitCode = -1;
                res.errorString = proc->errorString();
                if (onFinished)
                    onFinished(res);
                proc->deleteLater();
            });
    connect(proc, &QProcess::finished, this,
            [proc, done, locker, stdOutBuf, stdErrBuf, onFinished](int code, QProcess::ExitStatus status) {
                if (*done)
                    return;
                *done = true;
                stdOutBuf->append(QString::fromUtf8(proc->readAllStandardOutput()));
                stdErrBuf->append(QString::fromUtf8(proc->readAllStandardError()));
                CommandResult res;
                res.exitCode = (status == QProcess::NormalExit) ? code : -1;
                res.stdOut = *stdOutBuf;
                res.stdErr = *stdErrBuf;
                if (onFinished)
                    onFinished(res);
                proc->deleteLater();
            });

    proc->start(program, args);
}

// =============================================================================
// VALIDATORS & PURE PARSERS
// =============================================================================

bool NetworkBackend::isValidSsid(const QString &ssid) {
    if (ssid.isEmpty())
        return false;
    const QByteArray utf8 = ssid.toUtf8();
    if (utf8.isEmpty() || utf8.size() > 32)
        return false;
    for (QChar ch : ssid) {
        if (ch.unicode() < 0x20 || ch.unicode() == 0x7f)
            return false;
    }
    return true;
}

bool NetworkBackend::isValidInterfaceName(const QString &name) {
    if (name.isEmpty() || name == QLatin1String(".") || name == QLatin1String("..") || name.startsWith(QLatin1Char('-')))
        return false;
    static const QRegularExpression re(QStringLiteral("^[A-Za-z0-9_.:-]{1,15}$"));
    return re.match(name).hasMatch();
}

bool NetworkBackend::isValidConnectionId(const QString &id) {
    const QString trimmed = id.trimmed();
    if (trimmed.isEmpty() || trimmed.startsWith(QLatin1Char('-')))
        return false;
    for (QChar ch : trimmed) {
        if (ch.unicode() < 0x20 || ch.unicode() == 0x7f)
            return false;
    }
    return true;
}

bool NetworkBackend::isValidIpv4(const QString &ip) {
    const QString trimmed = ip.trimmed();
    if (trimmed.isEmpty())
        return false;
    QHostAddress addr;
    return addr.setAddress(trimmed) && addr.protocol() == QAbstractSocket::IPv4Protocol;
}

bool NetworkBackend::isValidIpv4Cidr(const QString &cidr) {
    const QString trimmed = cidr.trimmed();
    const qsizetype slash = trimmed.indexOf(QLatin1Char('/'));
    if (slash <= 0)
        return false;
    const QString ipPart = trimmed.left(slash);
    bool ok = false;
    const int prefix = trimmed.mid(slash + 1).toInt(&ok);
    return isValidIpv4(ipPart) && ok && prefix >= 1 && prefix <= 32;
}

bool NetworkBackend::isValidDnsList(const QString &csv, QStringList *normalizedOut) {
    const QStringList parts = csv.split(QRegularExpression(QStringLiteral("[,\\s]+")), Qt::SkipEmptyParts);
    if (parts.isEmpty())
        return false;
    QStringList out;
    for (const QString &raw : parts) {
        QHostAddress addr;
        if (!addr.setAddress(raw.trimmed()))
            return false;
        out.append(addr.toString());
    }
    if (normalizedOut)
        *normalizedOut = out;
    return true;
}

bool NetworkBackend::isValidPortSpec(const QString &spec) {
    const QString clean = spec.trimmed();
    if (clean.isEmpty())
        return false;
    const qsizetype colon = clean.indexOf(QLatin1Char(':'));
    if (colon >= 0) {
        bool ok1 = false;
        bool ok2 = false;
        const int p1 = clean.left(colon).toInt(&ok1);
        const int p2 = clean.mid(colon + 1).toInt(&ok2);
        return ok1 && ok2 && p1 >= 1 && p1 < p2 && p2 <= 65535;
    }
    bool ok = false;
    const int p = clean.toInt(&ok);
    return ok && p >= 1 && p <= 65535;
}

bool NetworkBackend::isValidFirewallAction(const QString &action) {
    const QString lower = action.trimmed().toLower();
    return lower == QLatin1String("allow") || lower == QLatin1String("deny")
        || lower == QLatin1String("reject") || lower == QLatin1String("limit");
}

bool NetworkBackend::isValidFirewallProto(const QString &proto) {
    const QString lower = proto.trimmed().toLower();
    return lower == QLatin1String("any") || lower == QLatin1String("tcp") || lower == QLatin1String("udp");
}

bool NetworkBackend::isValidVpnType(const QString &type) {
    return type == QLatin1String("wireguard") || type == QLatin1String("openvpn");
}

bool NetworkBackend::isValidVpnFile(const QString &path, const QString &type) {
    if (!isValidVpnType(type))
        return false;
    const QString trimmed = path.trimmed();
    if (trimmed.isEmpty() || trimmed.contains(QLatin1Char('\0')) || trimmed.contains(QLatin1Char('\n')))
        return false;
    const QFileInfo fi(trimmed);
    if (!fi.exists() || !fi.isFile() || !fi.isReadable())
        return false;
    const QString lower = fi.fileName().toLower();
    if (type == QLatin1String("wireguard"))
        return lower.endsWith(QLatin1String(".conf"));
    return lower.endsWith(QLatin1String(".ovpn")) || lower.endsWith(QLatin1String(".conf"));
}

bool NetworkBackend::isValidUfwRuleNumber(int num) {
    return num >= 1 && num <= 9999;
}

QStringList NetworkBackend::redactSensitiveArgs(const QStringList &args) {
    QStringList out = args;
    for (int i = 0; i + 1 < out.size(); ++i) {
        if (out[i] == QLatin1String("password") || out[i] == QLatin1String("802-11-wireless-security.psk"))
            out[i + 1] = QStringLiteral("***");
    }
    return out;
}

QStringList NetworkBackend::splitNmcliTerseLine(const QString &line) {
    QStringList fields;
    QString current;
    bool escaped = false;
    for (QChar ch : line) {
        if (escaped) {
            current.append(ch);
            escaped = false;
            continue;
        }
        if (ch == QLatin1Char('\\')) {
            escaped = true;
            continue;
        }
        if (ch == QLatin1Char(':')) {
            fields.append(current);
            current.clear();
            continue;
        }
        current.append(ch);
    }
    if (escaped)
        current.append(QLatin1Char('\\'));
    fields.append(current);
    return fields;
}

QString NetworkBackend::frequencyBandLabel(int mhz) {
    if (mhz >= 5925)
        return QStringLiteral("6 GHz");
    if (mhz >= 4900)
        return QStringLiteral("5 GHz");
    if (mhz >= 2400)
        return QStringLiteral("2.4 GHz");
    return {};
}

QVariantList NetworkBackend::parseNmcliWifiList(const QString &text) {
    // Fields: IN-USE:SSID:SIGNAL:SECURITY:FREQ:BSSID
    struct Best {
        bool inUse = false;
        int signal = -1;
        QVariantMap map;
    };
    QHash<QString, Best> bestBySsid;
    QStringList order;

    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &rawLine : lines) {
        const QStringList f = splitNmcliTerseLine(rawLine.trimmed());
        if (f.size() < 4)
            continue;
        const bool inUse = f[0].trimmed() == QLatin1String("*");
        const QString ssid = f[1].trimmed();
        if (ssid.isEmpty())
            continue;
        const int sig = qBound(0, f[2].trimmed().toInt(), 100);
        const QString sec = f[3].trimmed();
        const int freqMhz = (f.size() >= 5) ? f[4].section(QLatin1Char(' '), 0, 0).toInt() : 0;
        const QString bssid = (f.size() >= 6) ? f[5].trimmed() : QString();

        QVariantMap item;
        item.insert(QStringLiteral("inUse"), inUse);
        item.insert(QStringLiteral("ssid"), ssid);
        item.insert(QStringLiteral("signal"), sig);
        item.insert(QStringLiteral("security"), sec.isEmpty() || sec == QLatin1String("--") ? QStringLiteral("Open") : sec);
        item.insert(QStringLiteral("secured"), !sec.isEmpty() && sec != QLatin1String("--"));
        item.insert(QStringLiteral("band"), frequencyBandLabel(freqMhz));
        item.insert(QStringLiteral("bssid"), bssid);

        if (!bestBySsid.contains(ssid)) {
            bestBySsid.insert(ssid, Best{inUse, sig, item});
            order.append(ssid);
        } else {
            const Best &prev = bestBySsid.value(ssid);
            if ((inUse && !prev.inUse) || (inUse == prev.inUse && sig > prev.signal))
                bestBySsid[ssid] = Best{inUse, sig, item};
        }
    }

    QVariantList out;
    out.reserve(order.size());
    for (const QString &ssid : std::as_const(order))
        out.append(bestBySsid.value(ssid).map);

    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        const bool ia = ma.value(QStringLiteral("inUse")).toBool();
        const bool ib = mb.value(QStringLiteral("inUse")).toBool();
        if (ia != ib)
            return ia;
        const int sa = ma.value(QStringLiteral("signal")).toInt();
        const int sb = mb.value(QStringLiteral("signal")).toInt();
        if (sa != sb)
            return sa > sb;
        return ma.value(QStringLiteral("ssid")).toString().compare(mb.value(QStringLiteral("ssid")).toString(),
                                                                    Qt::CaseInsensitive) < 0;
    });
    return out;
}

QVariantList NetworkBackend::parseNmcliDevices(const QString &text) {
    // Fields: DEVICE:TYPE:STATE:CONNECTION
    QVariantList out;
    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &rawLine : lines) {
        const QStringList f = splitNmcliTerseLine(rawLine.trimmed());
        if (f.size() < 3)
            continue;
        const QString dev = f[0].trimmed();
        const QString type = f[1].trimmed();
        if (dev.isEmpty() || type == QLatin1String("loopback") || dev == QLatin1String("lo")
            || type == QLatin1String("wifi-p2p") || dev.startsWith(QLatin1String("p2p-dev-")))
            continue;
        QVariantMap m;
        m.insert(QStringLiteral("device"), dev);
        m.insert(QStringLiteral("type"), type);
        m.insert(QStringLiteral("state"), f[2].trimmed());
        const QString conn = (f.size() >= 4 && f[3].trimmed() != QLatin1String("--")) ? f[3].trimmed() : QString();
        m.insert(QStringLiteral("connection"), conn);
        out.append(m);
    }
    return out;
}

QVariantMap NetworkBackend::parseIpAddrJson(const QByteArray &json) {
    QVariantMap byIface;
    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isArray())
        return byIface;

    for (const QJsonValue &val : doc.array()) {
        const QJsonObject obj = val.toObject();
        const QString ifname = obj.value(QStringLiteral("ifname")).toString().trimmed();
        if (ifname.isEmpty() || ifname == QLatin1String("lo"))
            continue;
        const QString oper = obj.value(QStringLiteral("operstate")).toString().toLower();
        QString ipv4;
        QString ipv6;
        for (const QJsonValue &av : obj.value(QStringLiteral("addr_info")).toArray()) {
            const QJsonObject a = av.toObject();
            QString family = a.value(QStringLiteral("family")).toString();
            const QString local = a.value(QStringLiteral("local")).toString();
            const int prefix = a.value(QStringLiteral("prefixlen")).toInt();
            if (local.isEmpty())
                continue;
            if (family.isEmpty())
                family = local.contains(QLatin1Char(':')) ? QStringLiteral("inet6") : QStringLiteral("inet");
            const QString formatted = prefix > 0 ? QStringLiteral("%1/%2").arg(local).arg(prefix) : local;
            if (family == QLatin1String("inet") && ipv4.isEmpty())
                ipv4 = formatted;
            else if (family == QLatin1String("inet6") && ipv6.isEmpty() && !local.startsWith(QLatin1String("fe80")))
                ipv6 = formatted;
        }
        QVariantMap info;
        info.insert(QStringLiteral("operstate"), oper);
        info.insert(QStringLiteral("ipv4"), ipv4);
        info.insert(QStringLiteral("ipv6"), ipv6);
        byIface.insert(ifname, info);
    }
    return byIface;
}

QVariantList NetworkBackend::mergeInterfaces(const QVariantList &nmDevs, const QVariantMap &ipMap) {
    QVariantList out;
    QSet<QString> seen;

    for (const QVariant &v : nmDevs) {
        QVariantMap m = v.toMap();
        const QString dev = m.value(QStringLiteral("device")).toString();
        seen.insert(dev);
        const QVariantMap ipInfo = ipMap.value(dev).toMap();
        m.insert(QStringLiteral("ipv4"), ipInfo.value(QStringLiteral("ipv4")).toString());
        m.insert(QStringLiteral("ipv6"), ipInfo.value(QStringLiteral("ipv6")).toString());
        m.insert(QStringLiteral("operstate"), ipInfo.value(QStringLiteral("operstate")).toString());
        const QString state = m.value(QStringLiteral("state")).toString().toLower();
        m.insert(QStringLiteral("connected"), state == QLatin1String("connected") || !m.value(QStringLiteral("ipv4")).toString().isEmpty());
        out.append(m);
    }

    for (auto it = ipMap.constBegin(); it != ipMap.constEnd(); ++it) {
        if (seen.contains(it.key()))
            continue;
        const QVariantMap ipInfo = it.value().toMap();
        const QString ipv4 = ipInfo.value(QStringLiteral("ipv4")).toString();
        const QString oper = ipInfo.value(QStringLiteral("operstate")).toString();
        QVariantMap m;
        m.insert(QStringLiteral("device"), it.key());
        m.insert(QStringLiteral("type"), it.key().startsWith(QLatin1String("wg")) ? QStringLiteral("wireguard") : QStringLiteral("ethernet"));
        m.insert(QStringLiteral("state"), oper == QLatin1String("up") || !ipv4.isEmpty() ? QStringLiteral("connected") : oper);
        m.insert(QStringLiteral("connection"), QString());
        m.insert(QStringLiteral("ipv4"), ipv4);
        m.insert(QStringLiteral("ipv6"), ipInfo.value(QStringLiteral("ipv6")).toString());
        m.insert(QStringLiteral("operstate"), oper);
        m.insert(QStringLiteral("connected"), oper == QLatin1String("up") || !ipv4.isEmpty());
        out.append(m);
    }

    return out;
}

void NetworkBackend::parseNmcliConnections(const QString &text,
                                           QVariantList *wifiSavedOut,
                                           QVariantList *vpnOut,
                                           QVariantMap *devToConnUuidOut) {
    // Fields: NAME:UUID:TYPE:DEVICE
    QVariantList wifiSaved;
    QVariantList vpnList;
    QVariantMap devToUuid;

    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &rawLine : lines) {
        const QStringList f = splitNmcliTerseLine(rawLine.trimmed());
        if (f.size() < 4)
            continue;
        const QString name = f[0].trimmed();
        const QString uuid = f[1].trimmed();
        const QString type = f[2].trimmed();
        const QString device = (f[3].trimmed() != QLatin1String("--")) ? f[3].trimmed() : QString();
        if (name.isEmpty() || uuid.isEmpty())
            continue;

        if (!device.isEmpty() && type != QLatin1String("wireguard") && type != QLatin1String("vpn"))
            devToUuid.insert(device, uuid);

        if (type == QLatin1String("802-11-wireless") || type == QLatin1String("wifi")) {
            QVariantMap m;
            m.insert(QStringLiteral("name"), name);
            m.insert(QStringLiteral("uuid"), uuid);
            m.insert(QStringLiteral("device"), device);
            m.insert(QStringLiteral("active"), !device.isEmpty());
            wifiSaved.append(m);
        } else if (type == QLatin1String("wireguard") || type == QLatin1String("vpn")) {
            QVariantMap m;
            m.insert(QStringLiteral("name"), name);
            m.insert(QStringLiteral("uuid"), uuid);
            m.insert(QStringLiteral("type"), type == QLatin1String("wireguard") ? QStringLiteral("WireGuard") : QStringLiteral("OpenVPN"));
            m.insert(QStringLiteral("rawType"), type);
            m.insert(QStringLiteral("device"), device);
            m.insert(QStringLiteral("active"), !device.isEmpty());
            vpnList.append(m);
        }
    }

    if (wifiSavedOut)
        *wifiSavedOut = wifiSaved;
    if (vpnOut)
        *vpnOut = vpnList;
    if (devToConnUuidOut)
        *devToConnUuidOut = devToUuid;
}

QVariantMap NetworkBackend::parseNmcliConnectionDetail(const QString &text) {
    QVariantMap out;
    out.insert(QStringLiteral("method"), QStringLiteral("auto"));
    QStringList dnsParts;
    QString address;
    QString gateway;

    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &raw : lines) {
        const qsizetype colon = raw.indexOf(QLatin1Char(':'));
        if (colon <= 0)
            continue;
        const QString key = raw.left(colon).trimmed();
        const QString val = raw.mid(colon + 1).trimmed();
        if (val.isEmpty() || val == QLatin1String("--"))
            continue;
        if (key == QLatin1String("ipv4.method"))
            out.insert(QStringLiteral("method"), val == QLatin1String("manual") ? QStringLiteral("manual") : QStringLiteral("auto"));
        else if (key == QLatin1String("ipv4.addresses"))
            address = val.section(QLatin1Char(','), 0, 0).trimmed();
        else if (key == QLatin1String("ipv4.gateway"))
            gateway = val;
        else if (key == QLatin1String("ipv4.dns") || key.startsWith(QLatin1String("IP4.DNS"))) {
            const QStringList pieces = val.split(QRegularExpression(QStringLiteral("[,\\s]+")), Qt::SkipEmptyParts);
            for (const QString &p : pieces) {
                if (!dnsParts.contains(p))
                    dnsParts.append(p);
            }
        } else if (key.startsWith(QLatin1String("IP4.ADDRESS")) && address.isEmpty()) {
            address = val;
        } else if (key.startsWith(QLatin1String("IP4.GATEWAY")) && gateway.isEmpty()) {
            gateway = val;
        }
    }

    out.insert(QStringLiteral("address"), address);
    out.insert(QStringLiteral("gateway"), gateway);
    out.insert(QStringLiteral("dns"), dnsParts.join(QStringLiteral(", ")));
    return out;
}

QVariantMap NetworkBackend::parseTailscaleStatusJson(const QByteArray &json) {
    QVariantMap out;
    out.insert(QStringLiteral("connected"), false);
    out.insert(QStringLiteral("ip"), QString());
    out.insert(QStringLiteral("tailnet"), QString());
    out.insert(QStringLiteral("exitNode"), QString());
    out.insert(QStringLiteral("peers"), QVariantList());

    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isObject())
        return out;
    const QJsonObject root = doc.object();
    const QString state = root.value(QStringLiteral("BackendState")).toString();
    out.insert(QStringLiteral("connected"), state == QLatin1String("Running"));

    const QJsonObject selfObj = root.value(QStringLiteral("Self")).toObject();
    const QJsonArray selfIps = selfObj.value(QStringLiteral("TailscaleIPs")).toArray();
    if (!selfIps.isEmpty())
        out.insert(QStringLiteral("ip"), selfIps.first().toString());

    const QJsonObject currentTailnet = root.value(QStringLiteral("CurrentTailnet")).toObject();
    out.insert(QStringLiteral("tailnet"), currentTailnet.value(QStringLiteral("Name")).toString());

    const QJsonObject exitStatus = root.value(QStringLiteral("ExitNodeStatus")).toObject();
    if (!exitStatus.isEmpty())
        out.insert(QStringLiteral("exitNode"), exitStatus.value(QStringLiteral("ID")).toString());

    QVariantList peers;
    const QJsonObject peerMap = root.value(QStringLiteral("Peer")).toObject();
    for (auto it = peerMap.constBegin(); it != peerMap.constEnd(); ++it) {
        const QJsonObject p = it.value().toObject();
        const QJsonArray pIps = p.value(QStringLiteral("TailscaleIPs")).toArray();
        QVariantMap pm;
        pm.insert(QStringLiteral("hostName"), p.value(QStringLiteral("HostName")).toString());
        pm.insert(QStringLiteral("os"), p.value(QStringLiteral("OS")).toString());
        pm.insert(QStringLiteral("online"), p.value(QStringLiteral("Online")).toBool());
        pm.insert(QStringLiteral("ip"), pIps.isEmpty() ? QString() : pIps.first().toString());
        pm.insert(QStringLiteral("exitNode"), p.value(QStringLiteral("ExitNode")).toBool());
        peers.append(pm);
    }
    out.insert(QStringLiteral("peers"), peers);
    return out;
}

QVariantMap NetworkBackend::parseUfwStatusNumbered(const QString &text) {
    QVariantMap out;
    out.insert(QStringLiteral("active"), false);
    out.insert(QStringLiteral("defaultIn"), QStringLiteral("deny"));
    out.insert(QStringLiteral("defaultOut"), QStringLiteral("allow"));
    QVariantList rules;

    static const QRegularExpression ruleRe(
        QStringLiteral("^\\[\\s*(\\d+)\\]\\s+(.+?)\\s+(ALLOW IN|ALLOW OUT|ALLOW FWD|ALLOW|DENY IN|DENY OUT|DENY|REJECT IN|REJECT|LIMIT IN|LIMIT)\\s+(.*)$"));
    static const QRegularExpression defaultRe(
        QStringLiteral("Default:\\s*(\\w+)\\s*\\(incoming\\),\\s*(\\w+)\\s*\\(outgoing\\)"));

    const QStringList lines = text.split(QLatin1Char('\n'));
    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        if (line.startsWith(QLatin1String("Status:"))) {
            out.insert(QStringLiteral("active"), line.contains(QLatin1String("active"), Qt::CaseInsensitive)
                                                      && !line.contains(QLatin1String("inactive"), Qt::CaseInsensitive));
            continue;
        }
        const auto dMatch = defaultRe.match(line);
        if (dMatch.hasMatch()) {
            out.insert(QStringLiteral("defaultIn"), dMatch.captured(1).toLower());
            out.insert(QStringLiteral("defaultOut"), dMatch.captured(2).toLower());
            continue;
        }
        const auto rMatch = ruleRe.match(line);
        if (rMatch.hasMatch()) {
            QVariantMap rm;
            rm.insert(QStringLiteral("number"), rMatch.captured(1).toInt());
            rm.insert(QStringLiteral("to"), rMatch.captured(2).trimmed());
            rm.insert(QStringLiteral("action"), rMatch.captured(3).trimmed());
            rm.insert(QStringLiteral("from"), rMatch.captured(4).trimmed());
            rules.append(rm);
        }
    }

    out.insert(QStringLiteral("rules"), rules);
    return out;
}

// =============================================================================
// REFRESH & DATA QUERIES
// =============================================================================

void NetworkBackend::refreshAll() {
    m_demoMode = false;
    m_nmcliAvailable = !m_deps.findExecutable(QStringLiteral("nmcli")).isEmpty();
    m_ufwAvailable = !m_deps.findExecutable(QStringLiteral("ufw")).isEmpty();
    m_tailscaleAvailable = !m_deps.findExecutable(QStringLiteral("tailscale")).isEmpty();
    emit stateChanged();
    emit vpnChanged();
    emit firewallChanged();

    if (m_nmcliAvailable) {
        queryConnectivity();
        queryWifiState();
        queryWifiScanList();
        queryConnections();
        queryDevicesAndIps();
    } else {
        queryDevicesAndIps();
    }

    if (m_tailscaleAvailable)
        queryTailscale();

    if (m_ufwAvailable)
        queryFirewall(false);
    else {
        m_firewallLocked = false;
        m_firewallActive = false;
        m_firewallNotice = tr("ufw is not installed on this system.");
        emit firewallChanged();
    }
}

void NetworkBackend::queryConnectivity() {
    runCommand(QStringLiteral("nmcli"), {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("CONNECTIVITY"), QStringLiteral("g")},
               false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   m_connectivityState = normalizeConnectivityWord(res.stdOut);
                   emit stateChanged();
               });
}

void NetworkBackend::queryWifiState() {
    runCommand(QStringLiteral("nmcli"), {QStringLiteral("radio"), QStringLiteral("wifi")},
               false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   const QString w = res.stdOut.trimmed().toLower();
                   m_wifiEnabled = (w == QLatin1String("enabled") || w == QLatin1String("yes") || w == QLatin1String("on"));
                   emit wifiChanged();
               });
}

void NetworkBackend::queryWifiScanList() {
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("-t"), QStringLiteral("-e"), QStringLiteral("yes"),
                QStringLiteral("-f"), QStringLiteral("IN-USE,SSID,SIGNAL,SECURITY,FREQ,BSSID"),
                QStringLiteral("dev"), QStringLiteral("wifi"), QStringLiteral("list")},
               false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   m_allWifi = parseNmcliWifiList(res.stdOut);
                   m_connectedSsid.clear();
                   m_connectedSignal = 0;
                   for (const QVariant &v : std::as_const(m_allWifi)) {
                       const QVariantMap m = v.toMap();
                       if (m.value(QStringLiteral("inUse")).toBool()) {
                           m_connectedSsid = m.value(QStringLiteral("ssid")).toString();
                           m_connectedSignal = m.value(QStringLiteral("signal")).toInt();
                           break;
                       }
                   }
                   rebuildFilteredWifi();
               });
}

void NetworkBackend::queryConnections() {
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("-t"), QStringLiteral("-e"), QStringLiteral("yes"),
                QStringLiteral("-f"), QStringLiteral("NAME,UUID,TYPE,DEVICE"),
                QStringLiteral("connection"), QStringLiteral("show")},
               false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   parseNmcliConnections(res.stdOut, &m_savedWifiProfiles, &m_vpnProfiles, &m_ifaceToConnUuid);

                   const QString prevHotspotSsid = m_hotspotSsid;
                   m_hotspotActive = false;
                   m_hotspotSsid.clear();
                   for (const QVariant &v : std::as_const(m_savedWifiProfiles)) {
                       const QVariantMap m = v.toMap();
                       if (m.value(QStringLiteral("name")).toString() == QLatin1String("Hotspot")
                           && m.value(QStringLiteral("active")).toBool()) {
                           m_hotspotActive = true;
                           m_hotspotSsid = prevHotspotSsid.isEmpty() ? m.value(QStringLiteral("name")).toString() : prevHotspotSsid;
                           break;
                       }
                   }

                   m_activeVpnName.clear();
                   for (const QVariant &v : std::as_const(m_vpnProfiles)) {
                       const QVariantMap m = v.toMap();
                       if (m.value(QStringLiteral("active")).toBool()) {
                           m_activeVpnName = m.value(QStringLiteral("name")).toString();
                           break;
                       }
                   }

                   if (!m_selectedInterface.isEmpty()) {
                       const QString uuid = m_ifaceToConnUuid.value(m_selectedInterface).toString();
                       if (uuid != m_selectedConnectionUuid) {
                           m_selectedConnectionUuid = uuid;
                           emit selectedInterfaceChanged();
                           querySelectedConnectionDetails();
                       }
                   }

                   emit wifiChanged();
                   emit vpnChanged();
               });
}

void NetworkBackend::queryDevicesAndIps() {
    if (m_nmcliAvailable) {
        runCommand(QStringLiteral("nmcli"),
                   {QStringLiteral("-t"), QStringLiteral("-e"), QStringLiteral("yes"),
                    QStringLiteral("-f"), QStringLiteral("DEVICE,TYPE,STATE,CONNECTION"),
                    QStringLiteral("dev"), QStringLiteral("status")},
                   false, nullptr, [this](const CommandResult &res) {
                       if (m_demoMode)
                           return;
                       if (res.exitCode == 0)
                           m_nmDevices = parseNmcliDevices(res.stdOut);
                       for (const QVariant &v : std::as_const(m_nmDevices)) {
                           const QVariantMap m = v.toMap();
                           if (m.value(QStringLiteral("type")).toString() == QLatin1String("wifi")) {
                               m_wifiDevice = m.value(QStringLiteral("device")).toString();
                               break;
                           }
                       }
                       m_interfaces = mergeInterfaces(m_nmDevices, m_ipByDevice);
                       syncPrimarySummary();
                       emit interfacesChanged();
                       emit wifiChanged();
                   });
    }

    runCommand(QStringLiteral("ip"), {QStringLiteral("-j"), QStringLiteral("addr")},
               false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   m_ipByDevice = parseIpAddrJson(res.stdOut.toUtf8());
                   m_interfaces = mergeInterfaces(m_nmDevices, m_ipByDevice);
                   syncPrimarySummary();
                   emit interfacesChanged();
               });
}

void NetworkBackend::syncPrimarySummary() {
    QString pickedIface;
    QString pickedIp;
    for (const QVariant &v : std::as_const(m_interfaces)) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("connected")).toBool() && !m.value(QStringLiteral("ipv4")).toString().isEmpty()) {
            pickedIface = m.value(QStringLiteral("device")).toString();
            pickedIp = m.value(QStringLiteral("ipv4")).toString();
            break;
        }
    }
    if (pickedIface.isEmpty() && !m_interfaces.isEmpty())
        pickedIface = m_interfaces.constFirst().toMap().value(QStringLiteral("device")).toString();

    m_primaryInterface = pickedIface;
    m_primaryIpv4 = pickedIp;
    if (!m_nmcliAvailable)
        m_connectivityState = m_primaryIpv4.isEmpty() ? QStringLiteral("offline") : QStringLiteral("online");

    if (m_selectedInterface.isEmpty() && !m_primaryInterface.isEmpty())
        selectInterface(m_primaryInterface);

    emit stateChanged();
}

void NetworkBackend::selectInterface(const QString &device) {
    if (!isValidInterfaceName(device) || m_selectedInterface == device)
        return;
    m_selectedInterface = device;
    m_selectedConnectionUuid = m_ifaceToConnUuid.value(device).toString();
    m_selectedDnsServers.clear();
    m_selectedIpv4Method = QStringLiteral("auto");
    m_selectedIpv4Address.clear();
    m_selectedIpv4Gateway.clear();
    for (const QVariant &v : std::as_const(m_interfaces)) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("device")).toString() == device) {
            m_selectedIpv4Address = m.value(QStringLiteral("ipv4")).toString();
            break;
        }
    }
    emit selectedInterfaceChanged();
    querySelectedConnectionDetails();
}

void NetworkBackend::querySelectedConnectionDetails() {
    if (m_demoMode || !m_nmcliAvailable || m_selectedConnectionUuid.isEmpty())
        return;
    const QString targetUuid = m_selectedConnectionUuid;
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("-t"), QStringLiteral("connection"), QStringLiteral("show"), QStringLiteral("uuid"), targetUuid},
               false, nullptr, [this, targetUuid](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0 || targetUuid != m_selectedConnectionUuid)
                       return;
                   const QVariantMap det = parseNmcliConnectionDetail(res.stdOut);
                   m_selectedIpv4Method = det.value(QStringLiteral("method")).toString();
                   if (!det.value(QStringLiteral("address")).toString().isEmpty())
                       m_selectedIpv4Address = det.value(QStringLiteral("address")).toString();
                   m_selectedIpv4Gateway = det.value(QStringLiteral("gateway")).toString();
                   m_selectedDnsServers = det.value(QStringLiteral("dns")).toString();
                   emit selectedInterfaceChanged();
               });
}

void NetworkBackend::queryTailscale() {
    runCommand(QStringLiteral("tailscale"), {QStringLiteral("status"), QStringLiteral("--json")},
               false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode)
                       return;
                   if (res.exitCode != 0 && res.stdOut.trimmed().isEmpty()) {
                       m_tailscaleConnected = false;
                       emit vpnChanged();
                       return;
                   }
                   const QVariantMap ts = parseTailscaleStatusJson(res.stdOut.toUtf8());
                   m_tailscaleConnected = ts.value(QStringLiteral("connected")).toBool();
                   m_tailscaleIp = ts.value(QStringLiteral("ip")).toString();
                   m_tailscaleTailnet = ts.value(QStringLiteral("tailnet")).toString();
                   m_tailscaleExitNode = ts.value(QStringLiteral("exitNode")).toString();
                   m_tailscalePeers = ts.value(QStringLiteral("peers")).toList();
                   emit vpnChanged();
               });
}

void NetworkBackend::queryFirewall(bool elevated) {
    // Never elevate silently on startup; only use pkexec when elevated == true.
    if (!elevated) {
        m_firewallLocked = true;
        const int confState = readUfwConfEnabled();
        if (confState == 1)
            m_firewallActive = true;
        else if (confState == 0)
            m_firewallActive = false;
        m_firewallNotice = tr("Click Unlock Firewall above to inspect and manage UFW rules.");
        emit firewallChanged();
        return;
    }

    setBusy(true);
    runCommand(QStringLiteral("pkexec"), {QStringLiteral("ufw"), QStringLiteral("status"), QStringLiteral("verbose")},
               false, nullptr, [this](const CommandResult &vRes) {
                   if (m_demoMode) {
                       setBusy(false);
                       return;
                   }
                   if (vRes.exitCode != 0) {
                       setBusy(false);
                       m_firewallLocked = true;
                       m_firewallNotice = formatRunnerError(vRes);
                       emit firewallChanged();
                       setBanner(tr("Firewall authorization failed: %1").arg(formatRunnerError(vRes)), true);
                       return;
                   }
                   const QVariantMap parsedVerbose = parseUfwStatusNumbered(vRes.stdOut);
                   m_firewallActive = parsedVerbose.value(QStringLiteral("active")).toBool();
                   m_firewallDefaultIn = parsedVerbose.value(QStringLiteral("defaultIn")).toString();
                   m_firewallDefaultOut = parsedVerbose.value(QStringLiteral("defaultOut")).toString();

                   runCommand(QStringLiteral("pkexec"), {QStringLiteral("ufw"), QStringLiteral("status"), QStringLiteral("numbered")},
                              false, nullptr, [this](const CommandResult &nRes) {
                                  setBusy(false);
                                  if (m_demoMode)
                                      return;
                                  m_firewallLocked = false;
                                  m_firewallNotice.clear();
                                  if (nRes.exitCode == 0) {
                                      const QVariantMap parsedNum = parseUfwStatusNumbered(nRes.stdOut);
                                      m_firewallActive = parsedNum.value(QStringLiteral("active")).toBool();
                                      m_allRules = parsedNum.value(QStringLiteral("rules")).toList();
                                  }
                                  rebuildFilteredRules();
                              });
               });
}

void NetworkBackend::rebuildFilteredWifi() {
    const QString q = m_wifiFilter.trimmed().toLower();
    QVariantList out;
    for (const QVariant &v : std::as_const(m_allWifi)) {
        const QVariantMap m = v.toMap();
        if (!q.isEmpty()) {
            const QString hay = QStringLiteral("%1 %2 %3")
                                    .arg(m.value(QStringLiteral("ssid")).toString(),
                                         m.value(QStringLiteral("security")).toString(),
                                         m.value(QStringLiteral("band")).toString())
                                    .toLower();
            if (!hay.contains(q))
                continue;
        }
        out.append(m);
    }
    m_filteredWifi = out;
    emit wifiChanged();
}

void NetworkBackend::rebuildFilteredRules() {
    const QString q = m_firewallFilter.trimmed().toLower();
    QVariantList out;
    for (const QVariant &v : std::as_const(m_allRules)) {
        const QVariantMap m = v.toMap();
        if (!q.isEmpty()) {
            const QString hay = QStringLiteral("%1 %2 %3")
                                    .arg(m.value(QStringLiteral("to")).toString(),
                                         m.value(QStringLiteral("action")).toString(),
                                         m.value(QStringLiteral("from")).toString())
                                    .toLower();
            if (!hay.contains(q))
                continue;
        }
        out.append(m);
    }
    m_filteredRules = out;
    emit firewallChanged();
}

// =============================================================================
// WI-FI & HOTSPOT ACTIONS
// =============================================================================

void NetworkBackend::setWifiEnabled(bool enabled) {
    setBusy(true);
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("radio"), QStringLiteral("wifi"), enabled ? QStringLiteral("on") : QStringLiteral("off")},
               true, nullptr, [this, enabled](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       m_wifiEnabled = enabled;
                       if (!enabled) {
                           m_connectedSsid.clear();
                           m_connectedSignal = 0;
                       }
                       emit wifiChanged();
                       setBanner(enabled ? tr("Wi-Fi radio enabled") : tr("Wi-Fi radio disabled"), false);
                       if (enabled)
                           rescanWifi();
                   } else {
                       setBanner(tr("Failed to toggle Wi-Fi: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::rescanWifi() {
    setBusy(true);
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("dev"), QStringLiteral("wifi"), QStringLiteral("rescan")},
               false, nullptr, [this](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Scanned nearby Wi-Fi networks"), false);
                       queryWifiScanList();
                   } else {
                       setBanner(tr("Wi-Fi scan failed: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::connectWifi(const QString &ssid, const QString &password, bool isHidden) {
    if (!isValidSsid(ssid)) {
        setBanner(tr("Enter a valid Wi-Fi SSID (1–32 bytes)."), true);
        return;
    }

    QStringList args{QStringLiteral("dev"), QStringLiteral("wifi"), QStringLiteral("connect"), ssid};
    if (!password.isEmpty())
        args << QStringLiteral("password") << password;
    if (isHidden)
        args << QStringLiteral("hidden") << QStringLiteral("yes");

    setBusy(true);
    runCommand(QStringLiteral("nmcli"), args, true, nullptr, [this, ssid](const CommandResult &res) {
        setBusy(false);
        if (res.exitCode == 0) {
            setBanner(tr("Connected to %1").arg(ssid), false);
            queryWifiScanList();
            queryConnections();
            queryDevicesAndIps();
        } else {
            setBanner(tr("Failed to connect to %1: %2").arg(ssid, formatRunnerError(res)), true);
        }
    });
}

void NetworkBackend::disconnectDevice(const QString &device) {
    if (!isValidInterfaceName(device)) {
        setBanner(tr("Invalid network interface: %1").arg(device), true);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("nmcli"), {QStringLiteral("dev"), QStringLiteral("disconnect"), device},
               true, nullptr, [this, device](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Disconnected %1").arg(device), false);
                       queryWifiScanList();
                       queryConnections();
                       queryDevicesAndIps();
                   } else {
                       setBanner(tr("Failed to disconnect %1: %2").arg(device, formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::connectProfile(const QString &uuid) {
    if (!isValidConnectionId(uuid))
        return;
    setBusy(true);
    runCommand(QStringLiteral("nmcli"), {QStringLiteral("connection"), QStringLiteral("up"), QStringLiteral("uuid"), uuid},
               true, nullptr, [this](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Activated saved network profile"), false);
                       queryWifiScanList();
                       queryConnections();
                       queryDevicesAndIps();
                   } else {
                       setBanner(tr("Failed to activate profile: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::forgetProfile(const QString &uuid) {
    if (!isValidConnectionId(uuid))
        return;
    setBusy(true);
    runCommand(QStringLiteral("nmcli"), {QStringLiteral("connection"), QStringLiteral("delete"), QStringLiteral("uuid"), uuid},
               true, nullptr, [this](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Removed saved network profile"), false);
                       queryConnections();
                       queryWifiScanList();
                   } else {
                       setBanner(tr("Failed to remove profile: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::startHotspot(const QString &ssid, const QString &password) {
    if (!isValidSsid(ssid)) {
        setBanner(tr("Enter a valid hotspot name (1–32 bytes)."), true);
        return;
    }
    if (password.size() < 8) {
        setBanner(tr("Hotspot password must be at least 8 characters."), true);
        return;
    }
    QStringList args{QStringLiteral("dev"), QStringLiteral("wifi"), QStringLiteral("hotspot"),
                     QStringLiteral("ssid"), ssid, QStringLiteral("password"), password};
    if (isValidInterfaceName(m_wifiDevice))
        args << QStringLiteral("ifname") << m_wifiDevice;

    setBusy(true);
    runCommand(QStringLiteral("nmcli"), args, true, nullptr, [this, ssid](const CommandResult &res) {
        setBusy(false);
        if (res.exitCode == 0) {
            m_hotspotActive = true;
            m_hotspotSsid = ssid;
            emit wifiChanged();
            setBanner(tr("Started Wi-Fi hotspot '%1'").arg(ssid), false);
            queryConnections();
            queryDevicesAndIps();
        } else {
            setBanner(tr("Failed to start hotspot: %1").arg(formatRunnerError(res)), true);
        }
    });
}

void NetworkBackend::stopHotspot() {
    setBusy(true);
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("connection"), QStringLiteral("down"), QStringLiteral("id"), QStringLiteral("Hotspot")},
               true, nullptr, [this](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       m_hotspotActive = false;
                       m_hotspotSsid.clear();
                       emit wifiChanged();
                       setBanner(tr("Stopped Wi-Fi hotspot"), false);
                       queryConnections();
                       queryDevicesAndIps();
                   } else {
                       setBanner(tr("Failed to stop hotspot: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

// =============================================================================
// INTERFACES, DNS & STATIC IPV4
// =============================================================================

void NetworkBackend::applyDnsPreset(const QString &connUuid, const QString &presetOrCsv) {
    if (!isValidConnectionId(connUuid)) {
        setBanner(tr("Select a managed connection first."), true);
        return;
    }

    QString dnsValue;
    bool autoDns = false;
    const QString key = presetOrCsv.trimmed().toLower();
    if (key == QLatin1String("auto") || key.isEmpty()) {
        autoDns = true;
    } else if (key == QLatin1String("cloudflare")) {
        dnsValue = QStringLiteral("1.1.1.1 1.0.0.1");
    } else if (key == QLatin1String("quad9")) {
        dnsValue = QStringLiteral("9.9.9.9 149.112.112.112");
    } else if (key == QLatin1String("google")) {
        dnsValue = QStringLiteral("8.8.8.8 8.8.4.4");
    } else {
        QStringList parsed;
        if (!isValidDnsList(presetOrCsv, &parsed)) {
            setBanner(tr("Enter valid comma or space-separated IPv4/IPv6 DNS servers."), true);
            return;
        }
        dnsValue = parsed.join(QLatin1Char(' '));
    }

    QStringList args{QStringLiteral("connection"), QStringLiteral("modify"), QStringLiteral("uuid"), connUuid};
    if (autoDns) {
        args << QStringLiteral("ipv4.dns") << QString() << QStringLiteral("ipv4.ignore-auto-dns") << QStringLiteral("no");
    } else {
        args << QStringLiteral("ipv4.dns") << dnsValue << QStringLiteral("ipv4.ignore-auto-dns") << QStringLiteral("yes");
    }

    setBusy(true);
    runCommand(QStringLiteral("nmcli"), args, true, nullptr, [this, connUuid, autoDns, dnsValue](const CommandResult &res) {
        if (res.exitCode != 0) {
            setBusy(false);
            setBanner(tr("Failed to update DNS: %1").arg(formatRunnerError(res)), true);
            return;
        }
        runCommand(QStringLiteral("nmcli"), {QStringLiteral("connection"), QStringLiteral("up"), QStringLiteral("uuid"), connUuid},
                   true, nullptr, [this, autoDns, dnsValue](const CommandResult &upRes) {
                       setBusy(false);
                       if (upRes.exitCode == 0) {
                           const QString formattedDns = dnsValue.split(QLatin1Char(' '), Qt::SkipEmptyParts).join(QStringLiteral(", "));
                           m_selectedDnsServers = autoDns ? QString() : formattedDns;
                           emit selectedInterfaceChanged();
                           setBanner(autoDns ? tr("Restored automatic DHCP DNS") : tr("Applied DNS servers: %1").arg(formattedDns), false);
                           querySelectedConnectionDetails();
                       } else {
                           setBanner(tr("DNS saved but reactivating connection failed: %1").arg(formatRunnerError(upRes)), true);
                       }
                   });
    });
}

void NetworkBackend::applyIpv4Config(const QString &connUuid,
                                     bool manual,
                                     const QString &cidr,
                                     const QString &gateway,
                                     const QString &dnsCsv) {
    if (!isValidConnectionId(connUuid)) {
        setBanner(tr("Select a managed connection first."), true);
        return;
    }

    QStringList dnsNormalized;
    if (!dnsCsv.trimmed().isEmpty() && !isValidDnsList(dnsCsv, &dnsNormalized)) {
        setBanner(tr("Invalid DNS server list."), true);
        return;
    }

    QStringList args{QStringLiteral("connection"), QStringLiteral("modify"), QStringLiteral("uuid"), connUuid};
    if (manual) {
        if (!isValidIpv4Cidr(cidr)) {
            setBanner(tr("Enter a valid IPv4 CIDR address (e.g. 192.168.1.50/24)."), true);
            return;
        }
        if (!gateway.trimmed().isEmpty() && !isValidIpv4(gateway)) {
            setBanner(tr("Enter a valid IPv4 gateway address."), true);
            return;
        }
        args << QStringLiteral("ipv4.method") << QStringLiteral("manual")
             << QStringLiteral("ipv4.addresses") << cidr.trimmed()
             << QStringLiteral("ipv4.gateway") << gateway.trimmed();
        if (!dnsNormalized.isEmpty())
            args << QStringLiteral("ipv4.dns") << dnsNormalized.join(QLatin1Char(' '))
                 << QStringLiteral("ipv4.ignore-auto-dns") << QStringLiteral("yes");
    } else {
        args << QStringLiteral("ipv4.method") << QStringLiteral("auto")
             << QStringLiteral("ipv4.addresses") << QString()
             << QStringLiteral("ipv4.gateway") << QString()
             << QStringLiteral("ipv4.dns") << dnsNormalized.join(QLatin1Char(' '))
             << QStringLiteral("ipv4.ignore-auto-dns") << (dnsNormalized.isEmpty() ? QStringLiteral("no") : QStringLiteral("yes"));
    }

    setBusy(true);
    runCommand(QStringLiteral("nmcli"), args, true, nullptr, [this, connUuid, manual](const CommandResult &res) {
        if (res.exitCode != 0) {
            setBusy(false);
            setBanner(tr("Failed to update IPv4 config: %1").arg(formatRunnerError(res)), true);
            return;
        }
        runCommand(QStringLiteral("nmcli"), {QStringLiteral("connection"), QStringLiteral("up"), QStringLiteral("uuid"), connUuid},
                   true, nullptr, [this, manual](const CommandResult &upRes) {
                       setBusy(false);
                       if (upRes.exitCode == 0) {
                           setBanner(manual ? tr("Applied static IPv4 configuration") : tr("Switched interface to Automatic DHCP"), false);
                           queryDevicesAndIps();
                           querySelectedConnectionDetails();
                       } else {
                           setBanner(tr("Failed to apply IPv4 config: %1").arg(formatRunnerError(upRes)), true);
                       }
                   });
    });
}

// =============================================================================
// VPN & TAILSCALE ACTIONS
// =============================================================================

void NetworkBackend::importVpnProfile(const QString &type, const QString &filePath) {
    if (!isValidVpnFile(filePath, type)) {
        setBanner(type == QLatin1String("wireguard")
                      ? tr("Select a readable WireGuard .conf file.")
                      : tr("Select a readable OpenVPN .ovpn or .conf file."),
                  true);
        return;
    }

    const QFileInfo fi(filePath.trimmed());
    setBusy(true);
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("connection"), QStringLiteral("import"), QStringLiteral("type"), type, QStringLiteral("file"), fi.absoluteFilePath()},
               true, nullptr, [this, fi](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Imported VPN profile '%1'").arg(fi.fileName()), false);
                       queryConnections();
                   } else {
                       setBanner(tr("VPN import failed: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::toggleVpn(const QString &uuid, bool activate) {
    if (!isValidConnectionId(uuid))
        return;
    setBusy(true);
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("connection"), activate ? QStringLiteral("up") : QStringLiteral("down"), QStringLiteral("uuid"), uuid},
               true, nullptr, [this, activate](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(activate ? tr("VPN tunnel connected") : tr("VPN tunnel disconnected"), false);
                       queryConnections();
                       queryDevicesAndIps();
                   } else {
                       setBanner(tr("VPN toggle failed: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::deleteVpnProfile(const QString &uuid) {
    if (!isValidConnectionId(uuid))
        return;
    setBusy(true);
    runCommand(QStringLiteral("nmcli"),
               {QStringLiteral("connection"), QStringLiteral("delete"), QStringLiteral("uuid"), uuid},
               true, nullptr, [this](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Deleted VPN profile"), false);
                       queryConnections();
                   } else {
                       setBanner(tr("Failed to delete VPN profile: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::setTailscaleConnected(bool connected) {
    setBusy(true);
    runCommand(QStringLiteral("pkexec"),
               {QStringLiteral("tailscale"), connected ? QStringLiteral("up") : QStringLiteral("down")},
               true, nullptr, [this, connected](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       m_tailscaleConnected = connected;
                       emit vpnChanged();
                       setBanner(connected ? tr("Tailscale connected") : tr("Tailscale disconnected"), false);
                       queryTailscale();
                   } else {
                       setBanner(tr("Tailscale action failed: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::openOproStoreForTailscale() {
    QProcess::startDetached(QStringLiteral("opro-store"), {QStringLiteral("--search"), QStringLiteral("tailscale")});
}

// =============================================================================
// FIREWALL (UFW)
// =============================================================================

void NetworkBackend::unlockFirewall() {
    if (!m_ufwAvailable) {
        setBanner(tr("ufw is not installed on this system."), true);
        return;
    }
    queryFirewall(true);
}

void NetworkBackend::setFirewallEnabled(bool enabled) {
    if (!m_ufwAvailable) {
        setBanner(tr("ufw is not installed on this system."), true);
        return;
    }
    setBusy(true);
    const QStringList args = enabled
        ? QStringList{QStringLiteral("ufw"), QStringLiteral("--force"), QStringLiteral("enable")}
        : QStringList{QStringLiteral("ufw"), QStringLiteral("disable")};
    runCommand(QStringLiteral("pkexec"), args, true, nullptr, [this, enabled](const CommandResult &res) {
        setBusy(false);
        if (res.exitCode == 0) {
            m_firewallActive = enabled;
            setBanner(enabled ? tr("Firewall (ufw) enabled") : tr("Firewall (ufw) disabled"), false);
            queryFirewall(true);
        } else {
            setBanner(tr("Failed to update firewall state: %1").arg(formatRunnerError(res)), true);
        }
    });
}

void NetworkBackend::applyFirewallPreset(const QString &preset) {
    if (!m_ufwAvailable) {
        setBanner(tr("ufw is not installed on this system."), true);
        return;
    }

    QString script;
    QString label;
    if (preset == QLatin1String("home")) {
        script = QStringLiteral("ufw default deny incoming && ufw default allow outgoing && ufw allow ssh && ufw --force enable");
        label = tr("Home (SSH allowed)");
    } else if (preset == QLatin1String("public")) {
        script = QStringLiteral("ufw default deny incoming && ufw default allow outgoing && ufw delete allow ssh >/dev/null 2>&1 || true; ufw --force enable");
        label = tr("Public (Strict)");
    } else if (preset == QLatin1String("dev")) {
        script = QStringLiteral("ufw default deny incoming && ufw default allow outgoing && ufw allow ssh && ufw allow 3000/tcp && ufw allow 8080/tcp && ufw --force enable");
        label = tr("Developer (SSH, 3000, 8080)");
    } else {
        setBanner(tr("Unknown firewall preset: %1").arg(preset), true);
        return;
    }

    setBusy(true);
    runCommand(QStringLiteral("pkexec"), {QStringLiteral("/bin/sh"), QStringLiteral("-c"), script},
               true, nullptr, [this, label](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Applied firewall preset: %1").arg(label), false);
                       queryFirewall(true);
                   } else {
                       setBanner(tr("Failed to apply preset: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void NetworkBackend::addFirewallRule(const QString &action,
                                     const QString &portSpec,
                                     const QString &proto,
                                     const QString &sourceCidr) {
    const QString act = action.trimmed().toLower();
    const QString pr = proto.trimmed().toLower();
    const QString port = portSpec.trimmed();
    const QString src = sourceCidr.trimmed();

    if (!isValidFirewallAction(act)) {
        setBanner(tr("Invalid firewall rule action."), true);
        return;
    }
    if (!isValidPortSpec(port)) {
        setBanner(tr("Enter a valid port (1–65535) or range (start:end)."), true);
        return;
    }
    if (!isValidFirewallProto(pr)) {
        setBanner(tr("Invalid firewall protocol."), true);
        return;
    }
    if (!src.isEmpty() && !isValidIpv4(src) && !isValidIpv4Cidr(src)) {
        setBanner(tr("Enter a valid IPv4 address or CIDR source (or leave empty)."), true);
        return;
    }

    const QString target = (pr == QLatin1String("any")) ? port : QStringLiteral("%1/%2").arg(port, pr);
    QStringList args{QStringLiteral("ufw"), act};
    if (!src.isEmpty())
        args << QStringLiteral("from") << src << QStringLiteral("to") << QStringLiteral("any") << QStringLiteral("port") << port;
    else
        args << target;
    if (!src.isEmpty() && pr != QLatin1String("any"))
        args << QStringLiteral("proto") << pr;

    setBusy(true);
    runCommand(QStringLiteral("pkexec"), args, true, nullptr, [this, target](const CommandResult &res) {
        setBusy(false);
        if (res.exitCode == 0) {
            setBanner(tr("Added firewall rule for %1").arg(target), false);
            queryFirewall(true);
        } else {
            setBanner(tr("Failed to add firewall rule: %1").arg(formatRunnerError(res)), true);
        }
    });
}

void NetworkBackend::deleteFirewallRule(int ruleNumber) {
    if (!isValidUfwRuleNumber(ruleNumber)) {
        setBanner(tr("Invalid firewall rule number."), true);
        return;
    }

    setBusy(true);
    runCommand(QStringLiteral("pkexec"),
               {QStringLiteral("ufw"), QStringLiteral("--force"), QStringLiteral("delete"), QString::number(ruleNumber)},
               true, nullptr, [this, ruleNumber](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Deleted firewall rule #%1").arg(ruleNumber), false);
                       queryFirewall(true);
                   } else {
                       setBanner(tr("Failed to delete rule #%1: %2").arg(ruleNumber).arg(formatRunnerError(res)), true);
                   }
               });
}

// =============================================================================
// DEMO DATA
// =============================================================================

void NetworkBackend::loadDemoData() {
    m_demoMode = true;
    m_nmcliAvailable = true;
    m_ufwAvailable = true;
    m_tailscaleAvailable = true;
    m_connectivityState = QStringLiteral("online");
    m_primaryInterface = QStringLiteral("wlan0");
    m_primaryIpv4 = QStringLiteral("192.168.1.42/24");

    m_wifiEnabled = true;
    m_wifiDevice = QStringLiteral("wlan0");
    m_connectedSsid = QStringLiteral("Home-Fiber-5G");
    m_connectedSignal = 88;
    m_hotspotActive = false;
    m_hotspotSsid.clear();

    m_allWifi = {
        QVariantMap{{"inUse", true}, {"ssid", "Home-Fiber-5G"}, {"signal", 88}, {"security", "WPA2 WPA3"}, {"secured", true}, {"band", "5 GHz"}, {"bssid", "AA:BB:CC:11:22:33"}},
        QVariantMap{{"inUse", false}, {"ssid", "Office-Mesh"}, {"signal", 72}, {"security", "WPA2"}, {"secured", true}, {"band", "5 GHz"}, {"bssid", "AA:BB:CC:44:55:66"}},
        QVariantMap{{"inUse", false}, {"ssid", "Cafe-Guest"}, {"signal", 46}, {"security", "Open"}, {"secured", false}, {"band", "2.4 GHz"}, {"bssid", "AA:BB:CC:77:88:99"}}
    };
    m_savedWifiProfiles = {
        QVariantMap{{"name", "Home-Fiber-5G"}, {"uuid", "11111111-2222-3333-4444-555555555555"}, {"device", "wlan0"}, {"active", true}},
        QVariantMap{{"name", "Office-Mesh"}, {"uuid", "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"}, {"device", ""}, {"active", false}}
    };
    rebuildFilteredWifi();

    m_interfaces = {
        QVariantMap{{"device", "wlan0"}, {"type", "wifi"}, {"state", "connected"}, {"connection", "Home-Fiber-5G"}, {"ipv4", "192.168.1.42/24"}, {"ipv6", "fd00::42/64"}, {"operstate", "up"}, {"connected", true}},
        QVariantMap{{"device", "enp0s31f6"}, {"type", "ethernet"}, {"state", "disconnected"}, {"connection", ""}, {"ipv4", ""}, {"ipv6", ""}, {"operstate", "down"}, {"connected", false}}
    };
    m_ifaceToConnUuid = {
        {"wlan0", "11111111-2222-3333-4444-555555555555"},
        {"enp0s31f6", "22222222-3333-4444-5555-666666666666"}
    };
    m_selectedInterface = QStringLiteral("wlan0");
    m_selectedConnectionUuid = QStringLiteral("11111111-2222-3333-4444-555555555555");
    m_selectedDnsServers = QStringLiteral("1.1.1.1, 1.0.0.1");
    m_selectedIpv4Method = QStringLiteral("auto");
    m_selectedIpv4Address = QStringLiteral("192.168.1.42/24");
    m_selectedIpv4Gateway = QStringLiteral("192.168.1.1");
    emit interfacesChanged();
    emit selectedInterfaceChanged();

    m_vpnProfiles = {
        QVariantMap{{"name", "wg-home"}, {"uuid", "33333333-4444-5555-6666-777777777777"}, {"type", "WireGuard"}, {"rawType", "wireguard"}, {"device", "wg-home"}, {"active", true}},
        QVariantMap{{"name", "work-eu"}, {"uuid", "44444444-5555-6666-7777-888888888888"}, {"type", "OpenVPN"}, {"rawType", "vpn"}, {"device", ""}, {"active", false}}
    };
    m_activeVpnName = QStringLiteral("wg-home");
    m_tailscaleConnected = true;
    m_tailscaleIp = QStringLiteral("100.64.0.12");
    m_tailscaleTailnet = QStringLiteral("demo.ts.net");
    m_tailscaleExitNode = QString();
    m_tailscalePeers = {
        QVariantMap{{"hostName", "nas-vault"}, {"os", "linux"}, {"online", true}, {"ip", "100.64.0.5"}, {"exitNode", false}},
        QVariantMap{{"hostName", "cloud-relay"}, {"os", "linux"}, {"online", true}, {"ip", "100.64.0.9"}, {"exitNode", true}}
    };
    emit vpnChanged();

    m_firewallLocked = false;
    m_firewallActive = true;
    m_firewallNotice.clear();
    m_firewallDefaultIn = QStringLiteral("deny");
    m_firewallDefaultOut = QStringLiteral("allow");
    m_allRules = {
        QVariantMap{{"number", 1}, {"to", "22/tcp"}, {"action", "ALLOW IN"}, {"from", "Anywhere"}},
        QVariantMap{{"number", 2}, {"to", "3000/tcp"}, {"action", "ALLOW IN"}, {"from", "192.168.1.0/24"}},
        QVariantMap{{"number", 3}, {"to", "51820/udp"}, {"action", "ALLOW IN"}, {"from", "Anywhere"}}
    };
    rebuildFilteredRules();
    emit stateChanged();
}
