#include "devicesbackend.h"
#include "humanerrors.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QSysInfo>
#include <QTextStream>

#include <algorithm>
#include <memory>
#include <unistd.h>
#include <utility>

namespace {

QString readTrimmedFile(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.readAll()).trimmed();
}

QString normalizeHex4(const QString &raw) {
    const QString clean = raw.trimmed().toLower();
    if (clean.isEmpty())
        return {};
    return clean.rightJustified(4, '0');
}

QVariantList normalizeLsblkChildren(const QJsonArray &arr) {
    QVariantList out;
    for (const QJsonValue &val : arr) {
        const QJsonObject obj = val.toObject();
        const QString name = obj.value("name").toString();
        if (name.isEmpty())
            continue;
        QString mount = obj.value("mountpoint").toString();
        if (mount.isEmpty()) {
            const QJsonArray mps = obj.value("mountpoints").toArray();
            if (!mps.isEmpty() && !mps.first().isNull())
                mount = mps.first().toString();
        }
        const quint64 bytes = static_cast<quint64>(obj.value("size").toDouble(0));
        QVariantMap part;
        part.insert("name", name);
        part.insert("path", obj.value("path").toString("/dev/" + name));
        part.insert("type", obj.value("type").toString("part"));
        part.insert("fstype", obj.value("fstype").toString());
        part.insert("label", obj.value("label").toString());
        part.insert("mountpoint", mount);
        part.insert("mounted", !mount.isEmpty());
        part.insert("sizeBytes", static_cast<qulonglong>(bytes));
        part.insert("sizeText", DevicesBackend::formatSizeBytes(bytes));
        part.insert("readOnly", obj.value("ro").toBool());
        out.append(part);
    }
    return out;
}

QString classifyPciDevice(const QString &classCode, const QString &devClass) {
    const QString c = classCode.toLower();
    const QString d = devClass.toLower();
    if (c.startsWith("03") || d.contains("vga") || d.contains("display") || d.contains("3d"))
        return "gpu";
    if (c.startsWith("02") || d.contains("network") || d.contains("ethernet") || d.contains("wi-fi"))
        return "network";
    if (c.startsWith("04") || d.contains("audio") || d.contains("multimedia"))
        return "audio";
    if (c.startsWith("0c") || c.startsWith("07") || d.contains("usb") || d.contains("serial") || d.contains("smbus"))
        return "usb_serial";
    if (c.startsWith("01") || d.contains("storage") || d.contains("nvm") || d.contains("sata") || d.contains("raid"))
        return "storage";
    return "other";
}

} // namespace

DevicesBackend::DevicesBackend(QObject *parent) : QObject(parent), m_deps(defaultDependencies()) {
    init();
}

DevicesBackend::DevicesBackend(Dependencies deps, QObject *parent) : QObject(parent), m_deps(std::move(deps)) {
    const Dependencies def = defaultDependencies();
    if (m_deps.sysRoot.isEmpty())
        m_deps.sysRoot = def.sysRoot;
    if (m_deps.devRoot.isEmpty())
        m_deps.devRoot = def.devRoot;
    if (m_deps.etcGroupPath.isEmpty())
        m_deps.etcGroupPath = def.etcGroupPath;
    if (m_deps.procCpuinfoPath.isEmpty())
        m_deps.procCpuinfoPath = def.procCpuinfoPath;
    if (m_deps.procMeminfoPath.isEmpty())
        m_deps.procMeminfoPath = def.procMeminfoPath;
    if (m_deps.currentUser.isEmpty())
        m_deps.currentUser = def.currentUser;
    if (!m_deps.findExecutable)
        m_deps.findExecutable = def.findExecutable;
    if (!m_deps.runAsync)
        m_deps.runAsync = def.runAsync;
    if (!m_deps.notifyPolkit)
        m_deps.notifyPolkit = [](const QStringList &, const QString &) {};
    if (!m_deps.checkReadWriteAccess)
        m_deps.checkReadWriteAccess = def.checkReadWriteAccess;
    init();
}

DevicesBackend::~DevicesBackend() {
    cleanupBluetoothScan(false);
    m_hotplugDebounce.stop();
    if (m_monitorProc) {
        m_monitorProc->disconnect();
        if (m_monitorProc->state() != QProcess::NotRunning) {
            m_monitorProc->kill();
            m_monitorProc->waitForFinished(1000);
        }
        m_monitorProc->deleteLater();
        m_monitorProc = nullptr;
    }
    for (QProcess *proc : std::as_const(m_activeOneShots)) {
        if (!proc)
            continue;
        proc->disconnect();
        if (proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(1000);
        }
        proc->deleteLater();
    }
    m_activeOneShots.clear();
}

DevicesBackend::Dependencies DevicesBackend::defaultDependencies() {
    Dependencies d;
    d.sysRoot = "/sys";
    d.devRoot = "/dev";
    d.etcGroupPath = "/etc/group";
    d.procCpuinfoPath = "/proc/cpuinfo";
    d.procMeminfoPath = "/proc/meminfo";
    d.currentUser = qEnvironmentVariable("USER");
    d.findExecutable = [](const QString &name) { return QStandardPaths::findExecutable(name); };
    d.checkReadWriteAccess = [](const QString &path) {
        const QByteArray bytes = path.toLocal8Bit();
        return ::access(bytes.constData(), R_OK | W_OK) == 0;
    };
    d.runAsync = [this](const QString &program, const QStringList &args, std::function<void(const CommandResult &)> done) {
        auto *proc = new QProcess(this);
        auto *timer = new QTimer(proc);
        timer->setSingleShot(true);
        timer->setInterval(15000);
        m_activeOneShots.append(proc);

        auto finishedOnce = std::make_shared<bool>(false);
        auto finish = [this, proc, timer, done, finishedOnce](const CommandResult &res) {
            if (*finishedOnce)
                return;
            *finishedOnce = true;
            timer->stop();
            m_activeOneShots.removeAll(proc);
            proc->deleteLater();
            done(res);
        };

        connect(timer, &QTimer::timeout, proc, [proc, finish] {
            if (proc->state() != QProcess::NotRunning)
                proc->kill();
            CommandResult res;
            res.exitCode = -1;
            res.errorText = "Command timed out";
            finish(res);
        });

        connect(proc, &QProcess::errorOccurred, proc, [proc, finish](QProcess::ProcessError err) {
            if (err == QProcess::FailedToStart) {
                CommandResult res;
                res.exitCode = -1;
                res.errorText = proc->errorString();
                finish(res);
            }
        });

        connect(proc, &QProcess::finished, proc, [proc, finish](int code, QProcess::ExitStatus status) {
            CommandResult res;
            res.exitCode = status == QProcess::NormalExit ? code : -1;
            res.stdoutText = QString::fromUtf8(proc->readAllStandardOutput());
            res.stderrText = QString::fromUtf8(proc->readAllStandardError());
            finish(res);
        });

        proc->start(program, args);
        timer->start();
    };

    d.notifyPolkit = [this](const QStringList &cmdArgs, const QString &reason) {
        if (m_shellIpcBin.isEmpty() || cmdArgs.isEmpty() || reason.isEmpty())
            return;
        QProcess::startDetached(m_shellIpcBin, {"-q", "opro.polkit", "expect", cmdArgs.join(' '), reason});
    };

    return d;
}

void DevicesBackend::init() {
    m_lsblkBin = m_deps.findExecutable("lsblk");
    m_lspciBin = m_deps.findExecutable("lspci");
    m_udisksctlBin = m_deps.findExecutable("udisksctl");
    m_wpctlBin = m_deps.findExecutable("wpctl");
    m_nmcliBin = m_deps.findExecutable("nmcli");
    m_bluetoothctlBin = m_deps.findExecutable("bluetoothctl");
    m_rfkillBin = m_deps.findExecutable("rfkill");
    m_fwupdmgrBin = m_deps.findExecutable("fwupdmgr");
    m_lpstatBin = m_deps.findExecutable("lpstat");
    m_udevadmBin = m_deps.findExecutable("udevadm");
    m_fuserBin = m_deps.findExecutable("fuser");
    m_lsofBin = m_deps.findExecutable("lsof");
    m_pkexecBin = m_deps.findExecutable("pkexec");
    m_setfaclBin = m_deps.findExecutable("setfacl");
    m_shellIpcBin = m_deps.findExecutable("opro-shell-ipc");
    if (m_shellIpcBin.isEmpty()) {
        const QString localIpc = QDir::homePath() + QStringLiteral("/.local/bin/opro-shell-ipc");
        if (QFileInfo::exists(localIpc))
            m_shellIpcBin = localIpc;
    }
    m_launchFilesBin = m_deps.findExecutable("opro-exec");
    if (m_launchFilesBin.isEmpty()) {
        const QString localExec = QDir::homePath() + QStringLiteral("/.local/bin/opro-exec");
        if (QFileInfo::exists(localExec))
            m_launchFilesBin = localExec;
    }
    m_xdgOpenBin = m_deps.findExecutable("xdg-open");

    m_fwupdAvailable = !m_fwupdmgrBin.isEmpty();

    m_hotplugDebounce.setSingleShot(true);
    m_hotplugDebounce.setInterval(400);
    connect(&m_hotplugDebounce, &QTimer::timeout, this, &DevicesBackend::refreshAll);

    if (m_deps.autoLoadOnStart)
        refreshAll();
    if (m_deps.enableHotplugMonitor)
        startHotplugMonitor();
}

