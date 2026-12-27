#pragma once

#include <QByteArray>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class QProcess;

class DisksBackend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString activeTab READ activeTab WRITE setActiveTab NOTIFY navigationChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool logDrawerOpen READ logDrawerOpen WRITE setLogDrawerOpen NOTIFY logChanged)
    Q_PROPERTY(QString liveLogText READ liveLogText NOTIFY logChanged)
    Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY bannerChanged)
    Q_PROPERTY(bool statusBannerError READ statusBannerError NOTIFY bannerChanged)

    Q_PROPERTY(bool lsblkAvailable READ lsblkAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool udisksAvailable READ udisksAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool smartctlAvailable READ smartctlAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool btrfsAvailable READ btrfsAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool cryptsetupAvailable READ cryptsetupAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool ddAvailable READ ddAvailable NOTIFY stateChanged)

    Q_PROPERTY(QVariantList drives READ drives NOTIFY drivesChanged)
    Q_PROPERTY(int driveCount READ driveCount NOTIFY drivesChanged)
    Q_PROPERTY(QVariantList removableDrives READ removableDrives NOTIFY drivesChanged)
    Q_PROPERTY(int removableCount READ removableCount NOTIFY drivesChanged)
    Q_PROPERTY(int mountedVolumeCount READ mountedVolumeCount NOTIFY drivesChanged)
    Q_PROPERTY(qint64 rootTotalBytes READ rootTotalBytes NOTIFY stateChanged)
    Q_PROPERTY(qint64 rootUsedBytes READ rootUsedBytes NOTIFY stateChanged)
    Q_PROPERTY(qint64 rootAvailBytes READ rootAvailBytes NOTIFY stateChanged)
    Q_PROPERTY(int rootUsedPercent READ rootUsedPercent NOTIFY stateChanged)
    Q_PROPERTY(QString rootSummaryText READ rootSummaryText NOTIFY stateChanged)
    Q_PROPERTY(int hottestDriveTempC READ hottestDriveTempC NOTIFY drivesChanged)

    Q_PROPERTY(QString selectedDrivePath READ selectedDrivePath NOTIFY selectionChanged)
    Q_PROPERTY(QVariantMap selectedDrive READ selectedDrive NOTIFY selectionChanged)
    Q_PROPERTY(QString selectedPartitionPath READ selectedPartitionPath NOTIFY selectionChanged)
    Q_PROPERTY(QVariantMap selectedPartition READ selectedPartition NOTIFY selectionChanged)

    Q_PROPERTY(QString analyzerPath READ analyzerPath NOTIFY analyzerChanged)
    Q_PROPERTY(bool analyzerScanning READ analyzerScanning NOTIFY analyzerChanged)
    Q_PROPERTY(qint64 analyzerTotalBytes READ analyzerTotalBytes NOTIFY analyzerChanged)
    Q_PROPERTY(QString analyzerTotalText READ analyzerTotalText NOTIFY analyzerChanged)
    Q_PROPERTY(QString analyzerFilter READ analyzerFilter WRITE setAnalyzerFilter NOTIFY analyzerFilterChanged)
    Q_PROPERTY(QVariantList analyzerEntries READ analyzerEntries NOTIFY analyzerFilterChanged)
    Q_PROPERTY(int analyzerAllCount READ analyzerAllCount NOTIFY analyzerChanged)
    Q_PROPERTY(QVariantList analyzerBreadcrumbs READ analyzerBreadcrumbs NOTIFY analyzerChanged)
    Q_PROPERTY(QVariantList cacheInsights READ cacheInsights NOTIFY cacheInsightsChanged)

    Q_PROPERTY(QVariantList healthDrives READ healthDrives NOTIFY drivesChanged)
    Q_PROPERTY(QVariantMap smartReports READ smartReports NOTIFY smartChanged)
    Q_PROPERTY(QString btrfsUsageText READ btrfsUsageText NOTIFY smartChanged)

    Q_PROPERTY(QString flashImagePath READ flashImagePath NOTIFY flasherChanged)
    Q_PROPERTY(QString flashImageName READ flashImageName NOTIFY flasherChanged)
    Q_PROPERTY(qint64 flashImageSizeBytes READ flashImageSizeBytes NOTIFY flasherChanged)
    Q_PROPERTY(QString flashImageSizeText READ flashImageSizeText NOTIFY flasherChanged)
    Q_PROPERTY(QString flashImageSha256 READ flashImageSha256 NOTIFY flasherChanged)
    Q_PROPERTY(bool flashHashing READ flashHashing NOTIFY flasherChanged)
    Q_PROPERTY(QString flashTargetDevice READ flashTargetDevice NOTIFY flasherChanged)
    Q_PROPERTY(bool flashInProgress READ flashInProgress NOTIFY flasherChanged)
    Q_PROPERTY(int flashProgressPercent READ flashProgressPercent NOTIFY flasherChanged)
    Q_PROPERTY(QString flashSpeedText READ flashSpeedText NOTIFY flasherChanged)
    Q_PROPERTY(qint64 flashBytesWritten READ flashBytesWritten NOTIFY flasherChanged)

