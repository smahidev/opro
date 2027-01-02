#include "monitorbackend.h"
#include "humanerrors.h"

#include <QCollator>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTextStream>

#include <algorithm>
#include <csignal>
#include <memory>
#include <pwd.h>
#include <unistd.h>

namespace {
QString resolveCurrentUser() {
    const QString envUser = qEnvironmentVariable("USER");
    if (!envUser.isEmpty())
        return envUser;
    if (const struct passwd *pw = getpwuid(getuid()))
        return QString::fromLocal8Bit(pw->pw_name);
    return {};
}

QString vendorLabelFromHex(const QString &vendorHex) {
    const QString v = vendorHex.trimmed().toLower();
    if (v == QLatin1String("0x8086"))
        return QStringLiteral("Intel Graphics");
    if (v == QLatin1String("0x1002"))
        return QStringLiteral("AMD Radeon");
    if (v == QLatin1String("0x10de"))
        return QStringLiteral("NVIDIA");
    return {};
}

QString formatErrorText(const MonitorBackend::CommandResult &res) {
    return OproErrors::humanizeCommandError(res.exitCode, res.stdErr, QString(), res.errorString, false);
}
} // namespace

MonitorBackend::Dependencies MonitorBackend::defaultDependencies() {
    Dependencies d;
    d.procPath = QStringLiteral("/proc");
    d.sysPath = QStringLiteral("/sys");
    d.passwdPath = QStringLiteral("/etc/passwd");
    d.currentUser = resolveCurrentUser();
    d.autoStartTimer = true;
    return d;
}

MonitorBackend::MonitorBackend(QObject *parent)
    : MonitorBackend(defaultDependencies(), parent) {
}

MonitorBackend::MonitorBackend(const Dependencies &deps, QObject *parent)
    : QObject(parent)
    , m_deps(deps) {
    if (m_deps.procPath.isEmpty())
        m_deps.procPath = QStringLiteral("/proc");
    if (m_deps.sysPath.isEmpty())
        m_deps.sysPath = QStringLiteral("/sys");
    if (m_deps.passwdPath.isEmpty())
        m_deps.passwdPath = QStringLiteral("/etc/passwd");
    if (m_deps.currentUser.isEmpty())
        m_deps.currentUser = resolveCurrentUser();

    m_uidMap = parseEtcPasswd(readFileText(m_deps.passwdPath));
    const QString cpuinfo = readFileText(m_deps.procPath + QStringLiteral("/cpuinfo"));
    m_cpuModel = parseCpuModel(cpuinfo);

    m_timer.setInterval(m_intervalMs);
    connect(&m_timer, &QTimer::timeout, this, &MonitorBackend::refreshTelemetry);

    // Baseline sample so first delta computes accurately; take an immediate warmup
    // delta sample 220ms after startup so graphs and process CPU% populate at launch.
    if (m_deps.sampleOnStart)
        sampleSystemTelemetry(true);

    if (m_deps.autoStartTimer) {
        QTimer::singleShot(220, this, [this]() {
            sampleSystemTelemetry(true);
            updateTimerState();
        });
        updateTimerState();
    }
}

MonitorBackend::~MonitorBackend() = default;

QString MonitorBackend::readFileText(const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(file.readAll());
}

void MonitorBackend::appendHistory(QVariantList &list, double value, int maxSamples) {
    list.append(value);
    while (list.size() > maxSamples)
        list.removeFirst();
}

void MonitorBackend::setActiveTab(const QString &tab) {
    if (m_activeTab == tab)
        return;
    static const QStringList validTabs = {
        QStringLiteral("performance"),
        QStringLiteral("processes"),
        QStringLiteral("services"),
        QStringLiteral("ports"),
        QStringLiteral("startup")
    };
    if (!validTabs.contains(tab))
        return;
    m_activeTab = tab;
    emit navigationChanged();

    if (tab == QLatin1String("performance") || tab == QLatin1String("processes"))
        sampleSystemTelemetry(false);
    else if (tab == QLatin1String("services") && m_allServices.isEmpty() && !m_servicesBusy)
        refreshServices();
    else if (tab == QLatin1String("ports") && m_allPorts.isEmpty() && !m_portsBusy)
        refreshPorts();
    else if (tab == QLatin1String("startup") && m_allStartup.isEmpty() && !m_startupBusy)
        refreshStartup();
}

void MonitorBackend::setIntervalMs(int ms) {
    const int clamped = qBound(500, ms, 10000);
    if (m_intervalMs == clamped)
        return;
    m_intervalMs = clamped;
    m_timer.setInterval(m_intervalMs);
    emit samplingChanged();
}

void MonitorBackend::setPaused(bool paused) {
    if (m_paused == paused)
        return;
    m_paused = paused;
    emit samplingChanged();
    updateTimerState();
}

void MonitorBackend::setWindowActive(bool active) {
    if (m_windowActive == active)
        return;
    m_windowActive = active;
    emit samplingChanged();
    updateTimerState();
}

void MonitorBackend::togglePaused() {
    setPaused(!m_paused);
}

void MonitorBackend::updateTimerState() {
    if (!m_deps.autoStartTimer) {
        m_timer.stop();
        return;
    }
    if (m_windowActive && !m_paused) {
        if (!m_timer.isActive())
            m_timer.start();
    } else {
        m_timer.stop();
    }
}

void MonitorBackend::refreshNow() {
    refreshTelemetry();
    if (m_activeTab == QLatin1String("services"))
        refreshServices();
    else if (m_activeTab == QLatin1String("ports"))
        refreshPorts();
    else if (m_activeTab == QLatin1String("startup"))
        refreshStartup();
}

void MonitorBackend::refreshTelemetry() {
    sampleSystemTelemetry(true);
}

void MonitorBackend::setProcessFilter(const QString &filter) {
    if (m_processFilter == filter)
        return;
    m_processFilter = filter;
    emit processFilterChanged();
    rebuildFilteredProcesses();
}

void MonitorBackend::setProcessSortBy(const QString &sortBy) {
    if (m_processSortBy == sortBy)
        return;
    static const QStringList valid = {
        QStringLiteral("cpu"), QStringLiteral("memory"), QStringLiteral("pid"), QStringLiteral("name")
    };
    if (!valid.contains(sortBy))
        return;
    m_processSortBy = sortBy;
    emit processFilterChanged();
    rebuildFilteredProcesses();
}

void MonitorBackend::setProcessSortDesc(bool desc) {
    if (m_processSortDesc == desc)
        return;
    m_processSortDesc = desc;
    emit processFilterChanged();
    rebuildFilteredProcesses();
}

void MonitorBackend::setOnlyMyProcesses(bool mineOnly) {
    if (m_onlyMyProcesses == mineOnly)
        return;
    m_onlyMyProcesses = mineOnly;
    emit processFilterChanged();
    rebuildFilteredProcesses();
}

void MonitorBackend::setSelectedPid(int pid) {
    if (m_selectedPid == pid)
        return;
    m_selectedPid = pid;
    updateSelectedProcessFromAll();
    emit selectionChanged();
}

void MonitorBackend::setServiceScope(const QString &scope) {
    if (m_serviceScope == scope)
        return;
    if (scope != QLatin1String("all") && scope != QLatin1String("system") && scope != QLatin1String("user"))
        return;
    m_serviceScope = scope;
    emit serviceFilterChanged();
    refreshServices();
}

void MonitorBackend::setServiceFilter(const QString &filter) {
    if (m_serviceFilter == filter)
        return;
    m_serviceFilter = filter;
    emit serviceFilterChanged();
    rebuildFilteredServices();
}

void MonitorBackend::setServiceStateFilter(const QString &stateFilter) {
    if (m_serviceStateFilter == stateFilter)
        return;
    if (stateFilter != QLatin1String("all") && stateFilter != QLatin1String("active")
        && stateFilter != QLatin1String("failed") && stateFilter != QLatin1String("inactive")) {
        return;
    }
    m_serviceStateFilter = stateFilter;
    emit serviceFilterChanged();
    rebuildFilteredServices();
}

void MonitorBackend::setSelectedServiceUnit(const QString &unit) {
    if (m_selectedServiceUnit == unit)
        return;
    m_selectedServiceUnit = unit;
    emit selectedServiceChanged();
}

