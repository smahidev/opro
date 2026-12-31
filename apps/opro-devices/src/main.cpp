// opro-devices — Hardware, Drivers & COM/Serial Port Manager for Opro.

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

#include "devicesbackend.h"
#include "portalfilepicker.h"
#include "serialmonitor.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "-h") == 0 || std::strcmp(argv[i], "--help") == 0) {
            std::puts(
                "Usage: opro-devices [options]\n\n"
                "Options:\n"
                "  --serial                   Open directly on COM / Serial Ports\n"
                "  --usb                      Open directly on USB Devices\n"
                "  --storage                  Open directly on Storage & Drives\n"
                "  --pci                      Open directly on PCI & GPU\n"
                "  --audio                    Open directly on Audio Devices\n"
                "  --network                  Open directly on Network Interfaces\n"
                "  --bluetooth                Open directly on Bluetooth Pairing & Network\n"
                "  --firmware                 Open directly on BIOS & Firmware\n"
                "  --no-monitor               Disable udev hotplug watcher\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-devices " OPRO_SUITE_VERSION);
            return 0;
        }
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName("opro-devices");
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));

    // Matches the Wayland app_id to opro-devices.desktop and loads its SVG icon.
    app.setDesktopFileName("opro-devices");
    app.setWindowIcon(QIcon::fromTheme("opro-devices", QIcon(":/opro-devices.svg")));

    QQuickStyle::setStyle("Material");

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;

    const QStringList args = app.arguments();
    int initialSection = 0;
    bool monitorEnabled = true;

    for (int i = 1; i < args.size(); ++i) {
        const QString &arg = args.at(i);
        if (arg == "--serial")
            initialSection = 1;
        else if (arg == "--usb")
            initialSection = 2;
        else if (arg == "--storage")
            initialSection = 3;
        else if (arg == "--pci")
            initialSection = 4;
        else if (arg == "--audio")
            initialSection = 5;
        else if (arg == "--network" || arg == "--bluetooth")
            initialSection = 6;
        else if (arg == "--firmware")
            initialSection = 7;
        else if (arg == "--no-monitor")
            monitorEnabled = false;
    }

    DevicesBackend::Dependencies deps;
    deps.enableHotplugMonitor = monitorEnabled;
    deps.autoLoadOnStart = false;
    DevicesBackend backend(deps);
    SerialMonitor serialMonitor;

    PortalFilePicker filePicker;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("serialMonitor", &serialMonitor);
    engine.rootContext()->setContextProperty("filePicker", &filePicker);
    engine.rootContext()->setContextProperty("initialSection", initialSection);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;
    QTimer::singleShot(30, &backend, &DevicesBackend::refreshAll);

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
