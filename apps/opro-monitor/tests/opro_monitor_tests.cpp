#include <QAccessible>
#include <QAccessibleInterface>
#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeySequence>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlError>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSet>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "monitorbackend.h"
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
        if (QKeySequence(obj->property("sequence").toString()) == target) {
            return QMetaObject::invokeMethod(obj, "activated");
        }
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

class OproMonitorTests : public QObject {
    Q_OBJECT

private slots:
    void validatorsAndFormatters();
    void parsesProcStatMeminfoDiskstatsAndNetDev();
    void scansProcProcessesIncludingSpacesAndParens();
    void parsesSystemctlUnitsUnitFilesAndSsPorts();
    void dispatchesProcessSignalsReniceServiceActionsAndReportExport();
    void themeAndTranslatorSmoke();
    void englishCatalogListsEveryString();
    void catalogsMatchTheEnglishOne();
    void windowLoadsNavigatesAllTabsAndDialogsWithoutWarnings();
};

void OproMonitorTests::validatorsAndFormatters() {
    QVERIFY(!MonitorBackend::isValidPidForSignal(0));
    QVERIFY(!MonitorBackend::isValidPidForSignal(1));
    QVERIFY(!MonitorBackend::isValidPidForSignal(-15));
    QVERIFY(MonitorBackend::isValidPidForSignal(2));
    QVERIFY(MonitorBackend::isValidPidForSignal(4242));

    QVERIFY(MonitorBackend::isValidNiceValue(-20));
    QVERIFY(MonitorBackend::isValidNiceValue(0));
    QVERIFY(MonitorBackend::isValidNiceValue(19));
    QVERIFY(!MonitorBackend::isValidNiceValue(-21));
    QVERIFY(!MonitorBackend::isValidNiceValue(20));

    QVERIFY(MonitorBackend::isValidServiceUnit(QStringLiteral("pipewire.service")));
    QVERIFY(MonitorBackend::isValidServiceUnit(QStringLiteral("getty@tty1.service")));
    QVERIFY(MonitorBackend::isValidServiceUnit(QStringLiteral("dbus-broker.service")));
    QVERIFY(!MonitorBackend::isValidServiceUnit(QString()));
    QVERIFY(!MonitorBackend::isValidServiceUnit(QStringLiteral("-evil.service")));
    QVERIFY(!MonitorBackend::isValidServiceUnit(QStringLiteral("../evil.service")));
    QVERIFY(!MonitorBackend::isValidServiceUnit(QStringLiteral("foo bar.service")));
    QVERIFY(!MonitorBackend::isValidServiceUnit(QStringLiteral("bash.sh")));

    QVERIFY(MonitorBackend::isValidServiceAction(QStringLiteral("start")));
    QVERIFY(MonitorBackend::isValidServiceAction(QStringLiteral("stop")));
    QVERIFY(MonitorBackend::isValidServiceAction(QStringLiteral("restart")));
    QVERIFY(!MonitorBackend::isValidServiceAction(QStringLiteral("mask")));

    QVERIFY(MonitorBackend::isPhysicalDiskName(QStringLiteral("nvme0n1")));
    QVERIFY(!MonitorBackend::isPhysicalDiskName(QStringLiteral("nvme0n1p1")));
    QVERIFY(MonitorBackend::isPhysicalDiskName(QStringLiteral("sda")));
    QVERIFY(!MonitorBackend::isPhysicalDiskName(QStringLiteral("sda2")));
    QVERIFY(MonitorBackend::isPhysicalDiskName(QStringLiteral("vda")));
    QVERIFY(!MonitorBackend::isPhysicalDiskName(QStringLiteral("loop0")));
    QVERIFY(!MonitorBackend::isPhysicalDiskName(QStringLiteral("zram0")));
}

