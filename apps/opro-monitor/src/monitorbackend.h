#pragma once

#include <QHash>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class MonitorBackend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString activeTab READ activeTab WRITE setActiveTab NOTIFY navigationChanged)
    Q_PROPERTY(int intervalMs READ intervalMs WRITE setIntervalMs NOTIFY samplingChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY samplingChanged)
    Q_PROPERTY(bool windowActive READ windowActive WRITE setWindowActive NOTIFY samplingChanged)

    Q_PROPERTY(double cpuUsage READ cpuUsage NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList cpuHistory READ cpuHistory NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList perCoreUsage READ perCoreUsage NOTIFY telemetryChanged)
    Q_PROPERTY(QString cpuModel READ cpuModel NOTIFY telemetryChanged)
    Q_PROPERTY(int cpuCores READ cpuCores NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuFreqGhz READ cpuFreqGhz NOTIFY telemetryChanged)
    Q_PROPERTY(QString loadAverage READ loadAverage NOTIFY telemetryChanged)
    Q_PROPERTY(qint64 uptimeSeconds READ uptimeSeconds NOTIFY telemetryChanged)

    Q_PROPERTY(qint64 memUsedBytes READ memUsedBytes NOTIFY telemetryChanged)
    Q_PROPERTY(qint64 memTotalBytes READ memTotalBytes NOTIFY telemetryChanged)
    Q_PROPERTY(qint64 memAvailableBytes READ memAvailableBytes NOTIFY telemetryChanged)
    Q_PROPERTY(double memPercent READ memPercent NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList memHistory READ memHistory NOTIFY telemetryChanged)
    Q_PROPERTY(qint64 swapUsedBytes READ swapUsedBytes NOTIFY telemetryChanged)
    Q_PROPERTY(qint64 swapTotalBytes READ swapTotalBytes NOTIFY telemetryChanged)
    Q_PROPERTY(double swapPercent READ swapPercent NOTIFY telemetryChanged)

    Q_PROPERTY(double diskReadBps READ diskReadBps NOTIFY telemetryChanged)
    Q_PROPERTY(double diskWriteBps READ diskWriteBps NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList diskReadHistory READ diskReadHistory NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList diskWriteHistory READ diskWriteHistory NOTIFY telemetryChanged)

    Q_PROPERTY(double netRxBps READ netRxBps NOTIFY telemetryChanged)
    Q_PROPERTY(double netTxBps READ netTxBps NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList netRxHistory READ netRxHistory NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList netTxHistory READ netTxHistory NOTIFY telemetryChanged)
    Q_PROPERTY(QString netInterface READ netInterface NOTIFY telemetryChanged)

    Q_PROPERTY(bool gpuAvailable READ gpuAvailable NOTIFY telemetryChanged)
    Q_PROPERTY(QString gpuName READ gpuName NOTIFY telemetryChanged)
    Q_PROPERTY(int gpuFreqMhz READ gpuFreqMhz NOTIFY telemetryChanged)
    Q_PROPERTY(int gpuMaxFreqMhz READ gpuMaxFreqMhz NOTIFY telemetryChanged)
    Q_PROPERTY(double gpuUsagePercent READ gpuUsagePercent NOTIFY telemetryChanged)
    Q_PROPERTY(double gpuTempC READ gpuTempC NOTIFY telemetryChanged)
    Q_PROPERTY(double cpuTempC READ cpuTempC NOTIFY telemetryChanged)
    Q_PROPERTY(QVariantList sensors READ sensors NOTIFY telemetryChanged)

    Q_PROPERTY(QVariantList processes READ processes NOTIFY processesChanged)
    Q_PROPERTY(int totalProcessCount READ totalProcessCount NOTIFY processesChanged)
    Q_PROPERTY(int filteredProcessCount READ filteredProcessCount NOTIFY processesChanged)
    Q_PROPERTY(QString processFilter READ processFilter WRITE setProcessFilter NOTIFY processFilterChanged)
    Q_PROPERTY(QString processSortBy READ processSortBy WRITE setProcessSortBy NOTIFY processFilterChanged)
    Q_PROPERTY(bool processSortDesc READ processSortDesc WRITE setProcessSortDesc NOTIFY processFilterChanged)
    Q_PROPERTY(bool onlyMyProcesses READ onlyMyProcesses WRITE setOnlyMyProcesses NOTIFY processFilterChanged)
    Q_PROPERTY(int selectedPid READ selectedPid WRITE setSelectedPid NOTIFY selectionChanged)
    Q_PROPERTY(QVariantMap selectedProcess READ selectedProcess NOTIFY selectionChanged)
    Q_PROPERTY(bool actionBusy READ actionBusy NOTIFY actionBusyChanged)

    Q_PROPERTY(QVariantList services READ services NOTIFY servicesChanged)
    Q_PROPERTY(int totalServiceCount READ totalServiceCount NOTIFY servicesChanged)
    Q_PROPERTY(int filteredServiceCount READ filteredServiceCount NOTIFY servicesChanged)
    Q_PROPERTY(int failedServiceCount READ failedServiceCount NOTIFY servicesChanged)
    Q_PROPERTY(QString serviceScope READ serviceScope WRITE setServiceScope NOTIFY serviceFilterChanged)
    Q_PROPERTY(QString serviceFilter READ serviceFilter WRITE setServiceFilter NOTIFY serviceFilterChanged)
    Q_PROPERTY(QString serviceStateFilter READ serviceStateFilter WRITE setServiceStateFilter NOTIFY serviceFilterChanged)
    Q_PROPERTY(bool servicesBusy READ servicesBusy NOTIFY servicesBusyChanged)
    Q_PROPERTY(QString serviceNotice READ serviceNotice NOTIFY servicesChanged)
    Q_PROPERTY(QString selectedServiceUnit READ selectedServiceUnit WRITE setSelectedServiceUnit NOTIFY selectedServiceChanged)
    Q_PROPERTY(QString selectedServiceScope READ selectedServiceScope NOTIFY selectedServiceChanged)
    Q_PROPERTY(QString journalText READ journalText NOTIFY journalChanged)
    Q_PROPERTY(bool journalBusy READ journalBusy NOTIFY journalBusyChanged)

    Q_PROPERTY(QVariantList startupUnits READ startupUnits NOTIFY startupChanged)
    Q_PROPERTY(int totalStartupCount READ totalStartupCount NOTIFY startupChanged)
    Q_PROPERTY(int filteredStartupCount READ filteredStartupCount NOTIFY startupChanged)
    Q_PROPERTY(QString startupScope READ startupScope WRITE setStartupScope NOTIFY startupFilterChanged)
    Q_PROPERTY(QString startupFilter READ startupFilter WRITE setStartupFilter NOTIFY startupFilterChanged)
    Q_PROPERTY(QString startupStateFilter READ startupStateFilter WRITE setStartupStateFilter NOTIFY startupFilterChanged)
    Q_PROPERTY(bool startupBusy READ startupBusy NOTIFY startupBusyChanged)

    Q_PROPERTY(QVariantList ports READ ports NOTIFY portsChanged)
    Q_PROPERTY(int totalPortCount READ totalPortCount NOTIFY portsChanged)
    Q_PROPERTY(int filteredPortCount READ filteredPortCount NOTIFY portsChanged)
    Q_PROPERTY(QString portFilter READ portFilter WRITE setPortFilter NOTIFY portFilterChanged)
    Q_PROPERTY(QString portProtoFilter READ portProtoFilter WRITE setPortProtoFilter NOTIFY portFilterChanged)
    Q_PROPERTY(bool portsBusy READ portsBusy NOTIFY portsBusyChanged)
    Q_PROPERTY(QString portNotice READ portNotice NOTIFY portsChanged)

    Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY bannerChanged)
    Q_PROPERTY(bool statusBannerError READ statusBannerError NOTIFY bannerChanged)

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
        std::function<void(const CommandResult &)> callback)>;

    struct Dependencies {
        QString procPath;
        QString sysPath;
        QString passwdPath;
        QString currentUser;
        bool autoStartTimer = true;
        bool sampleOnStart = true;
        AsyncCommandRunner runAsync;
    };

    struct CpuCounters {
        quint64 user = 0;
        quint64 nice = 0;
        quint64 system = 0;
        quint64 idle = 0;
        quint64 iowait = 0;
        quint64 irq = 0;
        quint64 softirq = 0;
        quint64 steal = 0;

        quint64 active() const { return user + nice + system + irq + softirq + steal; }
        quint64 total() const { return active() + idle + iowait; }
    };

    struct StatSample {
        bool valid = false;
        CpuCounters aggregate;
        QList<CpuCounters> cores;
    };

    struct MemSample {
        bool valid = false;
        qint64 totalBytes = 0;
        qint64 availableBytes = 0;
        qint64 usedBytes = 0;
        qint64 swapTotalBytes = 0;
        qint64 swapUsedBytes = 0;
    };

    struct DiskSample {
        quint64 readSectors = 0;
        quint64 writeSectors = 0;
    };

    struct NetSample {
        quint64 rxBytes = 0;
        quint64 txBytes = 0;
        QString primaryInterface;
    };

    struct ProcProcessRaw {
        int pid = 0;
        int ppid = 0;
        QString name;
        QString command;
        QString state;
        QString user;
        bool isMine = false;
        int nice = 0;
        int threads = 1;
        quint64 procTicks = 0;
        quint64 startTime = 0;
        qint64 rssBytes = 0;
    };

    explicit MonitorBackend(QObject *parent = nullptr);
    MonitorBackend(const Dependencies &deps, QObject *parent);
    ~MonitorBackend() override;

    QString activeTab() const { return m_activeTab; }
    void setActiveTab(const QString &tab);

    int intervalMs() const { return m_intervalMs; }
    void setIntervalMs(int ms);

    bool paused() const { return m_paused; }
    void setPaused(bool paused);

    bool windowActive() const { return m_windowActive; }
    void setWindowActive(bool active);

    double cpuUsage() const { return m_cpuUsage; }
    QVariantList cpuHistory() const { return m_cpuHistory; }
    QVariantList perCoreUsage() const { return m_perCoreUsage; }
    QString cpuModel() const { return m_cpuModel; }
    int cpuCores() const { return m_cpuCores; }
    double cpuFreqGhz() const { return m_cpuFreqGhz; }
    QString loadAverage() const { return m_loadAverage; }
    qint64 uptimeSeconds() const { return m_uptimeSeconds; }

    qint64 memUsedBytes() const { return m_memUsedBytes; }
    qint64 memTotalBytes() const { return m_memTotalBytes; }
    qint64 memAvailableBytes() const { return m_memAvailableBytes; }
    double memPercent() const { return m_memPercent; }
    QVariantList memHistory() const { return m_memHistory; }
    qint64 swapUsedBytes() const { return m_swapUsedBytes; }
    qint64 swapTotalBytes() const { return m_swapTotalBytes; }
    double swapPercent() const { return m_swapPercent; }

    double diskReadBps() const { return m_diskReadBps; }
    double diskWriteBps() const { return m_diskWriteBps; }
    QVariantList diskReadHistory() const { return m_diskReadHistory; }
    QVariantList diskWriteHistory() const { return m_diskWriteHistory; }

    double netRxBps() const { return m_netRxBps; }
    double netTxBps() const { return m_netTxBps; }
    QVariantList netRxHistory() const { return m_netRxHistory; }
    QVariantList netTxHistory() const { return m_netTxHistory; }
    QString netInterface() const { return m_netInterface; }

    bool gpuAvailable() const { return m_gpuAvailable; }
    QString gpuName() const { return m_gpuName; }
    int gpuFreqMhz() const { return m_gpuFreqMhz; }
    int gpuMaxFreqMhz() const { return m_gpuMaxFreqMhz; }
    double gpuUsagePercent() const { return m_gpuUsagePercent; }
    double gpuTempC() const { return m_gpuTempC; }
    double cpuTempC() const { return m_cpuTempC; }
    QVariantList sensors() const { return m_sensors; }

    QVariantList processes() const { return m_filteredProcesses; }
    int totalProcessCount() const { return m_allProcesses.size(); }
    int filteredProcessCount() const { return m_filteredProcesses.size(); }
    QString processFilter() const { return m_processFilter; }
    void setProcessFilter(const QString &filter);
    QString processSortBy() const { return m_processSortBy; }
    void setProcessSortBy(const QString &sortBy);
    bool processSortDesc() const { return m_processSortDesc; }
    void setProcessSortDesc(bool desc);
    bool onlyMyProcesses() const { return m_onlyMyProcesses; }
    void setOnlyMyProcesses(bool mineOnly);
    int selectedPid() const { return m_selectedPid; }
    void setSelectedPid(int pid);
    QVariantMap selectedProcess() const { return m_selectedProcess; }
    bool actionBusy() const { return m_actionBusy; }

    QVariantList services() const { return m_filteredServices; }
    int totalServiceCount() const { return m_allServices.size(); }
    int filteredServiceCount() const { return m_filteredServices.size(); }
    int failedServiceCount() const { return m_failedServiceCount; }
    QString serviceScope() const { return m_serviceScope; }
    void setServiceScope(const QString &scope);
    QString serviceFilter() const { return m_serviceFilter; }
    void setServiceFilter(const QString &filter);
    QString serviceStateFilter() const { return m_serviceStateFilter; }
    void setServiceStateFilter(const QString &stateFilter);
    bool servicesBusy() const { return m_servicesBusy; }
    QString serviceNotice() const { return m_serviceNotice; }
    QString selectedServiceUnit() const { return m_selectedServiceUnit; }
    void setSelectedServiceUnit(const QString &unit);
    QString selectedServiceScope() const { return m_selectedServiceScope; }
    QString journalText() const { return m_journalText; }
    bool journalBusy() const { return m_journalBusy; }

    QVariantList startupUnits() const { return m_filteredStartup; }
    int totalStartupCount() const { return m_allStartup.size(); }
    int filteredStartupCount() const { return m_filteredStartup.size(); }
    QString startupScope() const { return m_startupScope; }
    void setStartupScope(const QString &scope);
    QString startupFilter() const { return m_startupFilter; }
    void setStartupFilter(const QString &filter);
    QString startupStateFilter() const { return m_startupStateFilter; }
    void setStartupStateFilter(const QString &stateFilter);
    bool startupBusy() const { return m_startupBusy; }

    QVariantList ports() const { return m_filteredPorts; }
    int totalPortCount() const { return m_allPorts.size(); }
    int filteredPortCount() const { return m_filteredPorts.size(); }
    QString portFilter() const { return m_portFilter; }
    void setPortFilter(const QString &filter);
    QString portProtoFilter() const { return m_portProtoFilter; }
    void setPortProtoFilter(const QString &protoFilter);
    bool portsBusy() const { return m_portsBusy; }
    QString portNotice() const { return m_portNotice; }

    QString statusBanner() const { return m_statusBanner; }
    bool statusBannerError() const { return m_statusBannerError; }

    Q_INVOKABLE void togglePaused();
    Q_INVOKABLE void refreshNow();
    Q_INVOKABLE void refreshTelemetry();
    Q_INVOKABLE void refreshServices();
    Q_INVOKABLE void refreshStartup();
    Q_INVOKABLE void refreshPorts();
    Q_INVOKABLE void clearBanner();
    Q_INVOKABLE void showNotice(const QString &message, bool isError = false);

    Q_INVOKABLE void terminateProcess(int pid);
    Q_INVOKABLE void killProcess(int pid);
    Q_INVOKABLE void reniceProcess(int pid, int niceValue);

    Q_INVOKABLE void selectService(const QString &unit, const QString &scope);
    Q_INVOKABLE void controlService(const QString &unit, const QString &scope, const QString &action);
    Q_INVOKABLE void loadServiceJournal(const QString &unit, const QString &scope);
    Q_INVOKABLE void setStartupEnabled(const QString &unit, const QString &scope, bool enabled);

    Q_INVOKABLE QString exportSnapshot(const QString &targetPath = {});
    Q_INVOKABLE void openLoginStartupApps();

    // Pure testable validators & parsers.
    static bool isValidPidForSignal(int pid);
    static bool isValidNiceValue(int niceValue);
    static bool isValidServiceUnit(const QString &unit);
    static bool isValidServiceAction(const QString &action);
    static bool isPhysicalDiskName(const QString &name);

    static QHash<int, QString> parseEtcPasswd(const QString &text);
    static StatSample parseProcStat(const QString &text);
    static MemSample parseProcMeminfo(const QString &text);
    static DiskSample parseProcDiskstats(const QString &text);
    static NetSample parseProcNetDev(const QString &text);
    static qint64 parseProcUptime(const QString &text);
    static QString parseProcLoadavg(const QString &text);
    static double parseCpuFreqGhz(const QString &cpuinfoText);
    static QString parseCpuModel(const QString &cpuinfoText);
    static QList<ProcProcessRaw> scanProcesses(const QString &procPath, const QHash<int, QString> &uidMap,
                                               const QString &currentUser, qint64 pageSize);
    static QVariantList parseSystemctlUnits(const QString &text, const QString &scope);
    static QVariantList parseSystemctlUnitFiles(const QString &text, const QString &scope);
    static QVariantList parseSsPorts(const QString &text);

