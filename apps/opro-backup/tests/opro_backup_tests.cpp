#include <QAccessible>
#include <QAccessibleInterface>
#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeySequence>
#include <QLocalServer>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlError>
#include <QQuickStyle>
#include <QRegularExpression>
#include <QSet>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "backupbackend.h"
#include "portalfilepicker.h"
#include "theme.h"
#include "translator.h"

namespace {
class TestFilePicker : public FilePicker {
public:
    QString nextPath;
    QString nextError;
    explicit TestFilePicker(QObject *parent = nullptr) : FilePicker(parent) {}
    void openFile(const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
    void openDirectory(const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
    void saveFile(const QString &, const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
};

QObject *findChildByName(QObject *obj, const QString &name) {
    if (!obj)
        return nullptr;
    if (obj->objectName() == name)
        return obj;
    for (QObject *child : obj->children()) {
        if (QObject *hit = findChildByName(child, name))
            return hit;
    }
    return nullptr;
}
bool writeTextFile(const QString &path, const QString &content, QFile::Permissions perms = {}) {
    const QFileInfo fi(path);
    if (!fi.dir().mkpath(QStringLiteral(".")))
        return false;
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    f.write(content.toUtf8());
    f.close();
    if (perms != QFile::Permissions{})
        f.setPermissions(perms);
    return true;
}

QJsonObject loadJsonObject(const QString &resourcePath) {
    QFile f(resourcePath);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

bool triggerShortcut(QObject *root, const QString &seqText) {
    const QKeySequence target(seqText);
    const QList<QObject *> children = root->findChildren<QObject *>();
    for (QObject *obj : children) {
        if (qstrcmp(obj->metaObject()->className(), "QQuickShortcut") != 0)
            continue;
        if (!obj->property("enabled").toBool())
            continue;
        if (QKeySequence(obj->property("sequence").toString()) == target)
            return QMetaObject::invokeMethod(obj, "activated");
    }
    return false;
}

QStringList placeholdersIn(const QString &text) {
    QStringList list;
    static const QRegularExpression re(QStringLiteral("%(?:Ln|\\d+)"));
    auto it = re.globalMatch(text);
    while (it.hasNext())
        list.append(it.next().captured(0));
    list.sort();
    return list;
}
} // namespace

class OproBackupTests : public QObject {
    Q_OBJECT

private slots:
    void validatorsAndParsers();
    void configBackupCreateInspectRestoreAndPrune();
    void snapperActionsScheduleAndRsyncJobs();
    void themeAndTranslatorSmoke();
    void englishCatalogListsEveryString();
    void catalogsMatchTheEnglishOne();
    void windowLoadsNavigatesAllTabsAndDialogsWithoutWarnings();
};

void OproBackupTests::validatorsAndParsers() {
    QVERIFY(BackupBackend::isValidSnapperConfig(QStringLiteral("root")));
    QVERIFY(BackupBackend::isValidSnapperConfig(QStringLiteral("home_btrfs")));
    QVERIFY(!BackupBackend::isValidSnapperConfig(QString()));
    QVERIFY(!BackupBackend::isValidSnapperConfig(QStringLiteral("root;rm")));

    QVERIFY(!BackupBackend::isValidSnapshotNumber(0));
    QVERIFY(!BackupBackend::isValidSnapshotNumber(-2));
    QVERIFY(BackupBackend::isValidSnapshotNumber(42));

    QCOMPARE(BackupBackend::sanitizeBackupLabel(QStringLiteral("  Before Upgrade!! ")), QStringLiteral("before-upgrade"));
    QCOMPARE(BackupBackend::sanitizeBackupLabel(QStringLiteral("   ")), QStringLiteral("manual"));

    QVERIFY(BackupBackend::isSafeArchiveEntry(QStringLiteral("manifest.json")));
    QVERIFY(!BackupBackend::isSafeArchiveEntry(QStringLiteral("./other/shell.json")));
    QVERIFY(BackupBackend::isSafeArchiveEntry(QStringLiteral("hypr/opro.lua")));
    QVERIFY(BackupBackend::isSafeArchiveEntry(QStringLiteral("terminals/foot/foot.ini")));
    QVERIFY(BackupBackend::isSafeArchiveEntry(QStringLiteral("home/.bashrc")));
    QVERIFY(!BackupBackend::isSafeArchiveEntry(QStringLiteral("../etc/passwd")));
    QVERIFY(!BackupBackend::isSafeArchiveEntry(QStringLiteral("/etc/shadow")));
    QVERIFY(!BackupBackend::isSafeArchiveEntry(QStringLiteral("unknown/file")));

    QVERIFY(BackupBackend::isValidSyncPair(QStringLiteral("/home/user/Work"), QStringLiteral("/mnt/backup/Work")));
    QVERIFY(!BackupBackend::isValidSyncPair(QStringLiteral("/home/user/Work"), QStringLiteral("/home/user/Work")));
    QVERIFY(!BackupBackend::isValidSyncPair(QStringLiteral("/home/user/Work"), QStringLiteral("/home/user/Work/sub")));
    QVERIFY(!BackupBackend::isValidSyncPair(QStringLiteral("relative"), QStringLiteral("/tmp/dst")));

    const QVariantMap cfg = BackupBackend::parseSnapperConfigFile(
        QStringLiteral("# comment\nSUBVOLUME=\"/\"\nFSTYPE=\"btrfs\"\nNUMBER_LIMIT=\"8\"\nTIMELINE_CREATE=\"yes\"\n"),
        QStringLiteral("root"));
    QCOMPARE(cfg.value(QStringLiteral("name")).toString(), QStringLiteral("root"));
    QCOMPARE(cfg.value(QStringLiteral("numberLimit")).toInt(), 8);
    QVERIFY(cfg.value(QStringLiteral("timelineCreate")).toBool());

    QCOMPARE(BackupBackend::parseBootedSnapshotFromCmdline(
                 QStringLiteral("root=UUID=123 rootflags=subvol=@/.snapshots/17/snapshot rw")),
             17);
    QCOMPARE(BackupBackend::parseBootedSnapshotFromCmdline(QStringLiteral("root=UUID=123 rootflags=subvol=@ rw")), 0);

    QCOMPARE(PortalFilePicker::decodeFileUri(QStringLiteral("file:///tmp/my%20folder")), QStringLiteral("/tmp/my folder"));
    QVERIFY(PortalFilePicker::decodeFileUri(QStringLiteral("https://example.com")).isEmpty());
    QCOMPARE(PortalFilePicker::encodePortalPath(QStringLiteral("/tmp/work")), QByteArray("/tmp/work\0", 10));
    QCOMPARE(PortalFilePicker::sanitizeRequestToken(QStringLiteral("bad:tok-1")), QStringLiteral("bad_tok_1"));

    const QByteArray snapJson = QByteArrayLiteral(
        "{\"root\":["
        "{\"number\":0,\"type\":\"single\",\"date\":\"\",\"user\":\"root\",\"description\":\"current\"},"
        "{\"number\":10,\"type\":\"single\",\"date\":\"2026-12-25 10:00:00\",\"user\":\"root\",\"cleanup\":\"number\",\"description\":\"Base\"},"
        "{\"number\":17,\"type\":\"pre\",\"pre-number\":0,\"date\":\"2026-12-27 12:00:00\",\"user\":\"root\",\"cleanup\":\"number\",\"description\":\"Update\"}"
        "]}");
    const QVariantList parsedSnaps = BackupBackend::parseSnapperListJson(snapJson, 17);
    QCOMPARE(parsedSnaps.size(), 2);
    QCOMPARE(parsedSnaps[0].toMap().value(QStringLiteral("number")).toInt(), 17);
    QVERIFY(parsedSnaps[0].toMap().value(QStringLiteral("isBooted")).toBool());
    QCOMPARE(parsedSnaps[1].toMap().value(QStringLiteral("number")).toInt(), 10);

    const QString statusTxt = BackupBackend::parseSnapperStatusOutput(QStringLiteral("+..... /etc/new\nc..... /etc/mod\n-..... /etc/old\n"));
    QVERIFY(statusTxt.contains(QStringLiteral("1 modified, 1 added, 1 deleted")));

    const QStringList rArgs = BackupBackend::buildRsyncArgs(
        QVariantMap{{QStringLiteral("source"), QStringLiteral("/home/u/Work")},
                    {QStringLiteral("destination"), QStringLiteral("/mnt/dst")},
                    {QStringLiteral("excludeCaches"), true},
                    {QStringLiteral("mirrorDelete"), true}},
        true);
    QVERIFY(rArgs.contains(QStringLiteral("--dry-run")));
    QVERIFY(rArgs.contains(QStringLiteral("--delete")));
    QVERIFY(rArgs.contains(QStringLiteral("/home/u/Work/")));
    QVERIFY(rArgs.contains(QStringLiteral("--exclude=.cache/")));
}

void OproBackupTests::configBackupCreateInspectRestoreAndPrune() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());

    BackupBackend::Dependencies deps;
    deps.homeDir = tmp.filePath(QStringLiteral("home"));
    deps.configDir = deps.homeDir + QStringLiteral("/.config/opro");
    deps.hyprDir = deps.homeDir + QStringLiteral("/.config/hypr");
    deps.backupDir = tmp.filePath(QStringLiteral("backups"));
    deps.systemdUserDir = deps.homeDir + QStringLiteral("/.config/systemd/user");
    deps.autoLoad = false;

    QVERIFY(writeTextFile(deps.configDir + QStringLiteral("/shell.json"), QStringLiteral("{\"bar\":{\"id\":\"opro.bar\"}}\n")));
    QVERIFY(writeTextFile(deps.hyprDir + QStringLiteral("/opro.lua"), QStringLiteral("-- orig hypr config\n")));
    QVERIFY(writeTextFile(deps.homeDir + QStringLiteral("/.config/foot/foot.ini"), QStringLiteral("font=monospace:size=12\n")));
    QVERIFY(writeTextFile(deps.homeDir + QStringLiteral("/.bashrc"), QStringLiteral("export TEST=1\n")));

    BackupBackend backend(deps, nullptr);
    QString err;
    const QString arch1 = backend.createConfigBackupSync(QStringLiteral("First Cut"), true, true, true, 0, &err);
    QVERIFY2(!arch1.isEmpty(), qPrintable(err));
    QVERIFY(QFileInfo::exists(arch1));
    QVERIFY(QFileInfo::exists(arch1 + QStringLiteral(".manifest.json")));
    QCOMPARE(backend.totalBackupCount(), 1);

    backend.inspectConfigBackup(arch1);
    QVERIFY(!backend.selectedBackupFiles().isEmpty());
    QVERIFY(backend.selectedBackupFiles().contains(QStringLiteral("opro/shell.json")));
    QVERIFY(backend.selectedBackupFiles().contains(QStringLiteral("hypr/opro.lua")));
    QVERIFY(backend.selectedBackupFiles().contains(QStringLiteral("home/.bashrc")));

    // Mutate config, then restore arch1 via GUI async flow (runs real tar)
    QVERIFY(writeTextFile(deps.hyprDir + QStringLiteral("/opro.lua"), QStringLiteral("-- corrupted\n")));
    backend.restoreConfigBackup(arch1);
    QTRY_VERIFY(!backend.busy());
    QVERIFY(!backend.statusBannerError());
    // Both restored file AND automatic pre-restore safety backup must exist
    QFile restoredHypr(deps.hyprDir + QStringLiteral("/opro.lua"));
    QVERIFY(restoredHypr.open(QIODevice::ReadOnly));
    QCOMPARE(QString::fromUtf8(restoredHypr.readAll()), QStringLiteral("-- orig hypr config\n"));
    QCOMPARE(backend.totalBackupCount(), 2);

    // Retention pruning keeps newest 2 when creating a third
    QTest::qWait(5);
    const QString arch3 = backend.createConfigBackupSync(QStringLiteral("Third"), true, false, false, 2, &err);
    QVERIFY(!arch3.isEmpty());
    QCOMPARE(backend.totalBackupCount(), 2);

    // Refuses delete outside backupDir
    const QString outsider = tmp.filePath(QStringLiteral("outside.tar.gz"));
    QVERIFY(writeTextFile(outsider, QStringLiteral("keep")));
    backend.deleteConfigBackup(outsider);
    QVERIFY(backend.statusBannerError());
    QVERIFY(QFileInfo::exists(outsider));

    // Delete valid archive removes archive + sidecar
    backend.deleteConfigBackup(arch3);
    QVERIFY(!QFileInfo::exists(arch3));
    QVERIFY(!QFileInfo::exists(arch3 + QStringLiteral(".manifest.json")));
    QCOMPARE(backend.totalBackupCount(), 1);
}

void OproBackupTests::snapperActionsScheduleAndRsyncJobs() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());