void OproMonitorTests::parsesProcStatMeminfoDiskstatsAndNetDev() {
    const QString statText = QStringLiteral(
        "cpu  1000 10 200 8000 50 5 15 0 0 0\n"
        "cpu0 500 5 100 4000 25 2 8 0 0 0\n"
        "cpu1 500 5 100 4000 25 3 7 0 0 0\n"
        "intr 12345\n");
    const auto st = MonitorBackend::parseProcStat(statText);
    QVERIFY(st.valid);
    QCOMPARE(st.cores.size(), 2);
    QCOMPARE(st.aggregate.active(), 1230ULL);
    QCOMPARE(st.aggregate.total(), 9280ULL);

    const QString memText = QStringLiteral(
        "MemTotal:       16384000 kB\n"
        "MemFree:         2000000 kB\n"
        "MemAvailable:    8192000 kB\n"
        "SwapTotal:       4194304 kB\n"
        "SwapFree:        3145728 kB\n");
    const auto mem = MonitorBackend::parseProcMeminfo(memText);
    QVERIFY(mem.valid);
    QCOMPARE(mem.totalBytes, 16384000LL * 1024LL);
    QCOMPARE(mem.availableBytes, 8192000LL * 1024LL);
    QCOMPARE(mem.usedBytes, 8192000LL * 1024LL);
    QCOMPARE(mem.swapTotalBytes, 4194304LL * 1024LL);
    QCOMPARE(mem.swapUsedBytes, 1048576LL * 1024LL);

    const QString diskText = QStringLiteral(
        " 259       0 nvme0n1 100 0 2000 10 50 0 1000 5 0 10 15\n"
        " 259       1 nvme0n1p1 100 0 2000 10 50 0 1000 5 0 10 15\n"
        "   7       0 loop0 10 0 500 1 0 0 0 0 0 0 0\n");
    const auto d = MonitorBackend::parseProcDiskstats(diskText);
    QCOMPARE(d.readSectors, 2000ULL);
    QCOMPARE(d.writeSectors, 1000ULL);

    const QString netText = QStringLiteral(
        "Inter-|\n"
        " face |bytes\n"
        "    lo: 999999 0 0 0 0 0 0 0 999999 0 0 0 0 0 0 0\n"
        " wlan0: 120000 10 0 0 0 0 0 0 45000 5 0 0 0 0 0 0\n");
    const auto net = MonitorBackend::parseProcNetDev(netText);
    QCOMPARE(net.rxBytes, 120000ULL);
    QCOMPARE(net.txBytes, 45000ULL);
    QCOMPARE(net.primaryInterface, QStringLiteral("wlan0"));

    QCOMPARE(MonitorBackend::parseProcUptime(QStringLiteral("3661.45 12000.0\n")), 3661LL);
    QCOMPARE(MonitorBackend::parseProcLoadavg(QStringLiteral("0.45 0.62 0.71 2/540 9999\n")),
             QStringLiteral("0.45  0.62  0.71"));

    const QString cpuinfo = QStringLiteral(
        "processor\t: 0\nmodel name\t: Intel Core Ultra 7\ncpu MHz\t\t: 2400.000\n"
        "processor\t: 1\nmodel name\t: Intel Core Ultra 7\ncpu MHz\t\t: 3600.000\n");
    QCOMPARE(MonitorBackend::parseCpuModel(cpuinfo), QStringLiteral("Intel Core Ultra 7"));
    QVERIFY(qFuzzyCompare(MonitorBackend::parseCpuFreqGhz(cpuinfo), 3.0));

    const auto uids = MonitorBackend::parseEtcPasswd(QStringLiteral("root:x:0:0::/root:/bin/bash\nalice:x:1000:1000::/home/alice:/bin/zsh\n"));
    QCOMPARE(uids.value(0), QStringLiteral("root"));
    QCOMPARE(uids.value(1000), QStringLiteral("alice"));
}