bool DevicesBackend::isValidSerialPortName(const QString &name) {
    static const QRegularExpression re("^(ttyUSB|ttyACM|ttyS|ttyAMA|ttyGS|rfcomm)[0-9]{1,4}$");
    return re.match(name).hasMatch();
}

bool DevicesBackend::isValidUsbBusId(const QString &busId) {
    static const QRegularExpression re("^[0-9]{1,3}-[0-9]+(\\.[0-9]+)*$");
    return re.match(busId).hasMatch();
}

bool DevicesBackend::isValidBlockPath(const QString &path) {
    if (path.isEmpty() || path.contains(".."))
        return false;
    static const QRegularExpression re("^/dev/[A-Za-z0-9._-]+$");
    return re.match(path).hasMatch();
}

bool DevicesBackend::isValidMacAddress(const QString &mac) {
    static const QRegularExpression re("^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$");
    return re.match(mac).hasMatch();
}

bool DevicesBackend::isValidUsername(const QString &user) {
    static const QRegularExpression re("^[a-z_][a-z0-9_-]{0,31}$");
    return re.match(user).hasMatch();
}

QString DevicesBackend::friendlyUsbSerialChip(const QString &vid, const QString &pid, const QString &driver) {
    const QString v = normalizeHex4(vid);
    const QString p = normalizeHex4(pid);
    if (v == "0403") {
        if (p == "6001")
            return "FTDI FT232R";
        if (p == "6010")
            return "FTDI FT2232";
        if (p == "6014")
            return "FTDI FT232H";
        if (p == "6015")
            return "FTDI FT231X";
        return "FTDI USB-Serial";
    }
    if (v == "10c4")
        return "Silicon Labs CP210x";
    if (v == "1a86") {
        if (p == "7523" || p == "7522")
            return "WCH CH340";
        if (p == "55d4" || p == "55d3")
            return "WCH CH9102 / CDC";
        return "WCH USB-Serial";
    }
    if (v == "067b")
        return "Prolific PL2303";
    if (v == "303a")
        return "Espressif ESP32 USB-JTAG/Serial";
    if (v == "2341" || v == "2a03")
        return "Arduino USB Serial";
    if (v == "0483")
        return "STMicroelectronics ST-Link / CDC";
    if (v == "2e8a")
        return "Raspberry Pi Pico CDC";
    if (v == "04e8")
        return "Samsung CDC ACM";
    if (driver == "cdc_acm")
        return "USB CDC ACM";
    if (!driver.isEmpty())
        return driver;
    return "Serial UART";
}

QString DevicesBackend::uartTypeLabel(int typeCode) {
    switch (typeCode) {
    case 1:
        return "8250 UART";
    case 2:
        return "16450 UART";
    case 3:
        return "16550 UART";
    case 4:
        return "16550A UART";
    case 5:
        return "Cirrus UART";
    case 6:
        return "ST16650";
    case 8:
        return "16650V2";
    case 13:
        return "16750 UART";
    case 19:
        return "16950 UART";
    default:
        return QString("UART (type %1)").arg(typeCode);
    }
}

QString DevicesBackend::formatSizeBytes(quint64 bytes) {
    if (bytes == 0)
        return "0 B";
    static const char *const units[] = {"B", "KiB", "MiB", "GiB", "TiB"};
    double val = static_cast<double>(bytes);
    int u = 0;
    while (val >= 1024.0 && u < 4) {
        val /= 1024.0;
        ++u;
    }
    if (u == 0)
        return QString::number(bytes) + " B";
    return QString::number(val, 'f', val >= 100.0 ? 0 : 1) + " " + units[u];
}

bool DevicesBackend::checkUserInGroup(const QString &etcGroupPath, const QString &groupName, const QString &username) {
    if (username.isEmpty() || groupName.isEmpty())
        return false;
    QFile file(etcGroupPath);
    if (!file.open(QIODevice::ReadOnly))
        return false;
    const QString text = QString::fromUtf8(file.readAll());
    for (const QString &line : text.split('\n', Qt::SkipEmptyParts)) {
        const QStringList cols = line.split(':');
        if (cols.size() >= 4 && cols.at(0) == groupName) {
            const QStringList members = cols.at(3).split(',', Qt::SkipEmptyParts);
            return members.contains(username);
        }
    }
    return false;
}

QVariantList DevicesBackend::scanSerialPorts(const QString &sysRoot, const QString &devRoot,
                                             const std::function<bool(const QString &)> &checkAccess) {
    QVariantList ports;

    // Build /dev/serial/by-id map -> tty basename.
    QHash<QString, QString> byIdMap;
    const QDir byIdDir(devRoot + "/serial/by-id");
    if (byIdDir.exists()) {
        for (const QFileInfo &entry : byIdDir.entryInfoList(QDir::Files | QDir::System | QDir::NoDotAndDotDot)) {
            QString targetName;
            if (!entry.symLinkTarget().isEmpty())
                targetName = QFileInfo(entry.symLinkTarget()).fileName();
            else
                targetName = entry.fileName();
            if (!targetName.isEmpty())
                byIdMap.insert(targetName, devRoot + "/serial/by-id/" + entry.fileName());
        }
    }

    const QDir ttyDir(sysRoot + "/class/tty");
    if (!ttyDir.exists())
        return ports;

    for (const QFileInfo &entry : ttyDir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        const QString name = entry.fileName();
        if (!isValidSerialPortName(name))
            continue;

        const QString baseSys = entry.absoluteFilePath();
        const QFileInfo devLink(baseSys + "/device");
        if (!devLink.exists())
            continue;

        int typeCode = -1;
        if (name.startsWith("ttyS")) {
            bool ok = false;
            typeCode = readTrimmedFile(baseSys + "/type").toInt(&ok);
            if (!ok || typeCode <= 0)
                continue;
        }

        const QFileInfo driverLink(baseSys + "/device/driver");
        const QString driver = driverLink.exists() ? QFileInfo(driverLink.symLinkTarget()).fileName() : QString();

        // Walk upward from resolved device path to locate parent USB attributes if present.
        QString vid, pid, manufacturer, product, serial;
        QString curPath = devLink.canonicalFilePath();
        if (curPath.isEmpty())
            curPath = devLink.absoluteFilePath();
        for (int depth = 0; depth < 5 && !curPath.isEmpty() && curPath != "/"; ++depth) {
            if (QFileInfo::exists(curPath + "/idVendor")) {
                vid = readTrimmedFile(curPath + "/idVendor");
                pid = readTrimmedFile(curPath + "/idProduct");
                manufacturer = readTrimmedFile(curPath + "/manufacturer");
                product = readTrimmedFile(curPath + "/product");
                serial = readTrimmedFile(curPath + "/serial");
                break;
            }
            curPath = QFileInfo(curPath).absolutePath();
        }

        const QString devPath = devRoot + "/" + name;
        const bool accessible = checkAccess ? checkAccess(devPath) : false;
        const bool isUsbSerial = name.startsWith("ttyUSB") || name.startsWith("ttyACM");
        const QString chip = !vid.isEmpty() || isUsbSerial ? friendlyUsbSerialChip(vid, pid, driver)
                             : (typeCode > 0 ? uartTypeLabel(typeCode) : (!driver.isEmpty() ? driver : "Serial UART"));

        QVariantMap item;
        item.insert("category", "serial");
        item.insert("name", name);
        item.insert("path", devPath);
        item.insert("byId", byIdMap.value(name));
        item.insert("isUsb", isUsbSerial);
        item.insert("driver", driver);
        item.insert("chip", chip);
        item.insert("vendorId", vid);
        item.insert("productId", pid);
        item.insert("vidPid", !vid.isEmpty() && !pid.isEmpty() ? (vid + ":" + pid) : QString());
        item.insert("manufacturer", manufacturer);
        item.insert("product", product);
        item.insert("serial", serial);
        item.insert("accessible", accessible);
        item.insert("title", !product.isEmpty() ? product : chip);
        ports.append(item);
    }

    std::sort(ports.begin(), ports.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap am = a.toMap();
        const QVariantMap bm = b.toMap();
        if (am.value("isUsb").toBool() != bm.value("isUsb").toBool())
            return am.value("isUsb").toBool();
        return am.value("name").toString().compare(bm.value("name").toString(), Qt::CaseInsensitive) < 0;
    });

    return ports;
}

