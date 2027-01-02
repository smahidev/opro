#include <QAccessible>
#include <QAccessibleInterface>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlError>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSet>
#include <QTemporaryDir>
#include <QTest>

#include "installerbackend.h"
#include "theme.h"
#include "translator.h"

namespace {
bool writeFile(const QString &path, const QString &content) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    return f.write(content.toUtf8()) >= 0;
}

QJsonObject loadCatalog(const QString &resPath) {
    QFile f(resPath);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

QStringList placeholdersIn(const QString &s) {
    QStringList out;
    static const QRegularExpression re(QStringLiteral("%(?:Ln|\\d+)"));
    auto it = re.globalMatch(s);
    while (it.hasNext())
        out << it.next().captured(0);
    out.sort();
    return out;
}

bool triggerShortcut(QObject *root, const QString &seqText) {
    const QKeySequence target(seqText);
    for (QObject *obj : root->findChildren<QObject *>()) {
        if (qstrcmp(obj->metaObject()->className(), "QQuickShortcut") != 0)
            continue;
        if (!obj->property("enabled").toBool())
            continue;
        if (QKeySequence(obj->property("sequence").toString()) == target)
            return QMetaObject::invokeMethod(obj, "activated");
    }
    return false;
}

QQuickItem *findItem(QQuickItem *from, const QString &name) {
    if (!from)
        return nullptr;
    if (from->objectName() == name)
        return from;
    for (QQuickItem *child : from->childItems()) {
        if (QQuickItem *found = findItem(child, name))
            return found;
    }
    return nullptr;
}
} // namespace

class OproInstallerTests : public QObject {
    Q_OBJECT

private slots:
    void distroDetectionAndRecommendations();
    void commandBuildersReflectOptions();
    void streamingInstallParsesProgressAndCompletes();
    void onlineUpdateDispatchesAndCompletes();
    void smartUpdateAndFreshVsInstalledFlows();
    void systemUpdateParsesAuthAndRebootEvents();
    void aiInstallParsesProgressAndAuthEvents();
    void englishCatalogListsEveryString();
    void catalogsMatchTheEnglishOne();
    void windowLoadsAndNavigatesAllStepsWithoutWarnings();
    void onboardingCardsSupportKeyboardAndAccessibility();
};

