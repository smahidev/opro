#include <algorithm>
#include <QAccessible>
#include <QAccessibleInterface>
#include <QCoreApplication>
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
#include <QTemporaryDir>
#include <QTest>

#include "disksbackend.h"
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

bool writeTextFile(const QString &path, const QString &content, QFileDevice::Permissions perms = {}) {
    QFileInfo info(path);
    QDir().mkpath(info.absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    if (f.write(content.toUtf8()) < 0)
        return false;
    f.close();
    if (perms != QFileDevice::Permissions())
        f.setPermissions(perms);
    return true;
}

QJsonObject loadJsonObject(const QString &resPath) {
    QFile f(resPath);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

QStringList placeholdersIn(const QString &text) {
    static const QRegularExpression re(QStringLiteral("%[0-9]+"));
    QStringList out;
    auto it = re.globalMatch(text);
    while (it.hasNext())
        out << it.next().captured(0);
    out.sort();
    return out;
}

bool triggerShortcut(QObject *root, const QString &seq) {
    const QKeySequence target(seq);
    for (QObject *child : root->findChildren<QObject *>()) {
        if (qstrcmp(child->metaObject()->className(), "QQuickShortcut") != 0)
            continue;
        if (!child->property("enabled").toBool())
            continue;
        const QString s = child->property("sequence").toString();
        if (!s.isEmpty() && QKeySequence(s) == target)
            return QMetaObject::invokeMethod(child, "activated");
        const QVariantList seqs = child->property("sequences").toList();
        for (const QVariant &v : seqs) {
            if (QKeySequence(v.toString()) == target)
                return QMetaObject::invokeMethod(child, "activated");
        }
    }
    return false;
}
} // namespace

class OproDisksTests : public QObject {
    Q_OBJECT

private slots:
    void validatorsAndParsers();
    void driveAnalyzerHealthAndFlasherActions();
    void themeAndTranslatorSmoke();
    void englishCatalogListsEveryString();
    void catalogsMatchTheEnglishOne();
    void windowLoadsNavigatesAllTabsDialogsAndPickerWithoutWarnings();
};

void OproDisksTests::validatorsAndParsers() {
    QVERIFY(DisksBackend::isValidBlockDevicePath(QStringLiteral("/dev/nvme0n1p7")));
    QVERIFY(DisksBackend::isValidBlockDevicePath(QStringLiteral("/dev/mapper/opro_root")));
    QVERIFY(DisksBackend::isValidBlockDevicePath(QStringLiteral("/dev/sdb1")));
    QVERIFY(!DisksBackend::isValidBlockDevicePath(QStringLiteral("/dev/sda1; rm -rf /")));
    QVERIFY(!DisksBackend::isValidBlockDevicePath(QStringLiteral("/tmp/fake")));

    QVERIFY(DisksBackend::isValidWholeDiskPath(QStringLiteral("/dev/nvme0n1")));
    QVERIFY(DisksBackend::isValidWholeDiskPath(QStringLiteral("/dev/sdb")));
    QVERIFY(!DisksBackend::isValidWholeDiskPath(QStringLiteral("/dev/sdb1")));
    QVERIFY(!DisksBackend::isValidWholeDiskPath(QStringLiteral("/dev/mapper/opro_root")));

    QVERIFY(DisksBackend::isValidUsbWholeDiskPath(QStringLiteral("/dev/sdb")));
    QVERIFY(DisksBackend::isValidUsbWholeDiskPath(QStringLiteral("/dev/mmcblk0")));
    QVERIFY(!DisksBackend::isValidUsbWholeDiskPath(QStringLiteral("/dev/nvme0n1")));
    QVERIFY(!DisksBackend::isValidUsbWholeDiskPath(QStringLiteral("/dev/sdb1")));

    QVERIFY(DisksBackend::isValidFilesystemType(QStringLiteral("ext4")));
    QVERIFY(DisksBackend::isValidFilesystemType(QStringLiteral("BTRFS")));
    QVERIFY(!DisksBackend::isValidFilesystemType(QStringLiteral("ntfs")));

    QVERIFY(DisksBackend::isValidVolumeLabel(QStringLiteral("USB_BOOT"), QStringLiteral("vfat")));
    QVERIFY(!DisksBackend::isValidVolumeLabel(QStringLiteral("WAYTOOLONGFATLABEL"), QStringLiteral("vfat")));
    QVERIFY(!DisksBackend::isValidVolumeLabel(QStringLiteral("-evil"), QStringLiteral("ext4")));
    QVERIFY(!DisksBackend::isValidVolumeLabel(QStringLiteral("bad$name"), QStringLiteral("ext4")));

    QVERIFY(DisksBackend::isProtectedMountpoint(QStringLiteral("/")));
    QVERIFY(DisksBackend::isProtectedMountpoint(QStringLiteral("/home")));
    QVERIFY(!DisksBackend::isProtectedMountpoint(QStringLiteral("/run/media/user/usb")));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString homeDir = tmp.filePath(QStringLiteral("home"));
    const QString goodFile = homeDir + QStringLiteral("/Downloads/image.iso");
    const QString sshKey = homeDir + QStringLiteral("/.ssh/id_ed25519");
    QVERIFY(writeTextFile(goodFile, QStringLiteral("ISO")));
    QVERIFY(writeTextFile(sshKey, QStringLiteral("KEY")));

    QVERIFY(DisksBackend::isValidImageFile(goodFile));
    QVERIFY(!DisksBackend::isValidImageFile(sshKey));
    QVERIFY(!DisksBackend::isValidImageFile(tmp.filePath(QStringLiteral("missing.iso"))));

    QVERIFY(DisksBackend::isSafeTrashTarget(goodFile, homeDir));
    QVERIFY(!DisksBackend::isSafeTrashTarget(homeDir, homeDir));
    QVERIFY(!DisksBackend::isSafeTrashTarget(sshKey, homeDir));
    QVERIFY(!DisksBackend::isSafeTrashTarget(tmp.filePath(QStringLiteral("outside.txt")), homeDir));

    QCOMPARE(DisksBackend::formatBytes(0), QStringLiteral("0 B"));
    QCOMPARE(DisksBackend::formatBytes(1536), QStringLiteral("1.5 KiB"));

    // lsblk parser with empty card reader, zram ignored, NVMe+LUKS crypt, removable USB
    const QByteArray sampleLsblk = R"JSON({
      "blockdevices": [
        { "name": "sda", "path": "/dev/sda", "type": "disk", "size": 0, "tran": "usb", "rm": true, "ro": false, "hotplug": false, "rota": false, "model": "SD/MMC", "vendor": "Generic-" },
        { "name": "zram0", "path": "/dev/zram0", "type": "disk", "size": 16000000000, "mountpoints": ["[SWAP]"] },
        {
          "name": "nvme0n1", "path": "/dev/nvme0n1", "type": "disk", "size": 512110190592, "tran": "nvme", "rm": false, "ro": false, "hotplug": false, "rota": false, "model": "SN720",
          "children": [
            {
              "name": "nvme0n1p7", "path": "/dev/nvme0n1p7", "type": "part", "size": 80047243776, "fstype": "crypto_LUKS",
              "children": [
                {
                  "name": "opro_root", "path": "/dev/mapper/opro_root", "type": "crypt", "size": 80030466560, "fstype": "btrfs",
                  "mountpoints": ["/var/cache/pacman/pkg", "/home/sa", "/"], "fsused": 45672235008, "fsavail": 31771820032, "fsuse%": "57%"
                }
              ]
            }
          ]
        },
        {
          "name": "sdb", "path": "/dev/sdb", "type": "disk", "size": 32000000000, "tran": "usb", "rm": true, "ro": false, "hotplug": true, "rota": false, "model": "Extreme",
          "children": [
            { "name": "sdb1", "path": "/dev/sdb1", "type": "part", "size": 31990000000, "fstype": "exfat", "label": "STICK", "mountpoints": ["/run/media/u/STICK"], "fsused": 1000000, "fsavail": 31989000000, "fsuse%": "1%" }
          ]
        }
      ]
    })JSON";
    const QVariantMap parsedLsblk = DisksBackend::parseLsblkJson(sampleLsblk);
    const QVariantList drives = parsedLsblk.value(QStringLiteral("drives")).toList();
    QCOMPARE(drives.size(), 3);
    QVERIFY(drives.at(0).toMap().value(QStringLiteral("noMedia")).toBool());
    QVERIFY(!drives.at(0).toMap().value(QStringLiteral("usbFlashEligible")).toBool());
    QVERIFY(drives.at(1).toMap().value(QStringLiteral("hasSystemMount")).toBool());
    QVERIFY(!drives.at(1).toMap().value(QStringLiteral("usbFlashEligible")).toBool());
    QCOMPARE(drives.at(1).toMap().value(QStringLiteral("partitions")).toList().size(), 2);
    QVERIFY(drives.at(2).toMap().value(QStringLiteral("usbFlashEligible")).toBool());
    QCOMPARE(parsedLsblk.value(QStringLiteral("removableDrives")).toList().size(), 1);

    const QString dfText =
        QStringLiteral("Filesystem Type 1B-blocks Used Available Use% Mounted on\n"
                       "/dev/mapper/opro_root btrfs 80030466048 45674479616 31769608192 59% /\n");
    const QVariantMap dfParsed = DisksBackend::parseDfOutput(dfText);
    QCOMPARE(dfParsed.value(QStringLiteral("usedPercent")).toInt(), 59);
    QCOMPARE(dfParsed.value(QStringLiteral("mountpoint")).toString(), QStringLiteral("/"));

    qint64 duTotal = 0;
    const QString duText = QStringLiteral("1000\t/home/u/Work\n3000\t/home/u/Videos\n4000\t/home/u\n");
    const QVariantList duEntries = DisksBackend::parseDuOutput(duText, QStringLiteral("/home/u"), &duTotal);
    QCOMPARE(duTotal, 4000LL);
    QCOMPARE(duEntries.size(), 2);
    QCOMPARE(duEntries.at(0).toMap().value(QStringLiteral("name")).toString(), QStringLiteral("Videos"));
    QCOMPARE(duEntries.at(0).toMap().value(QStringLiteral("percent")).toInt(), 75);

    const QByteArray smartJson = R"JSON({
      "model_name": "WDC PC SN720",
      "firmware_version": "10190101",
      "smart_status": { "passed": true },
      "temperature": { "current": 44 },
      "power_on_time": { "hours": 1800 },
      "nvme_smart_health_information_log": { "percentage_used": 3, "media_errors": 0, "data_units_written": 2000000 }
    })JSON";
    const QVariantMap sm = DisksBackend::parseSmartctlJson(smartJson);
    QVERIFY(sm.value(QStringLiteral("valid")).toBool());
    QVERIFY(sm.value(QStringLiteral("passed")).toBool());
    QCOMPARE(sm.value(QStringLiteral("temperatureC")).toInt(), 44);
    QCOMPARE(sm.value(QStringLiteral("wearPercent")).toInt(), 3);

    const QVariantMap ddProg = DisksBackend::parseDdProgressLine(
        QStringLiteral("1610612736 bytes (1.6 GB, 1.5 GiB) copied, 18.2 s, 88.5 MB/s"),
        3221225472LL);
    QVERIFY(ddProg.value(QStringLiteral("matched")).toBool());
    QCOMPARE(ddProg.value(QStringLiteral("percent")).toInt(), 50);
    QCOMPARE(ddProg.value(QStringLiteral("speedText")).toString(), QStringLiteral("88.5 MB/s"));

    const QString sysRoot = tmp.filePath(QStringLiteral("sys"));
    QVERIFY(writeTextFile(sysRoot + QStringLiteral("/block/nvme0n1/queue/scheduler"), QStringLiteral("[none] mq-deadline\n")));
    QVERIFY(writeTextFile(sysRoot + QStringLiteral("/block/nvme0n1/queue/discard_max_bytes"), QStringLiteral("2199023255040\n")));
    QVERIFY(writeTextFile(sysRoot + QStringLiteral("/class/nvme/nvme0/firmware_rev"), QStringLiteral("10190101\n")));
    QVERIFY(writeTextFile(sysRoot + QStringLiteral("/class/nvme/nvme0/state"), QStringLiteral("live\n")));
    QVERIFY(writeTextFile(sysRoot + QStringLiteral("/class/nvme/nvme0/hwmon4/temp1_input"), QStringLiteral("44850\n")));

    const QVariantMap sysInfo = DisksBackend::readSysfsDriveInfo(sysRoot, QStringLiteral("nvme0n1"));
    QCOMPARE(sysInfo.value(QStringLiteral("scheduler")).toString(), QStringLiteral("none"));
    QVERIFY(sysInfo.value(QStringLiteral("trimSupported")).toBool());
    QCOMPARE(sysInfo.value(QStringLiteral("firmware")).toString(), QStringLiteral("10190101"));
    QCOMPARE(sysInfo.value(QStringLiteral("tempC")).toInt(), 45);
}