QVariantList DevicesBackend::scanUsbDevices(const QString &sysRoot) {
    QVariantList devices;
    const QDir usbDir(sysRoot + "/bus/usb/devices");
    if (!usbDir.exists())
        return devices;

    const QStringList allEntries = usbDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);

    for (const QString &busId : allEntries) {
        if (busId.contains(':'))
            continue;
        const QString p = usbDir.filePath(busId);
        const QString vid = readTrimmedFile(p + "/idVendor");
        const QString pid = readTrimmedFile(p + "/idProduct");
        if (vid.isEmpty() && pid.isEmpty())
            continue;

        const QString manufacturer = readTrimmedFile(p + "/manufacturer");
        const QString product = readTrimmedFile(p + "/product");
        const QString serial = readTrimmedFile(p + "/serial");
        const QString speedRaw = readTrimmedFile(p + "/speed");
        const QString maxPower = readTrimmedFile(p + "/bMaxPower");
        const QString auth = readTrimmedFile(p + "/authorized");
        const QString busNum = readTrimmedFile(p + "/busnum");
        const QString devNum = readTrimmedFile(p + "/devnum");
        const bool isRootHub = busId.startsWith("usb");

        QStringList ifaceDrivers;
        const QString ifacePrefix = busId + ":";
        for (const QString &sub : allEntries) {
            if (!sub.startsWith(ifacePrefix))
                continue;
            const QFileInfo drvLink(usbDir.filePath(sub) + "/driver");
            if (drvLink.exists()) {
                const QString drv = QFileInfo(drvLink.symLinkTarget()).fileName();
                if (!drv.isEmpty() && !ifaceDrivers.contains(drv))
                    ifaceDrivers.append(drv);
            }
        }
        if (ifaceDrivers.isEmpty()) {
            const QFileInfo drvLink(p + "/driver");
            if (drvLink.exists())
                ifaceDrivers.append(QFileInfo(drvLink.symLinkTarget()).fileName());
        }

        QVariantMap dev;
        dev.insert("category", "usb");
        dev.insert("busId", busId);
        dev.insert("busNum", busNum);
        dev.insert("devNum", devNum);
        dev.insert("vendorId", vid);
        dev.insert("productId", pid);
        dev.insert("vidPid", vid + ":" + pid);
        dev.insert("manufacturer", manufacturer);
        dev.insert("product", product.isEmpty() ? (!manufacturer.isEmpty() ? manufacturer + " Device" : busId) : product);
        dev.insert("serial", serial);
        dev.insert("speed", speedRaw.isEmpty() ? QString() : speedRaw + " Mbps");
        dev.insert("maxPower", maxPower);
        dev.insert("authorized", auth.isEmpty() || auth == "1");
        dev.insert("isRootHub", isRootHub);
        dev.insert("driver", ifaceDrivers.join(", "));
        devices.append(dev);
    }

    std::sort(devices.begin(), devices.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap am = a.toMap();
        const QVariantMap bm = b.toMap();
        if (am.value("isRootHub").toBool() != bm.value("isRootHub").toBool())
            return !am.value("isRootHub").toBool();
        return am.value("busId").toString() < bm.value("busId").toString();
    });

    return devices;
}

QVariantList DevicesBackend::scanCameras(const QString &sysRoot) {
    QVariantList cams;
    const QDir dir(sysRoot + "/class/video4linux");
    if (!dir.exists())
        return cams;
    for (const QFileInfo &entry : dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        const QString node = entry.fileName();
        const QString name = readTrimmedFile(entry.absoluteFilePath() + "/name");
        const QFileInfo drvLink(entry.absoluteFilePath() + "/device/driver");
        const QString driver = drvLink.exists() ? QFileInfo(drvLink.symLinkTarget()).fileName() : QString();
        QVariantMap item;
        item.insert("category", "camera");
        item.insert("node", node);
        item.insert("path", "/dev/" + node);
        item.insert("name", name.isEmpty() ? node : name);
        item.insert("driver", driver);
        cams.append(item);
    }
    return cams;
}

QVariantList DevicesBackend::scanInputDevices(const QString &sysRoot) {
    QVariantList inputs;
    const QDir dir(sysRoot + "/class/input");
    if (!dir.exists())
        return inputs;
    for (const QFileInfo &entry : dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        const QString node = entry.fileName();
        if (!node.startsWith("event"))
            continue;
        const QString name = readTrimmedFile(entry.absoluteFilePath() + "/device/name");
        if (name.isEmpty())
            continue;
        const QString phys = readTrimmedFile(entry.absoluteFilePath() + "/device/phys");
        QVariantMap item;
        item.insert("category", "input");
        item.insert("node", node);
        item.insert("path", "/dev/input/" + node);
        item.insert("name", name);
        item.insert("phys", phys);
        inputs.append(item);
    }
    return inputs;
}

QVariantList DevicesBackend::scanSysfsNet(const QString &sysRoot) {
    QVariantList nets;
    const QDir dir(sysRoot + "/class/net");
    if (!dir.exists())
        return nets;
    for (const QFileInfo &entry : dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        const QString iface = entry.fileName();
        if (iface == "lo")
            continue;
        const QString base = entry.absoluteFilePath();
        const QString mac = readTrimmedFile(base + "/address");
        const QString operstate = readTrimmedFile(base + "/operstate");
        const bool isWifi = QFileInfo::exists(base + "/wireless");
        const QFileInfo drvLink(base + "/device/driver");
        const QString driver = drvLink.exists() ? QFileInfo(drvLink.symLinkTarget()).fileName() : QString();
        bool ok = false;
        const int speedMbps = readTrimmedFile(base + "/speed").toInt(&ok);
        QString speed;
        if (ok && speedMbps > 0)
            speed = QString::number(speedMbps) + " Mb/s";

        QVariantMap item;
        item.insert("category", "network");
        item.insert("name", iface);
        item.insert("type", isWifi ? "wifi" : "ethernet");
        item.insert("mac", mac);
        item.insert("state", operstate.isEmpty() ? QString("unknown") : operstate);
        item.insert("driver", driver);
        item.insert("speed", speed);
        item.insert("connection", "");
        nets.append(item);
    }
    return nets;
}

QVariantList DevicesBackend::scanPowerSupplies(const QString &sysRoot) {
    QVariantList supplies;
    const QDir dir(sysRoot + "/class/power_supply");
    if (!dir.exists())
        return supplies;
    for (const QFileInfo &entry : dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        const QString base = entry.absoluteFilePath();
        const QString type = readTrimmedFile(base + "/type");
        if (type.isEmpty())
            continue;
        QVariantMap item;
        item.insert("name", entry.fileName());
        item.insert("type", type);
        item.insert("status", readTrimmedFile(base + "/status"));
        item.insert("online", readTrimmedFile(base + "/online") == "1");
        bool capOk = false;
        const int cap = readTrimmedFile(base + "/capacity").toInt(&capOk);
        item.insert("capacity", capOk ? cap : -1);
        item.insert("cycleCount", readTrimmedFile(base + "/cycle_count"));
        const double ef = readTrimmedFile(base + "/energy_full").toDouble();
        const double efd = readTrimmedFile(base + "/energy_full_design").toDouble();
        if (ef > 0.0 && efd > 0.0)
            item.insert("health", qRound((ef / efd) * 100.0));
        supplies.append(item);
    }
    return supplies;
}

QVariantList DevicesBackend::scanHwmonSensors(const QString &sysRoot) {
    QVariantList list;
    const QDir dir(sysRoot + "/class/hwmon");
    if (!dir.exists())
        return list;

    for (const QFileInfo &hwEntry : dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        const QString base = hwEntry.absoluteFilePath();
        const QString chipName = readTrimmedFile(base + "/name");
        const QDir chipDir(base);

        QVariantList metrics;
        for (const QFileInfo &f : chipDir.entryInfoList({"temp*_input"}, QDir::Files, QDir::Name)) {
            bool ok = false;
            const int milli = readTrimmedFile(f.absoluteFilePath()).toInt(&ok);
            if (!ok || milli <= 0)
                continue;
            const QString labelPath = f.absoluteFilePath().replace("_input", "_label");
            QString label = readTrimmedFile(labelPath);
            if (label.isEmpty())
                label = f.fileName().replace("_input", "");
            QVariantMap m;
            m.insert("label", label);
            m.insert("kind", "temp");
            m.insert("valueC", milli / 1000.0);
            m.insert("valueText", QString::number(milli / 1000.0, 'f', 1) + " °C");
            metrics.append(m);
        }

        for (const QFileInfo &f : chipDir.entryInfoList({"fan*_input"}, QDir::Files, QDir::Name)) {
            bool ok = false;
            const int rpm = readTrimmedFile(f.absoluteFilePath()).toInt(&ok);
            if (!ok || rpm < 0)
                continue;
            const QString labelPath = f.absoluteFilePath().replace("_input", "_label");
            QString label = readTrimmedFile(labelPath);
            if (label.isEmpty())
                label = f.fileName().replace("_input", "");
            QVariantMap m;
            m.insert("label", label);
            m.insert("kind", "fan");
            m.insert("rpm", rpm);
            m.insert("valueText", QString::number(rpm) + " RPM");
            metrics.append(m);
        }

        if (!metrics.isEmpty()) {
            QVariantMap chip;
            chip.insert("chip", chipName.isEmpty() ? hwEntry.fileName() : chipName);
            chip.insert("metrics", metrics);
            list.append(chip);
        }
    }
    return list;
}

QVariantList DevicesBackend::parseLsblkJson(const QByteArray &json) {
    QVariantList disks;
    const QJsonArray arr = QJsonDocument::fromJson(json).object().value("blockdevices").toArray();
    for (const QJsonValue &val : arr) {
        const QJsonObject obj = val.toObject();
        const QString name = obj.value("name").toString();
        if (name.isEmpty() || name.startsWith("loop") || name.startsWith("zram"))
            continue;
        const quint64 sizeBytes = static_cast<quint64>(obj.value("size").toDouble(0));
        const QString model = obj.value("model").toString().trimmed();
        const QString vendor = obj.value("vendor").toString().trimmed();
        const QVariantList children = normalizeLsblkChildren(obj.value("children").toArray());
        int mountedCount = 0;
        for (const QVariant &cv : children)
            if (cv.toMap().value("mounted").toBool())
                ++mountedCount;

        QString diskMount = obj.value("mountpoint").toString();
        if (diskMount.isEmpty()) {
            const QJsonArray mps = obj.value("mountpoints").toArray();
            if (!mps.isEmpty() && !mps.first().isNull())
                diskMount = mps.first().toString();
        }
        if (!diskMount.isEmpty())
            ++mountedCount;

        QVariantMap disk;
        disk.insert("category", "storage");
        disk.insert("name", name);
        disk.insert("path", obj.value("path").toString("/dev/" + name));
        disk.insert("model", model.isEmpty() ? (vendor.isEmpty() ? name : vendor) : model);
        disk.insert("vendor", vendor);
        disk.insert("serial", obj.value("serial").toString().trimmed());
        disk.insert("sizeBytes", static_cast<qulonglong>(sizeBytes));
        disk.insert("sizeText", sizeBytes == 0 ? QString("0 B (No media)") : formatSizeBytes(sizeBytes));
        disk.insert("transport", obj.value("tran").toString());
        disk.insert("removable", obj.value("rm").toBool());
        disk.insert("readOnly", obj.value("ro").toBool());
        disk.insert("state", obj.value("state").toString());
        disk.insert("mountpoint", diskMount);
        disk.insert("mountedCount", mountedCount);
        disk.insert("children", children);
        disks.append(disk);
    }
    return disks;
}