public:
    struct CommandResult {
        int exitCode = 0;
        QString stdOut;
        QString stdErr;
        bool timedOut = false;
        QString startError;
    };

    using AsyncCommandRunner = std::function<void(const QString &program,
                                                const QStringList &args,
                                                const QByteArray &stdinData,
                                                std::function<void(const QString &chunk)> onOutput,
                                                std::function<void(const CommandResult &result)> onFinished)>;

    struct Dependencies {
        std::function<QString(const QString &)> findExecutable;
        AsyncCommandRunner runAsync;
        std::function<bool(const QString &path, QString *errorOut)> trashFile;
        std::function<bool(const QString &program, const QStringList &args)> startDetached;
        QString sysfsRoot = QStringLiteral("/sys");
        QString homeDir;
        bool useDirectScanProcess = false;
        bool autoLoad = true;
    };

    explicit DisksBackend(QObject *parent = nullptr);
    DisksBackend(const Dependencies &deps, QObject *parent);
    ~DisksBackend() override;

    static Dependencies defaultDependencies();

    QString activeTab() const { return m_activeTab; }
    void setActiveTab(const QString &tab);

    bool busy() const { return m_busyCount > 0; }
    bool logDrawerOpen() const { return m_logDrawerOpen; }
    void setLogDrawerOpen(bool open);
    QString liveLogText() const { return m_liveLogText; }
    QString statusBanner() const { return m_statusBanner; }
    bool statusBannerError() const { return m_statusBannerError; }

    bool lsblkAvailable() const { return m_lsblkAvailable; }
    bool udisksAvailable() const { return m_udisksAvailable; }
    bool smartctlAvailable() const { return m_smartctlAvailable; }
    bool btrfsAvailable() const { return m_btrfsAvailable; }
    bool cryptsetupAvailable() const { return m_cryptsetupAvailable; }
    bool ddAvailable() const { return m_ddAvailable; }

    QVariantList drives() const { return m_drives; }
    int driveCount() const { return m_drives.size(); }
    QVariantList removableDrives() const { return m_removableDrives; }
    int removableCount() const { return m_removableDrives.size(); }
    int mountedVolumeCount() const { return m_mountedVolumeCount; }
    qint64 rootTotalBytes() const { return m_rootTotalBytes; }
    qint64 rootUsedBytes() const { return m_rootUsedBytes; }
    qint64 rootAvailBytes() const { return m_rootAvailBytes; }
    int rootUsedPercent() const { return m_rootUsedPercent; }
    QString rootSummaryText() const { return m_rootSummaryText; }
    int hottestDriveTempC() const { return m_hottestDriveTempC; }

    QString selectedDrivePath() const { return m_selectedDrivePath; }
    QVariantMap selectedDrive() const;
    QString selectedPartitionPath() const { return m_selectedPartitionPath; }
    QVariantMap selectedPartition() const;

    QString analyzerPath() const { return m_analyzerPath; }
    bool analyzerScanning() const { return m_analyzerScanning; }
    qint64 analyzerTotalBytes() const { return m_analyzerTotalBytes; }
    QString analyzerTotalText() const { return m_analyzerTotalText; }
    QString analyzerFilter() const { return m_analyzerFilter; }
    void setAnalyzerFilter(const QString &filter);
    QVariantList analyzerEntries() const { return m_filteredAnalyzerEntries; }
    int analyzerAllCount() const { return m_allAnalyzerEntries.size(); }
    QVariantList analyzerBreadcrumbs() const { return m_analyzerBreadcrumbs; }
    QVariantList cacheInsights() const { return m_cacheInsights; }

    QVariantList healthDrives() const { return m_drives; }
    QVariantMap smartReports() const { return m_smartReports; }
    QString btrfsUsageText() const { return m_btrfsUsageText; }

    QString flashImagePath() const { return m_flashImagePath; }
    QString flashImageName() const { return m_flashImageName; }
    qint64 flashImageSizeBytes() const { return m_flashImageSizeBytes; }
    QString flashImageSizeText() const { return m_flashImageSizeText; }
    QString flashImageSha256() const { return m_flashImageSha256; }
    bool flashHashing() const { return m_flashHashing; }
    QString flashTargetDevice() const { return m_flashTargetDevice; }
    bool flashInProgress() const { return m_flashInProgress; }
    int flashProgressPercent() const { return m_flashProgressPercent; }
    QString flashSpeedText() const { return m_flashSpeedText; }
    qint64 flashBytesWritten() const { return m_flashBytesWritten; }

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void loadDemoData();
    Q_INVOKABLE void clearLiveLog();
    Q_INVOKABLE void clearBanner();
    Q_INVOKABLE void showNotice(const QString &message, bool isError = false);

    // Drives & Partitions
    Q_INVOKABLE void selectDrive(const QString &devicePath);
    Q_INVOKABLE void selectPartition(const QString &devicePath);
    Q_INVOKABLE void mountPartition(const QString &devicePath);
    Q_INVOKABLE void unmountPartition(const QString &devicePath);
    Q_INVOKABLE void unlockLuks(const QString &devicePath, const QString &passphrase);
    Q_INVOKABLE void lockLuks(const QString &devicePath);
    Q_INVOKABLE void ejectDrive(const QString &devicePath);
    Q_INVOKABLE void openMountpoint(const QString &mountpoint);
    Q_INVOKABLE void formatPartition(const QString &devicePath,
                                     const QString &fsType,
                                     const QString &label,
                                     const QString &confirmDeviceName);

    // Storage Analyzer
    Q_INVOKABLE void scanDirectory(const QString &dirPath);
    Q_INVOKABLE void navigateUp();
    Q_INVOKABLE void cancelScan();
    Q_INVOKABLE void openPath(const QString &path);
    Q_INVOKABLE void moveToTrash(const QString &path);
    Q_INVOKABLE void openStoreForCleanup();

    // Health & Maintenance
    Q_INVOKABLE void inspectSmart(const QString &devicePath);
    Q_INVOKABLE void installSmartmontools();
    Q_INVOKABLE void runTrim();
    Q_INVOKABLE void queryBtrfsUsage(const QString &mountpoint);

    // USB Flasher
    Q_INVOKABLE void setFlashImage(const QString &path);
    Q_INVOKABLE void setFlashTargetDevice(const QString &devicePath);
    Q_INVOKABLE void flashIsoToUsb(const QString &confirmDeviceName);

    // Validators
    static bool isValidBlockDevicePath(const QString &path);
    static bool isValidWholeDiskPath(const QString &path);
    static bool isValidUsbWholeDiskPath(const QString &path);
    static bool isValidFilesystemType(const QString &fsType);
    static bool isValidVolumeLabel(const QString &label, const QString &fsType);
    static bool isValidImageFile(const QString &path);
    static bool isProtectedMountpoint(const QString &mountpoint);
    static bool isSafeTrashTarget(const QString &path, const QString &homeDir);
    static bool isRemovableFlashTarget(const QVariantMap &driveMap);

    // Parsers & Helpers
    static QString formatBytes(qint64 bytes);
    static QVariantMap parseLsblkJson(const QByteArray &json);
    static QVariantMap parseDfOutput(const QString &text);
    static QVariantList parseDuOutput(const QString &text, const QString &baseDir, qint64 *totalOut = nullptr);
    static QVariantMap parseSmartctlJson(const QByteArray &json);
    static QVariantMap parseDdProgressLine(const QString &line, qint64 totalBytes);
    static QVariantMap readSysfsDriveInfo(const QString &sysfsRoot, const QString &devName);