void OproInstallerTests::distroDetectionAndRecommendations() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());

    const QString archOs = tmp.filePath(QStringLiteral("arch-os"));
    QVERIFY(writeFile(archOs, QStringLiteral("ID=cachyos\nID_LIKE=arch\nPRETTY_NAME=\"CachyOS Linux\"\n")));
    const QString fedoraOs = tmp.filePath(QStringLiteral("fedora-os"));
    QVERIFY(writeFile(fedoraOs, QStringLiteral("ID=fedora\nPRETTY_NAME=\"Fedora Linux 42\"\n")));
    const QString ubuntuOs = tmp.filePath(QStringLiteral("ubuntu-os"));
    QVERIFY(writeFile(ubuntuOs, QStringLiteral("ID=ubuntu\nID_LIKE=debian\nPRETTY_NAME=\"Ubuntu 24.04\"\n")));
    const QString manjaroOs = tmp.filePath(QStringLiteral("manjaro-os"));
    QVERIFY(writeFile(manjaroOs, QStringLiteral("ID=manjaro\nID_LIKE=arch\nPRETTY_NAME=\"Manjaro Linux\"\n")));
    const QString eosOs = tmp.filePath(QStringLiteral("eos-os"));
    QVERIFY(writeFile(eosOs, QStringLiteral("ID=endeavouros\nID_LIKE=arch\nPRETTY_NAME=\"EndeavourOS\"\n")));
    const QString garudaOs = tmp.filePath(QStringLiteral("garuda-os"));
    QVERIFY(writeFile(garudaOs, QStringLiteral("ID=garuda\nID_LIKE=arch\nPRETTY_NAME=\"Garuda Linux\"\n")));

    QCOMPARE(InstallerBackend::detectDistroId(archOs), QStringLiteral("arch"));
    QCOMPARE(InstallerBackend::detectDistroId(manjaroOs), QStringLiteral("arch"));
    QCOMPARE(InstallerBackend::detectDistroId(eosOs), QStringLiteral("arch"));
    QCOMPARE(InstallerBackend::detectDistroId(garudaOs), QStringLiteral("arch"));
    QCOMPARE(InstallerBackend::detectDistroPretty(archOs, QStringLiteral("arch")), QStringLiteral("CachyOS Linux"));
    QCOMPARE(InstallerBackend::packageManagerForDistro(QStringLiteral("arch")), QStringLiteral("pacman"));
    QCOMPARE(InstallerBackend::detectDistroId(fedoraOs), QStringLiteral("fedora"));
    QCOMPARE(InstallerBackend::packageManagerForDistro(QStringLiteral("fedora")), QStringLiteral("dnf"));
    QCOMPARE(InstallerBackend::detectDistroId(ubuntuOs), QStringLiteral("debian"));
    QCOMPARE(InstallerBackend::packageManagerForDistro(QStringLiteral("debian")), QStringLiteral("apt"));

    QCOMPARE(InstallerBackend::recommendedModeFor(QStringLiteral("arch"), QStringLiteral("hyprland"), true), QStringLiteral("standalone"));
    QCOMPARE(InstallerBackend::recommendedModeFor(QStringLiteral("arch"), QStringLiteral("tty"), false), QStringLiteral("standalone"));
    QCOMPARE(InstallerBackend::recommendedModeFor(QStringLiteral("arch"), QStringLiteral("kde"), false), QStringLiteral("standalone"));
    QCOMPARE(InstallerBackend::recommendedModeFor(QStringLiteral("fedora"), QStringLiteral("gnome"), false), QStringLiteral("standalone"));
    QCOMPARE(InstallerBackend::recommendedModeFor(QStringLiteral("debian"), QStringLiteral("gnome"), false), QStringLiteral("standalone"));
    QCOMPARE(InstallerBackend::recommendedModeFor(QStringLiteral("opensuse"), QStringLiteral("kde"), false), QStringLiteral("standalone"));

    QStringList archStandalone = InstallerBackend::requiredPackagesFor(QStringLiteral("arch"), QStringLiteral("standalone"));
    QVERIFY(archStandalone.contains(QStringLiteral("quickshell")));
    QVERIFY(archStandalone.contains(QStringLiteral("qt6-imageformats")));
    QVERIFY(archStandalone.contains(QStringLiteral("swaybg")));
    QVERIFY(archStandalone.contains(QStringLiteral("ghostty")));
    QVERIFY(archStandalone.contains(QStringLiteral("greetd")));
    QVERIFY(archStandalone.contains(QStringLiteral("hypridle")));
    QVERIFY(archStandalone.contains(QStringLiteral("mako")));
    QVERIFY(archStandalone.contains(QStringLiteral("pipewire")));
    QVERIFY(archStandalone.contains(QStringLiteral("papirus-icon-theme")));
    QStringList archAppsOnly = InstallerBackend::requiredPackagesFor(QStringLiteral("arch"), QStringLiteral("apps-only"));
    QVERIFY(!archAppsOnly.contains(QStringLiteral("hyprland")));

    QStringList fedoraPkgs = InstallerBackend::requiredPackagesFor(QStringLiteral("fedora"), QStringLiteral("standalone"));
    QVERIFY(fedoraPkgs.contains(QStringLiteral("qt6-qtbase-devel")));
    QVERIFY(fedoraPkgs.contains(QStringLiteral("ninja-build")));
    QVERIFY(fedoraPkgs.contains(QStringLiteral("hyprland")));
    QVERIFY(fedoraPkgs.contains(QStringLiteral("quickshell")));
    QVERIFY(fedoraPkgs.contains(QStringLiteral("dnf-plugins-core")));
    QStringList debianPkgs = InstallerBackend::requiredPackagesFor(QStringLiteral("debian"), QStringLiteral("standalone"));
    QVERIFY(debianPkgs.contains(QStringLiteral("qt6-base-dev")));
    QVERIFY(debianPkgs.contains(QStringLiteral("qml6-module-qtquick-controls")));
    QVERIFY(debianPkgs.contains(QStringLiteral("hyprland")));
    QVERIFY(debianPkgs.contains(QStringLiteral("quickshell")));
    QStringList susePkgs = InstallerBackend::requiredPackagesFor(QStringLiteral("opensuse"), QStringLiteral("standalone"));
    QVERIFY(susePkgs.contains(QStringLiteral("qt6-base-devel")));
    QVERIFY(susePkgs.contains(QStringLiteral("hyprland")));
    QVERIFY(susePkgs.contains(QStringLiteral("quickshell")));

    // Non-Arch distros default to full standalone desktop and query rpm/dpkg
    InstallerBackend::Dependencies fedDeps;
    fedDeps.osReleasePath = fedoraOs;
    fedDeps.homeDir = tmp.filePath(QStringLiteral("fed-home"));
    fedDeps.xdgConfigHome = fedDeps.homeDir + QStringLiteral("/.config");
    fedDeps.xdgDataHome = fedDeps.homeDir + QStringLiteral("/.local/share");
    fedDeps.findExecutable = [](const QString &name) {
        return (name == QLatin1String("rpm") || name == QLatin1String("hyprctl"))
            ? QStringLiteral("/usr/bin/") + name
            : QString();
    };
    fedDeps.runSync = [](const QString &prog, const QStringList &args) {
        InstallerBackend::CommandResult r;
        r.exitCode = (prog == QLatin1String("rpm") && args.contains(QStringLiteral("qt6-qtbase-devel"))) ? 1 : 0;
        return r;
    };
    InstallerBackend fedBackend(fedDeps, nullptr);
    QCOMPARE(fedBackend.selectedMode(), QStringLiteral("standalone"));
    QVERIFY(fedBackend.missingPackages().contains(QStringLiteral("qt6-qtbase-devel")));
    fedBackend.setSelectedMode(QStringLiteral("apps-only"));
    QCOMPARE(fedBackend.selectedMode(), QStringLiteral("apps-only"));

    InstallerBackend::Dependencies debDeps;
    debDeps.osReleasePath = ubuntuOs;
    debDeps.homeDir = tmp.filePath(QStringLiteral("deb-home"));
    debDeps.xdgConfigHome = debDeps.homeDir + QStringLiteral("/.config");
    debDeps.xdgDataHome = debDeps.homeDir + QStringLiteral("/.local/share");
    debDeps.findExecutable = [](const QString &name) {
        return name == QLatin1String("dpkg") ? QStringLiteral("/usr/bin/dpkg") : QString();
    };
    debDeps.runSync = [](const QString &prog, const QStringList &args) {
        InstallerBackend::CommandResult r;
        r.exitCode = (prog == QLatin1String("dpkg") && args.contains(QStringLiteral("qt6-base-dev"))) ? 1 : 0;
        return r;
    };
    InstallerBackend debBackend(debDeps, nullptr);
    QCOMPARE(debBackend.packageManager(), QStringLiteral("apt"));
    QVERIFY(debBackend.missingPackages().contains(QStringLiteral("qt6-base-dev")));

    // Batch package probe parsing across pacman, rpm (dnf/zypper), and dpkg-query (apt)
    const QStringList req{QStringLiteral("hyprland"), QStringLiteral("quickshell"), QStringLiteral("jq")};
    QCOMPARE(
        InstallerBackend::computeMissingFromBatchOutput(QStringLiteral("pacman"), req, QStringLiteral("hyprland\njq\n")),
        QStringList{QStringLiteral("quickshell")});
    QCOMPARE(
        InstallerBackend::computeMissingFromBatchOutput(QStringLiteral("dnf"), req, QStringLiteral("quickshell\njq\n")),
        QStringList{QStringLiteral("hyprland")});
    QCOMPARE(
        InstallerBackend::computeMissingFromBatchOutput(
            QStringLiteral("apt"),
            req,
            QStringLiteral("install ok installed\thyprland\nunknown ok not-installed\tquickshell\ndeinstall ok config-files\tjq\n")),
        (QStringList{QStringLiteral("quickshell"), QStringLiteral("jq")}));
}