QVariantList DevicesBackend::parseLspciNnk(const QString &output) {
    QVariantList list;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression hdrRe(
        "^([0-9a-fA-F:.]+)\\s+(.+?)\\s+\\[([0-9a-fA-F]{4})\\]:\\s+(.+?)(?:\\s+\\[([0-9a-fA-F]{4}:[0-9a-fA-F]{4})\\])?(?:\\s+\\(rev\\s+([^)]+)\\))?$");

    QList<QStringList> blocks;
    const QStringList allLines = clean.split('\n');
    for (const QString &rawLine : allLines) {
        if (rawLine.trimmed().isEmpty())
            continue;
        const bool indented = rawLine.startsWith('\t') || rawLine.startsWith(' ');
        if (!indented) {
            blocks.append(QStringList{rawLine.trimmed()});
        } else if (!blocks.isEmpty()) {
            blocks.last().append(rawLine.trimmed());
        }
    }

    for (const QStringList &lines : std::as_const(blocks)) {
        if (lines.isEmpty())
            continue;
        const QRegularExpressionMatch m = hdrRe.match(lines.first());
        if (!m.hasMatch())
            continue;

        const QString slot = m.captured(1);
        const QString devClass = m.captured(2);
        const QString classCode = m.captured(3);
        const QString name = m.captured(4);
        const QString pciId = m.captured(5);
        const QString rev = m.captured(6);

        QString subsystem, driver, modules;
        for (qsizetype i = 1; i < lines.size(); ++i) {
            const QString line = lines.at(i).trimmed();
            if (line.startsWith("Subsystem:"))
                subsystem = line.mid(10).trimmed();
            else if (line.startsWith("Kernel driver in use:"))
                driver = line.mid(21).trimmed();
            else if (line.startsWith("Kernel modules:"))
                modules = line.mid(15).trimmed();
        }

        QVariantMap item;
        item.insert("category", classifyPciDevice(classCode, devClass));
        item.insert("slot", slot);
        item.insert("deviceClass", devClass);
        item.insert("classCode", classCode);
        item.insert("name", name);
        item.insert("pciId", pciId);
        item.insert("rev", rev);
        item.insert("subsystem", subsystem);
        item.insert("driver", driver);
        item.insert("modules", modules);
        list.append(item);
    }
    return list;
}

QVariantList DevicesBackend::parseWpctlStatus(const QString &output) {
    QVariantList nodes;
    QString clean = output;
    clean.replace("\r\n", "\n");
    const QStringList lines = clean.split('\n');

    bool inAudio = false;
    QString subsection;
    static const QRegularExpression nodeRe(
        "^[\\s\\x{2502}\\x{251C}\\x{2514}\\x{2500}]*(\\*?)\\s*(\\d+)\\.\\s+(.+?)(?:\\s+\\[vol:\\s*([0-9.]+)(?:\\s+(MUTED))?\\])?\\s*$");

    for (const QString &rawLine : lines) {
        if (!rawLine.isEmpty() && !rawLine.at(0).isSpace()) {
            inAudio = rawLine.trimmed().startsWith("Audio");
            subsection.clear();
            continue;
        }
        if (!inAudio)
            continue;

        if (rawLine.contains("Sinks:")) {
            subsection = "sink";
            continue;
        }
        if (rawLine.contains("Sources:")) {
            subsection = "source";
            continue;
        }
        if (rawLine.contains("Filters:") || rawLine.contains("Streams:") || rawLine.contains("Devices:")) {
            subsection.clear();
            continue;
        }
        if (subsection.isEmpty())
            continue;

        const QRegularExpressionMatch m = nodeRe.match(rawLine);
        if (!m.hasMatch())
            continue;

        const bool isDefault = !m.captured(1).isEmpty();
        const int id = m.captured(2).toInt();
        const QString name = m.captured(3).trimmed();
        bool volOk = false;
        const double vol = m.captured(4).toDouble(&volOk);
        const bool muted = !m.captured(5).isEmpty();

        QVariantMap item;
        item.insert("category", "audio");
        item.insert("id", id);
        item.insert("kind", subsection);
        item.insert("isDefault", isDefault);
        item.insert("name", name);
        item.insert("volumePercent", volOk ? qRound(vol * 100.0) : -1);
        item.insert("muted", muted);
        nodes.append(item);
    }
    return nodes;
}

QVariantMap DevicesBackend::parseNmcliDevices(const QString &output) {
    QVariantMap byIface;
    QString clean = output;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QStringList parts = rawLine.split(':');
        if (parts.size() < 3)
            continue;
        const QString iface = parts.at(0).trimmed();
        if (iface.isEmpty() || iface == "lo")
            continue;
        QVariantMap m;
        m.insert("type", parts.at(1).trimmed());
        m.insert("nmState", parts.at(2).trimmed());
        m.insert("connection", parts.value(3).trimmed() == "--" ? QString() : parts.value(3).trimmed());
        byIface.insert(iface, m);
    }
    return byIface;
}

QVariantList DevicesBackend::parseRfkillJson(const QByteArray &json) {
    QVariantList list;
    const QJsonArray arr = QJsonDocument::fromJson(json).object().value("rfkilldevices").toArray();
    for (const QJsonValue &val : arr) {
        const QJsonObject obj = val.toObject();
        QVariantMap item;
        item.insert("id", obj.value("id").toInt());
        item.insert("type", obj.value("type").toString());
        item.insert("device", obj.value("device").toString());
        const bool soft = obj.value("soft").toString() == "blocked";
        const bool hard = obj.value("hard").toString() == "blocked";
        item.insert("softBlocked", soft);
        item.insert("hardBlocked", hard);
        item.insert("blocked", soft || hard);
        list.append(item);
    }
    return list;
}

QVariantMap DevicesBackend::parseBluetoothController(const QString &showOut) {
    QVariantMap ctrl;
    ctrl.insert("available", false);
    ctrl.insert("address", QString());
    ctrl.insert("name", QString());
    ctrl.insert("powered", false);
    ctrl.insert("discovering", false);
    ctrl.insert("pairable", false);

    QString clean = showOut;
    static const QRegularExpression ansiRe("\x1B\\[[0-9;?]*[ -/]*[@-~]");
    clean.remove(ansiRe);

    static const QRegularExpression ctrlRe("^Controller\\s+(([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2})\\b");
    QString alias;
    QString name;
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        const QRegularExpressionMatch cm = ctrlRe.match(line);
        if (cm.hasMatch() && ctrl.value("address").toString().isEmpty()) {
            ctrl.insert("available", true);
            ctrl.insert("address", cm.captured(1).toUpper());
            continue;
        }
        if (!ctrl.value("available").toBool())
            continue;
        if (line.startsWith("Name:"))
            name = line.mid(5).trimmed();
        else if (line.startsWith("Alias:"))
            alias = line.mid(6).trimmed();
        else if (line.startsWith("Powered:"))
            ctrl.insert("powered", line.mid(8).trimmed().compare("yes", Qt::CaseInsensitive) == 0);
        else if (line.startsWith("Discovering:"))
            ctrl.insert("discovering", line.mid(12).trimmed().compare("yes", Qt::CaseInsensitive) == 0);
        else if (line.startsWith("Pairable:"))
            ctrl.insert("pairable", line.mid(9).trimmed().compare("yes", Qt::CaseInsensitive) == 0);
    }

    if (ctrl.value("available").toBool()) {
        const QString display = !alias.isEmpty() ? alias : (!name.isEmpty() ? name : ctrl.value("address").toString());
        ctrl.insert("name", display);
    }
    return ctrl;
}

QVariantList DevicesBackend::parseBluetoothDevices(const QString &allOut, const QString &connectedOut) {
    return parseBluetoothDevices(allOut, allOut, connectedOut, QString());
}

