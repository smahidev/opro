// opro-monitor — Task manager, live performance graphs, systemd services, and listening ports.

#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

#include <cstdio>
#include <cstring>

#include "monitorbackend.h"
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
}

int main(int argc, char *argv[]) {
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "-h") == 0 || std::strcmp(argv[i], "--help") == 0) {
            std::puts(
                "Usage: opro-monitor [options]\n\n"
                "Opro System Monitor, Task Manager, Services & Ports\n\n"
                "Options:\n"
                "  --processes                Open directly on the Processes tab\n"
                "  --services                 Open directly on the Services tab\n"
                "  --ports                    Open directly on the Ports & Net tab\n"
                "  --startup                  Open directly on the Boot Units tab\n"
                "  --paused                   Start with live sampling paused\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-monitor " OPRO_SUITE_VERSION);
            return 0;
        }
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-monitor"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));
    app.setDesktopFileName(QStringLiteral("opro-monitor"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("opro-monitor"), QIcon(QStringLiteral(":/opro-monitor.svg"))));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Opro System Monitor, Task Manager, Services & Ports"));
    parser.addHelpOption();
    parser.addVersionOption();
    const QCommandLineOption optProcesses(QStringLiteral("processes"), QStringLiteral("Open directly on the Processes tab"));
    const QCommandLineOption optServices(QStringLiteral("services"), QStringLiteral("Open directly on the Services tab"));
    const QCommandLineOption optPorts(QStringLiteral("ports"), QStringLiteral("Open directly on the Ports & Net tab"));
    const QCommandLineOption optStartup(QStringLiteral("startup"), QStringLiteral("Open directly on the Startup tab"));
    const QCommandLineOption optPaused(QStringLiteral("paused"), QStringLiteral("Start with live sampling paused"));
    parser.addOptions({optProcesses, optServices, optPorts, optStartup, optPaused});
    parser.process(app);

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    MonitorBackend::Dependencies deps;
    deps.sampleOnStart = false;
    MonitorBackend backend(deps, nullptr);
    if (parser.isSet(optProcesses))
        backend.setActiveTab(QStringLiteral("processes"));
    else if (parser.isSet(optServices))
        backend.setActiveTab(QStringLiteral("services"));
    else if (parser.isSet(optPorts))
        backend.setActiveTab(QStringLiteral("ports"));
    else if (parser.isSet(optStartup))
        backend.setActiveTab(QStringLiteral("startup"));
    if (parser.isSet(optPaused))
        backend.setPaused(true);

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
    QTimer::singleShot(30, &backend, &MonitorBackend::refreshTelemetry);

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