void OproInstallerTests::commandBuildersReflectOptions() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString archOs = tmp.filePath(QStringLiteral("os-release"));
    QVERIFY(writeFile(archOs, QStringLiteral("ID=arch\nPRETTY_NAME=\"Arch Linux\"\n")));

    InstallerBackend::Dependencies deps;
    deps.osReleasePath = archOs;
    deps.homeDir = tmp.filePath(QStringLiteral("home"));
    deps.xdgConfigHome = deps.homeDir + QStringLiteral("/.config");
    deps.xdgDataHome = deps.homeDir + QStringLiteral("/.local/share");
    deps.repoDir = QStringLiteral("/tmp/opro-repo");
    deps.xdgDesktopEnv = QStringLiteral("Hyprland");
    deps.findExecutable = [](const QString &name) {
        if (name == QLatin1String("pacman") || name == QLatin1String("hyprctl"))
            return QStringLiteral("/usr/bin/") + name;
        return QString();
    };
    deps.runSync = [](const QString &, const QStringList &args) {
        InstallerBackend::CommandResult r;
        r.exitCode = args.contains(QStringLiteral("quickshell")) ? 1 : 0;
        return r;
    };

    InstallerBackend backend(deps, nullptr);
    QCOMPARE(backend.selectedMode(), QStringLiteral("standalone"));
    QVERIFY(backend.missingPackages().contains(QStringLiteral("quickshell")));

    backend.setSelectedPreset(QStringLiteral("macos"));
    backend.setSelectedTheme(QStringLiteral("opro-aurora"));
    backend.setSelectedLanguage(QStringLiteral("fr"));
    backend.setBuildApps(false);
    backend.setInstallDeps(true);
    const QStringList cmd = backend.buildInstallCommand();
    QVERIFY(!cmd.contains(QStringLiteral("--mode")));
    QVERIFY(cmd.contains(QStringLiteral("--preset")) && cmd.contains(QStringLiteral("macos")));
    QVERIFY(cmd.contains(QStringLiteral("--theme")) && cmd.contains(QStringLiteral("opro-aurora")));
    QVERIFY(cmd.contains(QStringLiteral("--language")) && cmd.contains(QStringLiteral("fr")));
    QVERIFY(cmd.contains(QStringLiteral("--install-deps")));
    QVERIFY(cmd.contains(QStringLiteral("--no-build")));
    QVERIFY(cmd.contains(QStringLiteral("--yes")));
    QCOMPARE(backend.selectedLanguage(), QStringLiteral("fr"));
    QCOMPARE(backend.appliedLanguage(), QStringLiteral("fr"));
    QVERIFY(writeFile(deps.xdgConfigHome + QStringLiteral("/opro/opro-preset"), QStringLiteral("windows\n")));
    backend.probeSystem();
    QCOMPARE(backend.appliedPreset(), QStringLiteral("windows"));

    backend.setSelectedMode(QStringLiteral("apps-only"));
    QVERIFY(!backend.buildInstallCommand().contains(QStringLiteral("--preset")));

    backend.setRestoreBackupOnUninstall(true);
    QVERIFY(backend.buildUninstallCommand().contains(QStringLiteral("--restore-backup")));
    backend.setRestoreBackupOnUninstall(false);
    QVERIFY(!backend.buildUninstallCommand().contains(QStringLiteral("--restore-backup")));
}