QVariantList DevicesBackend::parseBluetoothDevices(const QString &allOut, const QString &pairedOut,
                                                   const QString &connectedOut, const QString &trustedOut) {
    auto cleanAnsi = [](QString text) {
        static const QRegularExpression ansiRe("\x1B\\[[0-9;?]*[ -/]*[@-~]");
        text.remove(ansiRe);
        return text;
    };
    static const QRegularExpression devRe("^Device\\s+(([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2})\\s*(.*)$");
    auto collectMacs = [&](const QString &input) {
        QMap<QString, QString> map;
        for (const QString &rawLine : cleanAnsi(input).split('\n', Qt::SkipEmptyParts)) {
            const QRegularExpressionMatch m = devRe.match(rawLine.trimmed());
            if (m.hasMatch())
                map.insert(m.captured(1).toUpper(), m.captured(3).trimmed());
        }
        return map;
    };

    const QMap<QString, QString> pairedMap = collectMacs(pairedOut);
    const QMap<QString, QString> connectedMap = collectMacs(connectedOut);
    const QMap<QString, QString> trustedMap = collectMacs(trustedOut);

    QMap<QString, QString> orderedNames = collectMacs(allOut);
    for (auto it = pairedMap.begin(); it != pairedMap.end(); ++it) {
        if (!orderedNames.contains(it.key()) || orderedNames.value(it.key()).isEmpty())
            orderedNames.insert(it.key(), it.value());
    }
    for (auto it = connectedMap.begin(); it != connectedMap.end(); ++it) {
        if (!orderedNames.contains(it.key()) || orderedNames.value(it.key()).isEmpty())
            orderedNames.insert(it.key(), it.value());
    }

    QVariantList list;
    list.reserve(orderedNames.size());
    for (auto it = orderedNames.begin(); it != orderedNames.end(); ++it) {
        const QString mac = it.key();
        const QString name = it.value().trimmed();
        const bool connected = connectedMap.contains(mac);
        const bool paired = connected || pairedMap.contains(mac);
        const bool trusted = trustedMap.contains(mac);
        QVariantMap item;
        item.insert("category", "bluetooth");
        item.insert("mac", mac);
        item.insert("name", name.isEmpty() ? mac : name);
        item.insert("connected", connected);
        item.insert("paired", paired);
        item.insert("trusted", trusted);
        item.insert("discovered", !paired);
        list.append(item);
    }

    std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        const int rankA = ma.value("connected").toBool() ? 0 : (ma.value("paired").toBool() ? 1 : 2);
        const int rankB = mb.value("connected").toBool() ? 0 : (mb.value("paired").toBool() ? 1 : 2);
        if (rankA != rankB)
            return rankA < rankB;
        return ma.value("name").toString().compare(mb.value("name").toString(), Qt::CaseInsensitive) < 0;
    });

    return list;
}

QVariantList DevicesBackend::parseFwupdmgrJson(const QByteArray &json) {
    QVariantList list;
    const QJsonArray arr = QJsonDocument::fromJson(json).object().value("Devices").toArray();
    for (const QJsonValue &val : arr) {
        const QJsonObject obj = val.toObject();
        const QString name = obj.value("Name").toString();
        if (name.isEmpty())
            continue;
        const QJsonArray releases = obj.value("Releases").toArray();
        QString nextVersion;
        if (!releases.isEmpty())
            nextVersion = releases.first().toObject().value("Version").toString();
        QVariantMap item;
        item.insert("category", "firmware");
        item.insert("name", name);
        item.insert("vendor", obj.value("Vendor").toString());
        item.insert("version", obj.value("Version").toString());
        item.insert("plugin", obj.value("Plugin").toString());
        item.insert("updateAvailable", !nextVersion.isEmpty() && nextVersion != obj.value("Version").toString());
        item.insert("nextVersion", nextVersion);
        list.append(item);
    }
    return list;
}

QVariantList DevicesBackend::parseLpstat(const QString &output) {
    QVariantList list;
    for (const QString &rawLine : output.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (line.startsWith("printer ")) {
            const QString rest = line.mid(8);
            const QString name = rest.section(' ', 0, 0);
            QVariantMap p;
            p.insert("name", name);
            p.insert("summary", rest);
            list.append(p);
        }
    }
    return list;
}

QVariantMap DevicesBackend::parseUdevEventBlock(const QString &block) {
    QVariantMap ev;
    QString clean = block;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const int eq = rawLine.indexOf('=');
        if (eq > 0) {
            const QString k = rawLine.left(eq).trimmed();
            const QString v = rawLine.mid(eq + 1).trimmed();
            if (k == "ACTION")
                ev.insert("action", v);
            else if (k == "SUBSYSTEM")
                ev.insert("subsystem", v);
            else if (k == "DEVNAME")
                ev.insert("devName", v);
            else if (k == "ID_MODEL")
                ev.insert("model", v);
            else if (k == "ID_VENDOR")
                ev.insert("vendor", v);
        } else if (rawLine.startsWith("UDEV")) {
            const QStringList parts = rawLine.split(QRegularExpression("\\s+"), Qt::SkipEmptyParts);
            if (parts.size() >= 4) {
                if (!ev.contains("action"))
                    ev.insert("action", parts.at(2));
                if (!ev.contains("devName"))
                    ev.insert("devName", parts.at(3));
            }
        }
    }
    return ev;
}

void DevicesBackend::startHotplugMonitor() {
    if (m_udevadmBin.isEmpty() || m_monitorProc)
        return;

    m_monitorProc = new QProcess(this);
    m_monitorProc->setProcessChannelMode(QProcess::MergedChannels);

    connect(m_monitorProc, &QProcess::readyReadStandardOutput, this, [this] {
        m_monitorBuffer += QString::fromUtf8(m_monitorProc->readAllStandardOutput());
        m_monitorBuffer.replace("\r\n", "\n");
        qsizetype splitIdx = -1;
        while ((splitIdx = m_monitorBuffer.indexOf("\n\n")) >= 0) {
            const QString block = m_monitorBuffer.left(splitIdx);
            m_monitorBuffer.remove(0, splitIdx + 2);
            const QVariantMap ev = parseUdevEventBlock(block);
            const QString act = ev.value("action").toString();
            const QString sub = ev.value("subsystem").toString();
            if ((act == "add" || act == "remove" || act == "change") && !sub.isEmpty()) {
                m_hotplugEvents.prepend(ev);
                if (m_hotplugEvents.size() > 40)
                    m_hotplugEvents.removeLast();
                emit hotplugChanged();
                m_hotplugDebounce.start();
            }
        }
    });

    m_monitorProc->start(m_udevadmBin, {"monitor", "--udev", "--property",
                                        "--subsystem-match=usb", "--subsystem-match=tty", "--subsystem-match=block",
                                        "--subsystem-match=net", "--subsystem-match=bluetooth", "--subsystem-match=sound",
                                        "--subsystem-match=video4linux", "--subsystem-match=input"});
}

void DevicesBackend::refreshAll() {
    updateSystemSummary();
    refreshSerialPorts();
    refreshUsb();
    refreshStorage();
    refreshPci();
    refreshMultimedia();
    refreshNetworkBluetooth();
    refreshFirmwareSensors();
}

void DevicesBackend::refreshSerialPorts() {
    m_userInUucpGroup = checkUserInGroup(m_deps.etcGroupPath, "uucp", m_deps.currentUser)
                        || checkUserInGroup(m_deps.etcGroupPath, "dialout", m_deps.currentUser);
    m_serialPorts = scanSerialPorts(m_deps.sysRoot, m_deps.devRoot, m_deps.checkReadWriteAccess);
    emit serialChanged();
}

void DevicesBackend::refreshUsb() {
    m_usbDevices = scanUsbDevices(m_deps.sysRoot);
    emit usbChanged();
}

void DevicesBackend::refreshStorage() {
    if (m_lsblkBin.isEmpty())
        return;
    beginBusy();
    m_deps.runAsync(m_lsblkBin,
                    {"-J", "-b", "-o",
                     "NAME,KNAME,PATH,MODEL,VENDOR,SERIAL,SIZE,TYPE,FSTYPE,MOUNTPOINT,MOUNTPOINTS,LABEL,TRAN,RM,RO,STATE"},
                    [this](const CommandResult &res) {
                        if (res.exitCode == 0) {
                            m_storageDevices = parseLsblkJson(res.stdoutText.toUtf8());
                            emit storageChanged();
                        }
                        endBusy();
                    });
}

void DevicesBackend::refreshPci() {
    if (m_lspciBin.isEmpty())
        return;
    beginBusy();
    m_deps.runAsync(m_lspciBin, {"-nnk"}, [this](const CommandResult &res) {
        if (res.exitCode == 0) {
            m_pciDevices = parseLspciNnk(res.stdoutText);
            emit pciChanged();
            updateSystemSummary();
        }
        endBusy();
    });
}

void DevicesBackend::refreshMultimedia() {
    m_cameras = scanCameras(m_deps.sysRoot);
    m_inputDevices = scanInputDevices(m_deps.sysRoot);
    emit mediaChanged();

    if (m_wpctlBin.isEmpty())
        return;
    beginBusy();
    m_deps.runAsync(m_wpctlBin, {"status"}, [this](const CommandResult &res) {
        if (res.exitCode == 0) {
            m_audioDevices = parseWpctlStatus(res.stdoutText);
            emit mediaChanged();
        }
        endBusy();
    });
}

void DevicesBackend::refreshNetworkBluetooth() {
    QVariantList nets = scanSysfsNet(m_deps.sysRoot);
    m_networkDevices = nets;
    emit networkChanged();

    if (!m_nmcliBin.isEmpty()) {
        beginBusy();
        m_deps.runAsync(m_nmcliBin, {"-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status"},
                        [this](const CommandResult &res) {
                            if (res.exitCode == 0) {
                                const QVariantMap nm = parseNmcliDevices(res.stdoutText);
                                for (QVariant &v : m_networkDevices) {
                                    QVariantMap m = v.toMap();
                                    const QVariantMap extra = nm.value(m.value("name").toString()).toMap();
                                    if (!extra.isEmpty()) {
                                        m.insert("connection", extra.value("connection"));
                                        m.insert("nmState", extra.value("nmState"));
                                    }
                                    v = m;
                                }
                                emit networkChanged();
                            }
                            endBusy();
                        });
    }

    if (!m_rfkillBin.isEmpty()) {
        beginBusy();
        m_deps.runAsync(m_rfkillBin, {"-J"}, [this](const CommandResult &res) {
            if (res.exitCode == 0) {
                m_rfkillDevices = parseRfkillJson(res.stdoutText.toUtf8());
                emit networkChanged();
            }
            endBusy();
        });
    }

    if (!m_bluetoothctlBin.isEmpty())
        refreshBluetoothDevices();
}

