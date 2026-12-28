#pragma once

#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class DevicesBackend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap systemSummary READ systemSummary NOTIFY allChanged)
    Q_PROPERTY(QVariantList serialPorts READ serialPorts NOTIFY serialChanged)
    Q_PROPERTY(QVariantList usbDevices READ usbDevices NOTIFY usbChanged)
    Q_PROPERTY(QVariantList storageDevices READ storageDevices NOTIFY storageChanged)
    Q_PROPERTY(QVariantList pciDevices READ pciDevices NOTIFY pciChanged)
    Q_PROPERTY(QVariantList audioDevices READ audioDevices NOTIFY mediaChanged)
    Q_PROPERTY(QVariantList cameras READ cameras NOTIFY mediaChanged)
    Q_PROPERTY(QVariantList inputDevices READ inputDevices NOTIFY mediaChanged)
    Q_PROPERTY(QVariantList networkDevices READ networkDevices NOTIFY networkChanged)
    Q_PROPERTY(QVariantList bluetoothDevices READ bluetoothDevices NOTIFY networkChanged)
    Q_PROPERTY(QVariantList rfkillDevices READ rfkillDevices NOTIFY networkChanged)
    Q_PROPERTY(bool bluetoothAvailable READ bluetoothAvailable NOTIFY networkChanged)
    Q_PROPERTY(bool bluetoothPowered READ bluetoothPowered NOTIFY networkChanged)
    Q_PROPERTY(bool bluetoothScanning READ bluetoothScanning NOTIFY networkChanged)
    Q_PROPERTY(int bluetoothScanSecondsLeft READ bluetoothScanSecondsLeft NOTIFY networkChanged)
    Q_PROPERTY(QString bluetoothAdapterName READ bluetoothAdapterName NOTIFY networkChanged)
    Q_PROPERTY(QString bluetoothBusyMac READ bluetoothBusyMac NOTIFY networkChanged)
    Q_PROPERTY(QVariantList firmwareDevices READ firmwareDevices NOTIFY firmwareChanged)
    Q_PROPERTY(QVariantList sensors READ sensors NOTIFY firmwareChanged)
    Q_PROPERTY(QVariantList printers READ printers NOTIFY firmwareChanged)
    Q_PROPERTY(QVariantList hotplugEvents READ hotplugEvents NOTIFY hotplugChanged)

    Q_PROPERTY(int serialCount READ serialCount NOTIFY serialChanged)
    Q_PROPERTY(int usbCount READ usbCount NOTIFY usbChanged)
    Q_PROPERTY(int storageCount READ storageCount NOTIFY storageChanged)
    Q_PROPERTY(int pciCount READ pciCount NOTIFY pciChanged)
    Q_PROPERTY(int audioCount READ audioCount NOTIFY mediaChanged)
    Q_PROPERTY(int cameraCount READ cameraCount NOTIFY mediaChanged)
    Q_PROPERTY(int inputCount READ inputCount NOTIFY mediaChanged)
    Q_PROPERTY(int networkCount READ networkCount NOTIFY networkChanged)
    Q_PROPERTY(int bluetoothCount READ bluetoothCount NOTIFY networkChanged)
    Q_PROPERTY(int firmwareCount READ firmwareCount NOTIFY firmwareChanged)
    Q_PROPERTY(int sensorCount READ sensorCount NOTIFY firmwareChanged)

    Q_PROPERTY(bool userInUucpGroup READ userInUucpGroup NOTIFY serialChanged)
    Q_PROPERTY(QString currentUser READ currentUser CONSTANT)
    Q_PROPERTY(QVariantMap portHolders READ portHolders NOTIFY serialChanged)
    Q_PROPERTY(QVariantMap selectedDevice READ selectedDevice NOTIFY selectedChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY allChanged)
    Q_PROPERTY(bool fwupdAvailable READ fwupdAvailable NOTIFY firmwareChanged)

    Q_PROPERTY(QString statusKind READ statusKind NOTIFY statusChanged)
    Q_PROPERTY(QString statusCode READ statusCode NOTIFY statusChanged)
    Q_PROPERTY(QString statusArg READ statusArg NOTIFY statusChanged)