void OproDisksTests::driveAnalyzerHealthAndFlasherActions() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString homeDir = tmp.filePath(QStringLiteral("home"));
    const QString downloads = homeDir + QStringLiteral("/Downloads");
    const QString isoPath = downloads + QStringLiteral("/arch-opro.iso");
    const QString protectedSsh = homeDir + QStringLiteral("/.ssh/id_test");
    QVERIFY(writeTextFile(isoPath, QStringLiteral("FAKE_ISO_PAYLOAD_DATA")));
    QVERIFY(writeTextFile(protectedSsh, QStringLiteral("SECRET")));

    const QString sysRoot = tmp.filePath(QStringLiteral("sys"));
    QVERIFY(writeTextFile(sysRoot + QStringLiteral("/class/nvme/nvme0/hwmon0/temp1_input"), QStringLiteral("42000\n")));

    struct Call {
        QString prog;
        QStringList args;
        QByteArray stdinData;
    };
    QList<Call> calls;
    QStringList trashed;
    QList<QPair<QString, QStringList>> detached;

    DisksBackend::Dependencies deps;
    deps.sysfsRoot = sysRoot;
    deps.homeDir = homeDir;
    deps.useDirectScanProcess = false;
    deps.autoLoad = true;
    deps.findExecutable = [](const QString &name) {
        if (name == QLatin1String("lsblk") || name == QLatin1String("udisksctl")
            || name == QLatin1String("smartctl") || name == QLatin1String("btrfs")
            || name == QLatin1String("cryptsetup") || name == QLatin1String("dd"))
            return QStringLiteral("/usr/bin/") + name;
        return QString();
    };
    deps.trashFile = [&](const QString &path, QString *) {
        trashed.append(path);
        return true;
    };
    deps.startDetached = [&](const QString &prog, const QStringList &args) {
        detached.append({prog, args});
        return true;
    };
    deps.runAsync = [&](const QString &prog,
                        const QStringList &args,
                        const QByteArray &stdinData,
                        std::function<void(const QString &)> onOutput,
                        std::function<void(const DisksBackend::CommandResult &)> onFinished) {
        calls.append({prog, args, stdinData});
        DisksBackend::CommandResult res;
        if (prog == QLatin1String("lsblk")) {
            res.stdOut = QStringLiteral(
                "{\"blockdevices\":["
                "{\"name\":\"nvme0n1\",\"path\":\"/dev/nvme0n1\",\"type\":\"disk\",\"size\":512000000000,\"tran\":\"nvme\",\"rm\":false,\"ro\":false,\"hotplug\":false,\"rota\":false,\"model\":\"NVMe\","
                "\"children\":[{\"name\":\"nvme0n1p1\",\"path\":\"/dev/nvme0n1p1\",\"type\":\"part\",\"size\":512000000000,\"fstype\":\"btrfs\",\"mountpoints\":[\"/\"]}]},"
                "{\"name\":\"sdb\",\"path\":\"/dev/sdb\",\"type\":\"disk\",\"size\":32000000000,\"tran\":\"usb\",\"rm\":true,\"ro\":false,\"hotplug\":true,\"rota\":false,\"model\":\"USBStick\","
                "\"children\":["
                "{\"name\":\"sdb1\",\"path\":\"/dev/sdb1\",\"type\":\"part\",\"size\":16000000000,\"fstype\":\"exfat\",\"mountpoints\":[\"/run/media/u/USB1\"]},"
                "{\"name\":\"sdb2\",\"path\":\"/dev/sdb2\",\"type\":\"part\",\"size\":8000000000,\"fstype\":\"crypto_LUKS\",\"mountpoints\":[]},"
                "{\"name\":\"sdb3\",\"path\":\"/dev/sdb3\",\"type\":\"part\",\"size\":8000000000,\"fstype\":\"ext4\",\"mountpoints\":[]}"
                "]}"
                "]}");
        } else if (prog == QLatin1String("df")) {
            res.stdOut = QStringLiteral("Filesystem Type 1B-blocks Used Available Use% Mounted on\n/dev/nvme0n1p1 btrfs 512000000000 128000000000 384000000000 25% /\n");
        } else if (prog == QLatin1String("du")) {
            res.stdOut = QStringLiteral("1024\t") + downloads + QStringLiteral("\n2048\t") + homeDir + QLatin1Char('\n');
        } else if (prog == QLatin1String("pkexec") && args.contains(QStringLiteral("smartctl"))) {
            res.stdOut = QStringLiteral("{\"smart_status\":{\"passed\":true},\"temperature\":{\"current\":46},\"power_on_time\":{\"hours\":900}}");
        } else if (prog == QLatin1String("pkexec") && args.contains(QStringLiteral("dd"))) {
            if (onOutput)
                onOutput(QStringLiteral("20 bytes (20 B) copied, 0.1 s, 2.0 MB/s\n"));
        }
        onFinished(res);
    };

    DisksBackend backend(deps, nullptr);

    // Must never auto-invoke pkexec on launch
    for (const Call &c : std::as_const(calls))
        QVERIFY(c.prog != QLatin1String("pkexec"));
    QCOMPARE(backend.driveCount(), 2);
    QCOMPARE(backend.hottestDriveTempC(), 42);
    QCOMPARE(backend.rootUsedPercent(), 25);

    // System unmount refused; removable mount/unmount allowed
    backend.unmountPartition(QStringLiteral("/dev/nvme0n1p1"));
    QVERIFY(backend.statusBannerError());
    backend.mountPartition(QStringLiteral("/dev/sdb3"));
    QVERIFY(!backend.statusBannerError());

    // LUKS passphrase sent via stdinData, never argv or liveLogText
    backend.unlockLuks(QStringLiteral("/dev/sdb2"), QStringLiteral("LuksSecret42"));
    const auto unlockIt = std::find_if(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("udisksctl") && c.args.contains(QStringLiteral("unlock"));
    });
    QVERIFY(unlockIt != calls.cend());
    QCOMPARE(unlockIt->stdinData, QByteArray("LuksSecret42"));
    QVERIFY(!unlockIt->args.join(QLatin1Char(' ')).contains(QStringLiteral("LuksSecret42")));
    QVERIFY(!backend.liveLogText().contains(QStringLiteral("LuksSecret42")));

    // Format guard refuses wrong confirmation or mounted target, allows matching unmounted partition
    backend.formatPartition(QStringLiteral("/dev/sdb1"), QStringLiteral("ext4"), QStringLiteral("DATA"), QStringLiteral("sdb1"));
    QVERIFY(backend.statusBannerError());
    backend.formatPartition(QStringLiteral("/dev/sdb3"), QStringLiteral("ext4"), QStringLiteral("DATA"), QStringLiteral("wrong"));
    QVERIFY(backend.statusBannerError());
    backend.formatPartition(QStringLiteral("/dev/sdb3"), QStringLiteral("vfat"), QStringLiteral("DATA"), QStringLiteral("sdb3"));
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("pkexec") && c.args == QStringList({QStringLiteral("mkfs.vfat"), QStringLiteral("-F"), QStringLiteral("32"), QStringLiteral("-n"), QStringLiteral("DATA"), QStringLiteral("/dev/sdb3")});
    }));

    // Trash protection refuses ~/.ssh, permits ~/Downloads file
    backend.moveToTrash(protectedSsh);
    QVERIFY(backend.statusBannerError());
    QVERIFY(trashed.isEmpty());
    backend.moveToTrash(isoPath);
    QCOMPARE(trashed.size(), 1);

    // On-demand SMART + TRIM
    backend.inspectSmart(QStringLiteral("/dev/nvme0n1"));
    QVERIFY(backend.smartReports().contains(QStringLiteral("/dev/nvme0n1")));
    backend.runTrim();
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("pkexec") && c.args == QStringList({QStringLiteral("fstrim"), QStringLiteral("-av")});
    }));

    // Flasher rejects NVMe system disk and runs unmount + dd on USB target
    QVERIFY(writeTextFile(isoPath, QStringLiteral("REAL_ISO_BYTES_12345")));
    backend.setFlashImage(isoPath);
    QTRY_COMPARE(backend.flashHashing(), false);
    QCOMPARE(backend.flashImageSha256().size(), 64);

    backend.setFlashTargetDevice(QStringLiteral("/dev/nvme0n1"));
    QVERIFY(backend.statusBannerError());
    backend.setFlashTargetDevice(QStringLiteral("/dev/sdb"));
    QCOMPARE(backend.flashTargetDevice(), QStringLiteral("/dev/sdb"));

    backend.flashIsoToUsb(QStringLiteral("wrong"));
    QVERIFY(backend.statusBannerError());
    backend.flashIsoToUsb(QStringLiteral("sdb"));
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("pkexec") && c.args.contains(QStringLiteral("dd")) && c.args.contains(QStringLiteral("of=/dev/sdb"));
    }));
}