    const QString snapCfgDir = tmp.filePath(QStringLiteral("snapper_configs"));
    QVERIFY(writeTextFile(snapCfgDir + QStringLiteral("/root"),
                          QStringLiteral("SUBVOLUME=\"/\"\nFSTYPE=\"btrfs\"\nNUMBER_LIMIT=\"5\"\nTIMELINE_CREATE=\"no\"\n")));
    const QString cmdlinePath = tmp.filePath(QStringLiteral("cmdline"));
    QVERIFY(writeTextFile(cmdlinePath, QStringLiteral("root=UUID=1 rootflags=subvol=@/.snapshots/12/snapshot rw\n")));

    struct Call {
        QString prog;
        QStringList args;
        bool operator==(const Call &o) const { return prog == o.prog && args == o.args; }
    };
    QList<Call> calls;

    BackupBackend::Dependencies deps;
    deps.homeDir = tmp.filePath(QStringLiteral("home"));
    deps.configDir = deps.homeDir + QStringLiteral("/.config/opro");
    deps.hyprDir = deps.homeDir + QStringLiteral("/.config/hypr");
    deps.backupDir = tmp.filePath(QStringLiteral("backups"));
    deps.snapperConfigsDir = snapCfgDir;
    deps.procCmdlinePath = cmdlinePath;
    deps.systemdUserDir = deps.homeDir + QStringLiteral("/.config/systemd/user");
    deps.selfBinary = QStringLiteral("/usr/bin/opro-backup");
    deps.autoLoad = true;
    deps.findExecutable = [](const QString &name) { return QStringLiteral("/mock/bin/") + name; };
    deps.runAsync = [&](const QString &prog, const QStringList &args,
                        std::function<void(const QString &)> onOut,
                        std::function<void(const BackupBackend::CommandResult &)> onDone) {
        calls.append({prog, args});
        BackupBackend::CommandResult res;
        if (args.contains(QStringLiteral("list"))) {
            res.stdOut = QStringLiteral(
                "{\"root\":[{\"number\":12,\"type\":\"single\",\"date\":\"2026-12-27 12:00\",\"user\":\"root\",\"description\":\"Booted\"},"
                "{\"number\":9,\"type\":\"single\",\"date\":\"2026-12-26 09:00\",\"user\":\"root\",\"description\":\"Old\"}]}");
        } else if (args.contains(QStringLiteral("create"))) {
            res.stdOut = QStringLiteral("13\n");
            if (onOut)
                onOut(QStringLiteral("13\n"));
        } else if (args.contains(QStringLiteral("status"))) {
            res.stdOut = QStringLiteral("c..... /etc/fstab\n");
        } else if (prog == QLatin1String("rsync")) {
            if (onOut)
                onOut(QStringLiteral("sending incremental file list\nNumber of files transferred: 2\n"));
        }
        onDone(res);
    };