public:
    struct CommandResult {
        int exitCode = -1;
        QString stdoutText;
        QString stderrText;
        QString errorText;
    };

    struct Dependencies {
        QString sysRoot;
        QString devRoot;
        QString etcGroupPath;
        QString procCpuinfoPath;
        QString procMeminfoPath;
        QString currentUser;
        std::function<QString(const QString &)> findExecutable;
        std::function<void(const QString &, const QStringList &, std::function<void(const CommandResult &)>)> runAsync;
        std::function<void(const QStringList &, const QString &)> notifyPolkit;
        std::function<bool(const QString &)> checkReadWriteAccess;
        bool autoLoadOnStart = true;
        bool enableHotplugMonitor = true;
        bool useExternalScanProcess = true;
        int bluetoothScanDurationSec = 15;
    };

    explicit DevicesBackend(QObject *parent = nullptr);
    explicit DevicesBackend(Dependencies deps, QObject *parent = nullptr);
    ~DevicesBackend() override;

    QVariantMap systemSummary() const { return m_systemSummary; }
    QVariantList serialPorts() const { return m_serialPorts; }
    QVariantList usbDevices() const { return m_usbDevices; }
    QVariantList storageDevices() const { return m_storageDevices; }
    QVariantList pciDevices() const { return m_pciDevices; }
    QVariantList audioDevices() const { return m_audioDevices; }
    QVariantList cameras() const { return m_cameras; }
    QVariantList inputDevices() const { return m_inputDevices; }
    QVariantList networkDevices() const { return m_networkDevices; }
    QVariantList bluetoothDevices() const { return m_bluetoothDevices; }
    QVariantList rfkillDevices() const { return m_rfkillDevices; }
    bool bluetoothAvailable() const { return m_btAvailable; }
    bool bluetoothPowered() const { return m_btPowered; }
    bool bluetoothScanning() const { return m_btScanning; }
    int bluetoothScanSecondsLeft() const { return m_btScanSecondsLeft; }
    QString bluetoothAdapterName() const { return m_btAdapterName; }
    QString bluetoothBusyMac() const { return m_btBusyMac; }
    QVariantList firmwareDevices() const { return m_firmwareDevices; }
    QVariantList sensors() const { return m_sensors; }
    QVariantList printers() const { return m_printers; }
    QVariantList hotplugEvents() const { return m_hotplugEvents; }

    int serialCount() const { return m_serialPorts.size(); }
    int usbCount() const { return m_usbDevices.size(); }
    int storageCount() const { return m_storageDevices.size(); }
    int pciCount() const { return m_pciDevices.size(); }
    int audioCount() const { return m_audioDevices.size(); }
    int cameraCount() const { return m_cameras.size(); }
    int inputCount() const { return m_inputDevices.size(); }
    int networkCount() const { return m_networkDevices.size(); }
    int bluetoothCount() const { return m_bluetoothDevices.size(); }
    int firmwareCount() const { return m_firmwareDevices.size(); }
    int sensorCount() const { return m_sensorCountCached; }

    bool userInUucpGroup() const { return m_userInUucpGroup; }
    QString currentUser() const { return m_deps.currentUser; }
    QVariantMap portHolders() const { return m_portHolders; }
    QVariantMap selectedDevice() const { return m_selectedDevice; }
    bool busy() const { return m_busyCount > 0; }
    bool fwupdAvailable() const { return m_fwupdAvailable; }

    QString statusKind() const { return m_statusKind; }
    QString statusCode() const { return m_statusCode; }
    QString statusArg() const { return m_statusArg; }

    // Validators & static parsers (unit-tested).
    static bool isValidSerialPortName(const QString &name);
    static bool isValidUsbBusId(const QString &busId);
    static bool isValidBlockPath(const QString &path);
    static bool isValidMacAddress(const QString &mac);
    static bool isValidUsername(const QString &user);

    static QString friendlyUsbSerialChip(const QString &vid, const QString &pid, const QString &driver);
    static QString uartTypeLabel(int typeCode);
    static QString formatSizeBytes(quint64 bytes);
    static bool checkUserInGroup(const QString &etcGroupPath, const QString &groupName, const QString &username);

    static QVariantList scanSerialPorts(const QString &sysRoot, const QString &devRoot,
                                        const std::function<bool(const QString &)> &checkAccess);
    static QVariantList scanUsbDevices(const QString &sysRoot);
    static QVariantList scanCameras(const QString &sysRoot);
    static QVariantList scanInputDevices(const QString &sysRoot);
    static QVariantList scanSysfsNet(const QString &sysRoot);
    static QVariantList scanPowerSupplies(const QString &sysRoot);
    static QVariantList scanHwmonSensors(const QString &sysRoot);

    static QVariantList parseLsblkJson(const QByteArray &json);
    static QVariantList parseLspciNnk(const QString &output);
    static QVariantList parseWpctlStatus(const QString &output);
    static QVariantMap parseNmcliDevices(const QString &output);
    static QVariantList parseRfkillJson(const QByteArray &json);
    static QVariantMap parseBluetoothController(const QString &showOut);
    static QVariantList parseBluetoothDevices(const QString &allOut, const QString &connectedOut);
    static QVariantList parseBluetoothDevices(const QString &allOut, const QString &pairedOut,
                                              const QString &connectedOut, const QString &trustedOut);
    static QVariantList parseFwupdmgrJson(const QByteArray &json);
    static QVariantList parseLpstat(const QString &output);
    static QVariantMap parseUdevEventBlock(const QString &block);

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void refreshSerialPorts();
    Q_INVOKABLE void refreshUsb();
    Q_INVOKABLE void refreshStorage();
    Q_INVOKABLE void refreshPci();
    Q_INVOKABLE void refreshMultimedia();
    Q_INVOKABLE void refreshNetworkBluetooth();
    Q_INVOKABLE void refreshFirmwareSensors();

    Q_INVOKABLE void grantUucpGroup();
    Q_INVOKABLE void unlockSerialPort(const QString &portName);
    Q_INVOKABLE void checkPortHolders(const QString &portPath);
    Q_INVOKABLE void reauthorizeUsbDevice(const QString &busId);
    Q_INVOKABLE void mountPartition(const QString &devPath);
    Q_INVOKABLE void unmountPartition(const QString &devPath);
    Q_INVOKABLE void ejectDrive(const QString &devPath);
    Q_INVOKABLE void openMountPoint(const QString &mountPath);
    Q_INVOKABLE void setDefaultAudioNode(int nodeId);
    Q_INVOKABLE void refreshBluetoothDevices();
    Q_INVOKABLE void toggleBluetoothPower(bool on);
    Q_INVOKABLE void startBluetoothScan(int durationSec = 0);
    Q_INVOKABLE void stopBluetoothScan();
    Q_INVOKABLE void pairBluetooth(const QString &mac);
    Q_INVOKABLE void connectBluetooth(const QString &mac);
    Q_INVOKABLE void disconnectBluetooth(const QString &mac);
    Q_INVOKABLE void trustBluetooth(const QString &mac, bool trusted);
    Q_INVOKABLE void removeBluetooth(const QString &mac);
    Q_INVOKABLE void toggleRfkill(int rfkillId, bool currentlyBlocked);
    Q_INVOKABLE void refreshFirmwareMetadata();
    Q_INVOKABLE void exportHardwareReport(const QString &path = QString());
    Q_INVOKABLE void launchSuiteApp(const QString &appName, const QStringList &args = {});

    Q_INVOKABLE void selectDevice(const QVariantMap &device);
    Q_INVOKABLE void clearHotplugEvents();
    Q_INVOKABLE void dismissStatus();
    Q_INVOKABLE void showNotice(const QString &kind, const QString &code, const QString &arg = QString());