void DevicesBackend::refreshBluetoothDevices() {
    if (m_bluetoothctlBin.isEmpty()) {
        m_btAvailable = false;
        m_btPowered = false;
        m_btAdapterName.clear();
        m_bluetoothDevices.clear();
        emit networkChanged();
        return;
    }

    struct BtSnapshot {
        int remaining = 5;
        QString showOut;
        QString allOut;
        QString pairedOut;
        QString connectedOut;
        QString trustedOut;
        bool allOk = false;
    };

    const int seq = ++m_btRefreshSeq;
    auto st = std::make_shared<BtSnapshot>();
    beginBusy();

    auto finalizeOne = [this, st, seq]() {
        if (--st->remaining > 0)
            return;
        endBusy();
        if (seq != m_btRefreshSeq)
            return;
        const QVariantMap ctrl = parseBluetoothController(st->showOut);
        m_btAvailable = ctrl.value("available").toBool();
        m_btPowered = ctrl.value("powered").toBool();
        m_btAdapterName = ctrl.value("name").toString();
        if (st->allOk) {
            m_bluetoothDevices = parseBluetoothDevices(st->allOut, st->pairedOut, st->connectedOut, st->trustedOut);
        } else if (!m_btAvailable) {
            m_bluetoothDevices.clear();
        }
        emit networkChanged();
    };

    m_deps.runAsync(m_bluetoothctlBin, {"show"}, [st, finalizeOne](const CommandResult &res) {
        if (res.exitCode == 0)
            st->showOut = res.stdoutText;
        finalizeOne();
    });
    m_deps.runAsync(m_bluetoothctlBin, {"devices"}, [st, finalizeOne](const CommandResult &res) {
        if (res.exitCode == 0) {
            st->allOut = res.stdoutText;
            st->allOk = true;
        }
        finalizeOne();
    });
    m_deps.runAsync(m_bluetoothctlBin, {"devices", "Paired"}, [st, finalizeOne](const CommandResult &res) {
        if (res.exitCode == 0)
            st->pairedOut = res.stdoutText;
        finalizeOne();
    });
    m_deps.runAsync(m_bluetoothctlBin, {"devices", "Connected"}, [st, finalizeOne](const CommandResult &res) {
        if (res.exitCode == 0)
            st->connectedOut = res.stdoutText;
        finalizeOne();
    });
    m_deps.runAsync(m_bluetoothctlBin, {"devices", "Trusted"}, [st, finalizeOne](const CommandResult &res) {
        if (res.exitCode == 0)
            st->trustedOut = res.stdoutText;
        finalizeOne();
    });
}

void DevicesBackend::refreshFirmwareSensors() {
    m_sensors = scanHwmonSensors(m_deps.sysRoot);
    int totalMetrics = 0;
    for (const QVariant &v : std::as_const(m_sensors))
        totalMetrics += v.toMap().value("metrics").toList().size();
    m_sensorCountCached = totalMetrics;
    updateSystemSummary();
    emit firmwareChanged();

    if (!m_fwupdmgrBin.isEmpty()) {
        beginBusy();
        m_deps.runAsync(m_fwupdmgrBin, {"get-devices", "--json"}, [this](const CommandResult &res) {
            if (res.exitCode == 0)
                m_firmwareDevices = parseFwupdmgrJson(res.stdoutText.toUtf8());
            else
                m_firmwareDevices.clear();
            emit firmwareChanged();
            endBusy();
        });
    }

    if (!m_lpstatBin.isEmpty()) {
        beginBusy();
        m_deps.runAsync(m_lpstatBin, {"-p"}, [this](const CommandResult &res) {
            if (res.exitCode == 0)
                m_printers = parseLpstat(res.stdoutText);
            emit firmwareChanged();
            endBusy();
        });
    }
}

void DevicesBackend::updateSystemSummary() {
    QVariantMap summary;
    summary.insert("hostname", QSysInfo::machineHostName());
    summary.insert("kernel", QSysInfo::kernelVersion());
    summary.insert("arch", QSysInfo::currentCpuArchitecture());

    // CPU model & cores
    QString cpuModel;
    int cpuCores = 0;
    const QString cpuText = readTrimmedFile(m_deps.procCpuinfoPath);
    for (const QString &line : cpuText.split('\n', Qt::SkipEmptyParts)) {
        if (line.startsWith("processor"))
            ++cpuCores;
        else if (cpuModel.isEmpty() && line.startsWith("model name"))
            cpuModel = line.section(':', 1).trimmed();
    }
    summary.insert("cpuModel", cpuModel.isEmpty() ? QSysInfo::currentCpuArchitecture() : cpuModel);
    summary.insert("cpuCores", cpuCores);

    // RAM total
    quint64 memBytes = 0;
    const QString memText = readTrimmedFile(m_deps.procMeminfoPath);
    for (const QString &line : memText.split('\n', Qt::SkipEmptyParts)) {
        if (line.startsWith("MemTotal:")) {
            const quint64 kB = line.section(':', 1).trimmed().section(' ', 0, 0).toULongLong();
            memBytes = kB * 1024ULL;
            break;
        }
    }
    summary.insert("memoryTotal", formatSizeBytes(memBytes));

    // GPU from PCI scan
    QString gpuName;
    for (const QVariant &v : std::as_const(m_pciDevices)) {
        const QVariantMap m = v.toMap();
        if (m.value("category").toString() == "gpu") {
            gpuName = m.value("name").toString();
            break;
        }
    }
    summary.insert("gpuName", gpuName);

    // Power / Battery from sysfs
    const QVariantList supplies = scanPowerSupplies(m_deps.sysRoot);
    bool acOnline = false;
    int battPct = -1;
    QString battStatus;
    for (const QVariant &v : supplies) {
        const QVariantMap m = v.toMap();
        if (m.value("type").toString() == "Mains" && m.value("online").toBool())
            acOnline = true;
        if (m.value("type").toString() == "Battery" && m.value("capacity").toInt() >= 0 && battPct < 0) {
            battPct = m.value("capacity").toInt();
            battStatus = m.value("status").toString();
        }
    }
    summary.insert("acOnline", acOnline);
    summary.insert("batteryPercent", battPct);
    summary.insert("batteryStatus", battStatus);
    summary.insert("supplies", supplies);

    m_systemSummary = summary;
    emit allChanged();
}

void DevicesBackend::grantUucpGroup() {
    if (!isValidUsername(m_deps.currentUser) || m_pkexecBin.isEmpty()) {
        setStatus("error", "toolMissing", "pkexec/usermod");
        return;
    }
    const QStringList cmd{"usermod", "-aG", "uucp", m_deps.currentUser};
    m_deps.notifyPolkit(cmd, "Opro Devices: Grant serial port (uucp) group access");
    beginBusy();
    m_deps.runAsync(m_pkexecBin, cmd, [this](const CommandResult &res) {
        endBusy();
        if (res.exitCode == 0) {
            refreshSerialPorts();
            setStatus("ok", "uucpAdded", m_deps.currentUser);
        } else {
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_pkexecBin));
        }
    });
}

void DevicesBackend::unlockSerialPort(const QString &portName) {
    if (!isValidSerialPortName(portName) || !isValidUsername(m_deps.currentUser) || m_pkexecBin.isEmpty()) {
        setStatus("error", "invalidDevice", portName);
        return;
    }
    const QString devPath = m_deps.devRoot + "/" + portName;
    QStringList cmd;
    if (!m_setfaclBin.isEmpty())
        cmd = {m_setfaclBin, "-m", "u:" + m_deps.currentUser + ":rw", devPath};
    else
        cmd = {"chmod", "666", devPath};

    m_deps.notifyPolkit(cmd, "Opro Devices: Grant read/write ACL to " + devPath);
    beginBusy();
    m_deps.runAsync(m_pkexecBin, cmd, [this, devPath](const CommandResult &res) {
        endBusy();
        if (res.exitCode == 0) {
            refreshSerialPorts();
            setStatus("ok", "portUnlocked", devPath);
        } else {
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_pkexecBin));
        }
    });
}

void DevicesBackend::checkPortHolders(const QString &portPath) {
    if (portPath.isEmpty() || (!portPath.startsWith("/dev/") && !portPath.startsWith(m_deps.devRoot + "/")))
        return;

    const QString bin = !m_lsofBin.isEmpty() ? m_lsofBin : m_fuserBin;
    if (bin.isEmpty()) {
        setStatus("error", "toolMissing", "lsof/fuser");
        return;
    }
    const QStringList args = !m_lsofBin.isEmpty() ? QStringList{"-t", portPath} : QStringList{portPath};
    m_deps.runAsync(bin, args, [this, portPath](const CommandResult &res) {
        const QString out = res.stdoutText.trimmed();
        m_portHolders.insert(portPath, out.isEmpty() ? QString("free") : out.simplified());
        emit serialChanged();
    });
}

