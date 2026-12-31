// opro-network — Wi-Fi, Hotspot, Interfaces/DNS, WireGuard/OpenVPN/Tailscale VPN & UFW Firewall Manager.

#include <QCoreApplication>
#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

#include <cstdio>
#include <cstring>

#include "networkbackend.h"
#include "portalfilepicker.h"
#include "theme.h"
#include "translator.h"

namespace {
bool shortcutMatches(const QObject *shortcut, const QKeySequence &target) {
    if (qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") != 0)
        return false;
    if (!shortcut->property("enabled").toBool())
        return false;
    const QString seqStr = shortcut->property("sequence").toString();
    if (!seqStr.isEmpty() && QKeySequence(seqStr) == target)
        return true;
    const QVariantList seqs = shortcut->property("sequences").toList();
    for (const QVariant &v : seqs) {
        if (QKeySequence(v.toString()) == target)
            return true;
    }
    return false;
}

QString runQuick(const QString &program, const QStringList &args) {
    if (QStandardPaths::findExecutable(program).isEmpty())
        return {};
    QProcess p;
    p.start(program, args);
    if (!p.waitForFinished(3000)) {
        p.kill();
        return {};
    }
    if (p.exitCode() != 0)
        return {};
    return QString::fromUtf8(p.readAllStandardOutput()).trimmed();
}

int runHeadlessCli(int argc, char *argv[]) {
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "-h") == 0 || std::strcmp(argv[i], "--help") == 0) {
            std::puts(
                "Usage: opro-network [options]\n\n"
                "GUI Options:\n"
                "  --wifi                     Open directly on Wi-Fi & Hotspot\n"
                "  --ethernet                 Open directly on Interfaces & DNS\n"
                "  --vpn                      Open directly on VPN & Tailscale\n"
                "  --firewall                 Open directly on Firewall (UFW)\n"
                "  --demo                     Load sample Wi-Fi, interfaces, VPN, and UFW state\n\n"
                "Headless CLI Options:\n"
                "  --status                   Print connectivity, interface, VPN, and tool summary\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-network " OPRO_SUITE_VERSION);
            return 0;
        }
    }

    bool statusMode = false;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--status") == 0)
            statusMode = true;
    }
    if (!statusMode)
        return -1;

    QCoreApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-network"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));

    const bool hasNmcli = !QStandardPaths::findExecutable(QStringLiteral("nmcli")).isEmpty();
    const bool hasUfw = !QStandardPaths::findExecutable(QStringLiteral("ufw")).isEmpty();
    const bool hasTailscale = !QStandardPaths::findExecutable(QStringLiteral("tailscale")).isEmpty();

    const QString nmState = hasNmcli ? runQuick(QStringLiteral("nmcli"), {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("STATE"), QStringLiteral("g")}) : QStringLiteral("unavailable");
    const QString nmDevsRaw = hasNmcli ? runQuick(QStringLiteral("nmcli"), {QStringLiteral("-t"), QStringLiteral("-e"), QStringLiteral("yes"), QStringLiteral("-f"), QStringLiteral("DEVICE,TYPE,STATE,CONNECTION"), QStringLiteral("dev"), QStringLiteral("status")}) : QString();
    const QString nmConnsRaw = hasNmcli ? runQuick(QStringLiteral("nmcli"), {QStringLiteral("-t"), QStringLiteral("-e"), QStringLiteral("yes"), QStringLiteral("-f"), QStringLiteral("NAME,UUID,TYPE,DEVICE"), QStringLiteral("connection"), QStringLiteral("show")}) : QString();
    const QString ipRaw = runQuick(QStringLiteral("ip"), {QStringLiteral("-j"), QStringLiteral("-br"), QStringLiteral("addr")});

    const QVariantList ifaces = NetworkBackend::mergeInterfaces(
        NetworkBackend::parseNmcliDevices(nmDevsRaw),
        NetworkBackend::parseIpAddrJson(ipRaw.toUtf8()));
    QVariantList vpnList;
    NetworkBackend::parseNmcliConnections(nmConnsRaw, nullptr, &vpnList, nullptr);

    std::printf("connectivity: %s\n", qPrintable(nmState.isEmpty() ? QStringLiteral("unknown") : nmState));
    std::printf("tools: nmcli=%s ufw=%s tailscale=%s\n",
                hasNmcli ? "yes" : "no",
                hasUfw ? "yes" : "no",
                hasTailscale ? "yes" : "no");
    std::printf("interfaces: %lld\n", static_cast<long long>(ifaces.size()));
    for (const QVariant &v : ifaces) {
        const QVariantMap m = v.toMap();
        std::printf("  %s\t%s\t%s\t%s\n",
                    qPrintable(m.value(QStringLiteral("device")).toString()),
                    qPrintable(m.value(QStringLiteral("type")).toString()),
                    qPrintable(m.value(QStringLiteral("state")).toString()),
                    qPrintable(m.value(QStringLiteral("ipv4")).toString()));
    }
    std::printf("vpn_profiles: %lld\n", static_cast<long long>(vpnList.size()));
    return 0;
}
} // namespace

int main(int argc, char *argv[]) {
    if (const int cliExit = runHeadlessCli(argc, argv); cliExit >= 0)
        return cliExit;

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-network"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));
    app.setDesktopFileName(QStringLiteral("opro-network"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("opro-network"), QIcon(QStringLiteral(":/opro-network.svg"))));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    const QStringList args = app.arguments();
    const bool demoMode = args.contains(QStringLiteral("--demo"));
    NetworkBackend::Dependencies deps = NetworkBackend::defaultDependencies();
    deps.autoLoad = false;
    NetworkBackend backend(deps, nullptr);

    if (demoMode)
        backend.loadDemoData();
    if (args.contains(QStringLiteral("--wifi")))
        backend.setActiveTab(QStringLiteral("wifi"));
    else if (args.contains(QStringLiteral("--ethernet")))
        backend.setActiveTab(QStringLiteral("ethernet"));
    else if (args.contains(QStringLiteral("--vpn")))
        backend.setActiveTab(QStringLiteral("vpn"));
    else if (args.contains(QStringLiteral("--firewall")))
        backend.setActiveTab(QStringLiteral("firewall"));

    PortalFilePicker filePicker;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.rootContext()->setContextProperty(QStringLiteral("filePicker"), &filePicker);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    if (!demoMode)
        QTimer::singleShot(30, &backend, [&backend]() { backend.refreshAll(); });

    if (const QString shot = qEnvironmentVariable("OPRO_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OPRO_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OPRO_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [&engine, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
                    if (shortcutMatches(shortcut, key)) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OPRO_LOOK_DELAY_MS")
            ? qEnvironmentVariableIntValue("OPRO_LOOK_DELAY_MS")
            : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
