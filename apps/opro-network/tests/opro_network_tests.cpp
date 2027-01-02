#include <algorithm>
#include <QAccessible>
#include <QAccessibleInterface>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeySequence>
#include <QLocalServer>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlError>
#include <QQuickStyle>
#include <QRegularExpression>
#include <QSet>
#include <QTemporaryDir>
#include <QTest>

#include "networkbackend.h"
#include "portalfilepicker.h"
#include "theme.h"
#include "translator.h"

namespace {
class TestFilePicker : public FilePicker {
public:
    QString nextPath;
    QString nextError;
    explicit TestFilePicker(QObject *parent = nullptr) : FilePicker(parent) {}
    void openFile(const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
    void openDirectory(const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
    void saveFile(const QString &, const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
};

bool writeTextFile(const QString &path, const QString &content, QFile::Permissions perms = {}) {
    const QFileInfo fi(path);
    if (!fi.dir().mkpath(QStringLiteral(".")))
        return false;
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    f.write(content.toUtf8());
    f.close();
    if (perms != QFile::Permissions{})
        return f.setPermissions(perms);
    return true;
}

QJsonObject loadJsonObject(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

bool triggerShortcut(QObject *root, const QString &seqText) {
    const QKeySequence target(seqText);
    for (QObject *child : root->findChildren<QObject *>()) {
        if (qstrcmp(child->metaObject()->className(), "QQuickShortcut") != 0)
            continue;
        if (!child->property("enabled").toBool())
            continue;
        if (QKeySequence(child->property("sequence").toString()) == target)
            return QMetaObject::invokeMethod(child, "activated");
    }
    return false;
}

QStringList placeholdersIn(const QString &text) {
    QStringList list;
    static const QRegularExpression re(QStringLiteral("%(?:Ln|\\d+)"));
    auto it = re.globalMatch(text);
    while (it.hasNext())
        list.append(it.next().captured(0));
    list.sort();
    return list;
}
} // namespace

class OproNetworkTests : public QObject {
    Q_OBJECT

private slots:
    void validatorsAndParsers();
    void wifiDnsVpnAndFirewallActions();
    void themeAndTranslatorSmoke();
    void englishCatalogListsEveryString();
    void catalogsMatchTheEnglishOne();
    void windowLoadsNavigatesAllTabsDialogsAndPickerWithoutWarnings();
};

void OproNetworkTests::validatorsAndParsers() {
    QVERIFY(NetworkBackend::isValidSsid(QStringLiteral("Home-Fiber-5G")));
    QVERIFY(!NetworkBackend::isValidSsid(QString()));
    QVERIFY(!NetworkBackend::isValidSsid(QString(33, QLatin1Char('A'))));
    QVERIFY(!NetworkBackend::isValidSsid(QStringLiteral("Bad\nSSID")));

    QVERIFY(NetworkBackend::isValidInterfaceName(QStringLiteral("wlan0")));
    QVERIFY(NetworkBackend::isValidInterfaceName(QStringLiteral("enp0s31f6")));
    QVERIFY(!NetworkBackend::isValidInterfaceName(QStringLiteral("-eth0")));
    QVERIFY(!NetworkBackend::isValidInterfaceName(QStringLiteral("bad iface")));
    QVERIFY(!NetworkBackend::isValidInterfaceName(QStringLiteral("interface_name_over_limit")));

    QVERIFY(NetworkBackend::isValidIpv4(QStringLiteral("192.168.1.1")));
    QVERIFY(!NetworkBackend::isValidIpv4(QStringLiteral("999.1.2.3")));
    QVERIFY(NetworkBackend::isValidIpv4Cidr(QStringLiteral("192.168.1.50/24")));
    QVERIFY(!NetworkBackend::isValidIpv4Cidr(QStringLiteral("192.168.1.50")));
    QVERIFY(!NetworkBackend::isValidIpv4Cidr(QStringLiteral("192.168.1.50/33")));

    QStringList dnsOut;
    QVERIFY(NetworkBackend::isValidDnsList(QStringLiteral("1.1.1.1, 9.9.9.9"), &dnsOut));
    QCOMPARE(dnsOut, QStringList({QStringLiteral("1.1.1.1"), QStringLiteral("9.9.9.9")}));
    QVERIFY(!NetworkBackend::isValidDnsList(QStringLiteral("1.1.1.1; rm -rf /")));

    QVERIFY(NetworkBackend::isValidPortSpec(QStringLiteral("22")));
    QVERIFY(NetworkBackend::isValidPortSpec(QStringLiteral("8000:8010")));
    QVERIFY(!NetworkBackend::isValidPortSpec(QStringLiteral("0")));
    QVERIFY(!NetworkBackend::isValidPortSpec(QStringLiteral("9000:8000")));
    QVERIFY(!NetworkBackend::isValidPortSpec(QStringLiteral("22/tcp")));

    QVERIFY(NetworkBackend::isValidFirewallAction(QStringLiteral("allow")));
    QVERIFY(NetworkBackend::isValidFirewallAction(QStringLiteral("limit")));
    QVERIFY(!NetworkBackend::isValidFirewallAction(QStringLiteral("flush")));

    // Nmcli escaped colon splitting (BSSID / SSID containing colons)
    const QStringList splitFields = NetworkBackend::splitNmcliTerseLine(
        QStringLiteral("*:My\\:Home:88:WPA2:5180 MHz:AA\\:BB\\:CC\\:11\\:22\\:33"));
    QCOMPARE(splitFields.size(), 6);
    QCOMPARE(splitFields[1], QStringLiteral("My:Home"));
    QCOMPARE(splitFields[5], QStringLiteral("AA:BB:CC:11:22:33"));

    // Wi-Fi list deduplication keeps strongest signal / inUse
    const QString wifiRaw =
        " :Office:45:WPA2:2412 MHz:11\\:22\\:33\\:44\\:55\\:66\n"
        "*:Home\\:5G:92:WPA3:5180 MHz:AA\\:BB\\:CC\\:11\\:22\\:33\n"
        " :Office:76:WPA2:5240 MHz:11\\:22\\:33\\:44\\:55\\:99\n";
    const QVariantList wifiList = NetworkBackend::parseNmcliWifiList(wifiRaw);
    QCOMPARE(wifiList.size(), 2);
    QCOMPARE(wifiList[0].toMap().value(QStringLiteral("ssid")).toString(), QStringLiteral("Home:5G"));
    QCOMPARE(wifiList[0].toMap().value(QStringLiteral("band")).toString(), QStringLiteral("5 GHz"));
    QVERIFY(wifiList[0].toMap().value(QStringLiteral("inUse")).toBool());
    QCOMPARE(wifiList[1].toMap().value(QStringLiteral("signal")).toInt(), 76);

    // Interfaces merge nmcli + ip -j addr (filtering wifi-p2p & inferring missing family)
    const QVariantList devs = NetworkBackend::parseNmcliDevices(
        QStringLiteral("lo:loopback:connected (externally):lo\np2p-dev-wlp61s0:wifi-p2p:disconnected:--\nwlan0:wifi:connected:Home-Fiber\nenp0s31f6:ethernet:disconnected:--\n"));
    QCOMPARE(devs.size(), 2);
    const QVariantMap ips = NetworkBackend::parseIpAddrJson(QByteArrayLiteral(
        "[{\"ifname\":\"lo\",\"operstate\":\"UNKNOWN\",\"addr_info\":[{\"local\":\"127.0.0.1\",\"prefixlen\":8}]},"
        "{\"ifname\":\"wlan0\",\"operstate\":\"UP\",\"addr_info\":[{\"local\":\"192.168.1.42\",\"prefixlen\":24}]},"
        "{\"ifname\":\"wg0\",\"operstate\":\"UNKNOWN\",\"addr_info\":[{\"family\":\"inet\",\"local\":\"10.8.0.2\",\"prefixlen\":24}]}]"));
    const QVariantList merged = NetworkBackend::mergeInterfaces(devs, ips);
    QCOMPARE(merged.size(), 3);
    QCOMPARE(merged[0].toMap().value(QStringLiteral("ipv4")).toString(), QStringLiteral("192.168.1.42/24"));
    QCOMPARE(merged[2].toMap().value(QStringLiteral("type")).toString(), QStringLiteral("wireguard"));

    // Connections & VPN split
    QVariantList savedWifi, vpns;
    QVariantMap devUuid;
    NetworkBackend::parseNmcliConnections(
        QStringLiteral("Home-Fiber:u-wifi-1:802-11-wireless:wlan0\nwg-home:u-wg-1:wireguard:wg-home\ncorp:u-ovpn-1:vpn:--\n"),
        &savedWifi, &vpns, &devUuid);
    QCOMPARE(savedWifi.size(), 1);
    QCOMPARE(vpns.size(), 2);
    QCOMPARE(vpns[0].toMap().value(QStringLiteral("type")).toString(), QStringLiteral("WireGuard"));
    QVERIFY(vpns[0].toMap().value(QStringLiteral("active")).toBool());
    QCOMPARE(devUuid.value(QStringLiteral("wlan0")).toString(), QStringLiteral("u-wifi-1"));

    // Tailscale JSON parser
    const QVariantMap ts = NetworkBackend::parseTailscaleStatusJson(QByteArrayLiteral(
        "{\"BackendState\":\"Running\",\"Self\":{\"TailscaleIPs\":[\"100.64.0.12\"]},"
        "\"CurrentTailnet\":{\"Name\":\"demo.ts.net\"},"
        "\"Peer\":{\"p1\":{\"HostName\":\"nas\",\"OS\":\"linux\",\"Online\":true,\"TailscaleIPs\":[\"100.64.0.5\"],\"ExitNode\":true}}}"));
    QVERIFY(ts.value(QStringLiteral("connected")).toBool());
    QCOMPARE(ts.value(QStringLiteral("ip")).toString(), QStringLiteral("100.64.0.12"));
    QCOMPARE(ts.value(QStringLiteral("peers")).toList().size(), 1);

    // UFW status numbered parser
    const QVariantMap fw = NetworkBackend::parseUfwStatusNumbered(QStringLiteral(
        "Status: active\n"
        "Default: deny (incoming), allow (outgoing), disabled (routed)\n\n"
        "     To                         Action      From\n"
        "     --                         ------      ----\n"
        "[ 1] 22/tcp                     ALLOW IN    Anywhere\n"
        "[ 2] 3000/tcp                   DENY IN     10.0.0.0/8\n"));
    QVERIFY(fw.value(QStringLiteral("active")).toBool());
    QCOMPARE(fw.value(QStringLiteral("defaultIn")).toString(), QStringLiteral("deny"));
    QCOMPARE(fw.value(QStringLiteral("rules")).toList().size(), 2);
    QCOMPARE(fw.value(QStringLiteral("rules")).toList().at(0).toMap().value(QStringLiteral("to")).toString(),
             QStringLiteral("22/tcp"));

    // Secret redaction helper
    const QStringList redacted = NetworkBackend::redactSensitiveArgs(
        {QStringLiteral("dev"), QStringLiteral("wifi"), QStringLiteral("connect"), QStringLiteral("MySSID"),
         QStringLiteral("password"), QStringLiteral("SuperSecretPass")});
    QVERIFY(!redacted.contains(QStringLiteral("SuperSecretPass")));
    QCOMPARE(redacted.last(), QStringLiteral("***"));
}

void OproNetworkTests::wifiDnsVpnAndFirewallActions() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString wgConf = tmp.filePath(QStringLiteral("home-wg.conf"));
    QVERIFY(writeTextFile(wgConf, QStringLiteral("[Interface]\nPrivateKey = dummy\n")));

    struct Call {
        QString prog;
        QStringList args;
    };
    QList<Call> calls;
    bool hotspotRunning = false;
    QString mockDns;
    QString mockMethod = QStringLiteral("auto");
    QString mockIp;
    QString mockGw;

    NetworkBackend::Dependencies deps;
    deps.findExecutable = [](const QString &name) {
        if (name == QLatin1String("nmcli") || name == QLatin1String("ufw") || name == QLatin1String("tailscale"))
            return QStringLiteral("/usr/bin/") + name;
        return QString();
    };
    deps.autoLoad = true;
    deps.runAsync = [&](const QString &prog, const QStringList &args,
                        std::function<void(const QString &)>,
                        std::function<void(const NetworkBackend::CommandResult &)> done) {
        calls.append({prog, args});
        NetworkBackend::CommandResult res;
        if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("CONNECTIVITY"))) {
            res.stdOut = QStringLiteral("full\n");
        } else if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("radio"))) {
            res.stdOut = QStringLiteral("enabled\n");
        } else if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("dev")) && args.contains(QStringLiteral("wifi")) && args.contains(QStringLiteral("list"))) {
            res.stdOut = QStringLiteral("*:Home-Wifi:84:WPA2:5180 MHz:AA\\:BB\\:CC\\:11\\:22\\:33\n");
        } else if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("hotspot"))) {
            hotspotRunning = true;
            res.stdOut = QStringLiteral("Device 'wlan0' successfully activated with 'uuid-hs'.\n");
        } else if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("down")) && args.contains(QStringLiteral("Hotspot"))) {
            hotspotRunning = false;
        } else if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("modify"))) {
            const qsizetype dnsIdx = args.indexOf(QStringLiteral("ipv4.dns"));
            if (dnsIdx >= 0 && dnsIdx + 1 < args.size())
                mockDns = args.at(dnsIdx + 1);
            const qsizetype methodIdx = args.indexOf(QStringLiteral("ipv4.method"));
            if (methodIdx >= 0 && methodIdx + 1 < args.size())
                mockMethod = args.at(methodIdx + 1);
            const qsizetype addrIdx = args.indexOf(QStringLiteral("ipv4.addresses"));
            if (addrIdx >= 0 && addrIdx + 1 < args.size())
                mockIp = args.at(addrIdx + 1);
            const qsizetype gwIdx = args.indexOf(QStringLiteral("ipv4.gateway"));
            if (gwIdx >= 0 && gwIdx + 1 < args.size())
                mockGw = args.at(gwIdx + 1);
        } else if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("show")) && args.contains(QStringLiteral("uuid"))) {
            res.stdOut = QStringLiteral("ipv4.method:%1\nipv4.addresses:%2\nipv4.gateway:%3\nipv4.dns:%4\n")
                             .arg(mockMethod, mockIp, mockGw, mockDns);
        } else if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("show")) && !args.contains(QStringLiteral("uuid"))) {
            res.stdOut = QStringLiteral("Home-Wifi:uuid-1:802-11-wireless:wlan0\n");
            if (hotspotRunning)
                res.stdOut += QStringLiteral("Hotspot:uuid-hs:802-11-wireless:wlan0\n");
        } else if (prog == QLatin1String("nmcli") && args.contains(QStringLiteral("status"))) {
            res.stdOut = QStringLiteral("wlan0:wifi:connected:Home-Wifi\n");
        } else if (prog == QLatin1String("ip")) {
            res.stdOut = QStringLiteral("[{\"ifname\":\"wlan0\",\"operstate\":\"UP\",\"addr_info\":[{\"family\":\"inet\",\"local\":\"192.168.1.20\",\"prefixlen\":24}]}]");
        } else if (prog == QLatin1String("pkexec") && args.contains(QStringLiteral("verbose"))) {
            res.stdOut = QStringLiteral("Status: active\nDefault: deny (incoming), allow (outgoing), disabled (routed)\n");
        } else if (prog == QLatin1String("pkexec") && args.contains(QStringLiteral("numbered"))) {
            res.stdOut = QStringLiteral("Status: active\n[ 1] 22/tcp ALLOW IN Anywhere\n");
        }
        done(res);
    };

    NetworkBackend backend(deps, nullptr);

    // Must never invoke pkexec automatically on initial load!
    for (const Call &c : std::as_const(calls))
        QVERIFY(c.prog != QLatin1String("pkexec"));
    QVERIFY(backend.firewallLocked());
    QCOMPARE(backend.connectivityState(), QStringLiteral("online"));

    // Connect Wi-Fi redacts password in live log
    backend.connectWifi(QStringLiteral("OfficeWifi"), QStringLiteral("TopSecret99"), true);
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("TopSecret99")));
    QVERIFY(backend.liveLogText().contains(QStringLiteral("***")));

    // Start & stop hotspot redacts password
    backend.startHotspot(QStringLiteral("OproAP"), QStringLiteral("HotspotSecret1"));
    QVERIFY(backend.hotspotActive());
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("HotspotSecret1")));
    backend.stopHotspot();
    QVERIFY(!backend.hotspotActive());

    // DNS preset & static IPv4
    backend.applyDnsPreset(QStringLiteral("uuid-1"), QStringLiteral("cloudflare"));
    QCOMPARE(backend.selectedDnsServers(), QStringLiteral("1.1.1.1, 1.0.0.1"));
    backend.applyIpv4Config(QStringLiteral("uuid-1"), true, QStringLiteral("192.168.1.88/24"), QStringLiteral("192.168.1.1"), QStringLiteral("9.9.9.9"));
    QVERIFY(!backend.statusBannerError());
    QCOMPARE(backend.selectedIpv4Method(), QStringLiteral("manual"));
    QCOMPARE(backend.selectedDnsServers(), QStringLiteral("9.9.9.9"));

    // VPN import
    backend.importVpnProfile(QStringLiteral("wireguard"), wgConf);
    const QStringList expectedImportArgs{QStringLiteral("connection"), QStringLiteral("import"),
                                         QStringLiteral("type"), QStringLiteral("wireguard"),
                                         QStringLiteral("file"), wgConf};
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [&](const Call &c) {
        return c.prog == QLatin1String("nmcli") && c.args == expectedImportArgs;
    }));

    // Firewall unlock + add/delete rule
    backend.unlockFirewall();
    QVERIFY(!backend.firewallLocked());
    QVERIFY(backend.firewallActive());
    QCOMPARE(backend.totalFirewallRuleCount(), 1);
    backend.addFirewallRule(QStringLiteral("allow"), QStringLiteral("8080"), QStringLiteral("tcp"), QStringLiteral("192.168.1.0/24"));
    const QStringList expectedAddRule{QStringLiteral("ufw"), QStringLiteral("allow"), QStringLiteral("from"),
                                      QStringLiteral("192.168.1.0/24"), QStringLiteral("to"), QStringLiteral("any"),
                                      QStringLiteral("port"), QStringLiteral("8080"), QStringLiteral("proto"), QStringLiteral("tcp")};
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [&](const Call &c) {
        return c.prog == QLatin1String("pkexec") && c.args == expectedAddRule;
    }));
    backend.deleteFirewallRule(1);
    const QStringList expectedDelRule{QStringLiteral("ufw"), QStringLiteral("--force"), QStringLiteral("delete"), QStringLiteral("1")};
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [&](const Call &c) {
        return c.prog == QLatin1String("pkexec") && c.args == expectedDelRule;
    }));
}