void MonitorBackend::selectService(const QString &unit, const QString &scope) {
    m_selectedServiceUnit = unit;
    m_selectedServiceScope = scope;
    emit selectedServiceChanged();
    loadServiceJournal(unit, scope);
}

void MonitorBackend::setStartupScope(const QString &scope) {
    if (m_startupScope == scope)
        return;
    if (scope != QLatin1String("all") && scope != QLatin1String("system") && scope != QLatin1String("user"))
        return;
    m_startupScope = scope;
    emit startupFilterChanged();
    refreshStartup();
}

void MonitorBackend::setStartupFilter(const QString &filter) {
    if (m_startupFilter == filter)
        return;
    m_startupFilter = filter;
    emit startupFilterChanged();
    rebuildFilteredStartup();
}

void MonitorBackend::setStartupStateFilter(const QString &stateFilter) {
    if (m_startupStateFilter == stateFilter)
        return;
    if (stateFilter != QLatin1String("all") && stateFilter != QLatin1String("enabled")
        && stateFilter != QLatin1String("disabled")) {
        return;
    }
    m_startupStateFilter = stateFilter;
    emit startupFilterChanged();
    rebuildFilteredStartup();
}

void MonitorBackend::setPortFilter(const QString &filter) {
    if (m_portFilter == filter)
        return;
    m_portFilter = filter;
    emit portFilterChanged();
    rebuildFilteredPorts();
}

void MonitorBackend::setPortProtoFilter(const QString &protoFilter) {
    if (m_portProtoFilter == protoFilter)
        return;
    if (protoFilter != QLatin1String("all") && protoFilter != QLatin1String("tcp")
        && protoFilter != QLatin1String("udp")) {
        return;
    }
    m_portProtoFilter = protoFilter;
    emit portFilterChanged();
    rebuildFilteredPorts();
}

void MonitorBackend::clearBanner() {
    if (m_statusBanner.isEmpty() && !m_statusBannerError)
        return;
    m_statusBanner.clear();
    m_statusBannerError = false;
    emit bannerChanged();
}

void MonitorBackend::showNotice(const QString &message, bool isError) {
    if (!message.trimmed().isEmpty())
        setBanner(message, isError);
}

void MonitorBackend::setBanner(const QString &text, bool isError) {
    m_statusBanner = text;
    m_statusBannerError = isError;
    emit bannerChanged();
}

void MonitorBackend::runCommand(const QString &program, const QStringList &args,
                                std::function<void(const CommandResult &)> callback) {
    if (m_deps.runAsync) {
        m_deps.runAsync(program, args, std::move(callback));
        return;
    }

    auto *proc = new QProcess(this);
    auto done = std::make_shared<bool>(false);
    connect(proc, &QProcess::finished, this,
            [proc, done, callback](int exitCode, QProcess::ExitStatus exitStatus) {
                if (*done)
                    return;
                *done = true;
                CommandResult res;
                res.exitCode = (exitStatus == QProcess::NormalExit) ? exitCode : -1;
                res.stdOut = QString::fromUtf8(proc->readAllStandardOutput());
                res.stdErr = QString::fromUtf8(proc->readAllStandardError());
                proc->deleteLater();
                if (callback)
                    callback(res);
            });
    connect(proc, &QProcess::errorOccurred, this,
            [proc, done, callback](QProcess::ProcessError) {
                if (*done)
                    return;
                if (proc->state() != QProcess::NotRunning)
                    return;
                *done = true;
                CommandResult res;
                res.exitCode = -1;
                res.stdOut = QString::fromUtf8(proc->readAllStandardOutput());
                res.stdErr = QString::fromUtf8(proc->readAllStandardError());
                res.errorString = proc->errorString();
                proc->deleteLater();
                if (callback)
                    callback(res);
            });
    proc->start(program, args);
}

bool MonitorBackend::isValidPidForSignal(int pid) {
    return pid > 1;
}

bool MonitorBackend::isValidNiceValue(int niceValue) {
    return niceValue >= -20 && niceValue <= 19;
}

bool MonitorBackend::isValidServiceUnit(const QString &unit) {
    if (unit.isEmpty() || unit.startsWith('-') || unit.contains(QStringLiteral("..")))
        return false;
    static const QRegularExpression re(QStringLiteral("^[A-Za-z0-9@_.:-]+\\.(service|socket|timer|path)$"));
    return re.match(unit).hasMatch();
}

bool MonitorBackend::isValidServiceAction(const QString &action) {
    return action == QLatin1String("start")
        || action == QLatin1String("stop")
        || action == QLatin1String("restart");
}

bool MonitorBackend::isPhysicalDiskName(const QString &name) {
    if (name.startsWith(QLatin1String("loop"))
        || name.startsWith(QLatin1String("ram"))
        || name.startsWith(QLatin1String("zram"))
        || name.startsWith(QLatin1String("dm-"))
        || name.startsWith(QLatin1String("sr"))
        || name.startsWith(QLatin1String("fd"))) {
        return false;
    }
    static const QRegularExpression reNvme(QStringLiteral("^nvme\\d+n\\d+$"));
    static const QRegularExpression reMmc(QStringLiteral("^mmcblk\\d+$"));
    static const QRegularExpression reSd(QStringLiteral("^(sd|hd|vd|xvd)[a-z]+$"));
    return reNvme.match(name).hasMatch() || reMmc.match(name).hasMatch() || reSd.match(name).hasMatch();
}

QHash<int, QString> MonitorBackend::parseEtcPasswd(const QString &text) {
    QHash<int, QString> map;
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList parts = line.split(':');
        if (parts.size() >= 3) {
            bool ok = false;
            const int uid = parts[2].toInt(&ok);
            if (ok)
                map.insert(uid, parts[0]);
        }
    }
    return map;
}

MonitorBackend::StatSample MonitorBackend::parseProcStat(const QString &text) {
    StatSample out;
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        if (!line.startsWith(QLatin1String("cpu")))
            continue;
        const QStringList parts = line.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (parts.size() < 5)
            continue;
        CpuCounters c;
        c.user = parts.value(1).toULongLong();
        c.nice = parts.value(2).toULongLong();
        c.system = parts.value(3).toULongLong();
        c.idle = parts.value(4).toULongLong();
        c.iowait = parts.value(5).toULongLong();
        c.irq = parts.value(6).toULongLong();
        c.softirq = parts.value(7).toULongLong();
        c.steal = parts.value(8).toULongLong();
        if (parts[0] == QLatin1String("cpu")) {
            out.aggregate = c;
            out.valid = true;
        } else {
            out.cores.append(c);
        }
    }
    return out;
}

MonitorBackend::MemSample MonitorBackend::parseProcMeminfo(const QString &text) {
    MemSample out;
    qint64 memTotalKib = 0;
    qint64 memAvailKib = -1;
    qint64 memFreeKib = 0;
    qint64 buffersKib = 0;
    qint64 cachedKib = 0;
    qint64 swapTotalKib = 0;
    qint64 swapFreeKib = 0;

    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const int colon = line.indexOf(':');
        if (colon <= 0)
            continue;
        const QString key = line.left(colon).trimmed();
        const QString rest = line.mid(colon + 1).trimmed();
        const qint64 val = rest.split(' ', Qt::SkipEmptyParts).value(0).toLongLong();
        if (key == QLatin1String("MemTotal"))
            memTotalKib = val;
        else if (key == QLatin1String("MemAvailable"))
            memAvailKib = val;
        else if (key == QLatin1String("MemFree"))
            memFreeKib = val;
        else if (key == QLatin1String("Buffers"))
            buffersKib = val;
        else if (key == QLatin1String("Cached"))
            cachedKib = val;
        else if (key == QLatin1String("SwapTotal"))
            swapTotalKib = val;
        else if (key == QLatin1String("SwapFree"))
            swapFreeKib = val;
    }

    if (memAvailKib < 0)
        memAvailKib = memFreeKib + buffersKib + cachedKib;

    out.valid = memTotalKib > 0;
    out.totalBytes = memTotalKib * 1024LL;
    out.availableBytes = qBound(0LL, memAvailKib * 1024LL, out.totalBytes);
    out.usedBytes = qMax(0LL, out.totalBytes - out.availableBytes);
    out.swapTotalBytes = swapTotalKib * 1024LL;
    out.swapUsedBytes = qMax(0LL, (swapTotalKib - swapFreeKib) * 1024LL);
    return out;
}

