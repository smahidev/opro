// opro-audio — PipeWire Mixer, Per-App Stream Router, Mic Meter & Bluetooth Codec Studio.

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

#include "audiobackend.h"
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
                "Usage: opro-audio [options]\n\n"
                "GUI Options:\n"
                "  --apps                     Open directly on Per-App Stream Mixer\n"
                "  --devices                  Open directly on Output & Input Devices\n"
                "  --profiles                 Open directly on Hardware Profiles & Bluetooth Codecs\n"
                "  --studio                   Open directly on PipeWire Studio & Engine\n"
                "  --demo                     Load sample PipeWire sinks, streams, and Bluetooth LDAC data\n\n"
                "Headless CLI Options:\n"
                "  --status                   Print server, default output/input, stream counts, and tool availability\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-audio " OPRO_SUITE_VERSION);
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
    app.setApplicationName(QStringLiteral("opro-audio"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));

    const bool hasPactl = !QStandardPaths::findExecutable(QStringLiteral("pactl")).isEmpty();
    const bool hasWpctl = !QStandardPaths::findExecutable(QStringLiteral("wpctl")).isEmpty();
    const bool hasPwMeta = !QStandardPaths::findExecutable(QStringLiteral("pw-metadata")).isEmpty();
    const bool hasParec = !QStandardPaths::findExecutable(QStringLiteral("parec")).isEmpty();

    const QString infoRaw = hasPactl ? runQuick(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("info")}) : QString();
    const QVariantMap info = AudioBackend::parsePactlInfoJson(infoRaw.toUtf8());
    const bool connected = info.value(QStringLiteral("connected")).toBool();

    const QString sinksRaw = connected ? runQuick(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("sinks")}) : QString();
    const QString sourcesRaw = connected ? runQuick(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("sources")}) : QString();
    const QString sinkInputsRaw = connected ? runQuick(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("sink-inputs")}) : QString();
    const QString sourceOutputsRaw = connected ? runQuick(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("source-outputs")}) : QString();

    const QVariantList sinks = AudioBackend::parsePactlDevicesJson(sinksRaw.toUtf8(), info.value(QStringLiteral("defaultSink")).toString(), false);
    const QVariantList sources = AudioBackend::parsePactlDevicesJson(sourcesRaw.toUtf8(), info.value(QStringLiteral("defaultSource")).toString(), true);
    const QVariantList playback = AudioBackend::parsePactlStreamsJson(sinkInputsRaw.toUtf8(), false);
    const QVariantList recording = AudioBackend::parsePactlStreamsJson(sourceOutputsRaw.toUtf8(), true);

    std::printf("server: %s\n", connected ? qPrintable(info.value(QStringLiteral("serverName")).toString()) : "disconnected");
    std::printf("default_output: %s\n", qPrintable(info.value(QStringLiteral("defaultSink")).toString().isEmpty() ? QStringLiteral("none") : info.value(QStringLiteral("defaultSink")).toString()));
    std::printf("default_input: %s\n", qPrintable(info.value(QStringLiteral("defaultSource")).toString().isEmpty() ? QStringLiteral("none") : info.value(QStringLiteral("defaultSource")).toString()));
    std::printf("counts: sinks=%lld sources=%lld playback_streams=%lld recording_streams=%lld\n",
                static_cast<long long>(sinks.size()),
                static_cast<long long>(sources.size()),
                static_cast<long long>(playback.size()),
                static_cast<long long>(recording.size()));
    std::printf("tools: pactl=%s wpctl=%s pw-metadata=%s parec=%s\n",
                hasPactl ? "yes" : "no",
                hasWpctl ? "yes" : "no",
                hasPwMeta ? "yes" : "no",
                hasParec ? "yes" : "no");
    return 0;
}
} // namespace

int main(int argc, char *argv[]) {
    if (const int cliExit = runHeadlessCli(argc, argv); cliExit >= 0)
        return cliExit;

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-audio"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));
    app.setDesktopFileName(QStringLiteral("opro-audio"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("opro-audio"), QIcon(QStringLiteral(":/opro-audio.svg"))));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    const QStringList args = app.arguments();
    const bool demoMode = args.contains(QStringLiteral("--demo"));
    AudioBackend::Dependencies deps = AudioBackend::defaultDependencies();
    deps.autoLoad = false;
    AudioBackend backend(deps, nullptr);

    if (demoMode)
        backend.loadDemoData();

    if (args.contains(QStringLiteral("--apps")))
        backend.setActiveTab(QStringLiteral("apps"));
    else if (args.contains(QStringLiteral("--devices")))
        backend.setActiveTab(QStringLiteral("devices"));
    else if (args.contains(QStringLiteral("--profiles")))
        backend.setActiveTab(QStringLiteral("profiles"));
    else if (args.contains(QStringLiteral("--studio")))
        backend.setActiveTab(QStringLiteral("studio"));

    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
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