void OproMonitorTests::scansProcProcessesIncludingSpacesAndParens() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString procRoot = tmp.filePath(QStringLiteral("proc"));

    const auto writeProc = [&](int pid, const QString &comm, char state, int ppid, int niceVal, int threads, qint64 rssPages, int uid, const QByteArray &cmdline) {
        const QString dir = procRoot + QStringLiteral("/") + QString::number(pid);
        QVERIFY(QDir().mkpath(dir));
        // Fields: 1=pid 2=(comm) 3=state 4=ppid ... 14=utime 15=stime ... 19=nice 20=threads 21=0 22=starttime 23=vsize 24=rss
        const QString statLine = QStringLiteral("%1 (%2) %3 %4 1 1 0 -1 4194304 10 0 2 0 150 50 0 0 20 %5 %6 0 12345 100000 %7 0")
                                     .arg(pid)
                                     .arg(comm)
                                     .arg(QChar(state))
                                     .arg(ppid)
                                     .arg(niceVal)
                                     .arg(threads)
                                     .arg(rssPages);
        QVERIFY(writeTextFile(dir + QStringLiteral("/stat"), statLine));
        QVERIFY(writeTextFile(dir + QStringLiteral("/status"), QStringLiteral("Name:\t%1\nUid:\t%2\t%2\t%2\t%2\n").arg(comm).arg(uid)));
        QFile cf(dir + QStringLiteral("/cmdline"));
        QVERIFY(cf.open(QIODevice::WriteOnly));
        cf.write(cmdline);
        cf.close();
    };

    writeProc(1, QStringLiteral("systemd"), 'S', 0, 0, 1, 500, 0, QByteArray("/sbin/systemd\0--system", 22));
    writeProc(4242, QStringLiteral("Web Content (1)"), 'R', 4000, -5, 12, 4096, 1000, QByteArray("/usr/lib/browser\0--contentproc", 30));

    QHash<int, QString> uidMap;
    uidMap.insert(0, QStringLiteral("root"));
    uidMap.insert(1000, QStringLiteral("alice"));

    const auto list = MonitorBackend::scanProcesses(procRoot, uidMap, QStringLiteral("alice"), 4096);
    QCOMPARE(list.size(), 2);

    MonitorBackend::ProcProcessRaw browser;
    for (const auto &p : list) {
        if (p.pid == 4242)
            browser = p;
    }
    QCOMPARE(browser.pid, 4242);
    QCOMPARE(browser.name, QStringLiteral("Web Content (1)"));
    QCOMPARE(browser.ppid, 4000);
    QCOMPARE(browser.state, QStringLiteral("R"));
    QCOMPARE(browser.nice, -5);
    QCOMPARE(browser.threads, 12);
    QCOMPARE(browser.rssBytes, 4096LL * 4096LL);
    QCOMPARE(browser.procTicks, 200ULL);
    QCOMPARE(browser.user, QStringLiteral("alice"));
    QVERIFY(browser.isMine);
    QCOMPARE(browser.command, QStringLiteral("/usr/lib/browser --contentproc"));
}

