// opro-settings — standalone settings, appearance, & visual display studio for Opro.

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

#include "backend.h"
#include "portalfilepicker.h"
#include "theme.h"
#include "translator.h"

namespace {
int sectionIndexFromName(const QString &name) {
    const QString clean = name.trimmed().toLower();
    if (clean == QLatin1String("desktop") || clean == QLatin1String("presets"))
        return 0;
    if (clean == QLatin1String("appearance") || clean == QLatin1String("themes"))
        return 1;
    if (clean == QLatin1String("effects") || clean == QLatin1String("motion"))
        return 2;
    if (clean == QLatin1String("bar") || clean == QLatin1String("dock"))
        return 3;
    if (clean == QLatin1String("displays") || clean == QLatin1String("monitors") || clean == QLatin1String("audio"))
        return 4;
    if (clean == QLatin1String("power") || clean == QLatin1String("network"))
        return 5;
    if (clean == QLatin1String("input") || clean == QLatin1String("shortcuts")
        || clean == QLatin1String("startup") || clean == QLatin1String("autostart")
        || clean == QLatin1String("defaults") || clean == QLatin1String("apps"))
        return 6;
    if (clean == QLatin1String("system") || clean == QLatin1String("reset") || clean == QLatin1String("about"))
        return 7;
    return -1;
}

QByteArray demoMonitorsJson() {
    return QByteArrayLiteral(
        "["
        "{\"id\":0,\"name\":\"eDP-1\",\"description\":\"BOE 0x095F Built-in Display\",\"make\":\"BOE\",\"model\":\"0x095F\","
        "\"width\":1920,\"height\":1080,\"refreshRate\":60.0,\"x\":0,\"y\":360,\"scale\":1.25,\"transform\":0,"
        "\"focused\":false,\"disabled\":false,\"mirrorOf\":\"none\","
        "\"availableModes\":[\"1920x1080@60.00Hz\",\"1680x1050@60.00Hz\",\"1280x720@60.00Hz\"]},"
        "{\"id\":1,\"name\":\"DP-1\",\"description\":\"Dell U2724DE 27-inch\",\"make\":\"Dell Inc.\",\"model\":\"DELL U2724DE\","
        "\"width\":2560,\"height\":1440,\"refreshRate\":144.0,\"x\":1536,\"y\":0,\"scale\":1.0,\"transform\":0,"
        "\"focused\":true,\"disabled\":false,\"mirrorOf\":\"none\","
        "\"availableModes\":[\"2560x1440@144.00Hz\",\"2560x1440@120.00Hz\",\"2560x1440@60.00Hz\",\"1920x1080@60.00Hz\"]},"
        "{\"id\":2,\"name\":\"HDMI-A-1\",\"description\":\"LG ULTRAGEAR Side Portrait\",\"make\":\"LG Electronics\",\"model\":\"LG ULTRAGEAR\","
        "\"width\":1920,\"height\":1080,\"refreshRate\":60.0,\"x\":4096,\"y\":0,\"scale\":1.0,\"transform\":1,"
        "\"focused\":false,\"disabled\":false,\"mirrorOf\":\"none\","
        "\"availableModes\":[\"1920x1080@144.00Hz\",\"1920x1080@60.00Hz\",\"1280x720@60.00Hz\"]}"
        "]");
}
} // namespace

int main(int argc, char *argv[]) {
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "-h") == 0 || std::strcmp(argv[i], "--help") == 0) {
            std::puts(
                "Usage: opro-settings [options]\n\n"
                "Options:\n"
                "  --displays                 Open Visual Multi-Monitor & Display Arrangement Studio\n"
                "  --startup                  Open Login Startup Apps & Default File Associations\n"
                "  --defaults                 Open Default Applications & File Associations\n"
                "  --about, --system          Open About This System & Opro Updates\n"
                "  --section <name>           Open specific section (desktop|appearance|effects|bar|displays|power|input|system|about)\n"
                "  --welcome                  Open the 4-step First-Run Welcome Wizard\n"
                "  --demo-monitors            Populate sample multi-monitor layout for inspection\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-settings " OPRO_SUITE_VERSION);
            return 0;
        }
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName("opro-settings");
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));

    // Matches the window to opro-settings.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("opro-settings");
    app.setWindowIcon(QIcon::fromTheme("opro-settings", QIcon(":/opro-settings.svg")));

    QQuickStyle::setStyle("Material");

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Opro language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend::Paths backendPaths = Backend::defaultPaths();
    backendPaths.autoLoad = false;
    Backend backend(backendPaths);

    const QStringList args = app.arguments();
    const bool startInWelcome = args.contains(QStringLiteral("--welcome"));
    int initialSection = 0;
    if (args.contains(QStringLiteral("--displays"))) {
        initialSection = 4;
    } else if (args.contains(QStringLiteral("--startup")) || args.contains(QStringLiteral("--defaults"))) {
        initialSection = 6;
    } else if (args.contains(QStringLiteral("--about")) || args.contains(QStringLiteral("--system"))) {
        initialSection = 7;
    } else {
        const int idx = args.indexOf(QStringLiteral("--section"));
        if (idx >= 0 && idx + 1 < args.size()) {
            const int mapped = sectionIndexFromName(args.at(idx + 1));
            if (mapped >= 0)
                initialSection = mapped;
        }
    }
    if (args.contains(QStringLiteral("--demo-monitors"))) {
        backend.setDemoMonitors(true);
        backend.loadMonitorsFromJson(demoMonitorsJson());
    }

    PortalFilePicker filePicker;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("filePicker", &filePicker);
    engine.rootContext()->setContextProperty("startInWelcome", startInWelcome);
    engine.rootContext()->setContextProperty("initialSection", initialSection);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;
    QTimer::singleShot(30, &backend, &Backend::refresh);

    // Offscreen harness runs the app with these set, to see
    // the window without a display: size it to OPRO_LOOK_SIZE when given,
    // press the keys in OPRO_LOOK_KEYS through the window's Shortcuts,
    // save it once it has settled, and quit.
    if (const QString shot = qEnvironmentVariable("OPRO_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OPRO_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OPRO_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [&engine, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
                    if (qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") == 0
                        && shortcut->property("enabled").toBool()
                        && QKeySequence(shortcut->property("sequence").toString()) == key) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OPRO_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OPRO_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