    BackupBackend backend(deps, nullptr);
    QCOMPARE(backend.bootedSnapshot(), 12);
    QCOMPARE(backend.totalSnapshotCount(), 2);
    QVERIFY(!backend.snapshotsLocked());

    // Protects currently booted snapshot from delete
    backend.deleteSystemSnapshot(12);
    QVERIFY(backend.statusBannerError());

    // Delete non-booted snapshot succeeds
    backend.deleteSystemSnapshot(9);
    QVERIFY(calls.contains(Call{QStringLiteral("pkexec"), {QStringLiteral("snapper"), QStringLiteral("-c"), QStringLiteral("root"), QStringLiteral("delete"), QStringLiteral("9")}}));

    // Create + Diff + Restore
    backend.createSystemSnapshot(QStringLiteral("Before kernel bump"));
    QVERIFY(calls.contains(Call{QStringLiteral("pkexec"),
                                {QStringLiteral("snapper"), QStringLiteral("-c"), QStringLiteral("root"),
                                 QStringLiteral("create"), QStringLiteral("--cleanup-algorithm"), QStringLiteral("number"),
                                 QStringLiteral("--description"), QStringLiteral("Before kernel bump"), QStringLiteral("--print-number")}}));
    backend.inspectSnapshotDiff(9);
    QVERIFY(backend.snapshotDiffText().contains(QStringLiteral("1 modified")));

