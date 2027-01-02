// opro-installer — Guided native Qt 6 setup & maintenance wizard for Opro.

#include <QCoreApplication>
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

#include "installerbackend.h"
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
} // namespace

int main(int argc, char *argv[]) {
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "-h") == 0 || std::strcmp(argv[i], "--help") == 0) {
            std::puts(
                "Usage: opro-installer [options]\n\n"
                "Options:\n"
                "  --repo <dir>                           Override Opro source repository directory\n"
                "  --update-system                        Open Opro Updater to update system packages & Opro Suite\n"
                "  --install-ai <id>                      Install an AI provider using Opro's frosted-glass GUI\n"
                "  --uninstall                            Open directly on Uninstall / Maintenance\n"
                "  --demo                                 Load sample fresh-install state for preview\n"
                "  --demo-update                          Load sample installed-update state for preview\n"
                "  -v, --version                          Print version and exit\n"
                "  -h, --help                             Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-installer " OPRO_SUITE_VERSION);
            return 0;
        }
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-installer"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));
    app.setDesktopFileName(QStringLiteral("opro-installer"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("opro-installer"), QIcon(QStringLiteral(":/opro-installer.svg"))));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    const QStringList args = app.arguments();
    const bool demoMode = args.contains(QStringLiteral("--demo"));
    const bool demoUpdateMode = args.contains(QStringLiteral("--demo-update"));

    InstallerBackend::Dependencies deps = InstallerBackend::defaultDependencies();
    QString aiInstallProvider;
    const bool systemUpdateFlag = args.contains(QStringLiteral("--update-system"));
    for (int i = 1; i < args.size(); ++i) {
        if (args[i] == QLatin1String("--repo") && i + 1 < args.size())
            deps.repoDir = args[++i];
        else if (args[i] == QLatin1String("--install-ai") && i + 1 < args.size())
            aiInstallProvider = args[++i].trimmed();
    }
    const bool needProbe = !demoMode && !demoUpdateMode;
    const bool deferProbe = needProbe && aiInstallProvider.isEmpty()
        && !systemUpdateFlag && !args.contains(QStringLiteral("--uninstall"));
    deps.autoProbe = needProbe && !deferProbe;

    InstallerBackend backend(deps, nullptr);
    if (demoUpdateMode)
        backend.loadDemoUpdateData();
    else if (demoMode)
        backend.loadDemoData();
    if (args.contains(QStringLiteral("--uninstall")))
        backend.enterUninstallFlow();
    else if (!aiInstallProvider.isEmpty())
        backend.enterAiInstallFlow(aiInstallProvider);
    else if (systemUpdateFlag)
        backend.enterSystemUpdateFlow();

    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QObject::connect(&backend, &InstallerBackend::languageChanged, &translator, &Translator::reload);
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    if (deferProbe)
        QTimer::singleShot(30, &backend, &InstallerBackend::probeSystem);

    if (!aiInstallProvider.isEmpty()) {
        QTimer::singleShot(150, &backend, &InstallerBackend::startAiInstall);
    } else if (systemUpdateFlag) {
        QTimer::singleShot(150, &backend, &InstallerBackend::startSystemUpdate);
    }

    if (const QString shot = qEnvironmentVariable("OPRO_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OPRO_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OPRO_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(600 + i * 250, &app, [&engine, key = QKeySequence(keys[i])] {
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
            : 1200;
        QTimer::singleShot(600 + keys.size() * 250 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