void DevicesBackend::reauthorizeUsbDevice(const QString &busId) {
    if (!isValidUsbBusId(busId) || m_pkexecBin.isEmpty()) {
        setStatus("error", "invalidDevice", busId);
        return;
    }
    const QString authPath = m_deps.sysRoot + "/bus/usb/devices/" + busId + "/authorized";
    const QStringList cmd{"sh", "-c", "echo 0 > \"$1\" && sleep 0.25 && echo 1 > \"$1\"", "_", authPath};
    m_deps.notifyPolkit(cmd, "Opro Devices: Reset USB port " + busId);
    beginBusy();
    m_deps.runAsync(m_pkexecBin, cmd, [this, busId](const CommandResult &res) {
        endBusy();
        if (res.exitCode == 0) {
            refreshUsb();
            refreshSerialPorts();
            setStatus("ok", "usbReset", busId);
        } else {
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_pkexecBin));
        }
    });
}

void DevicesBackend::mountPartition(const QString &devPath) {
    if (!isValidBlockPath(devPath) || m_udisksctlBin.isEmpty()) {
        setStatus("error", "invalidDevice", devPath);
        return;
    }
    beginBusy();
    m_deps.runAsync(m_udisksctlBin, {"mount", "-b", devPath, "--no-user-interaction"}, [this, devPath](const CommandResult &res) {
        endBusy();
        if (res.exitCode == 0) {
            refreshStorage();
            setStatus("ok", "mounted", devPath);
        } else {
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_udisksctlBin));
        }
    });
}

void DevicesBackend::unmountPartition(const QString &devPath) {
    if (!isValidBlockPath(devPath) || m_udisksctlBin.isEmpty()) {
        setStatus("error", "invalidDevice", devPath);
        return;
    }
    beginBusy();
    m_deps.runAsync(m_udisksctlBin, {"unmount", "-b", devPath, "--no-user-interaction"}, [this, devPath](const CommandResult &res) {
        endBusy();
        if (res.exitCode == 0) {
            refreshStorage();
            setStatus("ok", "unmounted", devPath);
        } else {
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_udisksctlBin));
        }
    });
}

void DevicesBackend::ejectDrive(const QString &devPath) {
    if (!isValidBlockPath(devPath) || m_udisksctlBin.isEmpty()) {
        setStatus("error", "invalidDevice", devPath);
        return;
    }
    beginBusy();
    m_deps.runAsync(m_udisksctlBin, {"power-off", "-b", devPath, "--no-user-interaction"}, [this, devPath](const CommandResult &res) {
        endBusy();
        if (res.exitCode == 0) {
            refreshStorage();
            setStatus("ok", "ejected", devPath);
        } else {
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_udisksctlBin));
        }
    });
}

void DevicesBackend::openMountPoint(const QString &mountPath) {
    if (mountPath.isEmpty() || !QFileInfo::exists(mountPath))
        return;
    if (!m_launchFilesBin.isEmpty()) {
        if (m_launchFilesBin.endsWith(QLatin1String("opro-exec")))
            QProcess::startDetached(m_launchFilesBin, {QStringLiteral("files"), mountPath});
        else
            QProcess::startDetached(m_launchFilesBin, {mountPath});
    } else if (!m_xdgOpenBin.isEmpty()) {
        QProcess::startDetached(m_xdgOpenBin, {mountPath});
    }
}

void DevicesBackend::setDefaultAudioNode(int nodeId) {
    if (nodeId <= 0 || m_wpctlBin.isEmpty())
        return;
    beginBusy();
    m_deps.runAsync(m_wpctlBin, {"set-default", QString::number(nodeId)}, [this](const CommandResult &res) {
        endBusy();
        if (res.exitCode == 0) {
            refreshMultimedia();
            setStatus("ok", "audioDefaultSet");
        } else {
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_wpctlBin));
        }
    });
}

static QString btResultError(const DevicesBackend::CommandResult &res) {
    return OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, QStringLiteral("bluetoothctl"));
}

void DevicesBackend::cleanupBluetoothScan(bool emitChange) {
    m_btScanStopping = true;
    if (m_btScanCountdown) {
        m_btScanCountdown->stop();
        m_btScanCountdown->deleteLater();
        m_btScanCountdown = nullptr;
    }
    if (m_btScanPoll) {
        m_btScanPoll->stop();
        m_btScanPoll->deleteLater();
        m_btScanPoll = nullptr;
    }
    if (m_btEventDebounce) {
        m_btEventDebounce->stop();
        m_btEventDebounce->deleteLater();
        m_btEventDebounce = nullptr;
    }
    if (m_btScanProc) {
        QProcess *proc = m_btScanProc;
        m_btScanProc = nullptr;
        proc->disconnect();
        if (proc->state() != QProcess::NotRunning) {
            proc->terminate();
            if (!proc->waitForFinished(400)) {
                proc->kill();
                proc->waitForFinished(400);
            }
        }
        proc->deleteLater();
    }
    const bool changed = m_btScanning || m_btScanSecondsLeft != 0;
    m_btScanning = false;
    m_btScanSecondsLeft = 0;
    m_btScanStopping = false;
    if (emitChange && changed)
        emit networkChanged();
}

void DevicesBackend::toggleBluetoothPower(bool on) {
    if (m_bluetoothctlBin.isEmpty()) {
        setStatus("error", "toolMissing", "bluetoothctl");
        return;
    }
    if (!on && m_btScanning)
        stopBluetoothScan();

    beginBusy();
    m_deps.runAsync(m_bluetoothctlBin, {"power", on ? "on" : "off"}, [this, on](const CommandResult &res) {
        endBusy();
        refreshBluetoothDevices();
        if (res.exitCode == 0)
            setStatus("ok", on ? "btPowerOn" : "btPowerOff");
        else
            setStatus("error", "actionFailed", btResultError(res));
    });
}

void DevicesBackend::startBluetoothScan(int durationSec) {
    if (m_bluetoothctlBin.isEmpty()) {
        setStatus("error", "toolMissing", "bluetoothctl");
        return;
    }
    if (m_btScanning)
        cleanupBluetoothScan(false);

    const int secs = qBound(5, durationSec > 0 ? durationSec : m_deps.bluetoothScanDurationSec, 30);
    m_btScanning = true;
    m_btScanSecondsLeft = secs;
    m_btScanStopping = false;
    emit networkChanged();
    setStatus("ok", "btScanStarted");

    const QStringList scanArgs{"--timeout", QString::number(secs), "scan", "on"};
    if (!m_deps.useExternalScanProcess) {
        m_deps.runAsync(m_bluetoothctlBin, scanArgs, [this](const CommandResult &res) {
            if (!m_btScanning)
                return;
            m_btScanning = false;
            m_btScanSecondsLeft = 0;
            refreshBluetoothDevices();
            if (res.exitCode != 0 && !btResultError(res).isEmpty())
                setStatus("error", "actionFailed", btResultError(res));
            else
                emit networkChanged();
        });
        return;
    }

    auto *proc = new QProcess(this);
    m_btScanProc = proc;

    m_btScanCountdown = new QTimer(this);
    m_btScanCountdown->setInterval(1000);
    connect(m_btScanCountdown, &QTimer::timeout, this, [this]() {
        if (!m_btScanning)
            return;
        if (m_btScanSecondsLeft > 0)
            --m_btScanSecondsLeft;
        emit networkChanged();
    });
    m_btScanCountdown->start();

    m_btScanPoll = new QTimer(this);
    m_btScanPoll->setInterval(2500);
    connect(m_btScanPoll, &QTimer::timeout, this, &DevicesBackend::refreshBluetoothDevices);
    m_btScanPoll->start();

    m_btEventDebounce = new QTimer(this);
    m_btEventDebounce->setSingleShot(true);
    m_btEventDebounce->setInterval(350);
    connect(m_btEventDebounce, &QTimer::timeout, this, &DevicesBackend::refreshBluetoothDevices);

    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc]() {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput());
        if (out.contains("Device ") && m_btEventDebounce)
            m_btEventDebounce->start();
    });

    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError err) {
        if (err == QProcess::FailedToStart) {
            const QString msg = proc->errorString();
            cleanupBluetoothScan(true);
            refreshBluetoothDevices();
            setStatus("error", "actionFailed", msg);
        }
    });

    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        if (m_btScanProc != proc)
            return;
        const bool userStopped = m_btScanStopping;
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        cleanupBluetoothScan(true);
        refreshBluetoothDevices();
        if (!userStopped && exitCode != 0 && !err.isEmpty())
            setStatus("error", "actionFailed", err);
    });

    proc->start(m_bluetoothctlBin, scanArgs);
}

void DevicesBackend::stopBluetoothScan() {
    cleanupBluetoothScan(true);
    if (!m_bluetoothctlBin.isEmpty()) {
        m_deps.runAsync(m_bluetoothctlBin, {"scan", "off"}, [this](const CommandResult &) {
            refreshBluetoothDevices();
        });
    }
    setStatus("ok", "btScanStopped");
}

void DevicesBackend::pairBluetooth(const QString &mac) {
    if (!isValidMacAddress(mac)) {
        setStatus("error", "invalidDevice", mac);
        return;
    }
    if (m_bluetoothctlBin.isEmpty()) {
        setStatus("error", "toolMissing", "bluetoothctl");
        return;
    }
    const QString upperMac = mac.toUpper();
    m_btBusyMac = upperMac;
    emit networkChanged();
    beginBusy();

    m_deps.runAsync(m_bluetoothctlBin, {"--timeout", "12", "pair", upperMac}, [this, upperMac](const CommandResult &pairRes) {
        if (pairRes.exitCode != 0) {
            m_btBusyMac.clear();
            endBusy();
            refreshBluetoothDevices();
            setStatus("error", "actionFailed", btResultError(pairRes));
            return;
        }
        m_deps.runAsync(m_bluetoothctlBin, {"trust", upperMac}, [this, upperMac](const CommandResult &) {
            m_deps.runAsync(m_bluetoothctlBin, {"connect", upperMac}, [this, upperMac](const CommandResult &connRes) {
                m_btBusyMac.clear();
                endBusy();
                refreshBluetoothDevices();
                if (connRes.exitCode == 0)
                    setStatus("ok", "btPaired", upperMac);
                else
                    setStatus("error", "actionFailed", btResultError(connRes));
            });
        });
    });
}