void OproInstallerTests::streamingInstallParsesProgressAndCompletes() {
    QString label;
    QVERIFY(qAbs(InstallerBackend::parseInstallProgressLine(QStringLiteral("[3/6] Installing shell plugins..."), &label) - 0.5) < 0.01);
    QCOMPARE(label, QStringLiteral("Installing shell plugins..."));

    double evProg = -1.0;
    QString evPhase, evLabel;
    QVERIFY(InstallerBackend::parseProgressEventLine(QStringLiteral("@@OPRO_PROGRESS 72 apps Installing opro-settings (1/9)..."), &evProg, &evPhase, &evLabel));
    QVERIFY(qAbs(evProg - 0.72) < 0.01);
    QCOMPARE(evPhase, QStringLiteral("apps"));
    QCOMPARE(evLabel, QStringLiteral("Installing opro-settings (1/9)..."));

    InstallerBackend::Dependencies deps;
    deps.autoProbe = false;
    deps.repoDir = QStringLiteral("/tmp/opro");
    deps.runStreaming = [](const QString &, const QStringList &,
                           std::function<void(const QString &)> onLine,
                           std::function<void(int)> onDone) {
        onLine(QStringLiteral("@@OPRO_PROGRESS 15 backup Backing up existing user configs..."));
        onLine(QStringLiteral("[1/6] Backing up existing user configs..."));
        onLine(QStringLiteral("[3/6] Installing shell plugins..."));
        onLine(QStringLiteral("@@OPRO_PROGRESS 78 apps Building opro-settings (1/9)..."));
        onLine(QStringLiteral("[6/6] Applying preset 'hybrid'..."));
        onDone(0);
    };

    InstallerBackend backend(deps, nullptr);
    int clearedCount = 0;
    QStringList streamedLines;
    QObject::connect(&backend, &InstallerBackend::logCleared, &backend, [&] { ++clearedCount; });
    QObject::connect(&backend, &InstallerBackend::logLineAppended, &backend, [&](const QString &l) { streamedLines << l; });

    backend.startInstall();
    QVERIFY(!backend.busy());
    QVERIFY(backend.operationFinished());
    QVERIFY(backend.operationSuccess());
    QCOMPARE(backend.step(), 3);
    QCOMPARE(backend.progress(), 1.0);
    QVERIFY(backend.liveLogText().contains(QStringLiteral("Installing shell plugins...")));
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("@@OPRO_PROGRESS")));
    QVERIFY(clearedCount >= 1);
    QVERIFY(streamedLines.contains(QStringLiteral("[3/6] Installing shell plugins...")));
    QVERIFY(!backend.progressPhases().isEmpty());
    QCOMPARE(backend.progressPhases().last().toMap().value(QStringLiteral("state")).toString(), QStringLiteral("done"));

    // Standalone install from non-Hyprland session (e.g. XFCE/GNOME) requests reboot
    InstallerBackend::Dependencies xfceDeps = deps;
    xfceDeps.autoProbe = true;
    xfceDeps.xdgDesktopEnv = QStringLiteral("XFCE");
    InstallerBackend xfceBackend(xfceDeps, nullptr);
    xfceBackend.setSelectedMode(QStringLiteral("standalone"));
    xfceBackend.startInstall();
    QVERIFY(xfceBackend.operationSuccess());
    QVERIFY(xfceBackend.rebootRequired());

    // Standalone install already inside Hyprland does not require reboot
    InstallerBackend::Dependencies hyprDeps = deps;
    hyprDeps.autoProbe = true;
    hyprDeps.xdgDesktopEnv = QStringLiteral("Hyprland");
    InstallerBackend hyprBackend(hyprDeps, nullptr);
    hyprBackend.setSelectedMode(QStringLiteral("standalone"));
    hyprBackend.startInstall();
    QVERIFY(hyprBackend.operationSuccess());
    QVERIFY(!hyprBackend.rebootRequired());
}

