#include <QAccessible>
#include <QAccessibleInterface>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

#include "devicesbackend.h"
#include "portalfilepicker.h"
#include "serialmonitor.h"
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

bool writeFile(const QString &path, const QByteArray &contents) {
    QFileInfo info(path);
    QDir().mkpath(info.absolutePath());
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

QQuickItem *findItem(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = findItem(child, name))
            return found;
    }
    return nullptr;
}

struct RecordedCmd {
    QString program;
    QStringList args;
};

} // namespace

class OproDevicesTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void validatorsRejectUnsafeInputs() {
        QVERIFY(DevicesBackend::isValidSerialPortName("ttyACM0"));
        QVERIFY(DevicesBackend::isValidSerialPortName("ttyUSB12"));
        QVERIFY(DevicesBackend::isValidSerialPortName("ttyS4"));
        QVERIFY(!DevicesBackend::isValidSerialPortName("tty0"));
        QVERIFY(!DevicesBackend::isValidSerialPortName("ttyUSB0;id"));

        QVERIFY(SerialMonitor::isValidSerialPath("/dev/ttyUSB0"));
        QVERIFY(SerialMonitor::isValidSerialPath("/dev/serial/by-id/usb-FTDI_FT232R-if00-port0"));
        QVERIFY(!SerialMonitor::isValidSerialPath("/dev/ttyUSB0 && rm"));
        QVERIFY(!SerialMonitor::isValidSerialPath("/etc/passwd"));
        QVERIFY(!SerialMonitor::isValidSerialPath("/dev/serial/by-id/../../etc/shadow"));

        QVERIFY(DevicesBackend::isValidUsbBusId("1-2"));
        QVERIFY(DevicesBackend::isValidUsbBusId("2-3.1.4"));
        QVERIFY(!DevicesBackend::isValidUsbBusId("usb1"));
        QVERIFY(!DevicesBackend::isValidUsbBusId("1-2;touch"));

