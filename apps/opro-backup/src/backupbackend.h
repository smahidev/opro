#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class BackupBackend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString activeTab READ activeTab WRITE setActiveTab NOTIFY navigationChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool logDrawerOpen READ logDrawerOpen WRITE setLogDrawerOpen NOTIFY logChanged)
    Q_PROPERTY(QString liveLogText READ liveLogText NOTIFY logChanged)
    Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY bannerChanged)
    Q_PROPERTY(bool statusBannerError READ statusBannerError NOTIFY bannerChanged)

    Q_PROPERTY(bool snapperAvailable READ snapperAvailable NOTIFY snapshotsChanged)
    Q_PROPERTY(QString bootBackend READ bootBackend NOTIFY snapshotsChanged)
    Q_PROPERTY(int bootedSnapshot READ bootedSnapshot NOTIFY snapshotsChanged)
    Q_PROPERTY(QVariantList snapperConfigs READ snapperConfigs NOTIFY snapshotsChanged)
    Q_PROPERTY(QString activeSnapperConfig READ activeSnapperConfig WRITE setActiveSnapperConfig NOTIFY snapshotsChanged)
    Q_PROPERTY(QVariantList snapshots READ snapshots NOTIFY snapshotsChanged)
    Q_PROPERTY(int totalSnapshotCount READ totalSnapshotCount NOTIFY snapshotsChanged)
    Q_PROPERTY(QString snapshotFilter READ snapshotFilter WRITE setSnapshotFilter NOTIFY snapshotFilterChanged)
    Q_PROPERTY(bool snapshotsLocked READ snapshotsLocked NOTIFY snapshotsChanged)
    Q_PROPERTY(QString snapshotNotice READ snapshotNotice NOTIFY snapshotsChanged)
    Q_PROPERTY(int diffSnapshotNumber READ diffSnapshotNumber NOTIFY diffChanged)
    Q_PROPERTY(QString snapshotDiffText READ snapshotDiffText NOTIFY diffChanged)
    Q_PROPERTY(bool diffBusy READ diffBusy NOTIFY diffChanged)

    Q_PROPERTY(QVariantList configBackups READ configBackups NOTIFY backupsChanged)
    Q_PROPERTY(int totalBackupCount READ totalBackupCount NOTIFY backupsChanged)
    Q_PROPERTY(qint64 totalBackupBytes READ totalBackupBytes NOTIFY backupsChanged)
    Q_PROPERTY(QString backupFilter READ backupFilter WRITE setBackupFilter NOTIFY backupFilterChanged)
    Q_PROPERTY(QVariantMap selectedBackupManifest READ selectedBackupManifest NOTIFY inspectChanged)
    Q_PROPERTY(QStringList selectedBackupFiles READ selectedBackupFiles NOTIFY inspectChanged)

    Q_PROPERTY(QString scheduleFrequency READ scheduleFrequency NOTIFY scheduleChanged)
    Q_PROPERTY(int scheduleKeepCount READ scheduleKeepCount NOTIFY scheduleChanged)

    Q_PROPERTY(QVariantList syncJobs READ syncJobs NOTIFY syncJobsChanged)
    Q_PROPERTY(int totalSyncJobCount READ totalSyncJobCount NOTIFY syncJobsChanged)
    Q_PROPERTY(bool rsyncAvailable READ rsyncAvailable NOTIFY syncJobsChanged)