void DevicesBackend::connectBluetooth(const QString &mac) {
    if (!isValidMacAddress(mac)) {
        setStatus("error", "invalidDevice", mac);
        return;
    }
    if (m_bluetoothctlBin.isEmpty())
        return;
    const QString upperMac = mac.toUpper();
    m_btBusyMac = upperMac;
    emit networkChanged();
    beginBusy();
    m_deps.runAsync(m_bluetoothctlBin, {"connect", upperMac}, [this, upperMac](const CommandResult &res) {
        m_btBusyMac.clear();
        endBusy();
        refreshBluetoothDevices();
        if (res.exitCode == 0)
            setStatus("ok", "btConnected", upperMac);
        else
            setStatus("error", "actionFailed", btResultError(res));
    });
}

void DevicesBackend::disconnectBluetooth(const QString &mac) {
    if (!isValidMacAddress(mac)) {
        setStatus("error", "invalidDevice", mac);
        return;
    }
    if (m_bluetoothctlBin.isEmpty())
        return;
    const QString upperMac = mac.toUpper();
    m_btBusyMac = upperMac;
    emit networkChanged();
    beginBusy();
    m_deps.runAsync(m_bluetoothctlBin, {"disconnect", upperMac}, [this, upperMac](const CommandResult &res) {
        m_btBusyMac.clear();
        endBusy();
        refreshBluetoothDevices();
        if (res.exitCode == 0)
            setStatus("ok", "btDisconnected", upperMac);
        else
            setStatus("error", "actionFailed", btResultError(res));
    });
}

void DevicesBackend::trustBluetooth(const QString &mac, bool trusted) {
    if (!isValidMacAddress(mac)) {
        setStatus("error", "invalidDevice", mac);
        return;
    }
    if (m_bluetoothctlBin.isEmpty())
        return;
    const QString upperMac = mac.toUpper();
    m_btBusyMac = upperMac;
    emit networkChanged();
    beginBusy();
    m_deps.runAsync(m_bluetoothctlBin, {trusted ? "trust" : "untrust", upperMac}, [this, upperMac, trusted](const CommandResult &res) {
        m_btBusyMac.clear();
        endBusy();
        refreshBluetoothDevices();
        if (res.exitCode == 0)
            setStatus("ok", trusted ? "btTrusted" : "btUntrusted", upperMac);
        else
            setStatus("error", "actionFailed", btResultError(res));
    });
}

void DevicesBackend::removeBluetooth(const QString &mac) {
    if (!isValidMacAddress(mac)) {
        setStatus("error", "invalidDevice", mac);
        return;
    }
    if (m_bluetoothctlBin.isEmpty())
        return;
    const QString upperMac = mac.toUpper();
    m_btBusyMac = upperMac;
    emit networkChanged();
    beginBusy();
    m_deps.runAsync(m_bluetoothctlBin, {"remove", upperMac}, [this, upperMac](const CommandResult &res) {
        m_btBusyMac.clear();
        endBusy();
        refreshBluetoothDevices();
        if (res.exitCode == 0)
            setStatus("ok", "btRemoved", upperMac);
        else
            setStatus("error", "actionFailed", btResultError(res));
    });
}

void DevicesBackend::toggleRfkill(int rfkillId, bool currentlyBlocked) {
    if (rfkillId < 0 || m_rfkillBin.isEmpty())
        return;
    const QString op = currentlyBlocked ? "unblock" : "block";
    beginBusy();
    m_deps.runAsync(m_rfkillBin, {op, QString::number(rfkillId)}, [this](const CommandResult &res) {
        endBusy();
        refreshNetworkBluetooth();
        if (res.exitCode == 0)
            setStatus("ok", "rfkillToggled");
        else
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_rfkillBin));
    });
}

void DevicesBackend::refreshFirmwareMetadata() {
    if (m_fwupdmgrBin.isEmpty()) {
        setStatus("error", "toolMissing", "fwupdmgr");
        return;
    }
    beginBusy();
    m_deps.runAsync(m_fwupdmgrBin, {"refresh", "--force"}, [this](const CommandResult &res) {
        endBusy();
        refreshFirmwareSensors();
        if (res.exitCode == 0 || res.exitCode == 2)
            setStatus("ok", "fwRefreshed");
        else
            setStatus("error", "actionFailed", OproErrors::humanizeCommandError(res.exitCode, res.stderrText, res.stdoutText, res.errorText, false, m_fwupdmgrBin));
    });
}

void DevicesBackend::exportHardwareReport(const QString &path) {
    const QString target = path.isEmpty() ? (QDir::homePath() + "/opro-hardware-report.md") : path;
    QSaveFile file(target);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        setStatus("error", "exportFailed", target);
        return;
    }

    QString out;
    QTextStream ts(&out);
    ts << "# Opro Hardware & Devices Report\n\n";
    ts << "- Hostname: " << m_systemSummary.value("hostname").toString() << "\n";
    ts << "- Kernel: " << m_systemSummary.value("kernel").toString() << "\n";
    ts << "- CPU: " << m_systemSummary.value("cpuModel").toString() << " (" << m_systemSummary.value("cpuCores").toInt()
       << " threads)\n";
    ts << "- Memory: " << m_systemSummary.value("memoryTotal").toString() << "\n";
    if (!m_systemSummary.value("gpuName").toString().isEmpty())
        ts << "- GPU: " << m_systemSummary.value("gpuName").toString() << "\n";
    ts << "\n## COM & Serial Ports (" << m_serialPorts.size() << ")\n";
    for (const QVariant &v : std::as_const(m_serialPorts)) {
        const QVariantMap m = v.toMap();
        ts << "- " << m.value("path").toString() << " | " << m.value("chip").toString()
           << " | driver=" << m.value("driver").toString()
           << " | vidPid=" << m.value("vidPid").toString() << "\n";
    }
    ts << "\n## USB Devices (" << m_usbDevices.size() << ")\n";
    for (const QVariant &v : std::as_const(m_usbDevices)) {
        const QVariantMap m = v.toMap();
        ts << "- " << m.value("busId").toString() << " | " << m.value("vidPid").toString()
           << " | " << m.value("product").toString() << " (" << m.value("speed").toString() << ")\n";
    }
    ts << "\n## Storage Drives (" << m_storageDevices.size() << ")\n";
    for (const QVariant &v : std::as_const(m_storageDevices)) {
        const QVariantMap m = v.toMap();
        ts << "- " << m.value("path").toString() << " | " << m.value("model").toString()
           << " | " << m.value("sizeText").toString() << "\n";
    }
    ts << "\n## PCI Controllers (" << m_pciDevices.size() << ")\n";
    for (const QVariant &v : std::as_const(m_pciDevices)) {
        const QVariantMap m = v.toMap();
        ts << "- " << m.value("slot").toString() << " | " << m.value("name").toString()
           << " | driver=" << m.value("driver").toString() << "\n";
    }

    const QByteArray bytes = out.toUtf8();
    if (file.write(bytes) != bytes.size() || !file.commit()) {
        setStatus("error", "exportFailed", target);
        return;
    }
    setStatus("ok", "reportSaved", target);
}

void DevicesBackend::selectDevice(const QVariantMap &device) {
    m_selectedDevice = device;
    emit selectedChanged();
}

void DevicesBackend::clearHotplugEvents() {
    if (m_hotplugEvents.isEmpty())
        return;
    m_hotplugEvents.clear();
    emit hotplugChanged();
}

void DevicesBackend::launchSuiteApp(const QString &appName, const QStringList &args) {
    static const QStringList allowed{
        QStringLiteral("opro-disks"),
        QStringLiteral("opro-audio"),
        QStringLiteral("opro-network"),
    };
    if (!allowed.contains(appName))
        return;
    QString bin = QDir::homePath() + "/.local/bin/" + appName;
    if (!QFileInfo::exists(bin) || !QFileInfo(bin).isExecutable())
        bin = m_deps.findExecutable(appName);
    if (bin.isEmpty())
        bin = appName;
    QProcess::startDetached(bin, args);
}

void DevicesBackend::dismissStatus() {
    if (m_statusKind.isEmpty() && m_statusCode.isEmpty() && m_statusArg.isEmpty())
        return;
    m_statusKind.clear();
    m_statusCode.clear();
    m_statusArg.clear();
    emit statusChanged();
}

void DevicesBackend::showNotice(const QString &kind, const QString &code, const QString &arg) {
    setStatus(kind, code, arg);
}

void DevicesBackend::setStatus(const QString &kind, const QString &code, const QString &arg) {
    m_statusKind = kind;
    m_statusCode = code;
    m_statusArg = arg;
    emit statusChanged();
}

void DevicesBackend::beginBusy() {
    ++m_busyCount;
    if (m_busyCount == 1)
        emit allChanged();
}

void DevicesBackend::endBusy() {
    if (m_busyCount > 0)
        --m_busyCount;
    if (m_busyCount == 0)
        emit allChanged();
}