MonitorBackend::DiskSample MonitorBackend::parseProcDiskstats(const QString &text) {
    DiskSample out;
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList parts = line.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (parts.size() < 10)
            continue;
        if (!isPhysicalDiskName(parts[2]))
            continue;
        out.readSectors += parts[5].toULongLong();
        out.writeSectors += parts[9].toULongLong();
    }
    return out;
}

MonitorBackend::NetSample MonitorBackend::parseProcNetDev(const QString &text) {
    NetSample out;
    quint64 bestBytes = 0;
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const int colon = line.indexOf(':');
        if (colon <= 0)
            continue;
        const QString iface = line.left(colon).trimmed();
        if (iface == QLatin1String("lo"))
            continue;
        const QStringList cols = line.mid(colon + 1).split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (cols.size() < 10)
            continue;
        const quint64 rx = cols[0].toULongLong();
        const quint64 tx = cols[8].toULongLong();
        out.rxBytes += rx;
        out.txBytes += tx;
        if (rx + tx >= bestBytes) {
            bestBytes = rx + tx;
            out.primaryInterface = iface;
        }
    }
    return out;
}

qint64 MonitorBackend::parseProcUptime(const QString &text) {
    const QString first = text.trimmed().split(' ', Qt::SkipEmptyParts).value(0);
    bool ok = false;
    const double secs = first.toDouble(&ok);
    return ok ? static_cast<qint64>(secs) : 0;
}

QString MonitorBackend::parseProcLoadavg(const QString &text) {
    const QStringList parts = text.trimmed().split(' ', Qt::SkipEmptyParts);
    if (parts.size() < 3)
        return {};
    return QStringLiteral("%1  %2  %3").arg(parts[0], parts[1], parts[2]);
}

double MonitorBackend::parseCpuFreqGhz(const QString &cpuinfoText) {
    double sumMhz = 0.0;
    int count = 0;
    const QStringList lines = cpuinfoText.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        if (!line.startsWith(QLatin1String("cpu MHz")))
            continue;
        const int colon = line.indexOf(':');
        if (colon <= 0)
            continue;
        bool ok = false;
        const double mhz = line.mid(colon + 1).trimmed().toDouble(&ok);
        if (ok && mhz > 0.0) {
            sumMhz += mhz;
            ++count;
        }
    }
    return count > 0 ? (sumMhz / count) / 1000.0 : 0.0;
}

QString MonitorBackend::parseCpuModel(const QString &cpuinfoText) {
    const QStringList lines = cpuinfoText.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        if (!line.startsWith(QLatin1String("model name")))
            continue;
        const int colon = line.indexOf(':');
        if (colon > 0)
            return line.mid(colon + 1).trimmed();
    }
    return {};
}

QList<MonitorBackend::ProcProcessRaw> MonitorBackend::scanProcesses(
    const QString &procPath, const QHash<int, QString> &uidMap, const QString &currentUser, qint64 pageSize) {
    QList<ProcProcessRaw> out;
    const QDir procDir(procPath);
    const QFileInfoList entries = procDir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
    const qint64 safePageSize = pageSize > 0 ? pageSize : 4096;

    for (const QFileInfo &entry : entries) {
        bool isPid = false;
        const int pid = entry.fileName().toInt(&isPid);
        if (!isPid || pid <= 0)
            continue;

        const QString base = entry.absoluteFilePath();
        const QString statText = readFileText(base + QStringLiteral("/stat")).trimmed();
        const int firstParen = statText.indexOf('(');
        const int lastParen = statText.lastIndexOf(')');
        if (firstParen < 0 || lastParen <= firstParen)
            continue;

        const QString comm = statText.mid(firstParen + 1, lastParen - firstParen - 1);
        const QStringList rest = statText.mid(lastParen + 2).split(' ', Qt::SkipEmptyParts);
        if (rest.size() < 22)
            continue;

        ProcProcessRaw p;
        p.pid = pid;
        p.name = comm;
        p.state = rest[0];
        p.ppid = rest[1].toInt();
        p.procTicks = rest[11].toULongLong() + rest[12].toULongLong();
        p.nice = rest[16].toInt();
        p.threads = qMax(1, rest[17].toInt());
        p.startTime = rest[19].toULongLong();
        p.rssBytes = rest[21].toLongLong() * safePageSize;

        QFile cmdFile(base + QStringLiteral("/cmdline"));
        if (cmdFile.open(QIODevice::ReadOnly)) {
            QByteArray rawCmd = cmdFile.read(512);
            for (int i = 0; i < rawCmd.size(); ++i) {
                if (rawCmd.at(i) == '\0')
                    rawCmd[i] = ' ';
            }
            p.command = QString::fromUtf8(rawCmd).simplified();
        }
        if (p.command.isEmpty())
            p.command = QStringLiteral("[%1]").arg(comm);
        if (p.command.size() > 220)
            p.command = p.command.left(217) + QStringLiteral("...");

        int uid = -1;
        const QString statusText = readFileText(base + QStringLiteral("/status"));
        const QStringList statusLines = statusText.split('\n', Qt::SkipEmptyParts);
        for (const QString &sline : statusLines) {
            if (sline.startsWith(QLatin1String("Uid:"))) {
                const QStringList ucols = sline.mid(4).split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
                if (!ucols.isEmpty()) {
                    bool ok = false;
                    const int parsed = ucols[0].toInt(&ok);
                    if (ok)
                        uid = parsed;
                }
                break;
            }
        }
        if (uid >= 0)
            p.user = uidMap.value(uid, QString::number(uid));
        else
            p.user = entry.owner();

        p.isMine = !currentUser.isEmpty() && p.user == currentUser;
        out.append(p);
    }
    return out;
}

QVariantList MonitorBackend::parseSystemctlUnits(const QString &text, const QString &scope) {
    QVariantList out;
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (QString line : lines) {
        line = line.trimmed();
        if (line.isEmpty())
            continue;
        if (line.startsWith(QChar(0x25CF)) || line.startsWith(QLatin1String("*")))
            line = line.mid(1).trimmed();
        const QStringList cols = line.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (cols.size() < 4)
            continue;
        const QString unit = cols[0];
        if (!unit.endsWith(QLatin1String(".service")))
            continue;
        const QString load = cols[1];
        const QString active = cols[2];
        const QString sub = cols[3];
        const QString description = cols.mid(4).join(' ');
        QVariantMap item;
        item.insert(QStringLiteral("unit"), unit);
        item.insert(QStringLiteral("scope"), scope);
        item.insert(QStringLiteral("load"), load);
        item.insert(QStringLiteral("active"), active);
        item.insert(QStringLiteral("sub"), sub);
        item.insert(QStringLiteral("description"), description);
        item.insert(QStringLiteral("isFailed"), active == QLatin1String("failed"));
        out.append(item);
    }
    return out;
}

QVariantList MonitorBackend::parseSystemctlUnitFiles(const QString &text, const QString &scope) {
    QVariantList out;
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        if (line.isEmpty())
            continue;
        const QStringList cols = line.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (cols.size() < 2)
            continue;
        const QString unit = cols[0];
        if (!unit.endsWith(QLatin1String(".service")))
            continue;
        const QString state = cols[1];
        const QString preset = cols.size() >= 3 ? cols[2] : QStringLiteral("-");
        const bool isTemplate = unit.contains(QStringLiteral("@.service"));
        const bool toggleable = !isTemplate
            && (state == QLatin1String("enabled")
                || state == QLatin1String("disabled")
                || state == QLatin1String("enabled-runtime"));
        QVariantMap item;
        item.insert(QStringLiteral("unit"), unit);
        item.insert(QStringLiteral("scope"), scope);
        item.insert(QStringLiteral("state"), state);
        item.insert(QStringLiteral("preset"), preset);
        item.insert(QStringLiteral("enabled"), state.startsWith(QLatin1String("enabled")));
        item.insert(QStringLiteral("toggleable"), toggleable);
        out.append(item);
    }
    return out;
}