public:
    struct CommandResult {
        int exitCode = 0;
        QString stdOut;
        QString stdErr;
        QString errorString;
    };

    using AsyncCommandRunner = std::function<void(
        const QString &program,
        const QStringList &args,
        std::function<void(const QString &chunk)> onOutput,
        std::function<void(const CommandResult &)> onFinished)>;

    struct Dependencies {
        QString configDir;
        QString hyprDir;
        QString homeDir;
        QString backupDir;
        QString snapperConfigsDir;
        QString bootStoreDir;
        QString procCmdlinePath;
        QString systemdUserDir;
        QString selfBinary;
        bool autoLoad = true;
        AsyncCommandRunner runAsync;
        std::function<QString(const QString &)> findExecutable;
    };

    explicit BackupBackend(QObject *parent = nullptr);
    BackupBackend(const Dependencies &deps, QObject *parent);
    ~BackupBackend() override;

    QString activeTab() const { return m_activeTab; }
    void setActiveTab(const QString &tab);

    bool busy() const { return m_busy; }
    bool logDrawerOpen() const { return m_logDrawerOpen; }
    void setLogDrawerOpen(bool open);
    QString liveLogText() const { return m_liveLogText; }
    QString statusBanner() const { return m_statusBanner; }
    bool statusBannerError() const { return m_statusBannerError; }

    bool snapperAvailable() const { return m_snapperAvailable; }
    QString bootBackend() const { return m_bootBackend; }
    int bootedSnapshot() const { return m_bootedSnapshot; }
    QVariantList snapperConfigs() const { return m_snapperConfigs; }
    QString activeSnapperConfig() const { return m_activeSnapperConfig; }
    void setActiveSnapperConfig(const QString &config);
    QVariantList snapshots() const { return m_filteredSnapshots; }
    int totalSnapshotCount() const { return m_allSnapshots.size(); }
    QString snapshotFilter() const { return m_snapshotFilter; }
    void setSnapshotFilter(const QString &filter);
    bool snapshotsLocked() const { return m_snapshotsLocked; }
    QString snapshotNotice() const { return m_snapshotNotice; }
    int diffSnapshotNumber() const { return m_diffSnapshotNumber; }
    QString snapshotDiffText() const { return m_snapshotDiffText; }
    bool diffBusy() const { return m_diffBusy; }

    QVariantList configBackups() const { return m_filteredBackups; }
    int totalBackupCount() const { return m_allBackups.size(); }
    qint64 totalBackupBytes() const { return m_totalBackupBytes; }
    QString backupFilter() const { return m_backupFilter; }
    void setBackupFilter(const QString &filter);
    QVariantMap selectedBackupManifest() const { return m_selectedBackupManifest; }
    QStringList selectedBackupFiles() const { return m_selectedBackupFiles; }

    QString scheduleFrequency() const { return m_scheduleFrequency; }
    int scheduleKeepCount() const { return m_scheduleKeepCount; }

    QVariantList syncJobs() const { return m_syncJobs; }
    int totalSyncJobCount() const { return m_syncJobs.size(); }
    bool rsyncAvailable() const { return m_rsyncAvailable; }

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void refreshSnapshots(bool elevated = false);
    Q_INVOKABLE void refreshConfigBackups();
    Q_INVOKABLE void loadDemoData();
    Q_INVOKABLE void clearLiveLog();
    Q_INVOKABLE void clearBanner();
    Q_INVOKABLE void showNotice(const QString &message, bool isError = false);

    Q_INVOKABLE void createSystemSnapshot(const QString &description);
    Q_INVOKABLE void deleteSystemSnapshot(int number);
    Q_INVOKABLE void inspectSnapshotDiff(int number);
    Q_INVOKABLE void stageSystemRestore(int number);

    Q_INVOKABLE void createConfigBackup(const QString &label, bool includeOpro, bool includeHypr,
                                          bool includeTerminals, int keepCount = 0);
    QString createConfigBackupSync(const QString &label, bool includeOpro = true, bool includeHypr = true,
                                   bool includeTerminals = true, int keepCount = 0, QString *errorOut = nullptr);
    Q_INVOKABLE void inspectConfigBackup(const QString &filePath);
    Q_INVOKABLE void restoreConfigBackup(const QString &filePath);
    Q_INVOKABLE void deleteConfigBackup(const QString &filePath);

    Q_INVOKABLE void setAutoBackupSchedule(const QString &frequency, int keepCount);

    Q_INVOKABLE void addSyncJob(const QString &name, const QString &source, const QString &destination,
                                  bool excludeCaches, bool mirrorDelete);
    Q_INVOKABLE void deleteSyncJob(const QString &jobId);
    Q_INVOKABLE void runSyncJob(const QString &jobId, bool dryRun);

    // Pure testable validators & parsers.
    static bool isValidSnapperConfig(const QString &name);
    static bool isValidSnapshotNumber(int num);
    static QString sanitizeBackupLabel(const QString &label);
    static bool isSafeArchiveEntry(const QString &entry);
    static bool isValidSyncPair(const QString &source, const QString &destination);

    static QVariantMap parseSnapperConfigFile(const QString &text, const QString &name);
    static int parseBootedSnapshotFromCmdline(const QString &cmdline);
    static QVariantList parseSnapperListJson(const QByteArray &json, int bootedNum);
    static QString parseSnapperStatusOutput(const QString &text);
    static QStringList buildRsyncArgs(const QVariantMap &job, bool dryRun);
    static Dependencies defaultDependencies();