        QVERIFY(DevicesBackend::isValidBlockPath("/dev/nvme0n1p2"));
        QVERIFY(!DevicesBackend::isValidBlockPath("/dev/sda;reboot"));
        QVERIFY(DevicesBackend::isValidMacAddress("AA:BB:CC:11:22:33"));
        QVERIFY(!DevicesBackend::isValidMacAddress("AA:BB:ZZ:11:22:33"));
        QVERIFY(DevicesBackend::isValidUsername("sa"));
        QVERIFY(!DevicesBackend::isValidUsername("sa;id"));
    }

    void scansSysfsSerialPortsAndFiltersPhantomTtyS() {
        QTemporaryDir dir;
        const QString sys = dir.path() + "/sys";
        const QString dev = dir.path() + "/dev";

        // 1) FTDI USB0 under usb1/1-3/1-3:1.0
        QVERIFY(writeFile(sys + "/devices/usb1/1-3/idVendor", "0403\n"));
        QVERIFY(writeFile(sys + "/devices/usb1/1-3/idProduct", "6001\n"));
        QVERIFY(writeFile(sys + "/devices/usb1/1-3/manufacturer", "FTDI\n"));
        QVERIFY(writeFile(sys + "/devices/usb1/1-3/product", "FT232R USB UART\n"));
        QVERIFY(writeFile(sys + "/devices/usb1/1-3/serial", "A1B2C3\n"));
        QDir().mkpath(sys + "/devices/usb1/1-3/1-3:1.0");
        QDir().mkpath(sys + "/bus/usb/drivers/ftdi_sio");
        QDir().mkpath(sys + "/class/tty/ttyUSB0");
        QFile::link(sys + "/devices/usb1/1-3/1-3:1.0", sys + "/class/tty/ttyUSB0/device");
        QFile::link(sys + "/bus/usb/drivers/ftdi_sio", sys + "/devices/usb1/1-3/1-3:1.0/driver");

        // 2) Real Intel SOL UART ttyS4 (type=4) and phantom ttyS0 (type=0)
        QDir().mkpath(sys + "/devices/pci0/ttyS4dev");
        QDir().mkpath(sys + "/class/tty/ttyS4");
        QVERIFY(writeFile(sys + "/class/tty/ttyS4/type", "4\n"));
        QFile::link(sys + "/devices/pci0/ttyS4dev", sys + "/class/tty/ttyS4/device");

        QDir().mkpath(sys + "/devices/pci0/ttyS0dev");
        QDir().mkpath(sys + "/class/tty/ttyS0");
        QVERIFY(writeFile(sys + "/class/tty/ttyS0/type", "0\n"));
        QFile::link(sys + "/devices/pci0/ttyS0dev", sys + "/class/tty/ttyS0/device");

        // /dev markers & stable by-id symlink
        QVERIFY(writeFile(dev + "/ttyUSB0", ""));
        QVERIFY(writeFile(dev + "/ttyS4", ""));
        QDir().mkpath(dev + "/serial/by-id");
        QFile::link("../../ttyUSB0", dev + "/serial/by-id/usb-FTDI_FT232R_A1B2C3-if00-port0");

        const QVariantList ports = DevicesBackend::scanSerialPorts(
            sys, dev, [](const QString &p) { return p.endsWith("/ttyUSB0"); });
        QCOMPARE(ports.size(), 2);

        const QVariantMap usb0 = ports[0].toMap();
        QCOMPARE(usb0.value("name").toString(), QString("ttyUSB0"));
        QCOMPARE(usb0.value("chip").toString(), QString("FTDI FT232R"));
        QCOMPARE(usb0.value("driver").toString(), QString("ftdi_sio"));
        QCOMPARE(usb0.value("vidPid").toString(), QString("0403:6001"));
        QCOMPARE(usb0.value("accessible").toBool(), true);
        QVERIFY(usb0.value("byId").toString().endsWith("usb-FTDI_FT232R_A1B2C3-if00-port0"));

        const QVariantMap s4 = ports[1].toMap();
        QCOMPARE(s4.value("name").toString(), QString("ttyS4"));
        QCOMPARE(s4.value("chip").toString(), QString("16550A UART"));
        QCOMPARE(s4.value("accessible").toBool(), false);
    }

    void serialMonitorConnectsFormatsHexTimestampsAndModemLines() {
        QList<QByteArray> written;
        QList<QPair<bool, bool>> modemChanges;

        SerialMonitor::Transport tr;
        tr.useSocketNotifier = false;
        tr.openPort = [](const QString &, int, const QString &, QString *, QString *) { return 42; };
        tr.closePort = [](int) {};
        tr.writeBytes = [&written](int, const QByteArray &data, QString *) {
            written.append(data);
            return data.size();
        };
        tr.readBytes = [](int, bool *, QString *) { return QByteArray(); };
        tr.setModemLines = [&modemChanges](int, bool dtr, bool rts) {
            modemChanges.append({dtr, rts});
            return true;
        };

        SerialMonitor mon(tr);
        mon.connectPort("/dev/ttyUSB0", 115200, "8N1");
        QVERIFY(mon.connected());
        QCOMPARE(mon.portPath(), QString("/dev/ttyUSB0"));
        QVERIFY(mon.logText().contains("Connected /dev/ttyUSB0 (115200 8N1)"));

        mon.sendText("AT", "crlf");
        QCOMPARE(written.last(), QByteArray("AT\r\n"));
        QCOMPARE(mon.txBytes(), 4);
        QVERIFY(mon.logText().contains("TX AT"));

        mon.sendHex("41 54 0A");
        QCOMPARE(written.last(), QByteArray("AT\n"));
        QCOMPARE(mon.txBytes(), 7);

        mon.sendHex("ZZ");
        QCOMPARE(mon.errorCode(), QString("invalidHex"));

        mon.setHexView(true);
        mon.setShowTimestamps(false);
        mon.injectIncomingBytes(QByteArray("OK\r\n"));
        QCOMPARE(mon.rxBytes(), 4);
        QVERIFY(mon.logText().contains("4F 4B 0D 0A"));
        QVERIFY(mon.logText().contains("|OK..|"));

        mon.setDtr(false);
        QVERIFY(!mon.dtr());
        mon.pulseReset();
        QVERIFY(!mon.rts());
        QTRY_VERIFY(mon.dtr() && mon.rts());
        QVERIFY(modemChanges.size() >= 3);

        mon.disconnectPort();
        QVERIFY(!mon.connected());
    }

    void scansSysfsUsbCamerasInputPowerAndSensors() {
        QTemporaryDir dir;
        const QString sys = dir.path() + "/sys";

        QVERIFY(writeFile(sys + "/bus/usb/devices/1-2/idVendor", "04e8\n"));
        QVERIFY(writeFile(sys + "/bus/usb/devices/1-2/idProduct", "6860\n"));
        QVERIFY(writeFile(sys + "/bus/usb/devices/1-2/manufacturer", "SAMSUNG\n"));
        QVERIFY(writeFile(sys + "/bus/usb/devices/1-2/product", "SAMSUNG_Android\n"));
        QVERIFY(writeFile(sys + "/bus/usb/devices/1-2/speed", "480\n"));
        QDir().mkpath(sys + "/bus/usb/devices/usb1");
        QVERIFY(writeFile(sys + "/bus/usb/devices/usb1/idVendor", "1d6b\n"));
        QVERIFY(writeFile(sys + "/bus/usb/devices/usb1/idProduct", "0002\n"));
        QVERIFY(writeFile(sys + "/bus/usb/devices/usb1/product", "xHCI Host\n"));

        const QVariantList usbs = DevicesBackend::scanUsbDevices(sys);
        QCOMPARE(usbs.size(), 2);
        QCOMPARE(usbs[0].toMap().value("busId").toString(), QString("1-2"));
        QCOMPARE(usbs[0].toMap().value("isRootHub").toBool(), false);
        QCOMPARE(usbs[1].toMap().value("isRootHub").toBool(), true);

        QVERIFY(writeFile(sys + "/class/video4linux/video0/name", "Integrated Camera\n"));
        QCOMPARE(DevicesBackend::scanCameras(sys).size(), 1);

        QVERIFY(writeFile(sys + "/class/input/event3/device/name", "AT Keyboard\n"));
        QCOMPARE(DevicesBackend::scanInputDevices(sys).size(), 1);

        QVERIFY(writeFile(sys + "/class/power_supply/BAT0/type", "Battery\n"));
        QVERIFY(writeFile(sys + "/class/power_supply/BAT0/capacity", "82\n"));
        QVERIFY(writeFile(sys + "/class/power_supply/BAT0/status", "Charging\n"));
        QCOMPARE(DevicesBackend::scanPowerSupplies(sys).first().toMap().value("capacity").toInt(), 82);

        QVERIFY(writeFile(sys + "/class/hwmon/hwmon0/name", "coretemp\n"));
        QVERIFY(writeFile(sys + "/class/hwmon/hwmon0/temp1_label", "Package id 0\n"));
        QVERIFY(writeFile(sys + "/class/hwmon/hwmon0/temp1_input", "65500\n"));
        QVERIFY(writeFile(sys + "/class/hwmon/hwmon0/temp2_input", "0\n"));
        const QVariantList sensors = DevicesBackend::scanHwmonSensors(sys);
        QCOMPARE(sensors.size(), 1);
        QCOMPARE(sensors[0].toMap().value("metrics").toList().size(), 1);
        QCOMPARE(sensors[0].toMap().value("metrics").toList()[0].toMap().value("valueText").toString(), QString("65.5 °C"));
    }

    void parsesLsblkLspciWpctlNmcliRfkillBluetoothAndFwupd() {
        const QByteArray lsblkJson =
            "{\"blockdevices\":["
            "{\"name\":\"zram0\",\"size\":8000000,\"rm\":false,\"ro\":false},"
            "{\"name\":\"nvme0n1\",\"path\":\"/dev/nvme0n1\",\"model\":\"WDC SN720\",\"size\":512000000000,\"tran\":\"nvme\",\"rm\":false,\"ro\":false,"
            "\"children\":[{\"name\":\"nvme0n1p1\",\"path\":\"/dev/nvme0n1p1\",\"fstype\":\"vfat\",\"size\":536870912,\"mountpoint\":\"/boot\"}]}"
            "]}";
        const QVariantList disks = DevicesBackend::parseLsblkJson(lsblkJson);
        QCOMPARE(disks.size(), 1);
        QCOMPARE(disks[0].toMap().value("mountedCount").toInt(), 1);

        const QString lspciOut =
            "00:02.0 VGA compatible controller [0300]: Intel Corporation UHD Graphics 620 [8086:5917] (rev 07)\n"
            "\tSubsystem: Lenovo Device [17aa:2258]\n"
            "\tKernel driver in use: i915\n"
            "\tKernel modules: i915\n\n"
            "00:16.3 Serial controller [0700]: Intel Corporation SOL [8086:9d3d] (rev 21)\n"
            "\tKernel driver in use: serial\n";
        const QVariantList pci = DevicesBackend::parseLspciNnk(lspciOut);
        QCOMPARE(pci.size(), 2);
        QCOMPARE(pci[0].toMap().value("category").toString(), QString("gpu"));
        QCOMPARE(pci[0].toMap().value("driver").toString(), QString("i915"));
        QCOMPARE(pci[1].toMap().value("category").toString(), QString("usb_serial"));

        // Real lspci -nnk has no blank lines between device blocks
        const QString lspciCompact =
            "00:00.0 Host bridge [0600]: Intel Corporation Host Bridge [8086:5914] (rev 08)\n"
            "\tSubsystem: Lenovo Device [17aa:2258]\n"
            "\tKernel driver in use: skl_uncore\n"
            "00:02.0 VGA compatible controller [0300]: Intel Corporation UHD Graphics 620 [8086:5917] (rev 07)\n"
            "\tSubsystem: Lenovo Device [17aa:2258]\n"
            "\tKernel driver in use: i915\n"
            "02:00.0 Non-Volatile memory controller [0108]: Sandisk Corp PC SN720 NVMe SSD [15b7:5002]\n"
            "\tKernel driver in use: nvme\n";
        const QVariantList pciCompact = DevicesBackend::parseLspciNnk(lspciCompact);
        QCOMPARE(pciCompact.size(), 3);
        QCOMPARE(pciCompact[0].toMap().value("driver").toString(), QString("skl_uncore"));
        QCOMPARE(pciCompact[1].toMap().value("category").toString(), QString("gpu"));
        QCOMPARE(pciCompact[1].toMap().value("driver").toString(), QString("i915"));
        QCOMPARE(pciCompact[2].toMap().value("category").toString(), QString("storage"));
        QCOMPARE(pciCompact[2].toMap().value("driver").toString(), QString("nvme"));

        const QString wpctlOut =
            "Audio\n"
            " ├─ Sinks:\n"
            " │  *   42. Built-in Audio Analog Stereo [vol: 0.65]\n"
            " ├─ Sources:\n"
            " │  *   43. Built-in Mic [vol: 1.00 MUTED]\n"
            "Video\n"
            " ├─ Sources:\n"
            " │      55. Integrated Camera\n";
        const QVariantList audio = DevicesBackend::parseWpctlStatus(wpctlOut);
        QCOMPARE(audio.size(), 2);
        QCOMPARE(audio[0].toMap().value("kind").toString(), QString("sink"));
        QCOMPARE(audio[0].toMap().value("volumePercent").toInt(), 65);
        QCOMPARE(audio[1].toMap().value("muted").toBool(), true);

        const QVariantMap nm = DevicesBackend::parseNmcliDevices("wlp61s0:wifi:connected:HomeNet\n");
        QCOMPARE(nm.value("wlp61s0").toMap().value("connection").toString(), QString("HomeNet"));

        const QVariantList rfk = DevicesBackend::parseRfkillJson(
            "{\"rfkilldevices\":[{\"id\":1,\"type\":\"bluetooth\",\"device\":\"hci0\",\"soft\":\"blocked\",\"hard\":\"unblocked\"}]}");
        QCOMPARE(rfk.size(), 1);
        QCOMPARE(rfk[0].toMap().value("blocked").toBool(), true);

        const QVariantList bts = DevicesBackend::parseBluetoothDevices(
            "Device AA:BB:CC:DD:EE:FF Headphones\nDevice 11:22:33:44:55:66 Mouse\n",
            "Device AA:BB:CC:DD:EE:FF Headphones\n");
        QCOMPARE(bts.size(), 2);
        QCOMPARE(bts[0].toMap().value("connected").toBool(), true);
        QCOMPARE(bts[1].toMap().value("connected").toBool(), false);

        const QVariantList fw = DevicesBackend::parseFwupdmgrJson(
            "{\"Devices\":[{\"Name\":\"System Firmware\",\"Vendor\":\"LENOVO\",\"Version\":\"1.40\",\"Releases\":[{\"Version\":\"1.42\"}]}]}");
        QCOMPARE(fw.size(), 1);
        QCOMPARE(fw[0].toMap().value("updateAvailable").toBool(), true);
    }

    void dispatchesPrivilegedAndUserDeviceActions() {
        QTemporaryDir dir;
        const QString sys = dir.path() + "/sys";
        const QString dev = dir.path() + "/dev";
        const QString groupFile = dir.path() + "/group";
        QVERIFY(writeFile(groupFile, "uucp:x:984:otheruser\n"));

        QList<RecordedCmd> calls;
        DevicesBackend::Dependencies deps;
        deps.sysRoot = sys;
        deps.devRoot = dev;
        deps.etcGroupPath = groupFile;
        deps.currentUser = "alice";
        deps.autoLoadOnStart = false;
        deps.enableHotplugMonitor = false;
        deps.findExecutable = [](const QString &bin) { return "/mock/bin/" + bin; };
        deps.checkReadWriteAccess = [](const QString &) { return true; };
        deps.runAsync = [&calls](const QString &prog, const QStringList &args,
                                 std::function<void(const DevicesBackend::CommandResult &)> done) {
            calls.append({prog, args});
            done({0, {}, {}, {}});
        };

        DevicesBackend backend(deps);
        backend.refreshSerialPorts();
        QVERIFY(!backend.userInUucpGroup());

        backend.grantUucpGroup();
        QCOMPARE(calls.last().program, QString("/mock/bin/pkexec"));
        QCOMPARE(calls.last().args, (QStringList{"usermod", "-aG", "uucp", "alice"}));

        backend.unlockSerialPort("ttyACM0");
        QVERIFY(calls.last().args.contains("/mock/bin/setfacl"));
        QVERIFY(calls.last().args.contains("u:alice:rw"));

        calls.clear();
        backend.reauthorizeUsbDevice("usb1");
        QCOMPARE(calls.size(), 0);
        QCOMPARE(backend.statusCode(), QString("invalidDevice"));

        backend.reauthorizeUsbDevice("1-2");
        QCOMPARE(calls.size(), 1);
        QVERIFY(calls.last().args.last().endsWith("/bus/usb/devices/1-2/authorized"));

        calls.clear();
        backend.mountPartition("/dev/sdb1");
        QCOMPARE(calls.first().program, QString("/mock/bin/udisksctl"));
        QVERIFY(calls.first().args.contains("mount"));

        calls.clear();
        backend.setDefaultAudioNode(42);
        QCOMPARE(calls.first().program, QString("/mock/bin/wpctl"));
        QVERIFY(calls.first().args.contains("42"));

        calls.clear();
        backend.toggleRfkill(1, true);
        QCOMPARE(calls.first().program, QString("/mock/bin/rfkill"));
        QCOMPARE(calls.first().args, (QStringList{"unblock", "1"}));

        const QString reportPath = dir.path() + "/report.md";
        backend.exportHardwareReport(reportPath);
        QFile f(reportPath);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QVERIFY(QString::fromUtf8(f.readAll()).contains("# Opro Hardware & Devices Report"));
    }

    void themeAndTranslatorSmoke() {
        QTemporaryDir dir;
        QVERIFY(writeFile(dir.path() + "/theme/colors.toml", "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        Theme theme(dir.path());
        QCOMPARE(theme.light(), false);

        QVERIFY(writeFile(dir.path() + "/language", "fr\n"));
        Translator translator(dir.path() + "/language");
        QCOMPARE(translator.language(), QString("fr"));
        QCOMPARE(translator.translate("Main", "COM & Serial"), QString("COM & Série"));
    }

    void englishCatalogListsEveryString() {
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsNavigatesAllTabsAndSerialMonitorWithoutWarnings() {
        QTemporaryDir dir;
        QVERIFY(writeFile(dir.path() + "/theme/colors.toml", "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(writeFile(dir.path() + "/language", "en\n"));

        const QString sys = dir.path() + "/sys";
        const QString dev = dir.path() + "/dev";
        QVERIFY(writeFile(sys + "/devices/usb1/1-2/idVendor", "10c4\n"));
        QVERIFY(writeFile(sys + "/devices/usb1/1-2/idProduct", "ea60\n"));
        QVERIFY(writeFile(sys + "/devices/usb1/1-2/product", "CP2102 UART Bridge\n"));
        QDir().mkpath(sys + "/devices/usb1/1-2/1-2:1.0");
        QDir().mkpath(sys + "/class/tty/ttyUSB0");
        QFile::link(sys + "/devices/usb1/1-2/1-2:1.0", sys + "/class/tty/ttyUSB0/device");
        QVERIFY(writeFile(dev + "/ttyUSB0", ""));

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());

        DevicesBackend::Dependencies deps;
        deps.sysRoot = sys;
        deps.devRoot = dev;
        deps.etcGroupPath = dir.path() + "/group";
        deps.autoLoadOnStart = false;
        deps.enableHotplugMonitor = false;
        deps.checkReadWriteAccess = [](const QString &) { return true; };
        deps.findExecutable = [](const QString &) { return QString(); };
        DevicesBackend backend(deps);
        backend.refreshAll();

        SerialMonitor::Transport st;
        st.useSocketNotifier = false;
        st.openPort = [](const QString &, int, const QString &, QString *, QString *) { return 9; };
        st.closePort = [](int) {};
        st.writeBytes = [](int, const QByteArray &d, QString *) { return d.size(); };
        st.readBytes = [](int, bool *, QString *) { return QByteArray(); };
        st.setModemLines = [](int, bool, bool) { return true; };
        SerialMonitor serialMonitor(st);

        TestFilePicker filePicker;
        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &e : errors)
                warnings << e.toString();
        });
        connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("serialMonitor", &serialMonitor);
        engine.rootContext()->setContextProperty("filePicker", &filePicker);
        engine.rootContext()->setContextProperty("initialSection", 0);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *pages = findItem(window->contentItem(), "pages");
        QVERIFY(pages);
        for (int i = 0; i < 8; ++i) {
            QTest::keyClick(window, Qt::Key_1 + i);
            QTRY_COMPARE(pages->property("currentIndex").toInt(), i);
        }

        // Toggle COM & Serial Monitor panel with M key.
        auto *monitorPanel = findItem(window->contentItem(), "serialMonitorPanel");
        QVERIFY(monitorPanel);
        QTest::keyClick(window, Qt::Key_M);
        QTRY_COMPARE(pages->property("currentIndex").toInt(), 1);
        QTRY_VERIFY(monitorPanel->property("visible").toBool());

        // Single-key shortcuts remain disabled while typing inside filterField.
        auto *filterField = findItem(window->contentItem(), "filterField");
        QVERIFY(filterField);
        QTest::keyClick(window, '/');
        QTRY_VERIFY(filterField->property("activeFocus").toBool());
        QTest::keyClick(window, Qt::Key_8);
        QTest::keyClick(window, Qt::Key_Q);
        QCOMPARE(pages->property("currentIndex").toInt(), 1);
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!filterField->property("activeFocus").toBool());

        // Shortcuts dialog & detail dialog open and close without warnings.
        auto *help = window->findChild<QObject *>("helpDialog");
        QVERIFY(help);
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        backend.selectDevice({{"title", "CP2102"}, {"path", "/dev/ttyUSB0"}, {"driver", "cp210x"}});
        auto *detailDlg = window->findChild<QObject *>("detailDialog");
        QVERIFY(detailDlg);
        QMetaObject::invokeMethod(detailDlg, "open");
        QTRY_VERIFY(detailDlg->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!detailDlg->property("visible").toBool());

        auto *nav0 = findItem(window->contentItem(), "nav_0");
        QVERIFY(nav0);
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(nav0))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());

        // Live RTL Arabic switch works cleanly with zero QML warnings.
        QVERIFY(writeFile(dir.path() + "/language", "ar\n"));
        QTRY_COMPARE(translator.language(), QString("ar"));
        QVERIFY(window->property("rightToLeft").toBool());

        const QString pickedReport = dir.path() + "/picked-report.md";
        filePicker.nextPath = pickedReport;
        filePicker.pickSaveFile("exportReport", "Save", "", "report.md");
        QVERIFY(QFileInfo::exists(pickedReport));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void parsesBluetoothControllerAndPairingStates() {
        const QVariantMap ctrlOn = DevicesBackend::parseBluetoothController(
            "\x1B[0;94mController AA:BB:CC:DD:EE:FF (public)\x1B[0m\n"
            "\tName: opro-box\n"
            "\tAlias: Work Laptop\n"
            "\tPowered: yes\n"
            "\tDiscovering: yes\n"
            "\tPairable: yes\n");
        QCOMPARE(ctrlOn.value("available").toBool(), true);
        QCOMPARE(ctrlOn.value("address").toString(), QString("AA:BB:CC:DD:EE:FF"));
        QCOMPARE(ctrlOn.value("name").toString(), QString("Work Laptop"));
        QCOMPARE(ctrlOn.value("powered").toBool(), true);
        QCOMPARE(ctrlOn.value("discovering").toBool(), true);
        QCOMPARE(ctrlOn.value("pairable").toBool(), true);

        const QVariantMap ctrlNone = DevicesBackend::parseBluetoothController("No default controller available\n");
        QCOMPARE(ctrlNone.value("available").toBool(), false);
        QCOMPARE(ctrlNone.value("powered").toBool(), false);

        const QVariantList list = DevicesBackend::parseBluetoothDevices(
            "Device 33:33:33:33:33:33 Nearby Speaker\n"
            "Device 11:22:33:44:55:66 Mouse\n"
            "Device AA:BB:CC:DD:EE:FF Headphones\n",
            "Device 11:22:33:44:55:66 Mouse\nDevice AA:BB:CC:DD:EE:FF Headphones\n",
            "Device AA:BB:CC:DD:EE:FF Headphones\n",
            "Device AA:BB:CC:DD:EE:FF Headphones\n");
        QCOMPARE(list.size(), 3);
        // Sorted: Connected -> Paired -> Nearby
        QCOMPARE(list[0].toMap().value("name").toString(), QString("Headphones"));
        QCOMPARE(list[0].toMap().value("connected").toBool(), true);
        QCOMPARE(list[0].toMap().value("paired").toBool(), true);
        QCOMPARE(list[0].toMap().value("trusted").toBool(), true);
        QCOMPARE(list[0].toMap().value("discovered").toBool(), false);

        QCOMPARE(list[1].toMap().value("name").toString(), QString("Mouse"));
        QCOMPARE(list[1].toMap().value("connected").toBool(), false);
        QCOMPARE(list[1].toMap().value("paired").toBool(), true);
        QCOMPARE(list[1].toMap().value("trusted").toBool(), false);

        QCOMPARE(list[2].toMap().value("name").toString(), QString("Nearby Speaker"));
        QCOMPARE(list[2].toMap().value("paired").toBool(), false);
        QCOMPARE(list[2].toMap().value("discovered").toBool(), true);
    }

    void bluetoothScanPairTrustAndRemoveActions() {
        QTemporaryDir dir;
        QList<RecordedCmd> calls;
        bool holdScanOpen = false;
        std::function<void(const DevicesBackend::CommandResult &)> pendingScanDone;
        bool failPairOnStdoutOnly = false;

        DevicesBackend::Dependencies deps;
        deps.sysRoot = dir.path() + "/sys";
        deps.devRoot = dir.path() + "/dev";
        deps.etcGroupPath = dir.path() + "/group";
        deps.currentUser = "alice";
        deps.autoLoadOnStart = false;
        deps.enableHotplugMonitor = false;
        deps.useExternalScanProcess = false;
        deps.bluetoothScanDurationSec = 10;
        deps.findExecutable = [](const QString &bin) { return "/mock/bin/" + bin; };
        deps.checkReadWriteAccess = [](const QString &) { return true; };
        deps.runAsync = [&](const QString &prog, const QStringList &args,
                            std::function<void(const DevicesBackend::CommandResult &)> done) {
            calls.append({prog, args});
            if (args.contains("scan") && args.contains("on") && holdScanOpen) {
                pendingScanDone = done;
                return;
            }
            if (args.contains("pair") && failPairOnStdoutOnly) {
                done({1, "Failed to pair: org.bluez.Error.AuthenticationCanceled", {}, {}});
                return;
            }
            if (args == QStringList{"show"}) {
                done({0, "Controller AA:BB:CC:DD:EE:FF (public)\n\tAlias: ThinkPad BT\n\tPowered: yes\n\tPairable: yes\n", {}, {}});
                return;
            }
            done({0, {}, {}, {}});
        };

        DevicesBackend backend(deps);
        backend.refreshBluetoothDevices();
        QCOMPARE(backend.bluetoothAvailable(), true);
        QCOMPARE(backend.bluetoothPowered(), true);
        QCOMPARE(backend.bluetoothAdapterName(), QString("ThinkPad BT"));

        // Bad MAC rejected safely before calling bluetoothctl.
        calls.clear();
        backend.pairBluetooth("not-a-mac");
        QCOMPARE(calls.size(), 0);
        QCOMPARE(backend.statusCode(), QString("invalidDevice"));

        // Power toggle off -> calls power off.
        calls.clear();
        backend.toggleBluetoothPower(false);
        QCOMPARE(calls.first().args, (QStringList{"power", "off"}));
        QCOMPARE(backend.statusCode(), QString("btPowerOff"));

        // Start scan (held open), verify scanning state, then stop scan.
        calls.clear();
        holdScanOpen = true;
        backend.startBluetoothScan(12);
        QCOMPARE(backend.bluetoothScanning(), true);
        QCOMPARE(backend.bluetoothScanSecondsLeft(), 12);
        QCOMPARE(calls.first().args, (QStringList{"--timeout", "12", "scan", "on"}));
        backend.stopBluetoothScan();
        QCOMPARE(backend.bluetoothScanning(), false);
        QCOMPARE(backend.statusCode(), QString("btScanStopped"));
        holdScanOpen = false;

        // Pair -> Trust -> Connect chaining.
        calls.clear();
        backend.pairBluetooth("aa:bb:cc:11:22:33");
        QCOMPARE(backend.statusCode(), QString("btPaired"));
        QVERIFY(calls.size() >= 3);
        QCOMPARE(calls[0].args, (QStringList{"--timeout", "12", "pair", "AA:BB:CC:11:22:33"}));
        QCOMPARE(calls[1].args, (QStringList{"trust", "AA:BB:CC:11:22:33"}));
        QCOMPARE(calls[2].args, (QStringList{"connect", "AA:BB:CC:11:22:33"}));

        // Stdout-only failure surfaces human-readable message.
        calls.clear();
        failPairOnStdoutOnly = true;
        backend.pairBluetooth("AA:BB:CC:11:22:33");
        QCOMPARE(backend.statusKind(), QString("error"));
        QCOMPARE(backend.statusCode(), QString("actionFailed"));
        QVERIFY(backend.statusArg().contains("cancelled", Qt::CaseInsensitive));
        QVERIFY(!backend.statusArg().contains("org.bluez", Qt::CaseInsensitive));
        failPairOnStdoutOnly = false;

        // Trust / untrust / remove.
        calls.clear();
        backend.trustBluetooth("AA:BB:CC:11:22:33", true);
        QCOMPARE(calls.first().args, (QStringList{"trust", "AA:BB:CC:11:22:33"}));
        QCOMPARE(backend.statusCode(), QString("btTrusted"));

        calls.clear();
        backend.removeBluetooth("AA:BB:CC:11:22:33");
        QCOMPARE(calls.first().args, (QStringList{"remove", "AA:BB:CC:11:22:33"}));
        QCOMPARE(backend.statusCode(), QString("btRemoved"));
    }
};

QTEST_MAIN(OproDevicesTests)
#include "opro_devices_tests.moc"