QVariantList MonitorBackend::parseSsPorts(const QString &text) {
    QVariantList out;
    static const QRegularExpression procRe(QStringLiteral("\\(\"([^\"]+)\",pid=(\\d+)"));
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1String("Netid")))
            continue;
        const QStringList cols = line.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (cols.size() < 5)
            continue;
        const QString proto = cols[0].toLower();
        const QString state = cols[1];
        const QString localRaw = cols[4];
        const QString peerRaw = cols.size() > 5 ? cols[5] : QStringLiteral("*");
        const int lastColon = localRaw.lastIndexOf(':');
        if (lastColon <= 0)
            continue;

        QString address = localRaw.left(lastColon);
        if (address.startsWith('[') && address.endsWith(']'))
            address = address.mid(1, address.size() - 2);
        const QString portStr = localRaw.mid(lastColon + 1);
        const int port = portStr.toInt();

        QString procName;
        int pid = 0;
        if (cols.size() > 6) {
            const QString rest = cols.mid(6).join(' ');
            const QRegularExpressionMatch m = procRe.match(rest);
            if (m.hasMatch()) {
                procName = m.captured(1);
                pid = m.captured(2).toInt();
            }
        }

        QVariantMap row;
        row.insert(QStringLiteral("proto"), proto);
        row.insert(QStringLiteral("state"), state);
        row.insert(QStringLiteral("address"), address);
        row.insert(QStringLiteral("port"), port);
        row.insert(QStringLiteral("portText"), portStr);
        row.insert(QStringLiteral("peer"), peerRaw);
        row.insert(QStringLiteral("process"), procName);
        row.insert(QStringLiteral("pid"), pid);
        row.insert(QStringLiteral("local"), localRaw);
        out.append(row);
    }
    return out;
}

void MonitorBackend::sampleSystemTelemetry(bool recordHistory) {
    const qint64 nowMsec = QDateTime::currentMSecsSinceEpoch();
    const double elapsedSec = (m_lastSampleMsec > 0 && nowMsec > m_lastSampleMsec)
        ? qMax(0.1, static_cast<double>(nowMsec - m_lastSampleMsec) / 1000.0)
        : 1.0;
    m_lastSampleMsec = nowMsec;

    const StatSample statNow = parseProcStat(readFileText(m_deps.procPath + QStringLiteral("/stat")));
    quint64 deltaTotalTicks = 0;
    if (statNow.valid) {
        m_cpuCores = qMax(1, static_cast<int>(statNow.cores.size()));
        if (m_hasPrevStat) {
            deltaTotalTicks = statNow.aggregate.total() >= m_prevStat.aggregate.total()
                ? (statNow.aggregate.total() - m_prevStat.aggregate.total())
                : 0;
            const quint64 deltaActive = statNow.aggregate.active() >= m_prevStat.aggregate.active()
                ? (statNow.aggregate.active() - m_prevStat.aggregate.active())
                : 0;
            m_cpuUsage = deltaTotalTicks > 0
                ? qBound(0.0, (static_cast<double>(deltaActive) * 100.0) / static_cast<double>(deltaTotalTicks), 100.0)
                : 0.0;

            QVariantList perCore;
            for (int i = 0; i < statNow.cores.size(); ++i) {
                double pct = 0.0;
                if (i < m_prevStat.cores.size()) {
                    const quint64 cTotal = statNow.cores[i].total() - m_prevStat.cores[i].total();
                    const quint64 cActive = statNow.cores[i].active() - m_prevStat.cores[i].active();
                    if (cTotal > 0)
                        pct = qBound(0.0, (static_cast<double>(cActive) * 100.0) / static_cast<double>(cTotal), 100.0);
                }
                perCore.append(pct);
            }
            m_perCoreUsage = perCore;
        } else {
            m_cpuUsage = 0.0;
            QVariantList perCore;
            for (int i = 0; i < statNow.cores.size(); ++i)
                perCore.append(0.0);
            m_perCoreUsage = perCore;
        }
        m_prevStat = statNow;
        m_hasPrevStat = true;
    }

    const QString cpuinfoText = readFileText(m_deps.procPath + QStringLiteral("/cpuinfo"));
    if (m_cpuModel.isEmpty())
        m_cpuModel = parseCpuModel(cpuinfoText);
    const double parsedFreq = parseCpuFreqGhz(cpuinfoText);
    if (parsedFreq > 0.0)
        m_cpuFreqGhz = parsedFreq;
    m_loadAverage = parseProcLoadavg(readFileText(m_deps.procPath + QStringLiteral("/loadavg")));
    m_uptimeSeconds = parseProcUptime(readFileText(m_deps.procPath + QStringLiteral("/uptime")));

    const MemSample mem = parseProcMeminfo(readFileText(m_deps.procPath + QStringLiteral("/meminfo")));
    if (mem.valid) {
        m_memTotalBytes = mem.totalBytes;
        m_memAvailableBytes = mem.availableBytes;
        m_memUsedBytes = mem.usedBytes;
        m_memPercent = m_memTotalBytes > 0
            ? qBound(0.0, (static_cast<double>(m_memUsedBytes) * 100.0) / static_cast<double>(m_memTotalBytes), 100.0)
            : 0.0;
        m_swapTotalBytes = mem.swapTotalBytes;
        m_swapUsedBytes = mem.swapUsedBytes;
        m_swapPercent = m_swapTotalBytes > 0
            ? qBound(0.0, (static_cast<double>(m_swapUsedBytes) * 100.0) / static_cast<double>(m_swapTotalBytes), 100.0)
            : 0.0;
    }

    const DiskSample diskNow = parseProcDiskstats(readFileText(m_deps.procPath + QStringLiteral("/diskstats")));
    if (m_hasPrevDisk) {
        const quint64 dRead = diskNow.readSectors >= m_prevDisk.readSectors
            ? (diskNow.readSectors - m_prevDisk.readSectors)
            : 0;
        const quint64 dWrite = diskNow.writeSectors >= m_prevDisk.writeSectors
            ? (diskNow.writeSectors - m_prevDisk.writeSectors)
            : 0;
        m_diskReadBps = (static_cast<double>(dRead) * 512.0) / elapsedSec;
        m_diskWriteBps = (static_cast<double>(dWrite) * 512.0) / elapsedSec;
    } else {
        m_diskReadBps = 0.0;
        m_diskWriteBps = 0.0;
    }
    m_prevDisk = diskNow;
    m_hasPrevDisk = true;

    const NetSample netNow = parseProcNetDev(readFileText(m_deps.procPath + QStringLiteral("/net/dev")));
    if (!netNow.primaryInterface.isEmpty())
        m_netInterface = netNow.primaryInterface;
    if (m_hasPrevNet) {
        const quint64 dRx = netNow.rxBytes >= m_prevNet.rxBytes ? (netNow.rxBytes - m_prevNet.rxBytes) : 0;
        const quint64 dTx = netNow.txBytes >= m_prevNet.txBytes ? (netNow.txBytes - m_prevNet.txBytes) : 0;
        m_netRxBps = static_cast<double>(dRx) / elapsedSec;
        m_netTxBps = static_cast<double>(dTx) / elapsedSec;
    } else {
        m_netRxBps = 0.0;
        m_netTxBps = 0.0;
    }
    m_prevNet = netNow;
    m_hasPrevNet = true;

    scanThermalsAndGpu();

    if (recordHistory) {
        appendHistory(m_cpuHistory, m_cpuUsage);
        appendHistory(m_memHistory, m_memPercent);
        appendHistory(m_diskReadHistory, m_diskReadBps);
        appendHistory(m_diskWriteHistory, m_diskWriteBps);
        appendHistory(m_netRxHistory, m_netRxBps);
        appendHistory(m_netTxHistory, m_netTxBps);
    }

    const bool needProcs = !m_hasInitialProcSample
        || m_activeTab == QLatin1String("performance")
        || m_activeTab == QLatin1String("processes");
    if (!needProcs) {
        emit telemetryChanged();
        return;
    }

    const qint64 pageSize = static_cast<qint64>(sysconf(_SC_PAGESIZE));
    const QList<ProcProcessRaw> rawProcs = scanProcesses(m_deps.procPath, m_uidMap, m_deps.currentUser, pageSize);
    QHash<QString, quint64> nextTicks;
    QVariantList allProcs;
    allProcs.reserve(rawProcs.size());

    for (const ProcProcessRaw &p : rawProcs) {
        const QString key = QStringLiteral("%1:%2").arg(p.pid).arg(p.startTime);
        nextTicks.insert(key, p.procTicks);

        double cpuPct = 0.0;
        if (deltaTotalTicks > 0 && m_prevProcTicks.contains(key)) {
            const quint64 prev = m_prevProcTicks.value(key);
            if (p.procTicks >= prev) {
                const quint64 dp = p.procTicks - prev;
                cpuPct = qBound(0.0, (static_cast<double>(dp) * 100.0) / static_cast<double>(deltaTotalTicks), 100.0);
            }
        }
        const double memPct = m_memTotalBytes > 0
            ? qBound(0.0, (static_cast<double>(p.rssBytes) * 100.0) / static_cast<double>(m_memTotalBytes), 100.0)
            : 0.0;

        QVariantMap row;
        row.insert(QStringLiteral("pid"), p.pid);
        row.insert(QStringLiteral("ppid"), p.ppid);
        row.insert(QStringLiteral("name"), p.name);
        row.insert(QStringLiteral("command"), p.command);
        row.insert(QStringLiteral("state"), p.state);
        row.insert(QStringLiteral("user"), p.user);
        row.insert(QStringLiteral("isMine"), p.isMine);
        row.insert(QStringLiteral("nice"), p.nice);
        row.insert(QStringLiteral("threads"), p.threads);
        row.insert(QStringLiteral("cpuPercent"), cpuPct);
        row.insert(QStringLiteral("memBytes"), p.rssBytes);
        row.insert(QStringLiteral("memPercent"), memPct);
        allProcs.append(row);
    }
    m_prevProcTicks = nextTicks;
    m_allProcesses = allProcs;
    m_hasInitialProcSample = true;

    emit telemetryChanged();
    rebuildFilteredProcesses();
}