void OproNetworkTests::themeAndTranslatorSmoke() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString themeDir = tmp.filePath(QStringLiteral("current"));
    QVERIFY(writeTextFile(themeDir + QStringLiteral("/theme/colors.toml"),
                          QStringLiteral("accent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n")));

    const QString fakeHyprctl = tmp.filePath(QStringLiteral("hyprctl"));
    QVERIFY(writeTextFile(fakeHyprctl, QStringLiteral("#!/bin/sh\necho '{\"int\": 6}'\n"),
                          QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
    QLocalServer srv;
    const QString sockPath = tmp.filePath(QStringLiteral("hypr.sock"));
    QVERIFY(srv.listen(sockPath));

    Theme theme(themeDir, nullptr, fakeHyprctl, sockPath);
    QTRY_COMPARE(theme.radius(), 6);
    QCOMPARE(theme.accent(), QColor(QStringLiteral("#5e9eff")));

    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    Translator translator(langFile);
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::LeftToRight);
    QVERIFY(writeTextFile(langFile, QStringLiteral("ar\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("ar"));
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::RightToLeft);
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("en"));
}

void OproNetworkTests::englishCatalogListsEveryString() {
    const QJsonObject en = loadJsonObject(QStringLiteral(":/i18n/en.json"));
    QVERIFY(!en.isEmpty());

    QDir rootDir(QFileInfo(QStringLiteral(__FILE__)).absoluteDir());
    rootDir.cdUp();
    const QDir realSrc(rootDir.filePath(QStringLiteral("src")));
    const QStringList files = realSrc.entryList({QStringLiteral("*.qml"), QStringLiteral("*.cpp"), QStringLiteral("*.h")}, QDir::Files);
    QVERIFY(!files.isEmpty());

    static const QRegularExpression pat(QStringLiteral("\\b(?:qsTr|tr)\\(\\s*\"((?:[^\"\\\\]|\\\\.)*)\""));
    QSet<QString> expected;

    for (const QString &fname : files) {
        QFile f(realSrc.filePath(fname));
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QString text = QString::fromUtf8(f.readAll());
        auto it = pat.globalMatch(text);
        while (it.hasNext()) {
            QString s = it.next().captured(1);
            s.replace(QStringLiteral("\\\""), QStringLiteral("\""));
            s.replace(QStringLiteral("\\\\"), QStringLiteral("\\"));
            s.replace(QStringLiteral("\\n"), QStringLiteral("\n"));
            expected.insert(s);
        }
    }

    for (const QString &k : expected) {
        QVERIFY2(en.contains(k), qPrintable(QStringLiteral("Missing key in en.json: ") + k));
        if (k.contains(QStringLiteral("%Ln"))) {
            const QJsonObject obj = en.value(k).toObject();
            QVERIFY(obj.contains(QStringLiteral("one")));
            QCOMPARE(obj.value(QStringLiteral("other")).toString(), k);
        }
    }
    for (const QString &k : en.keys()) {
        QVERIFY2(expected.contains(k), qPrintable(QStringLiteral("Extra unused key in en.json: ") + k));
    }
}

void OproNetworkTests::catalogsMatchTheEnglishOne() {
    const QJsonObject en = loadJsonObject(QStringLiteral(":/i18n/en.json"));
    const QStringList langs = {QStringLiteral("da"), QStringLiteral("fr"), QStringLiteral("es"), QStringLiteral("ar")};
    for (const QString &lang : langs) {
        const QJsonObject cat = loadJsonObject(QStringLiteral(":/i18n/%1.json").arg(lang));
        QVERIFY2(!cat.isEmpty(), qPrintable(lang));
        QCOMPARE(cat.keys(), en.keys());
        for (const QString &k : en.keys()) {
            const QJsonValue ev = en.value(k);
            const QJsonValue cv = cat.value(k);
            if (ev.isObject()) {
                QVERIFY(cv.isObject());
                const QJsonObject cObj = cv.toObject();
                QVERIFY(!cObj.value(QStringLiteral("other")).toString().isEmpty());
                QCOMPARE(placeholdersIn(cObj.value(QStringLiteral("other")).toString()), placeholdersIn(k));
                if (lang == QLatin1String("ar")) {
                    for (const char *f : {"zero", "one", "two", "few", "many", "other"})
                        QVERIFY(!cObj.value(QLatin1String(f)).toString().isEmpty());
                } else {
                    for (const QString &form : cObj.keys())
                        QCOMPARE(placeholdersIn(cObj.value(form).toString()), placeholdersIn(k));
                }
            } else {
                const QString cs = cv.toString();
                QVERIFY2(!cs.isEmpty(), qPrintable(lang + QLatin1Char(':') + k));
                QCOMPARE(placeholdersIn(cs), placeholdersIn(k));
            }
        }
    }
}

void OproNetworkTests::windowLoadsNavigatesAllTabsDialogsAndPickerWithoutWarnings() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator(langFile);
    Theme theme(tmp.filePath(QStringLiteral("missing_theme")));
    NetworkBackend::Dependencies deps;
    deps.autoLoad = false;
    NetworkBackend backend(deps, nullptr);
    backend.loadDemoData();

    TestFilePicker filePicker;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QList<QQmlError> qmlWarnings;
    QObject::connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &warnings) {
        qmlWarnings.append(warnings);
    });
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);

    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.rootContext()->setContextProperty(QStringLiteral("filePicker"), &filePicker);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));

    QVERIFY(!engine.rootObjects().isEmpty());
    QObject *root = engine.rootObjects().constFirst();

    QVERIFY(triggerShortcut(root, QStringLiteral("2")));
    QCOMPARE(backend.activeTab(), QStringLiteral("wifi"));
    QVERIFY(triggerShortcut(root, QStringLiteral("3")));
    QCOMPARE(backend.activeTab(), QStringLiteral("ethernet"));
    QVERIFY(triggerShortcut(root, QStringLiteral("4")));
    QCOMPARE(backend.activeTab(), QStringLiteral("vpn"));
    QVERIFY(triggerShortcut(root, QStringLiteral("5")));
    QCOMPARE(backend.activeTab(), QStringLiteral("firewall"));
    QVERIFY(triggerShortcut(root, QStringLiteral("1")));
    QCOMPARE(backend.activeTab(), QStringLiteral("overview"));

    // Toggle live log drawer + close with Escape
    QVERIFY(triggerShortcut(root, QStringLiteral("L")));
    QVERIFY(backend.logDrawerOpen());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QVERIFY(!backend.logDrawerOpen());

    // Help dialog
    QVERIFY(triggerShortcut(root, QStringLiteral("?")));
    auto *helpDlg = root->findChild<QObject *>(QStringLiteral("helpDialog"));
    QVERIFY(helpDlg);
    QTRY_VERIFY(helpDlg->property("opened").toBool());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QTRY_VERIFY(!helpDlg->property("visible").toBool());

    if (QObject *navTab = root->findChild<QObject *>(QStringLiteral("nav_overview"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(navTab))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }
    if (QObject *sf = root->findChild<QObject *>(QStringLiteral("wifiSearchField"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(sf))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }

    // FilePicker integration & error propagation
    filePicker.nextError = QStringLiteral("Portal offline");
    filePicker.pickFile(QStringLiteral("importWireguard"), QStringLiteral("Pick"), QString());
    QVERIFY(backend.statusBannerError());
    QCOMPARE(backend.statusBanner(), QStringLiteral("Portal offline"));
    backend.clearBanner();

    // Live Arabic RTL & French switch
    QVERIFY(writeTextFile(langFile, QStringLiteral("ar\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("ar"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("fr\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("fr"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("en"));

    for (const QQmlError &err : qmlWarnings)
        qWarning() << "Unexpected QML warning:" << err.toString();
    QVERIFY(qmlWarnings.isEmpty());
}

QTEST_MAIN(OproNetworkTests)
#include "opro_network_tests.moc"