void OproInstallerTests::englishCatalogListsEveryString() {
    const QJsonObject en = loadCatalog(QStringLiteral(":/i18n/en.json"));
    QVERIFY(!en.isEmpty());

    QSet<QString> used;
    static const QRegularExpression re(QStringLiteral("\\b(?:qsTr|tr)\\(\\s*\"((?:\\\\.|[^\"\\\\])*)\""));
    const QStringList files{
        QStringLiteral(SOURCE_DIR "/src/Main.qml"),
        QStringLiteral(SOURCE_DIR "/src/installerbackend.cpp")
    };
    for (const QString &path : files) {
        QFile f(path);
        QVERIFY2(f.open(QIODevice::ReadOnly | QIODevice::Text), qPrintable(path));
        const QString src = QString::fromUtf8(f.readAll());
        auto it = re.globalMatch(src);
        while (it.hasNext())
            used.insert(it.next().captured(1));
    }

    QStringList missing;
    for (const QString &k : std::as_const(used)) {
        if (!en.contains(k))
            missing << k;
    }
    QStringList unused;
    for (auto it = en.begin(); it != en.end(); ++it) {
        if (!used.contains(it.key()))
            unused << it.key();
    }
    QVERIFY2(missing.isEmpty(), qPrintable(QStringLiteral("Missing en.json keys: ") + missing.join(QStringLiteral(" | "))));
    QVERIFY2(unused.isEmpty(), qPrintable(QStringLiteral("Unused en.json keys: ") + unused.join(QStringLiteral(" | "))));
}

void OproInstallerTests::catalogsMatchTheEnglishOne() {
    const QJsonObject en = loadCatalog(QStringLiteral(":/i18n/en.json"));
    const QStringList enKeyList = en.keys();
    const QSet<QString> enKeys(enKeyList.begin(), enKeyList.end());

    for (const QString &code : {QStringLiteral("da"), QStringLiteral("fr"), QStringLiteral("es"), QStringLiteral("ar")}) {
        const QJsonObject cat = loadCatalog(QStringLiteral(":/i18n/%1.json").arg(code));
        QVERIFY2(!cat.isEmpty(), qPrintable(code + QStringLiteral(" catalog empty")));
        const QStringList catKeyList = cat.keys();
        const QSet<QString> catKeys(catKeyList.begin(), catKeyList.end());
        QCOMPARE(catKeys, enKeys);
        for (const QString &k : enKeys) {
            const QString ev = en.value(k).toString();
            const QString cv = cat.value(k).toString();
            QVERIFY2(!cv.isEmpty(), qPrintable(code + QStringLiteral(" empty translation for: ") + k));
            QCOMPARE(placeholdersIn(cv), placeholdersIn(ev));
        }
    }
}

void OproInstallerTests::windowLoadsAndNavigatesAllStepsWithoutWarnings() {
    QQuickStyle::setStyle(QStringLiteral("Material"));
    Translator translator;
    Theme theme;
    InstallerBackend::Dependencies deps;
    deps.autoProbe = false;
    InstallerBackend backend(deps, nullptr);
    backend.loadDemoData();

    QStringList warnings;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    connect(&engine, &QQmlEngine::warnings, &engine, [&](const QList<QQmlError> &errs) {
        for (const QQmlError &e : errs)
            warnings << e.toString();
    });
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    QVERIFY(!engine.rootObjects().isEmpty());
    QObject *root = engine.rootObjects().constFirst();
    QTest::qWait(50);

    QVERIFY(triggerShortcut(root, QStringLiteral("Ctrl+2")));
    QCOMPARE(backend.step(), 1);
    QVERIFY(triggerShortcut(root, QStringLiteral("Ctrl+3")));
    QCOMPARE(backend.step(), 2);
    QVERIFY(triggerShortcut(root, QStringLiteral("Ctrl+4")));
    QCOMPARE(backend.step(), 3);
    QVERIFY(triggerShortcut(root, QStringLiteral("Ctrl+1")));
    QCOMPARE(backend.step(), 0);
    QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join(QLatin1Char('\n'))));
}