signals:
    void navigationChanged();
    void samplingChanged();
    void telemetryChanged();
    void processesChanged();
    void processFilterChanged();
    void selectionChanged();
    void actionBusyChanged();
    void servicesChanged();
    void serviceFilterChanged();
    void servicesBusyChanged();
    void selectedServiceChanged();
    void journalChanged();
    void journalBusyChanged();
    void startupChanged();
    void startupFilterChanged();
    void startupBusyChanged();
    void portsChanged();
    void portFilterChanged();
    void portsBusyChanged();
    void bannerChanged();

private:
    static Dependencies defaultDependencies();
    static QString readFileText(const QString &path);
    static void appendHistory(QVariantList &list, double value, int maxSamples = 60);

    void updateTimerState();
    void sampleSystemTelemetry(bool recordHistory);
    void scanThermalsAndGpu();
    void rebuildFilteredProcesses();
    void updateSelectedProcessFromAll();
    void rebuildFilteredServices();
    void rebuildFilteredStartup();
    void rebuildFilteredPorts();
    void sendSignalToProcess(int pid, int sig, const QString &signalName);
    void setBanner(const QString &text, bool isError = false);
    void runCommand(const QString &program, const QStringList &args,
                    std::function<void(const CommandResult &)> callback);

    Dependencies m_deps;
    QTimer m_timer;
    qint64 m_lastSampleMsec = 0;

    QString m_activeTab = QStringLiteral("performance");
    int m_intervalMs = 1000;
    bool m_paused = false;
    bool m_windowActive = true;

    bool m_hasPrevStat = false;
    StatSample m_prevStat;
    bool m_hasPrevDisk = false;
    DiskSample m_prevDisk;
    bool m_hasPrevNet = false;
    NetSample m_prevNet;
    bool m_hasInitialProcSample = false;
    QHash<QString, quint64> m_prevProcTicks; // key: "pid:starttime"

    QHash<int, QString> m_uidMap;
    QString m_cpuModel;
    int m_cpuCores = 1;
    double m_cpuFreqGhz = 0.0;
    QString m_loadAverage;
    qint64 m_uptimeSeconds = 0;

    double m_cpuUsage = 0.0;
    QVariantList m_cpuHistory;
    QVariantList m_perCoreUsage;

    qint64 m_memUsedBytes = 0;
    qint64 m_memTotalBytes = 0;
    qint64 m_memAvailableBytes = 0;
    double m_memPercent = 0.0;
    QVariantList m_memHistory;
    qint64 m_swapUsedBytes = 0;
    qint64 m_swapTotalBytes = 0;
    double m_swapPercent = 0.0;

    double m_diskReadBps = 0.0;
    double m_diskWriteBps = 0.0;
    QVariantList m_diskReadHistory;
    QVariantList m_diskWriteHistory;

    double m_netRxBps = 0.0;
    double m_netTxBps = 0.0;
    QVariantList m_netRxHistory;
    QVariantList m_netTxHistory;
    QString m_netInterface;

    bool m_gpuAvailable = false;
    QString m_gpuName;
    int m_gpuFreqMhz = 0;
    int m_gpuMaxFreqMhz = 0;
    double m_gpuUsagePercent = 0.0;
    double m_gpuTempC = -1.0;
    double m_cpuTempC = -1.0;
    QVariantList m_sensors;

    QVariantList m_allProcesses;
    QVariantList m_filteredProcesses;
    QString m_processFilter;
    QString m_processSortBy = QStringLiteral("cpu");
    bool m_processSortDesc = true;
    bool m_onlyMyProcesses = false;
    int m_selectedPid = -1;
    QVariantMap m_selectedProcess;
    bool m_actionBusy = false;

    QVariantList m_allServices;
    QVariantList m_filteredServices;
    int m_failedServiceCount = 0;
    QString m_serviceScope = QStringLiteral("all");
    QString m_serviceFilter;
    QString m_serviceStateFilter = QStringLiteral("all");
    bool m_servicesBusy = false;
    QString m_serviceNotice;
    QString m_selectedServiceUnit;
    QString m_selectedServiceScope;
    QString m_journalText;
    bool m_journalBusy = false;
    int m_serviceReqId = 0;

    QVariantList m_allStartup;
    QVariantList m_filteredStartup;
    QString m_startupScope = QStringLiteral("all");
    QString m_startupFilter;
    QString m_startupStateFilter = QStringLiteral("all");
    bool m_startupBusy = false;
    int m_startupReqId = 0;

    QVariantList m_allPorts;
    QVariantList m_filteredPorts;
    QString m_portFilter;
    QString m_portProtoFilter = QStringLiteral("all");
    bool m_portsBusy = false;
    QString m_portNotice;
    int m_portsReqId = 0;

    QString m_statusBanner;
    bool m_statusBannerError = false;
};