signals:
    void navigationChanged();
    void busyChanged();
    void logChanged();
    void bannerChanged();
    void snapshotsChanged();
    void snapshotFilterChanged();
    void diffChanged();
    void backupsChanged();
    void backupFilterChanged();
    void inspectChanged();
    void scheduleChanged();
    void syncJobsChanged();

private:
    static QString readTextFile(const QString &path);
    static bool writeTextAtomic(const QString &path, const QByteArray &data, QString *errorOut);

    struct BackupStage {
        bool valid = false;
        QString stageDirPath;
        QString labelSlug;
        QString displayLabel;
        QString archivePath;
        QString createdAt;
        QStringList scopes;
        QStringList files;
        bool useZstd = false;
    };

    void runCommand(const QString &program, const QStringList &args, bool holdLock,
                    std::function<void(const QString &)> onOutput,
                    std::function<void(const CommandResult &)> onFinished);
    void appendLog(const QString &chunk);
    void setBusy(bool value);
    void setBanner(const QString &text, bool isError = false);

    void scanSnapperConfigs();
    void detectBootBackend();
    void rebuildFilteredSnapshots();
    void rebuildFilteredBackups();
    void loadScheduleState();
    void loadSyncJobs();
    bool saveSyncJobsFile(QString *errorOut);

    bool stageBackupContents(const QString &label, bool includeOpro, bool includeHypr, bool includeTerminals,
                             BackupStage &outStage, QString *errorOut) const;
    bool finalizeArchiveRecord(const BackupStage &stage, int keepCount, QString *errorOut);
    void pruneOldBackups(int keepCount);
    bool isPathInsideBackupDir(const QString &filePath) const;
    bool applyExtractedRestore(const QString &extractDir, QString *errorOut);

    Dependencies m_deps;
    QString m_activeTab = QStringLiteral("overview");
    bool m_busy = false;
    bool m_logDrawerOpen = false;
    QString m_liveLogText;
    QString m_statusBanner;
    bool m_statusBannerError = false;

    bool m_snapperAvailable = false;
    QString m_bootBackend = QStringLiteral("limine");
    int m_bootedSnapshot = 0;
    QVariantList m_snapperConfigs;
    QString m_activeSnapperConfig = QStringLiteral("root");
    QVariantList m_allSnapshots;
    QVariantList m_filteredSnapshots;
    QString m_snapshotFilter;
    bool m_snapshotsLocked = false;
    QString m_snapshotNotice;
    int m_diffSnapshotNumber = 0;
    QString m_snapshotDiffText;
    bool m_diffBusy = false;

    QVariantList m_allBackups;
    QVariantList m_filteredBackups;
    qint64 m_totalBackupBytes = 0;
    QString m_backupFilter;
    QVariantMap m_selectedBackupManifest;
    QStringList m_selectedBackupFiles;

    QString m_scheduleFrequency = QStringLiteral("off");
    int m_scheduleKeepCount = 10;

    QVariantList m_syncJobs;
    bool m_rsyncAvailable = false;
    bool m_demoMode = false;
};
