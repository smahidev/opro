// opro-backup — System Btrfs/Snapper snapshots, desktop config backups, and rsync sync.

#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

#include <cstdio>
#include <cstring>

#include "backupbackend.h"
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

int runHeadlessCli(int argc, char *argv[]) {
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "-h") == 0 || std::strcmp(argv[i], "--help") == 0) {
            std::puts(
                "Usage: opro-backup [options]\n\n"
                "GUI Options:\n"
                "  --snapshots                Open directly on System Snapshots (Snapper/Btrfs)\n"
                "  --desktop                  Open directly on Desktop & Config Backups\n"
                "  --sync                     Open directly on Folder Sync (rsync)\n"
                "  --demo                     Load sample snapshots, archives, and sync jobs\n\n"
                "Headless CLI Options:\n"
                "  --create-config-backup     Create desktop/config backup archive immediately\n"
                "  --label <name>             Backup archive label (with --create-config-backup)\n"
                "  --keep <N>                 Retain newest N archives after creating one\n"
                "  --notify                   Send desktop notification via notify-send\n"
                "  --list-config-backups      List existing desktop backup archives\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-backup " OPRO_SUITE_VERSION);
            return 0;
        }
    }

    bool createMode = false;
    bool listMode = false;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--create-config-backup") == 0)
            createMode = true;
        else if (std::strcmp(argv[i], "--list-config-backups") == 0)
            listMode = true;
    }
    if (!createMode && !listMode)
        return -1;

    QCoreApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-backup"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));

    QString label = QStringLiteral("manual");
    int keep = 0;
    bool notifyMode = false;
    const QStringList args = app.arguments();
    for (int i = 1; i < args.size(); ++i) {
        if (args[i] == QLatin1String("--label") && i + 1 < args.size())
            label = args[++i];
        else if (args[i] == QLatin1String("--keep") && i + 1 < args.size())
            keep = qMax(0, args[++i].toInt());
        else if (args[i] == QLatin1String("--notify"))
            notifyMode = true;
    }

    BackupBackend::Dependencies deps;
    deps.homeDir = QDir::homePath();
    const QString xdgConfig = qEnvironmentVariable("XDG_CONFIG_HOME", deps.homeDir + QStringLiteral("/.config"));
    const QString xdgData = qEnvironmentVariable("XDG_DATA_HOME", deps.homeDir + QStringLiteral("/.local/share"));
    const QString envCfg = qEnvironmentVariable("OPRO_CONFIG_DIR");
    const bool hasOmarchy = QFileInfo::exists(QStringLiteral("/usr/share/omarchy"))
        && qEnvironmentVariable("OPRO_FORCE_NO_OMARCHY") != QLatin1String("1");
    deps.configDir = !envCfg.isEmpty() ? envCfg : (xdgConfig + (hasOmarchy ? QStringLiteral("/omarchy") : QStringLiteral("/opro")));
    deps.hyprDir = xdgConfig + QStringLiteral("/hypr");
    deps.backupDir = xdgData + QStringLiteral("/opro/backups");
    deps.systemdUserDir = xdgConfig + QStringLiteral("/systemd/user");
    deps.autoLoad = false;

    BackupBackend backend(deps, nullptr);
    if (createMode) {
        QString err;
        const QString outPath = backend.createConfigBackupSync(label, true, true, true, keep, &err);
        if (outPath.isEmpty()) {
            if (notifyMode) {
                QProcess::startDetached(QStringLiteral("notify-send"),
                                        {QStringLiteral("-u"), QStringLiteral("critical"),
                                         QStringLiteral("-a"), QStringLiteral("Opro Backup"),
                                         QStringLiteral("-i"), QStringLiteral("opro-backup"),
                                         QStringLiteral("Opro Backup failed"), err});
            }
            std::fprintf(stderr, "opro-backup: %s\n", qPrintable(err));
            return 1;
        }
        if (notifyMode) {
            QProcess::startDetached(QStringLiteral("notify-send"),
                                    {QStringLiteral("-a"), QStringLiteral("Opro Backup"),
                                     QStringLiteral("-i"), QStringLiteral("opro-backup"),
                                     QStringLiteral("Desktop backup saved"),
                                     QFileInfo(outPath).fileName()});
        }
        std::printf("%s\n", qPrintable(outPath));
        return 0;
    }

    backend.refreshConfigBackups();
    const QVariantList list = backend.configBackups();
    for (const QVariant &v : list) {
        const QVariantMap m = v.toMap();
        std::printf("%s\t%lld\t%s\t%s\n",
                    qPrintable(m.value(QStringLiteral("createdAt")).toString()),
                    static_cast<long long>(m.value(QStringLiteral("sizeBytes")).toLongLong()),
                    qPrintable(m.value(QStringLiteral("label")).toString()),
                    qPrintable(m.value(QStringLiteral("fileName")).toString()));
    }
    return 0;
}
} // namespace

int main(int argc, char *argv[]) {
    if (const int cliExit = runHeadlessCli(argc, argv); cliExit >= 0)
        return cliExit;

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-backup"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));
    app.setDesktopFileName(QStringLiteral("opro-backup"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("opro-backup"), QIcon(QStringLiteral(":/opro-backup.svg"))));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    const QStringList args = app.arguments();
    const bool demoMode = args.contains(QStringLiteral("--demo"));
    BackupBackend::Dependencies deps = BackupBackend::defaultDependencies();
    deps.autoLoad = !demoMode;
    BackupBackend backend(deps, nullptr);

    if (demoMode)
        backend.loadDemoData();
    if (args.contains(QStringLiteral("--snapshots")))
        backend.setActiveTab(QStringLiteral("snapshots"));
    else if (args.contains(QStringLiteral("--desktop")))
        backend.setActiveTab(QStringLiteral("desktop"));
    else if (args.contains(QStringLiteral("--sync")))
        backend.setActiveTab(QStringLiteral("sync"));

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

    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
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
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS")
            ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS")
            : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
