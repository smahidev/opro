#pragma once

#include <QEventLoopLocker>
#include <QHash>
#include <QNetworkAccessManager>
#include <QObject>
#include <QProcess>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <functional>
#include <memory>

#include "appiconprovider.h"

class StoreBackend : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool archAvailable READ archAvailable NOTIFY sourcesChanged)
    Q_PROPERTY(bool aurAvailable READ aurAvailable NOTIFY sourcesChanged)
    Q_PROPERTY(QString aurHelper READ aurHelper NOTIFY sourcesChanged)
    Q_PROPERTY(bool flatpakAvailable READ flatpakAvailable NOTIFY sourcesChanged)
    Q_PROPERTY(bool flathubConfigured READ flathubConfigured NOTIFY sourcesChanged)
    Q_PROPERTY(bool snapAvailable READ snapAvailable NOTIFY sourcesChanged)
    Q_PROPERTY(bool snapServiceActive READ snapServiceActive NOTIFY sourcesChanged)
    Q_PROPERTY(bool miseAvailable READ miseAvailable NOTIFY sourcesChanged)
    Q_PROPERTY(QString miseVersion READ miseVersion NOTIFY sourcesChanged)
    Q_PROPERTY(int enabledSourceCount READ enabledSourceCount NOTIFY sourcesChanged)
    Q_PROPERTY(int iconRevision READ iconRevision NOTIFY iconsUpdated)
    Q_PROPERTY(bool offlineMode READ offlineMode WRITE setOfflineMode NOTIFY offlineModeChanged)

    Q_PROPERTY(QVariantList curatedApps READ curatedApps NOTIFY curatedChanged)
    Q_PROPERTY(QVariantList searchResults READ searchResults NOTIFY searchChanged)
    Q_PROPERTY(QVariantList installedPackages READ installedPackages NOTIFY installedChanged)
    Q_PROPERTY(QVariantList updates READ updates NOTIFY updatesChanged)

    Q_PROPERTY(int installedCount READ installedCount NOTIFY installedChanged)
    Q_PROPERTY(int updatesCount READ updatesCount NOTIFY updatesChanged)
    Q_PROPERTY(int orphanCount READ orphanCount NOTIFY installedChanged)
    Q_PROPERTY(QStringList orphanPackages READ orphanPackages NOTIFY installedChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery NOTIFY searchChanged)
    Q_PROPERTY(QString sourceFilter READ sourceFilter WRITE setSourceFilter NOTIFY sourceFilterChanged)
    Q_PROPERTY(QString lastSearchFilter READ lastSearchFilter NOTIFY searchChanged)

    Q_PROPERTY(bool searching READ searching NOTIFY searchChanged)
    Q_PROPERTY(bool loadingInstalled READ loadingInstalled NOTIFY installedChanged)
    Q_PROPERTY(bool checkingUpdates READ checkingUpdates NOTIFY updatesChanged)
    Q_PROPERTY(bool loadingDetails READ loadingDetails NOTIFY detailsChanged)
    Q_PROPERTY(bool pkgbuildLoading READ pkgbuildLoading NOTIFY pkgbuildChanged)

    Q_PROPERTY(QVariantMap selectedPackage READ selectedPackage NOTIFY detailsChanged)
    Q_PROPERTY(QString pkgbuildPackage READ pkgbuildPackage NOTIFY pkgbuildChanged)
    Q_PROPERTY(QString pkgbuildContent READ pkgbuildContent NOTIFY pkgbuildChanged)
    Q_PROPERTY(QString pkgbuildError READ pkgbuildError NOTIFY pkgbuildChanged)

    Q_PROPERTY(bool operationRunning READ operationRunning NOTIFY operationChanged)
    Q_PROPERTY(QString operationKey READ operationKey NOTIFY operationChanged)
    Q_PROPERTY(QString operationTarget READ operationTarget NOTIFY operationChanged)
    Q_PROPERTY(QString operationLog READ operationLog NOTIFY operationChanged)
    Q_PROPERTY(int operationExitCode READ operationExitCode NOTIFY operationChanged)
    Q_PROPERTY(bool logDrawerOpen READ logDrawerOpen WRITE setLogDrawerOpen NOTIFY operationChanged)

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

    struct HttpResponse {
        int statusCode = 0;
        QByteArray body;
        QString errorText;
    };

    struct Dependencies {
        std::function<QString(const QString &)> findExecutable;
        std::function<void(const QString &, const QStringList &, std::function<void(const CommandResult &)>)> runAsync;
        std::function<void(const QString &, const QStringList &, std::function<void(const QString &)>,
                           std::function<void(int, const QString &)>)>
            runStreaming;
        std::function<void()> cancelStreaming;
        std::function<void(const QString &, std::function<void(const HttpResponse &)>)> httpGet;
        std::function<void(const QStringList &, const QString &)> notifyPolkit;
        QString stateDir;
        bool autoLoadOnStart = true;
        bool keepAliveDuringOps = true;
        AppIconResolver::Config iconConfig = {};
    };

    explicit StoreBackend(QObject *parent = nullptr);
    StoreBackend(Dependencies deps, QObject *parent = nullptr);
    ~StoreBackend() override;

    bool archAvailable() const { return m_archAvailable; }
    bool aurAvailable() const { return m_aurAvailable; }
    QString aurHelper() const { return m_aurHelper; }
    bool flatpakAvailable() const { return m_flatpakAvailable; }
    bool flathubConfigured() const { return m_flathubConfigured; }
    bool snapAvailable() const { return m_snapAvailable; }
    bool snapServiceActive() const { return m_snapServiceActive; }
    bool miseAvailable() const { return m_miseAvailable; }
    QString miseVersion() const { return m_miseVersion; }
    int enabledSourceCount() const;
    int iconRevision() const { return m_iconRevision; }
    std::shared_ptr<AppIconResolver> iconResolver() const { return m_iconResolver; }
    bool offlineMode() const { return m_offlineMode; }
    void setOfflineMode(bool offline);

    QVariantList curatedApps() const { return m_curatedApps; }
    QVariantList searchResults() const { return m_searchResults; }
    QVariantList installedPackages() const { return m_installedPackages; }
    QVariantList updates() const { return m_updates; }

    int installedCount() const { return m_installedPackages.size(); }
    int updatesCount() const { return m_updates.size(); }
    int orphanCount() const { return m_orphanPackages.size(); }
    QStringList orphanPackages() const { return m_orphanPackages; }
    QString searchQuery() const { return m_searchQuery; }
    QString sourceFilter() const { return m_sourceFilter; }
    QString lastSearchFilter() const { return m_lastSearchFilter; }
    void setSourceFilter(const QString &filter);

    bool searching() const { return m_searching; }
    bool loadingInstalled() const { return m_loadingInstalled; }
    bool checkingUpdates() const { return m_checkingUpdates; }
    bool loadingDetails() const { return m_loadingDetails; }
    bool pkgbuildLoading() const { return m_pkgbuildLoading; }

    QVariantMap selectedPackage() const { return m_selectedPackage; }
    QString pkgbuildPackage() const { return m_pkgbuildPackage; }
    QString pkgbuildContent() const { return m_pkgbuildContent; }
    QString pkgbuildError() const { return m_pkgbuildError; }

    bool operationRunning() const { return m_operationRunning; }
    QString operationKey() const { return m_operationKey; }
    QString operationTarget() const { return m_operationTarget; }
    QString operationLog() const { return m_operationLog; }
    int operationExitCode() const { return m_operationExitCode; }
    bool logDrawerOpen() const { return m_logDrawerOpen; }

    QString statusKind() const { return m_statusKind; }
    QString statusCode() const { return m_statusCode; }
    QString statusArg() const { return m_statusArg; }

    // Pure helpers (unit-tested).
    static bool isValidPackageName(const QString &name);
    static QVariantList parsePacmanSearch(const QString &output);
    static QVariantList parsePacmanInstalled(const QString &qiOutput, const QSet<QString> &foreignSet);
    static QVariantList parsePacmanUpdates(const QString &output, const QString &source);
    static QVariantMap parsePacmanInfo(const QString &output, const QString &source, bool installed = false);
    static QVariantList parseAurRpcSearch(const QByteArray &json);
    static QVariantMap parseAurRpcInfo(const QByteArray &json);
    static QVariantList parseFlatpakSearch(const QString &output);
    static QVariantList parseFlatpakInstalled(const QString &output);
    static QVariantList parseFlatpakUpdates(const QString &output);
    static QVariantList parseSnapSearch(const QString &output);
    static QVariantList parseSnapInstalled(const QString &output);
    static QVariantList parseSnapUpdates(const QString &output);
    static QVariantList parseMiseSearch(const QString &output);
    static QVariantList parseMiseInstalled(const QByteArray &json);
    static QVariantList parseMiseUpdates(const QByteArray &json);
    static QVariantMap parseMiseToolInfo(const QByteArray &json, const QString &fallbackName = QString());
    static QVariantList buildCuratedCatalog();

    Q_INVOKABLE QString iconUrlFor(const QString &source, const QString &name,
                                   const QString &iconHint = QString(),
                                   const QString &explicitUrl = QString());

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void refreshSources();
    Q_INVOKABLE void refreshInstalled();
    Q_INVOKABLE void checkUpdates();
    Q_INVOKABLE void search(const QString &query, const QString &sourceFilter = QString());
    Q_INVOKABLE void clearSearch();
    Q_INVOKABLE void loadPackageDetails(const QVariantMap &pkgMap);
    Q_INVOKABLE void switchSelectedSource(const QString &source, const QString &name);
    Q_INVOKABLE void fetchPkgbuild(const QString &pkgNameOrBase);

    Q_INVOKABLE void installPackage(const QString &source, const QString &name);
    Q_INVOKABLE void removePackage(const QString &source, const QString &name);
    Q_INVOKABLE void updatePackage(const QString &source, const QString &name);
    Q_INVOKABLE void updateAll();
    Q_INVOKABLE void enableFlatpak();
    Q_INVOKABLE void enableSnap();
    Q_INVOKABLE void enableMise();
    Q_INVOKABLE void cleanOrphans();
    Q_INVOKABLE void cleanCache();

    Q_INVOKABLE void cancelOperation();
    Q_INVOKABLE void clearLog();
    Q_INVOKABLE void setLogDrawerOpen(bool open);
    Q_INVOKABLE void dismissStatus();