void OproMonitorTests::parsesSystemctlUnitsUnitFilesAndSsPorts() {
    const QString unitsOut = QStringLiteral(
        "  pipewire.service   loaded active   running PipeWire Multimedia Service\n"
        "● broken.service     loaded failed   failed  Broken Test Service\n");
    const QVariantList units = MonitorBackend::parseSystemctlUnits(unitsOut, QStringLiteral("user"));
    QCOMPARE(units.size(), 2);
    QCOMPARE(units[0].toMap().value(QStringLiteral("unit")).toString(), QStringLiteral("pipewire.service"));
    QVERIFY(!units[0].toMap().value(QStringLiteral("isFailed")).toBool());
    QCOMPARE(units[1].toMap().value(QStringLiteral("unit")).toString(), QStringLiteral("broken.service"));
    QCOMPARE(units[1].toMap().value(QStringLiteral("active")).toString(), QStringLiteral("failed"));
    QVERIFY(units[1].toMap().value(QStringLiteral("isFailed")).toBool());

    const QString unitFilesOut = QStringLiteral(
        "bluetooth.service                            enabled  enabled\n"
        "getty@.service                               enabled  enabled\n"
        "dbus-broker.service                          disabled enabled\n"
        "at-spi-dbus-bus.service                      static   -\n");
    const QVariantList files = MonitorBackend::parseSystemctlUnitFiles(unitFilesOut, QStringLiteral("system"));
    QCOMPARE(files.size(), 4);
    QVERIFY(files[0].toMap().value(QStringLiteral("toggleable")).toBool());
    QVERIFY(files[0].toMap().value(QStringLiteral("enabled")).toBool());
    QVERIFY(!files[1].toMap().value(QStringLiteral("toggleable")).toBool()); // template @.service
    QVERIFY(files[2].toMap().value(QStringLiteral("toggleable")).toBool());
    QVERIFY(!files[2].toMap().value(QStringLiteral("enabled")).toBool());
    QVERIFY(!files[3].toMap().value(QStringLiteral("toggleable")).toBool()); // static

    const QString ssOut = QStringLiteral(
        "Netid State  Recv-Q Send-Q Local Address:Port Peer Address:PortProcess\n"
        "tcp   LISTEN 0      128    127.0.0.1:631       0.0.0.0:*     users:((\"cupsd\",pid=388,fd=7))\n"
        "tcp   LISTEN 0      4096   *:22                *:*\n"
        "udp   UNCONN 0      0      [::1]:5353          [::]:*        users:((\"avahi\",pid=512,fd=9))\n");
    const QVariantList ports = MonitorBackend::parseSsPorts(ssOut);
    QCOMPARE(ports.size(), 3);
    QCOMPARE(ports[0].toMap().value(QStringLiteral("port")).toInt(), 631);
    QCOMPARE(ports[0].toMap().value(QStringLiteral("process")).toString(), QStringLiteral("cupsd"));
    QCOMPARE(ports[0].toMap().value(QStringLiteral("pid")).toInt(), 388);
    QCOMPARE(ports[1].toMap().value(QStringLiteral("port")).toInt(), 22);
    QCOMPARE(ports[1].toMap().value(QStringLiteral("pid")).toInt(), 0);
    QCOMPARE(ports[2].toMap().value(QStringLiteral("proto")).toString(), QStringLiteral("udp"));
    QCOMPARE(ports[2].toMap().value(QStringLiteral("address")).toString(), QStringLiteral("::1"));
}