signals:
    void navigationChanged();
    void busyChanged();
    void logChanged();
    void bannerChanged();
    void stateChanged();
    void drivesChanged();
    void selectionChanged();
    void analyzerChanged();
    void analyzerFilterChanged();
    void cacheInsightsChanged();
    void smartChanged();
    void flasherChanged();

private:
    void setBusy(bool value);
    void appendLog(const QString &text);
    void setBanner(const QString &text, bool isError = false);
    void runCommand(const QString &program,
                    const QStringList &args,
                    const QByteArray &stdinData,
                    bool keepAlive,
                    std::function<void(const QString &)> onOutput,
                    std::function<void(const CommandResult &)> onFinished);
    void queryLsblk();
    void queryDf();
    void queryCacheInsights();
    void rebuildFilteredAnalyzer();
    void rebuildBreadcrumbs();
    void enrichDrivesWithSysfs();
    void ensureValidSelection();
    void runDdFlashStep(const QString &targetDev, const QStringList &mountedParts, int idx);
    QVariantMap findPartitionByPath(const QString &path, QVariantMap *parentDriveOut = nullptr) const;
    QVariantMap findDriveByPath(const QString &path) const;

    Dependencies m_deps;
    bool m_demoMode = false;
    QString m_activeTab = QStringLiteral("overview");
    int m_busyCount = 0;
    bool m_logDrawerOpen = false;
    QString m_liveLogText;
    QString m_statusBanner;
    bool m_statusBannerError = false;

    bool m_lsblkAvailable = false;
    bool m_udisksAvailable = false;
    bool m_smartctlAvailable = false;
    bool m_btrfsAvailable = false;
    bool m_cryptsetupAvailable = false;
    bool m_ddAvailable = false;

    QVariantList m_drives;
    QVariantList m_removableDrives;
    int m_mountedVolumeCount = 0;
    qint64 m_rootTotalBytes = 0;
    qint64 m_rootUsedBytes = 0;
    qint64 m_rootAvailBytes = 0;
    int m_rootUsedPercent = 0;
    QString m_rootSummaryText;
    int m_hottestDriveTempC = -1;

    QString m_selectedDrivePath;
    QString m_selectedPartitionPath;

    QString m_analyzerPath;
    bool m_analyzerScanning = false;
    qint64 m_analyzerTotalBytes = 0;
    QString m_analyzerTotalText;
    QString m_analyzerFilter;
    QVariantList m_allAnalyzerEntries;
    QVariantList m_filteredAnalyzerEntries;
    QVariantList m_analyzerBreadcrumbs;
    QVariantList m_cacheInsights;
    quint64 m_scanGeneration = 0;
    QPointer<QProcess> m_scanProcess;

    QVariantMap m_smartReports;
    QString m_btrfsUsageText;

    QString m_flashImagePath;
    QString m_flashImageName;
    qint64 m_flashImageSizeBytes = 0;
    QString m_flashImageSizeText;
    QString m_flashImageSha256;
    bool m_flashHashing = false;
    quint64 m_hashGeneration = 0;
    QString m_flashTargetDevice;
    bool m_flashInProgress = false;
    int m_flashProgressPercent = 0;
    QString m_flashSpeedText;
    qint64 m_flashBytesWritten = 0;
};
