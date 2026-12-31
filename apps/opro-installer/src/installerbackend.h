#pragma once

#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <functional>

class InstallerBackend : public QObject {
    Q_OBJECT

    Q_PROPERTY(int step READ step WRITE setStep NOTIFY stateChanged)
    Q_PROPERTY(bool maintenanceMode READ maintenanceMode WRITE setMaintenanceMode NOTIFY stateChanged)
    Q_PROPERTY(bool systemUpdateMode READ systemUpdateMode NOTIFY stateChanged)
    Q_PROPERTY(bool aiInstallMode READ aiInstallMode NOTIFY stateChanged)
    Q_PROPERTY(QString aiProviderId READ aiProviderId NOTIFY stateChanged)
    Q_PROPERTY(QString aiProviderName READ aiProviderName NOTIFY stateChanged)
    Q_PROPERTY(bool authPromptVisible READ authPromptVisible NOTIFY operationChanged)
    Q_PROPERTY(QString authPromptMessage READ authPromptMessage NOTIFY operationChanged)
    Q_PROPERTY(bool authPromptError READ authPromptError NOTIFY operationChanged)
    Q_PROPERTY(bool rebootRequired READ rebootRequired NOTIFY operationChanged)
    Q_PROPERTY(QString distroId READ distroId NOTIFY stateChanged)
    Q_PROPERTY(QString distroPretty READ distroPretty NOTIFY stateChanged)
    Q_PROPERTY(QString packageManager READ packageManager NOTIFY stateChanged)
    Q_PROPERTY(QString session READ session NOTIFY stateChanged)
    Q_PROPERTY(bool hasOmarchy READ hasOmarchy NOTIFY stateChanged)
    Q_PROPERTY(bool hasHyprland READ hasHyprland NOTIFY stateChanged)
    Q_PROPERTY(bool hasQuickshell READ hasQuickshell NOTIFY stateChanged)
    Q_PROPERTY(qint64 freeSpaceBytes READ freeSpaceBytes NOTIFY stateChanged)
    Q_PROPERTY(bool installed READ installed NOTIFY stateChanged)
    Q_PROPERTY(bool isUpdateFlow READ isUpdateFlow NOTIFY stateChanged)
    Q_PROPERTY(bool hasUpdateAvailable READ hasUpdateAvailable NOTIFY stateChanged)
    Q_PROPERTY(QString updateTargetVersion READ updateTargetVersion NOTIFY stateChanged)
    Q_PROPERTY(QString installedVersion READ installedVersion NOTIFY stateChanged)
    Q_PROPERTY(QString installedMode READ installedMode NOTIFY stateChanged)
    Q_PROPERTY(QString recommendedMode READ recommendedMode NOTIFY stateChanged)
    Q_PROPERTY(QString setupTitle READ setupTitle NOTIFY stateChanged)
    Q_PROPERTY(QString setupSummary READ setupSummary NOTIFY stateChanged)
    Q_PROPERTY(QString repoDir READ repoDir WRITE setRepoDir NOTIFY stateChanged)
    Q_PROPERTY(QString configTargetPath READ configTargetPath NOTIFY stateChanged)
    Q_PROPERTY(QString suiteVersion READ suiteVersion CONSTANT)

    Q_PROPERTY(QString selectedMode READ selectedMode WRITE setSelectedMode NOTIFY stateChanged)
    Q_PROPERTY(QString selectedPreset READ selectedPreset WRITE setSelectedPreset NOTIFY stateChanged)
    Q_PROPERTY(QString selectedTheme READ selectedTheme WRITE setSelectedTheme NOTIFY stateChanged)
    Q_PROPERTY(bool installDeps READ installDeps WRITE setInstallDeps NOTIFY stateChanged)
    Q_PROPERTY(bool buildApps READ buildApps WRITE setBuildApps NOTIFY stateChanged)
    Q_PROPERTY(bool launchWelcomeAfter READ launchWelcomeAfter WRITE setLaunchWelcomeAfter NOTIFY stateChanged)
    Q_PROPERTY(bool restoreBackupOnUninstall READ restoreBackupOnUninstall WRITE setRestoreBackupOnUninstall NOTIFY stateChanged)