void OproInstallerTests::systemUpdateParsesAuthAndRebootEvents() {
    InstallerBackend::Dependencies deps;
    deps.autoProbe = false;
    deps.homeDir = QStringLiteral("/nonexistent-opro-test-home");
    deps.findExecutable = [](const QString &name) {
        return name == QLatin1String("opro-shell") ? QStringLiteral("/mock/opro-shell") : QString();
    };
    QString detachedProgram;
    QStringList detachedArgs;
    deps.startDetached = [&](const QString &prog, const QStringList &args) {
        detachedProgram = prog;
        detachedArgs = args;
        return true;
    };
    bool sawAuthPrompt = false;
    bool sawAuthRetry = false;
    deps.runStreaming = [&](const QString &, const QStringList &args,
                            std::function<void(const QString &)> onLine,
                            std::function<void(int)> onDone) {
        QVERIFY(args.contains(QStringLiteral("--gui-stream")));
        onLine(QStringLiteral("@@OPRO_AUTH_PROMPT Administrator password required"));
        sawAuthPrompt = true;
        onLine(QStringLiteral("@@OPRO_AUTH_RETRY Incorrect password. Please try again."));
        sawAuthRetry = true;
        onLine(QStringLiteral("@@OPRO_PROGRESS 45 system Downloading & upgrading packages..."));
        onLine(QStringLiteral("@@OPRO_SHELL_RESTART_NEEDED"));
        onLine(QStringLiteral("@@OPRO_REBOOT_REQUIRED"));
        onDone(0);
    };

    InstallerBackend backend(deps, nullptr);
    backend.startSystemUpdate();
    QVERIFY(sawAuthPrompt);
    QVERIFY(sawAuthRetry);
    QVERIFY(backend.systemUpdateMode());
    QVERIFY(backend.rebootRequired());
    QVERIFY(!backend.authPromptVisible());
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("@@OPRO_AUTH_")));
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("@@OPRO_SHELL_RESTART_NEEDED")));
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("@@OPRO_REBOOT_REQUIRED")));
    QCOMPARE(detachedProgram, QStringLiteral("/mock/opro-shell"));
    QCOMPARE(detachedArgs, (QStringList{QStringLiteral("restart"), QStringLiteral("--detached")}));
    QCOMPARE(backend.lastAction(), QStringLiteral("system-update"));
    QVERIFY(backend.operationSuccess());
    QCOMPARE(backend.step(), 3);
}

void OproInstallerTests::aiInstallParsesProgressAndAuthEvents() {
    InstallerBackend::Dependencies deps;
    deps.autoProbe = false;
    QString capturedProgram;
    QStringList capturedArgs;
    bool sawAuthPrompt = false;
    deps.runStreaming = [&](const QString &prog, const QStringList &args,
                            std::function<void(const QString &)> onLine,
                            std::function<void(int)> onDone) {
        capturedProgram = prog;
        capturedArgs = args;
        onLine(QStringLiteral("@@OPRO_PROGRESS 10 prepare Preparing Claude Code installation..."));
        onLine(QStringLiteral("@@OPRO_AUTH_PROMPT Administrator password required to install Claude Code"));
        sawAuthPrompt = true;
        onLine(QStringLiteral("@@OPRO_PROGRESS 45 install Installing Claude Code..."));
        onLine(QStringLiteral("@@OPRO_PROGRESS 100 done Claude Code installed successfully"));
        onDone(0);
    };

    InstallerBackend backend(deps, nullptr);
    backend.enterAiInstallFlow(QStringLiteral("claude"));
    QVERIFY(backend.aiInstallMode());
    QCOMPARE(backend.aiProviderId(), QStringLiteral("claude"));
    QCOMPARE(backend.aiProviderName(), QStringLiteral("Claude Code"));

    backend.startAiInstall();
    QVERIFY(capturedProgram.contains(QStringLiteral("opro-ai-quota")));
    QCOMPARE(capturedArgs, (QStringList{QStringLiteral("--install-stream"), QStringLiteral("claude")}));
    QVERIFY(sawAuthPrompt);
    QVERIFY(!backend.authPromptVisible());
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("@@OPRO_PROGRESS")));
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("@@OPRO_AUTH_")));
    QCOMPARE(backend.lastAction(), QStringLiteral("ai-install"));
    QVERIFY(backend.operationSuccess());
    QCOMPARE(backend.step(), 3);
}