void MonitorBackend::scanThermalsAndGpu() {
    bool foundGpu = false;
    QString gpuName;
    int gpuFreq = 0;
    int gpuMaxFreq = 0;
    double gpuUsage = 0.0;
    double gpuTemp = -1.0;

    const QDir drmDir(m_deps.sysPath + QStringLiteral("/class/drm"));
    const QStringList cards = drmDir.entryList({QStringLiteral("card*")}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString &card : cards) {
        if (card.contains('-'))
            continue;
        const QString cardBase = drmDir.absoluteFilePath(card);
        const QString vendor = vendorLabelFromHex(readFileText(cardBase + QStringLiteral("/device/vendor")));
        const QString busyStr = readFileText(cardBase + QStringLiteral("/device/gpu_busy_percent")).trimmed();
        const QString gtCurStr = readFileText(cardBase + QStringLiteral("/gt_cur_freq_mhz")).trimmed();
        const QString gtMaxStr = readFileText(cardBase + QStringLiteral("/gt_max_freq_mhz")).trimmed();
        if (busyStr.isEmpty() && gtCurStr.isEmpty())
            continue;

        foundGpu = true;
        gpuName = vendor.isEmpty() ? card : vendor;
        if (!gtCurStr.isEmpty())
            gpuFreq = gtCurStr.toInt();
        if (!gtMaxStr.isEmpty())
            gpuMaxFreq = gtMaxStr.toInt();
        if (!busyStr.isEmpty())
            gpuUsage = qBound(0.0, busyStr.toDouble(), 100.0);
        else if (gpuMaxFreq > 0)
            gpuUsage = qBound(0.0, (static_cast<double>(gpuFreq) * 100.0) / static_cast<double>(gpuMaxFreq), 100.0);

        const QDir cardHwmon(cardBase + QStringLiteral("/device/hwmon"));
        const QStringList hms = cardHwmon.entryList({QStringLiteral("hwmon*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        if (!hms.isEmpty()) {
            const QString tStr = readFileText(cardHwmon.absoluteFilePath(hms.first()) + QStringLiteral("/temp1_input")).trimmed();
            bool ok = false;
            const double mC = tStr.toDouble(&ok);
            if (ok && mC > 0)
                gpuTemp = mC / 1000.0;
        }
        break;
    }

    m_gpuAvailable = foundGpu;
    m_gpuName = gpuName;
    m_gpuFreqMhz = gpuFreq;
    m_gpuMaxFreqMhz = gpuMaxFreq;
    m_gpuUsagePercent = gpuUsage;
    m_gpuTempC = gpuTemp;

    double bestCpuTemp = -1.0;
    double fallbackCpuTemp = -1.0;
    QVariantList sensorsList;

    const QDir hwmonRoot(m_deps.sysPath + QStringLiteral("/class/hwmon"));
    const QStringList hwmons = hwmonRoot.entryList({QStringLiteral("hwmon*")}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString &hm : hwmons) {
        const QString hmDirPath = hwmonRoot.absoluteFilePath(hm);
        const QString chipName = readFileText(hmDirPath + QStringLiteral("/name")).trimmed();
        const QDir hmDir(hmDirPath);
        const QStringList inputs = hmDir.entryList({QStringLiteral("temp*_input")}, QDir::Files, QDir::Name);
        for (const QString &inFile : inputs) {
            bool ok = false;
            const double millideg = readFileText(hmDir.absoluteFilePath(inFile)).trimmed().toDouble(&ok);
            if (!ok || millideg <= 0.0 || millideg > 150000.0)
                continue;
            const double tempC = millideg / 1000.0;
            QString labelFile = inFile;
            labelFile.replace(QStringLiteral("_input"), QStringLiteral("_label"));
            QString label = readFileText(hmDir.absoluteFilePath(labelFile)).trimmed();
            if (label.isEmpty())
                label = chipName.isEmpty() ? hm : chipName;

            if (chipName == QLatin1String("coretemp") || chipName == QLatin1String("k10temp")
                || chipName == QLatin1String("zenpower")) {
                if (bestCpuTemp < 0.0 || label.contains(QLatin1String("Package"), Qt::CaseInsensitive)
                    || label.contains(QLatin1String("Tctl"), Qt::CaseInsensitive)) {
                    bestCpuTemp = tempC;
                }
            } else if ((chipName == QLatin1String("thinkpad") || chipName == QLatin1String("acpitz"))
                       && fallbackCpuTemp < 0.0) {
                fallbackCpuTemp = tempC;
            }

            if (m_gpuTempC < 0.0 && (chipName == QLatin1String("amdgpu") || chipName == QLatin1String("radeon")
                                      || chipName == QLatin1String("nouveau"))) {
                m_gpuTempC = tempC;
            }

            if (sensorsList.size() < 8) {
                QVariantMap s;
                s.insert(QStringLiteral("label"), chipName.isEmpty() ? label : QStringLiteral("%1 · %2").arg(chipName, label));
                s.insert(QStringLiteral("tempC"), tempC);
                sensorsList.append(s);
            }
        }
    }

    m_cpuTempC = bestCpuTemp >= 0.0 ? bestCpuTemp : fallbackCpuTemp;
    m_sensors = sensorsList;
}

void MonitorBackend::rebuildFilteredProcesses() {
    const QString q = m_processFilter.trimmed().toLower();
    QVariantList filtered;
    filtered.reserve(m_allProcesses.size());

    for (const QVariant &v : m_allProcesses) {
        const QVariantMap m = v.toMap();
        if (m_onlyMyProcesses && !m.value(QStringLiteral("isMine")).toBool())
            continue;
        if (!q.isEmpty()) {
            const QString hay = QStringLiteral("%1 %2 %3 %4")
                                    .arg(m.value(QStringLiteral("name")).toString(),
                                         m.value(QStringLiteral("command")).toString(),
                                         m.value(QStringLiteral("user")).toString(),
                                         QString::number(m.value(QStringLiteral("pid")).toInt()))
                                    .toLower();
            if (!hay.contains(q))
                continue;
        }
        filtered.append(m);
    }

    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);

    std::sort(filtered.begin(), filtered.end(), [&](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        int cmp = 0;
        if (m_processSortBy == QLatin1String("memory")) {
            const qint64 va = ma.value(QStringLiteral("memBytes")).toLongLong();
            const qint64 vb = mb.value(QStringLiteral("memBytes")).toLongLong();
            cmp = (va < vb) ? -1 : (va > vb ? 1 : 0);
        } else if (m_processSortBy == QLatin1String("pid")) {
            const int va = ma.value(QStringLiteral("pid")).toInt();
            const int vb = mb.value(QStringLiteral("pid")).toInt();
            cmp = (va < vb) ? -1 : (va > vb ? 1 : 0);
        } else if (m_processSortBy == QLatin1String("name")) {
            cmp = collator.compare(ma.value(QStringLiteral("name")).toString(),
                                   mb.value(QStringLiteral("name")).toString());
        } else {
            const double va = ma.value(QStringLiteral("cpuPercent")).toDouble();
            const double vb = mb.value(QStringLiteral("cpuPercent")).toDouble();
            cmp = (va < vb) ? -1 : (va > vb ? 1 : 0);
            if (cmp == 0) {
                const qint64 maBytes = ma.value(QStringLiteral("memBytes")).toLongLong();
                const qint64 mbBytes = mb.value(QStringLiteral("memBytes")).toLongLong();
                cmp = (maBytes < mbBytes) ? -1 : (maBytes > mbBytes ? 1 : 0);
            }
        }
        if (cmp == 0)
            return ma.value(QStringLiteral("pid")).toInt() < mb.value(QStringLiteral("pid")).toInt();
        return m_processSortDesc ? (cmp > 0) : (cmp < 0);
    });

    m_filteredProcesses = filtered;
    updateSelectedProcessFromAll();
    emit processesChanged();
    emit selectionChanged();
}

void MonitorBackend::updateSelectedProcessFromAll() {
    if (m_selectedPid <= 0) {
        m_selectedProcess.clear();
        return;
    }
    for (const QVariant &v : m_allProcesses) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("pid")).toInt() == m_selectedPid) {
            m_selectedProcess = m;
            return;
        }
    }
    m_selectedProcess.clear();
}