void OproDisksTests::themeAndTranslatorSmoke() {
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

void OproDisksTests::englishCatalogListsEveryString() {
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

void OproDisksTests::catalogsMatchTheEnglishOne() {
    const QJsonObject en = loadJsonObject(QStringLiteral(":/i18n/en.json"));
    const QStringList langs = {QStringLiteral("da"), QStringLiteral("fr"), QStringLiteral("es"), QStringLiteral("ar")};
    for (const QString &lang : langs) {
        const QJsonObject cat = loadJsonObject(QStringLiteral(":/i18n/%1.json").arg(lang));
        QVERIFY2(!cat.isEmpty(), qPrintable(lang));
        QCOMPARE(cat.keys(), en.keys());
        for (const QString &k : en.keys()) {
            const QJsonValue ev = en.value(k);
            const QJsonValue cv = cat.value(k);
            if (ev.isObject()) {
                QVERIFY(cv.isObject());
                const QJsonObject cObj = cv.toObject();
                QVERIFY(!cObj.value(QStringLiteral("other")).toString().isEmpty());
                QCOMPARE(placeholdersIn(cObj.value(QStringLiteral("other")).toString()), placeholdersIn(k));
                if (lang == QLatin1String("ar")) {
                    for (const char *f : {"zero", "one", "two", "few", "many", "other"})
                        QVERIFY(!cObj.value(QLatin1String(f)).toString().isEmpty());
                } else {
                    for (const QString &form : cObj.keys())
                        QCOMPARE(placeholdersIn(cObj.value(form).toString()), placeholdersIn(k));
                }
            } else {
                const QString cs = cv.toString();
                QVERIFY2(!cs.isEmpty(), qPrintable(lang + QLatin1Char(':') + k));
                QCOMPARE(placeholdersIn(cs), placeholdersIn(k));
            }
        }
    }
}

void OproDisksTests::windowLoadsNavigatesAllTabsDialogsAndPickerWithoutWarnings() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator(langFile);
    Theme theme(tmp.filePath(QStringLiteral("missing_theme")));
    DisksBackend::Dependencies deps;
    deps.autoLoad = false;
    DisksBackend backend(deps, nullptr);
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
    QCOMPARE(backend.activeTab(), QStringLiteral("drives"));
    QVERIFY(triggerShortcut(root, QStringLiteral("3")));
    QCOMPARE(backend.activeTab(), QStringLiteral("analyzer"));
    QVERIFY(triggerShortcut(root, QStringLiteral("4")));
    QCOMPARE(backend.activeTab(), QStringLiteral("health"));
    QVERIFY(triggerShortcut(root, QStringLiteral("5")));
    QCOMPARE(backend.activeTab(), QStringLiteral("flasher"));
    QVERIFY(triggerShortcut(root, QStringLiteral("1")));
    QCOMPARE(backend.activeTab(), QStringLiteral("overview"));

    QVERIFY(triggerShortcut(root, QStringLiteral("L")));
    QVERIFY(backend.logDrawerOpen());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QVERIFY(!backend.logDrawerOpen());

    QVERIFY(triggerShortcut(root, QStringLiteral("?")));
    auto *helpDlg = root->findChild<QObject *>(QStringLiteral("helpDialog"));
    QVERIFY(helpDlg);
    QTRY_VERIFY(helpDlg->property("opened").toBool());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QTRY_VERIFY(!helpDlg->property("visible").toBool());

    if (QObject *navTab = root->findChild<QObject *>(QStringLiteral("nav_overview"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(navTab))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }
    if (QObject *sf = root->findChild<QObject *>(QStringLiteral("driveSearchField"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(sf))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }

    filePicker.nextError = QStringLiteral("Portal offline");
    filePicker.pickFile(QStringLiteral("pickIsoImage"), QStringLiteral("Pick"), QString());
    QVERIFY(backend.statusBannerError());
    QCOMPARE(backend.statusBanner(), QStringLiteral("Portal offline"));
    backend.clearBanner();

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

QTEST_MAIN(OproDisksTests)
#include "opro_disks_tests.moc"