void OproInstallerTests::onlineUpdateDispatchesAndCompletes() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    QString capturedProgram;
    QStringList capturedArgs;

    auto deps = InstallerBackend::defaultDependencies();
    deps.homeDir = tmp.path();
    deps.xdgConfigHome = tmp.filePath(QStringLiteral(".config"));
    deps.xdgDataHome = tmp.filePath(QStringLiteral(".local/share"));
    deps.autoProbe = false;
    deps.runStreaming = [&](const QString &prog, const QStringList &args,
                            std::function<void(const QString &)> onLine,
                            std::function<void(int)> onDone) {
        capturedProgram = prog;
        capturedArgs = args;
        onLine(QStringLiteral("[1/4] Downloading Opro v2.1.5..."));
        onLine(QStringLiteral("[4/4] Refreshing Opro shell..."));
        onDone(0);
    };

    InstallerBackend backend(deps, nullptr);
    backend.startOnlineUpdate();
    QVERIFY(capturedProgram.endsWith(QStringLiteral("opro")));
    QCOMPARE(capturedArgs, (QStringList{QStringLiteral("update"), QStringLiteral("--from-release"), QStringLiteral("--yes")}));
    QVERIFY(backend.operationFinished());
    QVERIFY(backend.operationSuccess());
    QCOMPARE(backend.lastAction(), QStringLiteral("update"));
    QCOMPARE(backend.step(), 3);
}

void OproInstallerTests::smartUpdateAndFreshVsInstalledFlows() {
    QVERIFY(InstallerBackend::isVersionNewer(QStringLiteral("2.1.8"), QStringLiteral("2.1.7")));
    QVERIFY(!InstallerBackend::isVersionNewer(QStringLiteral("2.1.7"), QStringLiteral("2.1.7")));
    QVERIFY(!InstallerBackend::isVersionNewer(QStringLiteral("2.0.0"), QStringLiteral("2.1.7")));

    // Fresh install demo must NOT be in update flow
    InstallerBackend::Dependencies freshDeps;
    freshDeps.autoProbe = false;
    InstallerBackend fresh(freshDeps, nullptr);
    fresh.loadDemoData();
    QVERIFY(!fresh.installed());
    QVERIFY(!fresh.isUpdateFlow());
    QVERIFY(!fresh.hasUpdateAvailable());
    fresh.nextStep();
    QCOMPARE(fresh.step(), 1);

    // Installed update demo MUST skip step 1 (Layout & Theme)
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString fakeInstall = tmp.filePath(QStringLiteral("install.sh"));
    QVERIFY(writeFile(fakeInstall, QStringLiteral("#!/bin/sh\nexit 0\n")));

    QString capturedProg;
    QStringList capturedArgs;
    InstallerBackend::Dependencies updDeps;
    updDeps.autoProbe = false;
    updDeps.repoDir = tmp.path();
    updDeps.homeDir = tmp.filePath(QStringLiteral("home"));
    updDeps.xdgConfigHome = updDeps.homeDir + QStringLiteral("/.config");
    updDeps.xdgDataHome = updDeps.homeDir + QStringLiteral("/.local/share");
    updDeps.runStreaming = [&](const QString &prog, const QStringList &args,
                               std::function<void(const QString &)> onLine,
                               std::function<void(int)> onDone) {
        capturedProg = prog;
        capturedArgs = args;
        onLine(QStringLiteral("@@OPRO_PROGRESS 50 shell Installing shell plugins..."));
        onDone(0);
    };

    InstallerBackend upd(updDeps, nullptr);
    upd.loadDemoUpdateData();
    upd.setRepoDir(tmp.path());
    QVERIFY(upd.installed());
    QVERIFY(upd.isUpdateFlow());
    QVERIFY(upd.hasUpdateAvailable());
    QCOMPARE(upd.updateTargetVersion(), upd.suiteVersion());
    upd.nextStep();
    QCOMPARE(upd.step(), 2);
    upd.prevStep();
    QCOMPARE(upd.step(), 0);

    // Local update omits --preset and --theme so user choices are preserved
    upd.startSmartUpdate();
    QCOMPARE(capturedProg, QStringLiteral("bash"));
    QVERIFY(capturedArgs.contains(fakeInstall));
    QVERIFY(!capturedArgs.contains(QStringLiteral("--preset")));
    QVERIFY(!capturedArgs.contains(QStringLiteral("--theme")));
    QVERIFY(capturedArgs.contains(QStringLiteral("--yes")));
    QCOMPARE(upd.lastAction(), QStringLiteral("update"));
    QVERIFY(upd.operationSuccess());
    QCOMPARE(upd.step(), 3);

    // Verify update QML loads cleanly with zero warnings
    QQuickStyle::setStyle(QStringLiteral("Material"));
    Translator translator;
    Theme theme;
    QStringList warnings;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    connect(&engine, &QQmlEngine::warnings, &engine, [&](const QList<QQmlError> &errs) {
        for (const QQmlError &e : errs)
            warnings << e.toString();
    });
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &upd);
    upd.setStep(0);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    QVERIFY(!engine.rootObjects().isEmpty());
    QTest::qWait(40);
    QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join(QLatin1Char('\n'))));
}

