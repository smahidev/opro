// opro-files — Frosted-glass file manager with Spacebar Quick Look.

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QSet>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStorageInfo>
#include <QTimer>
#include <QUrl>

#include <cstdio>
#include <cstring>

#include "filesbackend.h"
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
                "Usage: opro-files [options] [path]\n\n"
                "GUI Options:\n"
                "  --quicklook <file>         Open Spacebar Quick Look directly on a file\n"
                "  --demo                     Load sample project folder and files\n\n"
                "Headless CLI Options:\n"
                "  --status                   Print home, trash, and mounted drive summary\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-files " OPRO_SUITE_VERSION);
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
    app.setApplicationName(QStringLiteral("opro-files"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));

    const QString home = QDir::homePath();
    const QString xdgData = qEnvironmentVariable("XDG_DATA_HOME");
    const QString trash = (xdgData.isEmpty() ? home + QStringLiteral("/.local/share") : xdgData) + QStringLiteral("/Trash/files");
    const int homeCount = static_cast<int>(QDir(home).entryList(QDir::AllEntries | QDir::NoDotAndDotDot).size());
    const int trashCount = QDir(trash).exists()
        ? static_cast<int>(QDir(trash).entryList(QDir::AllEntries | QDir::NoDotAndDotDot).size())
        : 0;
    std::printf("home: %s (%d items)\n", qPrintable(home), homeCount);
    std::printf("trash: %s (%d items)\n", qPrintable(trash), trashCount);
    QSet<QString> seenDevices;
    for (const QStorageInfo &st : QStorageInfo::mountedVolumes()) {
        if (!st.isValid() || !st.isReady() || st.bytesTotal() <= 0)
            continue;
        const QString fs = QString::fromLatin1(st.fileSystemType());
        if (fs == QLatin1String("tmpfs") || fs == QLatin1String("devtmpfs") || fs == QLatin1String("squashfs"))
            continue;
        const QString devKey = QString::fromLatin1(st.device()) + QLatin1Char('|') + QString::number(st.bytesTotal());
        if (seenDevices.contains(devKey))
            continue;
        seenDevices.insert(devKey);
        std::printf("drive: %s\t%s\t%s free\n",
                    qPrintable(st.rootPath()),
                    qPrintable(fs),
                    qPrintable(FilesBackend::formatBytes(st.bytesAvailable())));
    }
    return 0;
}
} // namespace

int main(int argc, char *argv[]) {
    if (const int cliExit = runHeadlessCli(argc, argv); cliExit >= 0)
        return cliExit;

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-files"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));
    app.setDesktopFileName(QStringLiteral("opro-files"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("opro-files"), QIcon(QStringLiteral(":/opro-files.svg"))));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    const QStringList args = app.arguments();
    const bool demoMode = args.contains(QStringLiteral("--demo"));
    QString quickLookTarget;
    QString startPath;

    for (int i = 1; i < args.size(); ++i) {
        const QString a = args.at(i);
        if (a == QLatin1String("--quicklook") && i + 1 < args.size()) {
            quickLookTarget = args.at(++i);
        } else if (a == QLatin1String("--demo")) {
            continue;
        } else if (!a.startsWith(QLatin1Char('-')) && startPath.isEmpty()) {
            startPath = a;
        }
    }

    FilesBackend::Dependencies deps = FilesBackend::defaultDependencies();
    deps.autoLoad = false;
    FilesBackend backend(deps, nullptr);

    if (demoMode) {
        backend.loadDemoData();
    } else if (!quickLookTarget.isEmpty()) {
        const QFileInfo fi(quickLookTarget);
        backend.navigate(fi.isDir() ? fi.absoluteFilePath() : fi.absolutePath());
        backend.openQuickLook(fi.absoluteFilePath());
    } else if (!startPath.isEmpty()) {
        backend.navigate(startPath);
    }

    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    if (!demoMode && quickLookTarget.isEmpty() && startPath.isEmpty())
        QTimer::singleShot(30, &backend, [&backend]() { backend.navigate(QDir::homePath()); });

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
            : 1200;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