void OproMonitorTests::dispatchesProcessSignalsReniceServiceActionsAndReportExport() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString proc = tmp.filePath(QStringLiteral("proc"));
    const QString sys = tmp.filePath(QStringLiteral("sys"));
    const QString passwd = tmp.filePath(QStringLiteral("passwd"));
    QVERIFY(writeTextFile(passwd, QStringLiteral("root:x:0:0::/root:/bin/bash\nalice:x:1000:1000::/home/alice:/bin/zsh\n")));
    QVERIFY(writeTextFile(proc + QStringLiteral("/stat"), QStringLiteral("cpu 100 0 50 850 0 0 0 0 0 0\ncpu0 100 0 50 850 0 0 0 0 0 0\n")));
    QVERIFY(writeTextFile(proc + QStringLiteral("/meminfo"), QStringLiteral("MemTotal: 8192000 kB\nMemAvailable: 4096000 kB\n")));
    QVERIFY(writeTextFile(proc + QStringLiteral("/cpuinfo"), QStringLiteral("model name\t: Test CPU\ncpu MHz\t\t: 3200\n")));
    QVERIFY(writeTextFile(proc + QStringLiteral("/uptime"), QStringLiteral("120.5 240.0\n")));
    QVERIFY(writeTextFile(proc + QStringLiteral("/loadavg"), QStringLiteral("0.10 0.20 0.30 1/20 120\n")));
    QVERIFY(writeTextFile(proc + QStringLiteral("/diskstats"), QStringLiteral("259 0 nvme0n1 10 0 100 1 5 0 50 1 0 1 2\n")));
    QVERIFY(writeTextFile(proc + QStringLiteral("/net/dev"), QStringLiteral("eth0: 1000 1 0 0 0 0 0 0 500 1 0 0 0 0 0 0\n")));

    const auto makeProc = [&](int pid, const QString &comm, int niceVal, int uid) {
        const QString d = proc + QStringLiteral("/") + QString::number(pid);
        QVERIFY(QDir().mkpath(d));
        QVERIFY(writeTextFile(d + QStringLiteral("/stat"),
                              QStringLiteral("%1 (%2) S 1 1 1 0 -1 0 0 0 0 0 10 5 0 0 20 %3 1 0 99 10000 1024 0")
                                  .arg(pid).arg(comm).arg(niceVal)));
        QVERIFY(writeTextFile(d + QStringLiteral("/status"), QStringLiteral("Uid:\t%1\t%1\t%1\t%1\n").arg(uid)));
        QVERIFY(writeTextFile(d + QStringLiteral("/cmdline"), comm));
    };
    makeProc(1, QStringLiteral("systemd"), 0, 0);
    makeProc(101, QStringLiteral("root-daemon"), 0, 0);
    makeProc(4242, QStringLiteral("my-worker"), 0, 1000);

    QVERIFY(QDir().mkpath(sys + QStringLiteral("/class/drm/card1/device")));
    QVERIFY(writeTextFile(sys + QStringLiteral("/class/drm/card1/device/vendor"), QStringLiteral("0x8086\n")));
    QVERIFY(writeTextFile(sys + QStringLiteral("/class/drm/card1/gt_cur_freq_mhz"), QStringLiteral("450\n")));
    QVERIFY(writeTextFile(sys + QStringLiteral("/class/drm/card1/gt_max_freq_mhz"), QStringLiteral("1200\n")));
    QVERIFY(QDir().mkpath(sys + QStringLiteral("/class/hwmon/hwmon0")));
    QVERIFY(writeTextFile(sys + QStringLiteral("/class/hwmon/hwmon0/name"), QStringLiteral("coretemp\n")));
    QVERIFY(writeTextFile(sys + QStringLiteral("/class/hwmon/hwmon0/temp1_label"), QStringLiteral("Package id 0\n")));
    QVERIFY(writeTextFile(sys + QStringLiteral("/class/hwmon/hwmon0/temp1_input"), QStringLiteral("52000\n")));

    struct RecordedCall {
        QString program;
        QStringList args;
        bool operator==(const RecordedCall &other) const {
            return program == other.program && args == other.args;
        }
    };
    QList<RecordedCall> calls;

    MonitorBackend::Dependencies deps;
    deps.procPath = proc;
    deps.sysPath = sys;
    deps.passwdPath = passwd;
    deps.currentUser = QStringLiteral("alice");
    deps.autoStartTimer = false;
    deps.runAsync = [&](const QString &prog, const QStringList &args, std::function<void(const MonitorBackend::CommandResult &)> cb) {
        calls.append({prog, args});
        MonitorBackend::CommandResult res;
        if (prog == QLatin1String("journalctl"))
            res.stdOut = QStringLiteral("Dec 27 12:00:00 host pipewire[42]: Started");
        else if (args.contains(QStringLiteral("list-units")))
            res.stdOut = QStringLiteral("pipewire.service loaded active running PipeWire");
        else if (args.contains(QStringLiteral("list-unit-files")))
            res.stdOut = QStringLiteral("bluetooth.service enabled enabled");
        else if (prog == QLatin1String("ss"))
            res.stdOut = QStringLiteral("tcp LISTEN 0 128 127.0.0.1:8080 0.0.0.0:* users:((\"node\",pid=4242,fd=10))");
        cb(res);
    };

    MonitorBackend backend(deps, nullptr);
    QVERIFY(backend.gpuAvailable());
    QCOMPARE(backend.gpuName(), QStringLiteral("Intel Graphics"));
    QCOMPARE(backend.gpuFreqMhz(), 450);
    QCOMPARE(backend.cpuTempC(), 52.0);
    QCOMPARE(backend.totalProcessCount(), 3);

    // Refuses protected PID 1
    backend.terminateProcess(1);
    QVERIFY(backend.statusBannerError());
    QVERIFY(calls.isEmpty());

    // User-owned process sends direct kill -TERM
    backend.terminateProcess(4242);
    QCOMPARE(calls.last().program, QStringLiteral("kill"));
    QCOMPARE(calls.last().args, (QStringList{QStringLiteral("-TERM"), QStringLiteral("4242")}));
    QVERIFY(!backend.statusBannerError());

    // Root-owned process elevates via pkexec kill -KILL
    backend.killProcess(101);
    QCOMPARE(calls.last().program, QStringLiteral("pkexec"));
    QCOMPARE(calls.last().args, (QStringList{QStringLiteral("kill"), QStringLiteral("-KILL"), QStringLiteral("101")}));

    // Raising nice uses direct renice; lowering below current uses pkexec
    backend.reniceProcess(4242, 10);
    QCOMPARE(calls.last().program, QStringLiteral("renice"));
    QCOMPARE(calls.last().args, (QStringList{QStringLiteral("-n"), QStringLiteral("10"), QStringLiteral("-p"), QStringLiteral("4242")}));
    backend.reniceProcess(4242, -5);
    QCOMPARE(calls.last().program, QStringLiteral("pkexec"));
    QCOMPARE(calls.last().args.first(), QStringLiteral("renice"));

    // Services + journal + startup toggle
    backend.controlService(QStringLiteral("pipewire.service"), QStringLiteral("user"), QStringLiteral("restart"));
    QVERIFY(calls.contains(RecordedCall{QStringLiteral("systemctl"), {QStringLiteral("--user"), QStringLiteral("restart"), QStringLiteral("pipewire.service")}}));

    backend.selectService(QStringLiteral("pipewire.service"), QStringLiteral("user"));
    QVERIFY(backend.journalText().contains(QStringLiteral("Started")));

    backend.setStartupEnabled(QStringLiteral("bluetooth.service"), QStringLiteral("system"), false);
    QVERIFY(calls.contains(RecordedCall{QStringLiteral("pkexec"), {QStringLiteral("systemctl"), QStringLiteral("--system"), QStringLiteral("disable"), QStringLiteral("bluetooth.service")}}));

    backend.refreshPorts();
    QCOMPARE(backend.totalPortCount(), 1);

    const QString snapPath = tmp.filePath(QStringLiteral("out/snapshot.txt"));
    const QString written = backend.exportSnapshot(snapPath);
    QCOMPARE(written, snapPath);
    QFile snapFile(snapPath);
    QVERIFY(snapFile.open(QIODevice::ReadOnly));
    const QString content = QString::fromUtf8(snapFile.readAll());
    QVERIFY(content.contains(QStringLiteral("Test CPU")));
    QVERIFY(content.contains(QStringLiteral("my-worker")));
    QVERIFY(content.contains(QStringLiteral("127.0.0.1:8080")));
}