void MonitorBackend::terminateProcess(int pid) {
    sendSignalToProcess(pid, SIGTERM, QStringLiteral("TERM"));
}

void MonitorBackend::killProcess(int pid) {
    sendSignalToProcess(pid, SIGKILL, QStringLiteral("KILL"));
}

void MonitorBackend::sendSignalToProcess(int pid, int sig, const QString &signalName) {
    if (!isValidPidForSignal(pid)) {
        setBanner(tr("Refused to signal protected PID %1").arg(pid), true);
        return;
    }
    bool isMine = false;
    QString name = QString::number(pid);
    for (const QVariant &v : m_allProcesses) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("pid")).toInt() == pid) {
            isMine = m.value(QStringLiteral("isMine")).toBool();
            name = m.value(QStringLiteral("name")).toString();
            break;
        }
    }

    if (m_deps.runAsync || !isMine) {
        auto locker = std::make_shared<QEventLoopLocker>();
        m_actionBusy = true;
        emit actionBusyChanged();
        const QString prog = isMine ? QStringLiteral("kill") : QStringLiteral("pkexec");
        const QStringList args = isMine
            ? QStringList{QStringLiteral("-%1").arg(signalName), QString::number(pid)}
            : QStringList{QStringLiteral("kill"), QStringLiteral("-%1").arg(signalName), QString::number(pid)};
        runCommand(prog, args, [this, locker, pid, name, signalName](const CommandResult &res) {
            m_actionBusy = false;
            emit actionBusyChanged();
            if (res.exitCode == 0) {
                setBanner(tr("Sent SIG%1 to %2 (PID %3)").arg(signalName, name).arg(pid), false);
                sampleSystemTelemetry(false);
            } else {
                setBanner(tr("Failed to signal %1: %2").arg(name, formatErrorText(res)), true);
            }
        });
        return;
    }

    if (::kill(static_cast<pid_t>(pid), sig) == 0) {
        setBanner(tr("Sent SIG%1 to %2 (PID %3)").arg(signalName, name).arg(pid), false);
        sampleSystemTelemetry(false);
    } else {
        setBanner(tr("Failed to signal %1 (PID %2)").arg(name).arg(pid), true);
    }
}

void MonitorBackend::reniceProcess(int pid, int niceValue) {
    if (!isValidPidForSignal(pid)) {
        setBanner(tr("Refused to reprioritize protected PID %1").arg(pid), true);
        return;
    }
    if (!isValidNiceValue(niceValue)) {
        setBanner(tr("Nice value must stay between -20 and 19"), true);
        return;
    }

    bool isMine = false;
    int currentNice = 0;
    for (const QVariant &v : m_allProcesses) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("pid")).toInt() == pid) {
            isMine = m.value(QStringLiteral("isMine")).toBool();
            currentNice = m.value(QStringLiteral("nice")).toInt();
            break;
        }
    }

    const bool isRoot = (m_deps.currentUser == QLatin1String("root"));
    const bool needsRoot = !isRoot && (!isMine || niceValue < currentNice);
    auto locker = std::make_shared<QEventLoopLocker>();
    m_actionBusy = true;
    emit actionBusyChanged();

    const QString prog = needsRoot ? QStringLiteral("pkexec") : QStringLiteral("renice");
    const QStringList args = needsRoot
        ? QStringList{QStringLiteral("renice"), QStringLiteral("-n"), QString::number(niceValue), QStringLiteral("-p"), QString::number(pid)}
        : QStringList{QStringLiteral("-n"), QString::number(niceValue), QStringLiteral("-p"), QString::number(pid)};

    runCommand(prog, args, [this, locker, pid, niceValue](const CommandResult &res) {
        m_actionBusy = false;
        emit actionBusyChanged();
        if (res.exitCode == 0) {
            setBanner(tr("Set nice priority %1 on PID %2").arg(niceValue).arg(pid), false);
            sampleSystemTelemetry(false);
        } else {
            setBanner(tr("Failed to set priority on PID %1: %2").arg(pid).arg(formatErrorText(res)), true);
        }
    });
}

void MonitorBackend::refreshServices() {
    const int reqId = ++m_serviceReqId;
    m_servicesBusy = true;
    m_serviceNotice.clear();
    emit servicesBusyChanged();
    emit servicesChanged();

    const bool fetchSystem = (m_serviceScope == QLatin1String("all") || m_serviceScope == QLatin1String("system"));
    const bool fetchUser = (m_serviceScope == QLatin1String("all") || m_serviceScope == QLatin1String("user"));
    const int totalCalls = (fetchSystem ? 1 : 0) + (fetchUser ? 1 : 0);

    struct CombineState {
        int remaining = 0;
        QVariantList sysUnits;
        QVariantList userUnits;
        QString sysErr;
        QString userErr;
    };
    auto state = std::make_shared<CombineState>();
    state->remaining = totalCalls;

    auto publishServices = [this, reqId, state, fetchSystem, fetchUser]() {
        if (reqId != m_serviceReqId)
            return;
        QVariantList combined;
        combined.append(state->userUnits);
        combined.append(state->sysUnits);
        m_allServices = combined;

        if (state->remaining <= 0) {
            if (combined.isEmpty()) {
                if (!state->sysErr.isEmpty() && (!fetchUser || !state->userErr.isEmpty()))
                    m_serviceNotice = state->sysErr;
                else if (!state->userErr.isEmpty())
                    m_serviceNotice = state->userErr;
            }
            m_servicesBusy = false;
            emit servicesBusyChanged();
        }
        rebuildFilteredServices();
    };

    if (fetchSystem) {
        runCommand(QStringLiteral("systemctl"),
                   {QStringLiteral("--system"), QStringLiteral("list-units"), QStringLiteral("--type=service"),
                    QStringLiteral("--all"), QStringLiteral("--no-pager"), QStringLiteral("--no-legend"), QStringLiteral("--plain")},
                   [state, publishServices](const CommandResult &res) {
                       if (res.exitCode == 0 || !res.stdOut.trimmed().isEmpty())
                           state->sysUnits = parseSystemctlUnits(res.stdOut, QStringLiteral("system"));
                       else
                           state->sysErr = formatErrorText(res);
                       state->remaining -= 1;
                       publishServices();
                   });
    }

    if (fetchUser) {
        runCommand(QStringLiteral("systemctl"),
                   {QStringLiteral("--user"), QStringLiteral("list-units"), QStringLiteral("--type=service"),
                    QStringLiteral("--all"), QStringLiteral("--no-pager"), QStringLiteral("--no-legend"), QStringLiteral("--plain")},
                   [state, publishServices](const CommandResult &res) {
                       if (res.exitCode == 0 || !res.stdOut.trimmed().isEmpty())
                           state->userUnits = parseSystemctlUnits(res.stdOut, QStringLiteral("user"));
                       else
                           state->userErr = formatErrorText(res);
                       state->remaining -= 1;
                       publishServices();
                   });
    }
}