    Q_PROPERTY(QStringList missingPackages READ missingPackages NOTIFY stateChanged)
    Q_PROPERTY(QVariantList availablePresets READ availablePresets CONSTANT)
    Q_PROPERTY(QVariantList availableThemes READ availableThemes CONSTANT)
    Q_PROPERTY(QVariantList availableLanguages READ availableLanguages CONSTANT)
    Q_PROPERTY(QString selectedLanguage READ selectedLanguage WRITE setSelectedLanguage NOTIFY stateChanged)
    Q_PROPERTY(QString appliedLanguage READ appliedLanguage NOTIFY stateChanged)
    Q_PROPERTY(QString appliedPreset READ appliedPreset NOTIFY stateChanged)
    Q_PROPERTY(QString appliedTheme READ appliedTheme NOTIFY stateChanged)

    Q_PROPERTY(bool busy READ busy NOTIFY operationChanged)
    Q_PROPERTY(double progress READ progress NOTIFY operationChanged)
    Q_PROPERTY(QString currentStepLabel READ currentStepLabel NOTIFY operationChanged)
    Q_PROPERTY(QString currentSubstep READ currentSubstep NOTIFY operationChanged)
    Q_PROPERTY(QVariantList progressPhases READ progressPhases NOTIFY operationChanged)
    Q_PROPERTY(int elapsedSeconds READ elapsedSeconds NOTIFY operationChanged)
    Q_PROPERTY(bool canRetry READ canRetry NOTIFY operationChanged)
    Q_PROPERTY(QString liveLogText READ liveLogText NOTIFY operationChanged)
    Q_PROPERTY(bool operationFinished READ operationFinished NOTIFY operationChanged)
    Q_PROPERTY(bool operationSuccess READ operationSuccess NOTIFY operationChanged)
    Q_PROPERTY(QString lastAction READ lastAction NOTIFY operationChanged)
    Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY operationChanged)
    Q_PROPERTY(bool statusBannerError READ statusBannerError NOTIFY operationChanged)
    Q_PROPERTY(bool onlineUpdateAvailable READ onlineUpdateAvailable NOTIFY stateChanged)
    Q_PROPERTY(QString onlineLatestVersion READ onlineLatestVersion NOTIFY stateChanged)
    Q_PROPERTY(bool checkingOnlineUpdate READ checkingOnlineUpdate NOTIFY stateChanged)