void OproMonitorTests::themeAndTranslatorSmoke() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());

    const QString themeDir = tmp.filePath(QStringLiteral("current"));
    QVERIFY(writeTextFile(themeDir + QStringLiteral("/theme/colors.toml"),
                          QStringLiteral("accent = \"#7aa2f7\"\nbackground = \"#1a1b26\"\nforeground = \"#c0caf5\"\nred = \"#f7768e\"\n")));

    const QString fakeHyprctl = tmp.filePath(QStringLiteral("hyprctl"));
    QVERIFY(writeTextFile(fakeHyprctl,
                          QStringLiteral("#!/bin/sh\necho '{\"int\": 10}'\n"),
                          QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));

    const QString sockPath = tmp.filePath(QStringLiteral("hypr.sock"));
    QLocalServer server;
    QVERIFY(server.listen(sockPath));

    Theme theme(themeDir, nullptr, fakeHyprctl, sockPath);
    QTRY_COMPARE(theme.radius(), 10);
    QCOMPARE(theme.accent(), QColor(QStringLiteral("#7aa2f7")));
    QVERIFY(!theme.light());

    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    Translator translator(langFile);
    QCOMPARE(translator.language(), QStringLiteral("en"));
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::LeftToRight);

    QSignalSpy langSpy(&translator, &Translator::changed);
    QVERIFY(writeTextFile(langFile, QStringLiteral("ar\n")));
    QTRY_VERIFY(langSpy.count() >= 1);
    QCOMPARE(translator.language(), QStringLiteral("ar"));
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::RightToLeft);

    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("en"));
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::LeftToRight);
}