void OproInstallerTests::onboardingCardsSupportKeyboardAndAccessibility() {
    InstallerBackend::Dependencies deps;
    deps.autoProbe = false;
    InstallerBackend backend(deps, nullptr);
    backend.loadDemoData();

    QQuickStyle::setStyle(QStringLiteral("Material"));
    Translator translator;
    Theme theme;
    QStringList warnings;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    connect(&engine, &QQmlEngine::warnings, &engine, [&](const QList<QQmlError> &errs) {
        for (const QQmlError &e : errs)
            warnings << e.toString();
    });
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    QVERIFY(!engine.rootObjects().isEmpty());

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    QVERIFY(window);
    QVERIFY(QTest::qWaitForWindowExposed(window));
    window->requestActivate();
    QVERIFY(QTest::qWaitForWindowActive(window));

    // Step 0 language chip responds to keyboard Space and exposes an accessible name.
    auto *langChip = findItem(window->contentItem(), QStringLiteral("installerLangChip_fr"));
    QVERIFY(langChip);
    QVERIFY(langChip->property("activeFocusOnTab").toBool());
    if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(langChip)) {
        QVERIFY(!iface->text(QAccessible::Name).isEmpty());
        QVERIFY(iface->state().checkable);
    }
    langChip->forceActiveFocus();
    QTRY_VERIFY(langChip->hasActiveFocus());
    QTest::keyClick(window, Qt::Key_Space);
    QTRY_COMPARE(backend.selectedLanguage(), QStringLiteral("fr"));

    // Left rail step item responds to keyboard Return and exposes an accessible name.
    auto *stepItem = findItem(window->contentItem(), QStringLiteral("installerStepItem_1"));
    QVERIFY(stepItem);
    QVERIFY(stepItem->property("activeFocusOnTab").toBool());
    if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(stepItem)) {
        QVERIFY(!iface->text(QAccessible::Name).isEmpty());
        QVERIFY(iface->state().selectable);
    }
    stepItem->forceActiveFocus();
    QTRY_VERIFY(stepItem->hasActiveFocus());
    QTest::keyClick(window, Qt::Key_Return);
    QTRY_COMPARE(backend.step(), 1);

    // Step 1 preset and theme cards respond to keyboard Space/Return.
    auto *presetCard = findItem(window->contentItem(), QStringLiteral("installerPresetCard_macos"));
    QVERIFY(presetCard);
    QVERIFY(presetCard->property("activeFocusOnTab").toBool());
    if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(presetCard)) {
        QVERIFY(!iface->text(QAccessible::Name).isEmpty());
        QVERIFY(iface->state().checkable);
    }
    presetCard->forceActiveFocus();
    QTRY_VERIFY(presetCard->hasActiveFocus());
    QTest::keyClick(window, Qt::Key_Space);
    QTRY_COMPARE(backend.selectedPreset(), QStringLiteral("macos"));

    auto *themeCard = findItem(window->contentItem(), QStringLiteral("installerThemeCard_opro-aurora"));
    QVERIFY(themeCard);
    QVERIFY(themeCard->property("activeFocusOnTab").toBool());
    if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(themeCard)) {
        QVERIFY(!iface->text(QAccessible::Name).isEmpty());
        QVERIFY(iface->state().checkable);
    }
    themeCard->forceActiveFocus();
    QTRY_VERIFY(themeCard->hasActiveFocus());
    QTest::keyClick(window, Qt::Key_Return);
    QTRY_COMPARE(backend.selectedTheme(), QStringLiteral("opro-aurora"));

    // Alt+Left / Alt+Right respect step and flow bounds (fresh LTR flow).
    backend.setSelectedLanguage(QStringLiteral("en"));
    backend.setStep(0);
    QTRY_COMPARE(backend.step(), 0);
    QVERIFY(!triggerShortcut(window, QStringLiteral("Alt+Left")));
    QVERIFY(triggerShortcut(window, QStringLiteral("Alt+Right")));
    QCOMPARE(backend.step(), 1);
    QVERIFY(triggerShortcut(window, QStringLiteral("Alt+Right")));
    QCOMPARE(backend.step(), 2);
    QVERIFY(!triggerShortcut(window, QStringLiteral("Alt+Right")));
    backend.setStep(3);
    QVERIFY(!triggerShortcut(window, QStringLiteral("Alt+Left")));
    QCOMPARE(backend.step(), 3);
    backend.enterAiInstallFlow(QStringLiteral("codex"));
    QCOMPARE(backend.step(), 2);
    QVERIFY(!triggerShortcut(window, QStringLiteral("Alt+Left")));
    QCOMPARE(backend.step(), 2);

    QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join(QLatin1Char('\n'))));
}


QTEST_MAIN(OproInstallerTests)
#include "opro_installer_tests.moc"