public:
    struct CommandResult {
        int exitCode = 0;
        QString stdOut;
        QString stdErr;
    };

    using SyncRunner = std::function<CommandResult(const QString &program, const QStringList &args)>;
    using StreamingRunner = std::function<void(
        const QString &program,
        const QStringList &args,
        std::function<void(const QString &line)> onLine,
        std::function<void(int exitCode)> onDone)>;

    struct Dependencies {
        QString osReleasePath;
        QString omarchyRootPath;
        QString homeDir;
        QString xdgConfigHome;
        QString xdgDataHome;
        QString repoDir;
        QString xdgDesktopEnv;
        QString hyprlandSig;
        QString waylandDisplay;
        bool autoProbe = true;
        bool useAsyncPackageProbe = false;
        std::function<QString(const QString &)> findExecutable;
        std::function<qint64(const QString &path)> freeSpaceQuery;
        SyncRunner runSync;
        StreamingRunner runStreaming;
        std::function<bool(const QString &program, const QStringList &args)> startDetached;
    };

    static Dependencies defaultDependencies();
    static QString detectDistroId(const QString &osReleasePath, const QString &omarchyRootPath);
    static QString detectDistroPretty(const QString &osReleasePath, const QString &fallbackId);
    static QString packageManagerForDistro(const QString &distroId);
    static QString detectSessionName(const QString &xdgDesktop, const QString &hyprSig, const QString &waylandDisplay);
    static QString recommendedModeFor(const QString &distroId, const QString &session, bool hasHyprland);
    static QStringList requiredPackagesFor(const QString &distroId, const QString &mode);
    static QStringList computeMissingFromBatchOutput(const QString &packageManager, const QStringList &required, const QString &stdoutText);
    static double parseInstallProgressLine(const QString &line, QString *labelOut = nullptr);
    static bool parseProgressEventLine(const QString &line, double *progressOut, QString *phaseOut = nullptr, QString *labelOut = nullptr);
    static bool isVersionNewer(const QString &candidate, const QString &current);

    explicit InstallerBackend(QObject *parent = nullptr);
    InstallerBackend(const Dependencies &deps, QObject *parent);
    ~InstallerBackend() override;

    int step() const { return m_step; }
    void setStep(int s);
    bool maintenanceMode() const { return m_maintenanceMode; }
    void setMaintenanceMode(bool on);
    bool systemUpdateMode() const { return m_systemUpdateMode; }
    bool aiInstallMode() const { return m_aiInstallMode; }
    QString aiProviderId() const { return m_aiProviderId; }
    QString aiProviderName() const { return m_aiProviderName; }
    bool authPromptVisible() const { return m_authPromptVisible; }
    QString authPromptMessage() const { return m_authPromptMessage; }
    bool authPromptError() const { return m_authPromptError; }
    bool rebootRequired() const { return m_rebootRequired; }

    QString distroId() const { return m_distroId; }
    QString distroPretty() const { return m_distroPretty; }
    QString packageManager() const { return m_packageManager; }
    QString session() const { return m_session; }
    bool hasOmarchy() const { return m_hasOmarchy; }
    bool hasHyprland() const { return m_hasHyprland; }
    bool hasQuickshell() const { return m_hasQuickshell; }
    qint64 freeSpaceBytes() const { return m_freeSpaceBytes; }
    bool installed() const { return m_installed; }
    bool isUpdateFlow() const { return m_installed && !m_maintenanceMode; }
    bool hasUpdateAvailable() const;
    QString updateTargetVersion() const;
    QString installedVersion() const { return m_installedVersion; }
    QString installedMode() const { return m_installedMode; }
    QString recommendedMode() const { return m_recommendedMode; }
    QString setupTitle() const;
    QString setupSummary() const;
    QString repoDir() const { return m_repoDir; }
    void setRepoDir(const QString &dir);
    QString configTargetPath() const;
    QString suiteVersion() const;

    QString selectedMode() const { return m_selectedMode; }
    void setSelectedMode(const QString &mode);
    QString selectedPreset() const { return m_selectedPreset; }
    void setSelectedPreset(const QString &preset);
    QString selectedTheme() const { return m_selectedTheme; }
    void setSelectedTheme(const QString &theme);
    bool installDeps() const { return m_installDeps; }
    void setInstallDeps(bool on);
    bool buildApps() const { return m_buildApps; }
    void setBuildApps(bool on);
    bool launchWelcomeAfter() const { return m_launchWelcomeAfter; }
    void setLaunchWelcomeAfter(bool on);
    bool restoreBackupOnUninstall() const { return m_restoreBackupOnUninstall; }
    void setRestoreBackupOnUninstall(bool on);

    QStringList missingPackages() const { return m_missingPackages; }
    QVariantList availablePresets() const { return m_availablePresets; }
    QVariantList availableThemes() const { return m_availableThemes; }
    QVariantList availableLanguages() const { return m_availableLanguages; }
    QString selectedLanguage() const { return m_selectedLanguage; }
    Q_INVOKABLE
    void setSelectedLanguage(const QString &lang);
    QString appliedLanguage() const { return m_appliedLanguage; }
    QString appliedPreset() const { return m_appliedPreset; }
    QString appliedTheme() const { return m_appliedTheme; }

    bool busy() const { return m_busy; }
    double progress() const { return m_progress; }
    QString currentStepLabel() const { return m_currentStepLabel; }
    QString currentSubstep() const { return m_currentSubstep; }
    QVariantList progressPhases() const { return m_progressPhases; }
    int elapsedSeconds() const { return m_elapsedSeconds; }
    bool canRetry() const { return m_operationFinished && !m_operationSuccess && !m_busy; }
    QString liveLogText() const { return m_liveLogText; }
    bool operationFinished() const { return m_operationFinished; }
    bool operationSuccess() const { return m_operationSuccess; }
    QString lastAction() const { return m_lastAction; }
    QString statusBanner() const { return m_statusBanner; }
    bool statusBannerError() const { return m_statusBannerError; }
    bool onlineUpdateAvailable() const { return m_onlineUpdateAvailable; }
    QString onlineLatestVersion() const { return m_onlineLatestVersion; }
    bool checkingOnlineUpdate() const { return m_checkingOnlineUpdate; }

    Q_INVOKABLE void probeSystem();
    Q_INVOKABLE void nextStep();
    Q_INVOKABLE void prevStep();
    Q_INVOKABLE void enterUninstallFlow();
    Q_INVOKABLE void enterUpdateFlow();
    Q_INVOKABLE void enterSystemUpdateFlow();
    Q_INVOKABLE void startSystemUpdate();
    Q_INVOKABLE void enterAiInstallFlow(const QString &providerId);
    Q_INVOKABLE void startAiInstall();
    Q_INVOKABLE void submitAuthPassword(const QString &password);
    Q_INVOKABLE void cancelAuthPrompt();
    Q_INVOKABLE void rebootSystem();
    Q_INVOKABLE void checkOnlineUpdate();
    Q_INVOKABLE void startOnlineUpdate();
    Q_INVOKABLE void startSmartUpdate();
    Q_INVOKABLE QStringList buildInstallCommand() const;
    Q_INVOKABLE QStringList buildUninstallCommand() const;
    Q_INVOKABLE QString installCommandPreview() const;
    Q_INVOKABLE QString uninstallCommandPreview() const;
    Q_INVOKABLE void startInstall();
    Q_INVOKABLE void startUninstall();
    Q_INVOKABLE void cancelOperation();
    Q_INVOKABLE void launchSettings();
    Q_INVOKABLE void copyLogToClipboard();
    Q_INVOKABLE void clearLog();
    Q_INVOKABLE void loadDemoData();
    Q_INVOKABLE void loadDemoUpdateData();