void OproMonitorTests::englishCatalogListsEveryString() {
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

void OproMonitorTests::catalogsMatchTheEnglishOne() {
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
                    for (const QString &form : {QStringLiteral("zero"), QStringLiteral("one"), QStringLiteral("two"), QStringLiteral("few"), QStringLiteral("many"), QStringLiteral("other")})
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

void OproMonitorTests::windowLoadsNavigatesAllTabsAndDialogsWithoutWarnings() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator(langFile);
    Theme theme(tmp.filePath(QStringLiteral("missing_theme")));

    MonitorBackend::Dependencies deps;
    deps.autoStartTimer = false;
    deps.runAsync = [](const QString &prog, const QStringList &args, std::function<void(const MonitorBackend::CommandResult &)> cb) {
        MonitorBackend::CommandResult res;
        if (args.contains(QStringLiteral("list-units")))
            res.stdOut = QStringLiteral("demo.service loaded active running Demo Service");
        else if (args.contains(QStringLiteral("list-unit-files")))
            res.stdOut = QStringLiteral("demo.service enabled enabled");
        else if (prog == QLatin1String("ss"))
            res.stdOut = QStringLiteral("tcp LISTEN 0 128 127.0.0.1:9000 0.0.0.0:* users:((\"demo\",pid=2,fd=3))");
        cb(res);
    };
    MonitorBackend backend(deps, nullptr);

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
    QCOMPARE(backend.activeTab(), QStringLiteral("processes"));
    QVERIFY(triggerShortcut(root, QStringLiteral("3")));
    QCOMPARE(backend.activeTab(), QStringLiteral("services"));
    QVERIFY(triggerShortcut(root, QStringLiteral("4")));
    QCOMPARE(backend.activeTab(), QStringLiteral("ports"));
    QVERIFY(triggerShortcut(root, QStringLiteral("5")));
    QCOMPARE(backend.activeTab(), QStringLiteral("startup"));
    QVERIFY(triggerShortcut(root, QStringLiteral("1")));
    QCOMPARE(backend.activeTab(), QStringLiteral("performance"));

    QVERIFY(triggerShortcut(root, QStringLiteral("Space")));
    QVERIFY(backend.paused());
    QVERIFY(triggerShortcut(root, QStringLiteral("Space")));
    QVERIFY(!backend.paused());

    QVERIFY(triggerShortcut(root, QStringLiteral("?")));
    auto *helpDlg = root->findChild<QObject *>(QStringLiteral("helpDialog"));
    QVERIFY(helpDlg);
    QTRY_VERIFY(helpDlg->property("opened").toBool());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QTRY_VERIFY(!helpDlg->property("opened").toBool());

    // Open Process Inspector dialog as well to ensure zero QML warnings inside dialogs.
    auto *procDlg = root->findChild<QObject *>(QStringLiteral("processDialog"));
    QVERIFY(procDlg);
    QVERIFY(QMetaObject::invokeMethod(procDlg, "open"));
    QTRY_VERIFY(procDlg->property("opened").toBool());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QTRY_VERIFY(!procDlg->property("opened").toBool());

    if (QObject *navTab = root->findChild<QObject *>(QStringLiteral("nav_overview"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(navTab))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }
    if (QObject *sf = root->findChild<QObject *>(QStringLiteral("processSearchField"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(sf))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }

    // Live language swap to RTL Arabic and French with zero QML warnings.
    QVERIFY(writeTextFile(langFile, QStringLiteral("ar\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("ar"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("fr\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("fr"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("en"));

    QVERIFY(triggerShortcut(root, QStringLiteral("Ctrl+E")));
    // When nextPath is set beforehand, Ctrl+E writes directly through filePicker -> exportSnapshot.
    const QString snapPath = tmp.filePath(QStringLiteral("picked-monitor.txt"));
    filePicker.nextPath = snapPath;
    QVERIFY(triggerShortcut(root, QStringLiteral("Ctrl+E")));
    QVERIFY(QFileInfo::exists(snapPath));

    for (const QQmlError &err : qmlWarnings) {
        qWarning() << "Unexpected QML warning:" << err.toString();
    }
    QVERIFY(qmlWarnings.isEmpty());
}

QTEST_MAIN(OproMonitorTests)
#include "opro_monitor_tests.moc"