    backend.stageSystemRestore(9);
    QVERIFY(calls.contains(Call{QStringLiteral("pkexec"),
                                {QStringLiteral("sh"), QStringLiteral("-c"),
                                 QStringLiteral("snapper -c root rollback \"$1\" && (command -v limine-snapper-sync >/dev/null 2>&1 && limine-snapper-sync || true)"),
                                 QStringLiteral("_"), QStringLiteral("9")}}));

    // Auto-backup systemd units created & removed atomically
    backend.setAutoBackupSchedule(QStringLiteral("daily"), 12);
    QCOMPARE(backend.scheduleFrequency(), QStringLiteral("daily"));
    QCOMPARE(backend.scheduleKeepCount(), 12);
    const QString svcPath = deps.systemdUserDir + QStringLiteral("/opro-backup-auto.service");
    const QString timerPath = deps.systemdUserDir + QStringLiteral("/opro-backup-auto.timer");
    QVERIFY(QFileInfo::exists(svcPath));
    QVERIFY(QFileInfo::exists(timerPath));
    QFile sf(svcPath);
    QVERIFY(sf.open(QIODevice::ReadOnly));
    QVERIFY(QString::fromUtf8(sf.readAll()).contains(QStringLiteral("--notify")));
    QFile tf(timerPath);
    QVERIFY(tf.open(QIODevice::ReadOnly));
    QVERIFY(QString::fromUtf8(tf.readAll()).contains(QStringLiteral("OnCalendar=daily")));