void MonitorBackend::rebuildFilteredServices() {
    const QString q = m_serviceFilter.trimmed().toLower();
    int failedCount = 0;
    QVariantList filtered;

    for (const QVariant &v : m_allServices) {
        const QVariantMap m = v.toMap();
        const QString active = m.value(QStringLiteral("active")).toString();
        if (active == QLatin1String("failed"))
            ++failedCount;
        if (m_serviceStateFilter == QLatin1String("active") && active != QLatin1String("active"))
            continue;
        if (m_serviceStateFilter == QLatin1String("failed") && active != QLatin1String("failed"))
            continue;
        if (m_serviceStateFilter == QLatin1String("inactive") && active == QLatin1String("active"))
            continue;

        if (!q.isEmpty()) {
            const QString hay = QStringLiteral("%1 %2 %3 %4")
                                    .arg(m.value(QStringLiteral("unit")).toString(),
                                         m.value(QStringLiteral("description")).toString(),
                                         active,
                                         m.value(QStringLiteral("scope")).toString())
                                    .toLower();
            if (!hay.contains(q))
                continue;
        }
        filtered.append(m);
    }

    std::sort(filtered.begin(), filtered.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        const bool fa = ma.value(QStringLiteral("isFailed")).toBool();
        const bool fb = mb.value(QStringLiteral("isFailed")).toBool();
        if (fa != fb)
            return fa;
        return ma.value(QStringLiteral("unit")).toString() < mb.value(QStringLiteral("unit")).toString();
    });

    m_failedServiceCount = failedCount;
    m_filteredServices = filtered;
    emit servicesChanged();
}

void MonitorBackend::controlService(const QString &unit, const QString &scope, const QString &action) {
    if (!isValidServiceUnit(unit) || !isValidServiceAction(action)) {
        setBanner(tr("Invalid service action request"), true);
        return;
    }

    auto locker = std::make_shared<QEventLoopLocker>();
    m_actionBusy = true;
    emit actionBusyChanged();

    const bool isUser = (scope == QLatin1String("user"));
    const QString prog = isUser ? QStringLiteral("systemctl") : QStringLiteral("pkexec");
    const QStringList args = isUser
        ? QStringList{QStringLiteral("--user"), action, unit}
        : QStringList{QStringLiteral("systemctl"), QStringLiteral("--system"), action, unit};

    runCommand(prog, args, [this, locker, unit, scope, action](const CommandResult &res) {
        m_actionBusy = false;
        emit actionBusyChanged();
        if (res.exitCode == 0) {
            if (action == QLatin1String("start"))
                setBanner(tr("Started %1").arg(unit), false);
            else if (action == QLatin1String("stop"))
                setBanner(tr("Stopped %1").arg(unit), false);
            else if (action == QLatin1String("restart"))
                setBanner(tr("Restarted %1").arg(unit), false);
            else if (action == QLatin1String("reload"))
                setBanner(tr("Reloaded %1").arg(unit), false);
            else
                setBanner(tr("Updated %1").arg(unit), false);
            refreshServices();
            if (m_selectedServiceUnit == unit)
                loadServiceJournal(unit, scope);
        } else {
            setBanner(tr("Service action failed on %1: %2").arg(unit, formatErrorText(res)), true);
        }
    });
}

void MonitorBackend::loadServiceJournal(const QString &unit, const QString &scope) {
    if (!isValidServiceUnit(unit))
        return;
    m_journalBusy = true;
    emit journalBusyChanged();

    QStringList args;
    if (scope == QLatin1String("user"))
        args << QStringLiteral("--user");
    args << QStringLiteral("-u") << unit << QStringLiteral("-n") << QStringLiteral("120") << QStringLiteral("--no-pager");

    runCommand(QStringLiteral("journalctl"), args, [this, unit](const CommandResult &res) {
        m_journalBusy = false;
        emit journalBusyChanged();
        if (m_selectedServiceUnit != unit)
            return;
        const QString out = res.stdOut.trimmed();
        if (!out.isEmpty())
            m_journalText = out;
        else if (res.exitCode != 0)
            m_journalText = formatErrorText(res);
        else
            m_journalText = tr("No recent journal entries for %1.").arg(unit);
        emit journalChanged();
    });
}

void MonitorBackend::refreshStartup() {
    const int reqId = ++m_startupReqId;
    m_startupBusy = true;
    emit startupBusyChanged();

    const bool fetchSystem = (m_startupScope == QLatin1String("all") || m_startupScope == QLatin1String("system"));
    const bool fetchUser = (m_startupScope == QLatin1String("all") || m_startupScope == QLatin1String("user"));
    const int totalCalls = (fetchSystem ? 1 : 0) + (fetchUser ? 1 : 0);

    struct CombineState {
        int remaining = 0;
        QVariantList sysFiles;
        QVariantList userFiles;
    };
    auto state = std::make_shared<CombineState>();
    state->remaining = totalCalls;

    auto publishStartup = [this, reqId, state]() {
        if (reqId != m_startupReqId)
            return;
        QVariantList combined;
        combined.append(state->userFiles);
        combined.append(state->sysFiles);
        m_allStartup = combined;
        if (state->remaining <= 0) {
            m_startupBusy = false;
            emit startupBusyChanged();
        }
        rebuildFilteredStartup();
    };

    if (fetchSystem) {
        runCommand(QStringLiteral("systemctl"),
                   {QStringLiteral("--system"), QStringLiteral("list-unit-files"),
                    QStringLiteral("--type=service"), QStringLiteral("--no-pager"), QStringLiteral("--no-legend")},
                   [state, publishStartup](const CommandResult &res) {
                       if (res.exitCode == 0 || !res.stdOut.trimmed().isEmpty())
                           state->sysFiles = parseSystemctlUnitFiles(res.stdOut, QStringLiteral("system"));
                       state->remaining -= 1;
                       publishStartup();
                   });
    }

    if (fetchUser) {
        runCommand(QStringLiteral("systemctl"),
                   {QStringLiteral("--user"), QStringLiteral("list-unit-files"),
                    QStringLiteral("--type=service"), QStringLiteral("--no-pager"), QStringLiteral("--no-legend")},
                   [state, publishStartup](const CommandResult &res) {
                       if (res.exitCode == 0 || !res.stdOut.trimmed().isEmpty())
                           state->userFiles = parseSystemctlUnitFiles(res.stdOut, QStringLiteral("user"));
                       state->remaining -= 1;
                       publishStartup();
                   });
    }
}

void MonitorBackend::rebuildFilteredStartup() {
    const QString q = m_startupFilter.trimmed().toLower();
    QVariantList filtered;

    for (const QVariant &v : m_allStartup) {
        const QVariantMap m = v.toMap();
        const bool enabled = m.value(QStringLiteral("enabled")).toBool();
        if (m_startupStateFilter == QLatin1String("enabled") && !enabled)
            continue;
        if (m_startupStateFilter == QLatin1String("disabled") && enabled)
            continue;
        if (!q.isEmpty()) {
            const QString hay = QStringLiteral("%1 %2 %3")
                                    .arg(m.value(QStringLiteral("unit")).toString(),
                                         m.value(QStringLiteral("state")).toString(),
                                         m.value(QStringLiteral("scope")).toString())
                                    .toLower();
            if (!hay.contains(q))
                continue;
        }
        filtered.append(m);
    }

    std::sort(filtered.begin(), filtered.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        const bool ea = ma.value(QStringLiteral("enabled")).toBool();
        const bool eb = mb.value(QStringLiteral("enabled")).toBool();
        if (ea != eb)
            return ea;
        return ma.value(QStringLiteral("unit")).toString() < mb.value(QStringLiteral("unit")).toString();
    });

    m_filteredStartup = filtered;
    emit startupChanged();
}

