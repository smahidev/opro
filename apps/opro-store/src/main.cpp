// opro-store — native Software Center (pacman, apt, dnf, zypper, AUR, Flatpak, Snap, Mise) for Opro.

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

#include "portalfilepicker.h"
#include "storebackend.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "-h") == 0 || std::strcmp(argv[i], "--help") == 0) {
            std::puts(
                "Usage: opro-store [options]\n\n"
                "Options:\n"
                "  --updates                  Open directly on Available Updates\n"
                "  --sources                  Open directly on Package Sources\n"
                "  --installed                Open directly on Installed Packages\n"
                "  --offline                  Run in offline catalog mode\n"
                "  --search <query>           Open Search pre-filled with <query>\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-store " OPRO_SUITE_VERSION);
            return 0;
        }
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName("opro-store");
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));

    // Matches the window to opro-store.desktop so Hyprland and app launchers
    // pick up the installed SVG icon; the bundled icon covers build/ runs.
    app.setDesktopFileName("opro-store");
    app.setWindowIcon(QIcon::fromTheme("opro-store", QIcon(":/opro-store.svg")));

    QQuickStyle::setStyle("Material");

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;

    const QStringList args = app.arguments();
    int initialSection = 0;
    QString initialQuery;
    bool offlineMode = false;

    for (int i = 1; i < args.size(); ++i) {
        const QString &arg = args.at(i);
        if (arg == "--updates")
            initialSection = 3;
        else if (arg == "--sources")
            initialSection = 4;
        else if (arg == "--installed")
            initialSection = 2;
        else if (arg == "--offline")
            offlineMode = true;
        else if (arg == "--search" && i + 1 < args.size()) {
            initialSection = 1;
            initialQuery = args.at(++i);
        }
    }

    StoreBackend backend(false);
    if (offlineMode)
        backend.setOfflineMode(true);

    PortalFilePicker filePicker;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.addImageProvider(QStringLiteral("appicon"), new AppIconProvider(backend.iconResolver()));
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("filePicker", &filePicker);
    engine.rootContext()->setContextProperty("initialSection", initialSection);
    engine.rootContext()->setContextProperty("initialQuery", initialQuery);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;
    QTimer::singleShot(30, &backend, [&backend, initialQuery]() {
        backend.refreshAll();
        if (!initialQuery.isEmpty())
            backend.search(initialQuery, "all");
    });

    // Offscreen verification harness for UI snapshots.
    if (const QString shot = qEnvironmentVariable("OPRO_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OPRO_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
            window && size.size() == 2)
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