signals:
    void sourcesChanged();
    void curatedChanged();
    void searchChanged();
    void sourceFilterChanged();
    void installedChanged();
    void updatesChanged();
    void detailsChanged();
    void pkgbuildChanged();
    void operationChanged();
    void statusChanged();
    void offlineModeChanged();
    void iconsUpdated();

private:
    struct CommandStep {
        QString program;
        QStringList args;
        QString polkitReason;
    };

    Dependencies defaultDependencies();
    void init();
    void refreshCuratedState();
    void annotateListWithInstalled(QVariantList &list) const;
    void applySelectedInstalledState();
    void pumpIconFetchQueue();
    void startStepQueue(const QString &opKey, const QString &target, const QList<CommandStep> &steps,
                        const QString &successCode, const QString &successArg);
    void runNextStep();
    void appendLogLine(const QString &line);
    void notifyPolkitExpect(const QStringList &cmdArgs, const QString &reason);
    void setStatus(const QString &kind, const QString &code, const QString &arg = {});
    QVariantMap installedEntryFor(const QString &source, const QString &name) const;
    static QString installedLookupKey(const QString &source, const QString &name);

    Dependencies m_deps;
    QNetworkAccessManager m_nam;

    QString m_pacmanBin;
    QString m_checkupdatesBin;
    QString m_paccacheBin;
    QString m_pkexecBin;
    QString m_omarchyShellBin;
    QString m_flatpakBin;
    QString m_snapBin;
    QString m_systemctlBin;
    QString m_miseBin;

    bool m_archAvailable = false;
    bool m_aurAvailable = false;
    QString m_aurHelper;
    bool m_flatpakAvailable = false;
    bool m_flathubConfigured = false;
    bool m_snapAvailable = false;
    bool m_snapServiceActive = false;
    bool m_miseAvailable = false;
    QString m_miseVersion;
    bool m_offlineMode = false;

    std::shared_ptr<AppIconResolver> m_iconResolver;
    int m_iconRevision = 0;
    QSet<QString> m_iconAttemptedKeys;
    QSet<QString> m_iconInFlightKeys;
    struct IconFetchJob {
        QString cacheKey;
        QString url;
    };
    QList<IconFetchJob> m_iconQueue;
    QTimer m_iconEmitDebounce;

    QVariantList m_curatedApps;
    QVariantList m_searchResults;
    QVariantList m_installedPackages;
    QVariantList m_updates;
    QStringList m_orphanPackages;
    QHash<QString, QVariantMap> m_installedMap;

    QString m_searchQuery;
    QString m_sourceFilter = "all";
    QString m_lastSearchFilter;
    int m_searchToken = 0;
    int m_searchPending = 0;
    QVariantList m_searchAccumulator;
    bool m_searching = false;

    bool m_loadingInstalled = false;
    int m_installedToken = 0;
    int m_installedPending = 0;
    QVariantList m_installedAccumulator;

    bool m_checkingUpdates = false;
    int m_updatesToken = 0;
    int m_updatesPending = 0;
    QVariantList m_updatesAccumulator;

    bool m_loadingDetails = false;
    int m_detailsToken = 0;
    QVariantMap m_selectedPackage;

    bool m_pkgbuildLoading = false;
    QString m_pkgbuildPackage;
    QString m_pkgbuildContent;
    QString m_pkgbuildError;

    bool m_operationRunning = false;
    bool m_operationCancelled = false;
    QString m_operationKey;
    QString m_operationTarget;
    QString m_operationLog;
    int m_operationExitCode = 0;
    bool m_logDrawerOpen = false;
    QList<CommandStep> m_pendingSteps;
    QString m_pendingSuccessCode;
    QString m_pendingSuccessArg;

    QString m_statusKind;
    QString m_statusCode;
    QString m_statusArg;

    QList<QProcess *> m_activeOneShots;
    QProcess *m_streamProcess = nullptr;
    QString m_streamBuffer;
    std::unique_ptr<QEventLoopLocker> m_opLocker;
};