void MonitorBackend::setStartupEnabled(const QString &unit, const QString &scope, bool enabled) {
    if (!isValidServiceUnit(unit)) {
        setBanner(tr("Invalid unit name: %1").arg(unit), true);
        return;
    }

    auto locker = std::make_shared<QEventLoopLocker>();
    m_actionBusy = true;
    emit actionBusyChanged();

    const QString action = enabled ? QStringLiteral("enable") : QStringLiteral("disable");
    const bool isUser = (scope == QLatin1String("user"));
    const QString prog = isUser ? QStringLiteral("systemctl") : QStringLiteral("pkexec");
    const QStringList args = isUser
        ? QStringList{QStringLiteral("--user"), action, unit}
        : QStringList{QStringLiteral("systemctl"), QStringLiteral("--system"), action, unit};

    runCommand(prog, args, [this, locker, unit, enabled](const CommandResult &res) {
        m_actionBusy = false;
        emit actionBusyChanged();
        if (res.exitCode == 0) {
            setBanner(enabled ? tr("Enabled %1 at startup").arg(unit) : tr("Disabled %1 at startup").arg(unit), false);
            refreshStartup();
        } else {
            setBanner(tr("Startup change failed on %1: %2").arg(unit, formatErrorText(res)), true);
        }
    });
}

void MonitorBackend::refreshPorts() {
    const int reqId = ++m_portsReqId;
    m_portsBusy = true;
    m_portNotice.clear();
    emit portsBusyChanged();
    emit portsChanged();

    runCommand(QStringLiteral("ss"), {QStringLiteral("-H"), QStringLiteral("-tulnp")},
               [this, reqId](const CommandResult &res) {
                   if (reqId != m_portsReqId)
                       return;
                   m_portsBusy = false;
                   emit portsBusyChanged();
                   if (res.exitCode == 0 || !res.stdOut.trimmed().isEmpty()) {
                       m_allPorts = parseSsPorts(res.stdOut);
                   } else {
                       m_allPorts.clear();
                       m_portNotice = formatErrorText(res);
                   }
                   rebuildFilteredPorts();
               });
}

void MonitorBackend::rebuildFilteredPorts() {
    const QString q = m_portFilter.trimmed().toLower();
    QVariantList filtered;

    for (const QVariant &v : m_allPorts) {
        const QVariantMap m = v.toMap();
        const QString proto = m.value(QStringLiteral("proto")).toString();
        if (m_portProtoFilter != QLatin1String("all") && !proto.startsWith(m_portProtoFilter))
            continue;
        if (!q.isEmpty()) {
            const QString hay = QStringLiteral("%1 %2 %3 %4 %5")
                                    .arg(proto,
                                         m.value(QStringLiteral("local")).toString(),
                                         m.value(QStringLiteral("process")).toString(),
                                         m.value(QStringLiteral("state")).toString(),
                                         QString::number(m.value(QStringLiteral("pid")).toInt()))
                                    .toLower();
            if (!hay.contains(q))
                continue;
        }
        filtered.append(m);
    }

    std::sort(filtered.begin(), filtered.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        const int pa = ma.value(QStringLiteral("port")).toInt();
        const int pb = mb.value(QStringLiteral("port")).toInt();
        if (pa != pb)
            return pa < pb;
        return ma.value(QStringLiteral("proto")).toString() < mb.value(QStringLiteral("proto")).toString();
    });

    m_filteredPorts = filtered;
    emit portsChanged();
}

QString MonitorBackend::exportSnapshot(const QString &targetPath) {
    QString path = targetPath.trimmed();
    if (path.isEmpty()) {
        QString baseDir = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
        if (baseDir.isEmpty())
            baseDir = QDir::homePath();
        path = QDir(baseDir).filePath(
            QStringLiteral("opro-monitor-%1.txt")
                .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss"))));
    }

    const QFileInfo fi(path);
    if (!fi.dir().mkpath(QStringLiteral("."))) {
        setBanner(tr("Could not create export directory: %1").arg(fi.dir().path()), true);
        return {};
    }

    QString out;
    QTextStream ts(&out);
    ts << "Opro Monitor Snapshot — " << QDateTime::currentDateTime().toString(Qt::ISODate) << "\n";
    ts << "CPU Model: " << (m_cpuModel.isEmpty() ? QStringLiteral("Unknown") : m_cpuModel) << "\n";
    ts << "CPU Cores: " << m_cpuCores << "  |  CPU Usage: " << QString::number(m_cpuUsage, 'f', 1)
       << "%  |  Load: " << m_loadAverage << "\n";
    ts << "Memory: " << QString::number(static_cast<double>(m_memUsedBytes) / (1024.0 * 1024.0 * 1024.0), 'f', 2)
       << " / " << QString::number(static_cast<double>(m_memTotalBytes) / (1024.0 * 1024.0 * 1024.0), 'f', 2)
       << " GiB (" << QString::number(m_memPercent, 'f', 1) << "%)\n";
    ts << "Disk R/W: " << QString::number(m_diskReadBps / (1024.0 * 1024.0), 'f', 2) << " / "
       << QString::number(m_diskWriteBps / (1024.0 * 1024.0), 'f', 2) << " MiB/s\n";
    ts << "Network (" << (m_netInterface.isEmpty() ? QStringLiteral("-") : m_netInterface) << ") RX/TX: "
       << QString::number(m_netRxBps / 1024.0, 'f', 1) << " / "
       << QString::number(m_netTxBps / 1024.0, 'f', 1) << " KiB/s\n";
    if (m_cpuTempC >= 0.0)
        ts << "CPU Temp: " << QString::number(m_cpuTempC, 'f', 1) << " C\n";
    if (m_gpuAvailable)
        ts << "GPU: " << m_gpuName << "  |  Usage: " << QString::number(m_gpuUsagePercent, 'f', 1)
           << "%  |  Freq: " << m_gpuFreqMhz << " MHz\n";

    ts << "\nTop Processes (up to 25):\n";
    const int limit = qMin(25, static_cast<int>(m_filteredProcesses.size()));
    for (int i = 0; i < limit; ++i) {
        const QVariantMap p = m_filteredProcesses[i].toMap();
        ts << "  " << p.value(QStringLiteral("pid")).toInt()
           << "\t" << QString::number(p.value(QStringLiteral("cpuPercent")).toDouble(), 'f', 1) << "%"
           << "\t" << QString::number(static_cast<double>(p.value(QStringLiteral("memBytes")).toLongLong()) / (1024.0 * 1024.0), 'f', 1) << " MiB"
           << "\t" << p.value(QStringLiteral("user")).toString()
           << "\t" << p.value(QStringLiteral("name")).toString() << "\n";
    }

    if (!m_filteredPorts.isEmpty()) {
        ts << "\nListening Ports:\n";
        for (const QVariant &v : m_filteredPorts) {
            const QVariantMap r = v.toMap();
            ts << "  " << r.value(QStringLiteral("proto")).toString()
               << "\t" << r.value(QStringLiteral("local")).toString()
               << "\t" << r.value(QStringLiteral("process")).toString()
               << " (" << r.value(QStringLiteral("pid")).toInt() << ")\n";
        }
    }

    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        setBanner(tr("Failed to open snapshot target: %1").arg(file.errorString()), true);
        return {};
    }
    file.write(out.toUtf8());
    if (!file.commit()) {
        setBanner(tr("Failed to save snapshot: %1").arg(file.errorString()), true);
        return {};
    }

    setBanner(tr("Exported snapshot to %1").arg(path), false);
    return path;
}

void MonitorBackend::openLoginStartupApps() {
    QString bin = QDir::homePath() + QStringLiteral("/.local/bin/opro-settings");
    if (!QFileInfo::exists(bin) || !QFileInfo(bin).isExecutable())
        bin = QStandardPaths::findExecutable(QStringLiteral("opro-settings"));
    if (bin.isEmpty())
        bin = QStringLiteral("opro-settings");
    QProcess::startDetached(bin, {QStringLiteral("--startup")});
}