signals:
    void stateChanged();
    void operationChanged();
    void languageChanged();
    void logCleared();
    void logLineAppended(const QString &line);

private:
    void initCatalogs();
    void initPhases(const QString &action);
    void setActivePhase(const QString &phaseId);
    void finishPhases(bool success);
    void startElapsedTimer();
    void stopElapsedTimer();
    void refreshMissingPackages();
    QString findUninstallScript() const;
    QString detectRepoDir() const;
    void appendLogLine(const QString &line);
    void setBanner(const QString &msg, bool error);

    Dependencies m_deps;
    int m_step = 0;
    bool m_maintenanceMode = false;
    bool m_systemUpdateMode = false;
    bool m_aiInstallMode = false;
    QString m_aiProviderId;
    QString m_aiProviderName;
    bool m_authPromptVisible = false;
    QString m_authPromptMessage;
    bool m_authPromptError = false;
    bool m_rebootRequired = false;

    QString m_distroId = QStringLiteral("unknown");
    QString m_distroPretty = QStringLiteral("Linux");
    QString m_packageManager;
    QString m_session = QStringLiteral("wayland");
    bool m_hasOmarchy = false;
    bool m_hasHyprland = false;
    bool m_hasQuickshell = false;
    qint64 m_freeSpaceBytes = 0;
    bool m_installed = false;
    QString m_installedVersion;
    QString m_installedMode;
    QString m_recommendedMode = QStringLiteral("standalone");
    QString m_repoDir;

    QString m_selectedMode = QStringLiteral("standalone");
    QString m_selectedPreset = QStringLiteral("hybrid");
    QString m_selectedTheme = QStringLiteral("opro-glass-dark");
    QString m_selectedLanguage = QStringLiteral("en");
    bool m_languageUserPicked = false;
    QString m_appliedLanguage;
    QString m_appliedPreset;
    QString m_appliedTheme;
    bool m_installDeps = true;
    bool m_buildApps = true;
    bool m_launchWelcomeAfter = true;
    bool m_restoreBackupOnUninstall = true;

    QStringList m_missingPackages;
    QVariantList m_availablePresets;
    QVariantList m_availableThemes;
    QVariantList m_availableLanguages;

    bool m_busy = false;
    double m_progress = 0.0;
    QString m_currentStepLabel;
    QString m_currentSubstep;
    QVariantList m_progressPhases;
    int m_elapsedSeconds = 0;
    QTimer m_elapsedTimer;
    QString m_liveLogText;
    bool m_operationFinished = false;
    bool m_operationSuccess = false;
    QString m_lastAction;
    QString m_statusBanner;
    bool m_statusBannerError = false;
    QPointer<QProcess> m_activeProcess;
    QPointer<QProcess> m_pkgProbeProcess;
    bool m_cancelled = false;
    bool m_onlineUpdateAvailable = false;
    QString m_onlineLatestVersion;
    bool m_checkingOnlineUpdate = false;
    bool m_onlineUpdateCheckedOnce = false;
};
