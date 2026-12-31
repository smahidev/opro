// opro-disks — Disks, Partitions, LUKS, Storage Analyzer, Health & USB Flasher.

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

#include "disksbackend.h"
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
                "Usage: opro-disks [options]\n\n"
                "GUI Options:\n"
                "  --drives                   Open directly on Drives & Partitions\n"
                "  --analyzer                 Open directly on Storage Analyzer\n"
                "  --health                   Open directly on Health & SMART\n"
                "  --flasher                  Open directly on USB Flasher\n"
                "  --path <dir>               Initial folder to analyze in Storage Analyzer\n"
                "  --demo                     Load sample NVMe, LUKS, USB, analyzer, and SMART data\n\n"
                "Headless CLI Options:\n"
                "  --status                   Print drive, root usage, removable USB, and tool summary\n"
                "  -v, --version              Print application version and exit\n"
                "  -h, --help                 Show this help and exit");
            return 0;
        }
        if (std::strcmp(argv[i], "-v") == 0 || std::strcmp(argv[i], "--version") == 0) {
            std::puts("opro-disks " OPRO_SUITE_VERSION);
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
    app.setApplicationName(QStringLiteral("opro-disks"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));

    const bool hasLsblk = !QStandardPaths::findExecutable(QStringLiteral("lsblk")).isEmpty();
    const bool hasUdisks = !QStandardPaths::findExecutable(QStringLiteral("udisksctl")).isEmpty();
    const bool hasSmartctl = !QStandardPaths::findExecutable(QStringLiteral("smartctl")).isEmpty();
    const bool hasBtrfs = !QStandardPaths::findExecutable(QStringLiteral("btrfs")).isEmpty();

    const QString lsblkRaw = hasLsblk
        ? runQuick(QStringLiteral("lsblk"),
                   {QStringLiteral("-J"), QStringLiteral("-b"), QStringLiteral("-o"),
                    QStringLiteral("NAME,KNAME,PATH,TYPE,SIZE,FSTYPE,FSVER,LABEL,UUID,MOUNTPOINT,MOUNTPOINTS,MODEL,SERIAL,TRAN,RM,RO,HOTPLUG,ROTA,VENDOR,PKNAME,FSUSED,FSAVAIL,FSUSE%")})
        : QString();
    const QString dfRaw = runQuick(QStringLiteral("df"),
                                   {QStringLiteral("-B1"), QStringLiteral("-T"),
                                    QStringLiteral("-x"), QStringLiteral("tmpfs"),
                                    QStringLiteral("-x"), QStringLiteral("devtmpfs"),
                                    QStringLiteral("-x"), QStringLiteral("squashfs"),
                                    QStringLiteral("-x"), QStringLiteral("overlay")});

    const QVariantMap parsed = DisksBackend::parseLsblkJson(lsblkRaw.toUtf8());
    const QVariantList drives = parsed.value(QStringLiteral("drives")).toList();
    const QVariantList rem = parsed.value(QStringLiteral("removableDrives")).toList();
    const QVariantMap df = DisksBackend::parseDfOutput(dfRaw);

    std::printf("drives: %lld\n", static_cast<long long>(drives.size()));
    std::printf("removable_usb: %lld\n", static_cast<long long>(rem.size()));
    std::printf("root_usage: %d%% (%s / %s)\n",
                df.value(QStringLiteral("usedPercent")).toInt(),
                qPrintable(DisksBackend::formatBytes(df.value(QStringLiteral("usedBytes")).toLongLong())),
                qPrintable(DisksBackend::formatBytes(df.value(QStringLiteral("totalBytes")).toLongLong())));
    std::printf("tools: lsblk=%s udisksctl=%s smartctl=%s btrfs=%s\n",
                hasLsblk ? "yes" : "no",
                hasUdisks ? "yes" : "no",
                hasSmartctl ? "yes" : "no",
                hasBtrfs ? "yes" : "no");
    for (const QVariant &v : drives) {
        const QVariantMap dm = v.toMap();
        std::printf("  %s\t%s\t%s\t%s\n",
                    qPrintable(dm.value(QStringLiteral("path")).toString()),
                    qPrintable(dm.value(QStringLiteral("model")).toString()),
                    qPrintable(dm.value(QStringLiteral("transport")).toString()),
                    qPrintable(dm.value(QStringLiteral("sizeText")).toString()));
    }
    return 0;
}
} // namespace

int main(int argc, char *argv[]) {
    if (const int cliExit = runHeadlessCli(argc, argv); cliExit >= 0)
        return cliExit;

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("opro-disks"));
    app.setApplicationVersion(QStringLiteral(OPRO_SUITE_VERSION));
    app.setDesktopFileName(QStringLiteral("opro-disks"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("opro-disks"), QIcon(QStringLiteral(":/opro-disks.svg"))));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    const QStringList args = app.arguments();
    const bool demoMode = args.contains(QStringLiteral("--demo"));
    DisksBackend::Dependencies deps = DisksBackend::defaultDependencies();
    deps.autoLoad = false;
    DisksBackend backend(deps, nullptr);

    if (demoMode)
        backend.loadDemoData();

    QString targetPath;
    for (int i = 1; i + 1 < args.size(); ++i) {
        if (args.at(i) == QLatin1String("--path")) {
            targetPath = args.at(i + 1);
            break;
        }
    }
    if (!targetPath.isEmpty()) {
        backend.setActiveTab(QStringLiteral("analyzer"));
        backend.scanDirectory(targetPath);
    }

    if (args.contains(QStringLiteral("--drives")))
        backend.setActiveTab(QStringLiteral("drives"));
    else if (args.contains(QStringLiteral("--analyzer")))
        backend.setActiveTab(QStringLiteral("analyzer"));
    else if (args.contains(QStringLiteral("--health")))
        backend.setActiveTab(QStringLiteral("health"));
    else if (args.contains(QStringLiteral("--flasher")))
        backend.setActiveTab(QStringLiteral("flasher"));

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