signals:
    void allChanged();
    void serialChanged();
    void usbChanged();
    void storageChanged();
    void pciChanged();
    void mediaChanged();
    void networkChanged();
    void firmwareChanged();
    void hotplugChanged();
    void selectedChanged();
    void statusChanged();

private:
    Dependencies defaultDependencies();
    void init();
    void updateSystemSummary();
    void startHotplugMonitor();
    void setStatus(const QString &kind, const QString &code, const QString &arg = {});
    void beginBusy();
    void endBusy();
    void cleanupBluetoothScan(bool emitChange = true);

    Dependencies m_deps;

    QString m_lsblkBin;
    QString m_lspciBin;
    QString m_udisksctlBin;
    QString m_wpctlBin;
    QString m_nmcliBin;
    QString m_bluetoothctlBin;
    QString m_rfkillBin;
    QString m_fwupdmgrBin;
    QString m_lpstatBin;
    QString m_udevadmBin;
    QString m_fuserBin;
    QString m_lsofBin;
    QString m_pkexecBin;
    QString m_setfaclBin;
    QString m_omarchyShellBin;
    QString m_launchFilesBin;
    QString m_xdgOpenBin;

    QVariantMap m_systemSummary;
    QVariantList m_serialPorts;
    QVariantList m_usbDevices;
    QVariantList m_storageDevices;
    QVariantList m_pciDevices;
    QVariantList m_audioDevices;
    QVariantList m_cameras;
    QVariantList m_inputDevices;
    QVariantList m_networkDevices;
    QVariantList m_bluetoothDevices;
    QVariantList m_rfkillDevices;
    bool m_btAvailable = false;
    bool m_btPowered = false;
    bool m_btScanning = false;
    bool m_btScanStopping = false;
    int m_btScanSecondsLeft = 0;
    QString m_btAdapterName;
    QString m_btBusyMac;
    int m_btRefreshSeq = 0;
    QVariantList m_firmwareDevices;
    QVariantList m_sensors;
    QVariantList m_printers;
    QVariantList m_hotplugEvents;
    int m_sensorCountCached = 0;

    bool m_userInUucpGroup = false;
    bool m_fwupdAvailable = false;
    QVariantMap m_portHolders;
    QVariantMap m_selectedDevice;
    int m_busyCount = 0;

    QString m_statusKind;
    QString m_statusCode;
    QString m_statusArg;

    QList<QProcess *> m_activeOneShots;
    QProcess *m_monitorProc = nullptr;
    QString m_monitorBuffer;
    QTimer m_hotplugDebounce;
    QProcess *m_btScanProc = nullptr;
    QTimer *m_btScanCountdown = nullptr;
    QTimer *m_btScanPoll = nullptr;
    QTimer *m_btEventDebounce = nullptr;
};