    backend.setAutoBackupSchedule(QStringLiteral("off"), 12);
    QVERIFY(!QFileInfo::exists(svcPath));
    QVERIFY(!QFileInfo::exists(timerPath));

    // Rsync job lifecycle + validation
    backend.addSyncJob(QStringLiteral("Bad"), QStringLiteral("/tmp/src"), QStringLiteral("/tmp/src/sub"), true, false);
    QCOMPARE(backend.totalSyncJobCount(), 0);

    const QString srcDir = tmp.filePath(QStringLiteral("src_work"));
    const QString dstDir = tmp.filePath(QStringLiteral("dst_work"));
    QVERIFY(QDir().mkpath(srcDir));
    backend.addSyncJob(QStringLiteral("Work Sync"), srcDir, dstDir, true, false);
    QCOMPARE(backend.totalSyncJobCount(), 1);
    const QString jobId = backend.syncJobs().first().toMap().value(QStringLiteral("id")).toString();

    backend.runSyncJob(jobId, true);
    QVERIFY(calls.last().prog == QLatin1String("rsync"));
    QVERIFY(calls.last().args.contains(QStringLiteral("--dry-run")));
    QCOMPARE(backend.syncJobs().first().toMap().value(QStringLiteral("lastStatus")).toString(), QStringLiteral("Dry Run OK"));

    backend.deleteSyncJob(jobId);
    QCOMPARE(backend.totalSyncJobCount(), 0);
}

void OproBackupTests::themeAndTranslatorSmoke() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString themeDir = tmp.filePath(QStringLiteral("current"));
    QVERIFY(writeTextFile(themeDir + QStringLiteral("/theme/colors.toml"),
                          QStringLiteral("accent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n")));

    const QString fakeHyprctl = tmp.filePath(QStringLiteral("hyprctl"));
    QVERIFY(writeTextFile(fakeHyprctl, QStringLiteral("#!/bin/sh\necho '{\"int\": 6}'\n"),
                          QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
    QLocalServer srv;
    const QString sockPath = tmp.filePath(QStringLiteral("hypr.sock"));
    QVERIFY(srv.listen(sockPath));

    Theme theme(themeDir, nullptr, fakeHyprctl, sockPath);
    QTRY_COMPARE(theme.radius(), 6);
    QCOMPARE(theme.accent(), QColor(QStringLiteral("#5e9eff")));

    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    Translator translator(langFile);
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::LeftToRight);
    QVERIFY(writeTextFile(langFile, QStringLiteral("ar\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("ar"));
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::RightToLeft);
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("en"));
}

void OproBackupTests::englishCatalogListsEveryString() {
    const QJsonObject en = loadJsonObject(QStringLiteral(":/i18n/en.json"));
    QVERIFY(!en.isEmpty());

    QDir rootDir(QFileInfo(QStringLiteral(__FILE__)).absoluteDir());
    rootDir.cdUp();
    const QDir realSrc(rootDir.filePath(QStringLiteral("src")));
    const QStringList files = realSrc.entryList({QStringLiteral("*.qml"), QStringLiteral("*.cpp"), QStringLiteral("*.h")}, QDir::Files);
    QVERIFY(!files.isEmpty());

    static const QRegularExpression pat(QStringLiteral("\\b(?:qsTr|tr)\\(\\s*\"((?:[^\"\\\\]|\\\\.)*)\""));
    QSet<QString> expected;

    for (const QString &fname : files) {
        QFile f(realSrc.filePath(fname));
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QString text = QString::fromUtf8(f.readAll());
        auto it = pat.globalMatch(text);
        while (it.hasNext()) {
            QString s = it.next().captured(1);
            s.replace(QStringLiteral("\\\""), QStringLiteral("\""));
            s.replace(QStringLiteral("\\\\"), QStringLiteral("\\"));
            s.replace(QStringLiteral("\\n"), QStringLiteral("\n"));
            expected.insert(s);
        }
    }

    for (const QString &k : expected) {
        QVERIFY2(en.contains(k), qPrintable(QStringLiteral("Missing key in en.json: ") + k));
        if (k.contains(QStringLiteral("%Ln"))) {
            const QJsonObject obj = en.value(k).toObject();
            QVERIFY(obj.contains(QStringLiteral("one")));
            QCOMPARE(obj.value(QStringLiteral("other")).toString(), k);
        }
    }
    for (const QString &k : en.keys()) {
        QVERIFY2(expected.contains(k), qPrintable(QStringLiteral("Extra unused key in en.json: ") + k));
    }
}

void OproBackupTests::catalogsMatchTheEnglishOne() {
    const QJsonObject en = loadJsonObject(QStringLiteral(":/i18n/en.json"));
    const QStringList codes = {QStringLiteral("da"), QStringLiteral("fr"), QStringLiteral("es"), QStringLiteral("ar")};
    for (const QString &code : codes) {
        const QJsonObject cat = loadJsonObject(QStringLiteral(":/i18n/%1.json").arg(code));
        QCOMPARE(cat.keys(), en.keys());
        for (const QString &k : en.keys()) {
            const QStringList expectedPh = placeholdersIn(k);
            if (en.value(k).isObject()) {
                const QJsonObject obj = cat.value(k).toObject();
                QVERIFY2(obj.contains(QStringLiteral("other")), qPrintable(code + ": missing 'other' for " + k));
                QCOMPARE(placeholdersIn(obj.value(QStringLiteral("other")).toString()), expectedPh);
                if (code == QLatin1String("ar")) {
                    for (const QString &form : {QStringLiteral("zero"), QStringLiteral("one"), QStringLiteral("two"),
                                                QStringLiteral("few"), QStringLiteral("many"), QStringLiteral("other")})
                        QVERIFY2(obj.contains(form), qPrintable(QStringLiteral("ar missing form ") + form + " for " + k));
                }
            } else {
                const QString val = cat.value(k).toString();
                QVERIFY2(!val.isEmpty(), qPrintable(code + ": empty translation for " + k));
                QCOMPARE(placeholdersIn(val), expectedPh);
            }
        }
    }
}

void OproBackupTests::windowLoadsNavigatesAllTabsAndDialogsWithoutWarnings() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator(langFile);
    Theme theme(tmp.filePath(QStringLiteral("missing_theme")));
    BackupBackend::Dependencies deps;
    deps.homeDir = tmp.filePath(QStringLiteral("home"));
    deps.configDir = deps.homeDir + QStringLiteral("/.config/opro");
    deps.hyprDir = deps.homeDir + QStringLiteral("/.config/hypr");
    deps.backupDir = tmp.filePath(QStringLiteral("backups"));
    deps.autoLoad = false;
    BackupBackend backend(deps, nullptr);
    backend.loadDemoData();

    TestFilePicker filePicker;
    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QList<QQmlError> qmlWarnings;
    QObject::connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &warnings) {
        qmlWarnings.append(warnings);
    });
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);

    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.rootContext()->setContextProperty(QStringLiteral("filePicker"), &filePicker);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));

    QVERIFY(!engine.rootObjects().isEmpty());
    QObject *root = engine.rootObjects().constFirst();

    QVERIFY(triggerShortcut(root, QStringLiteral("2")));
    QCOMPARE(backend.activeTab(), QStringLiteral("snapshots"));
    QVERIFY(triggerShortcut(root, QStringLiteral("3")));
    QCOMPARE(backend.activeTab(), QStringLiteral("desktop"));
    QVERIFY(triggerShortcut(root, QStringLiteral("4")));
    QCOMPARE(backend.activeTab(), QStringLiteral("sync"));

    filePicker.nextPath = QStringLiteral("/tmp/picked-source");
    filePicker.pickDirectory(QStringLiteral("syncSrc"), QStringLiteral("Pick"), QString());
    auto *srcField = findChildByName(root, QStringLiteral("syncSrcField"));
    QVERIFY(srcField);
    QCOMPARE(srcField->property("text").toString(), QStringLiteral("/tmp/picked-source"));

    filePicker.nextPath.clear();
    filePicker.nextError = QStringLiteral("Portal unavailable");
    filePicker.pickDirectory(QStringLiteral("syncDst"), QStringLiteral("Pick"), QString());
    QVERIFY(backend.statusBannerError());
    QCOMPARE(backend.statusBanner(), QStringLiteral("Portal unavailable"));
    backend.clearBanner();

    QVERIFY(triggerShortcut(root, QStringLiteral("1")));
    QCOMPARE(backend.activeTab(), QStringLiteral("overview"));

    // Toggle live log drawer + close with Escape
    QVERIFY(triggerShortcut(root, QStringLiteral("L")));
    QVERIFY(backend.logDrawerOpen());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QVERIFY(!backend.logDrawerOpen());

    // Open Help and Create Snapshot dialogs
    QVERIFY(triggerShortcut(root, QStringLiteral("?")));
    auto *helpDlg = root->findChild<QObject *>(QStringLiteral("helpDialog"));
    QVERIFY(helpDlg);
    QTRY_VERIFY(helpDlg->property("opened").toBool());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QTRY_VERIFY(!helpDlg->property("visible").toBool());

    QVERIFY(triggerShortcut(root, QStringLiteral("2")));
    QVERIFY(triggerShortcut(root, QStringLiteral("S")));
    auto *snapDlg = root->findChild<QObject *>(QStringLiteral("createSnapshotDialog"));
    QVERIFY(snapDlg);
    QTRY_VERIFY(snapDlg->property("opened").toBool());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QTRY_VERIFY(!snapDlg->property("visible").toBool());

    if (QObject *navTab = root->findChild<QObject *>(QStringLiteral("nav_overview"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(navTab))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }
    if (QObject *sf = root->findChild<QObject *>(QStringLiteral("snapshotSearchField"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(sf))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }

    // Language switch to Arabic RTL and French with zero QML warnings
    QVERIFY(writeTextFile(langFile, QStringLiteral("ar\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("ar"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("fr\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("fr"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("en"));

    for (const QQmlError &err : qmlWarnings)
        qWarning() << "Unexpected QML warning:" << err.toString();
    QVERIFY(qmlWarnings.isEmpty());
}

QTEST_MAIN(OproBackupTests)
#include "opro_backup_tests.moc"
