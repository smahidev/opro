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
class QTimer;

class AudioBackend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString activeTab READ activeTab WRITE setActiveTab NOTIFY navigationChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool logDrawerOpen READ logDrawerOpen WRITE setLogDrawerOpen NOTIFY logChanged)
    Q_PROPERTY(QString liveLogText READ liveLogText NOTIFY logChanged)
    Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY bannerChanged)
    Q_PROPERTY(bool statusBannerError READ statusBannerError NOTIFY bannerChanged)
    Q_PROPERTY(bool windowActive READ windowActive WRITE setWindowActive NOTIFY windowActiveChanged)

    Q_PROPERTY(bool pactlAvailable READ pactlAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool wpctlAvailable READ wpctlAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool pwMetadataAvailable READ pwMetadataAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool parecAvailable READ parecAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool easyeffectsAvailable READ easyeffectsAvailable NOTIFY stateChanged)

    Q_PROPERTY(bool serverConnected READ serverConnected NOTIFY stateChanged)
    Q_PROPERTY(QString serverName READ serverName NOTIFY stateChanged)
    Q_PROPERTY(QString serverVersion READ serverVersion NOTIFY stateChanged)
    Q_PROPERTY(QString sampleSpec READ sampleSpec NOTIFY stateChanged)
    Q_PROPERTY(QString defaultSinkName READ defaultSinkName NOTIFY devicesChanged)
    Q_PROPERTY(QString defaultSourceName READ defaultSourceName NOTIFY devicesChanged)
    Q_PROPERTY(int defaultSinkVolume READ defaultSinkVolume NOTIFY devicesChanged)
    Q_PROPERTY(bool defaultSinkMuted READ defaultSinkMuted NOTIFY devicesChanged)
    Q_PROPERTY(QString defaultSinkDescription READ defaultSinkDescription NOTIFY devicesChanged)
    Q_PROPERTY(int defaultSourceVolume READ defaultSourceVolume NOTIFY devicesChanged)
    Q_PROPERTY(bool defaultSourceMuted READ defaultSourceMuted NOTIFY devicesChanged)
    Q_PROPERTY(QString defaultSourceDescription READ defaultSourceDescription NOTIFY devicesChanged)

    Q_PROPERTY(double micPeakLevel READ micPeakLevel NOTIFY micPeakChanged)
    Q_PROPERTY(bool micMeterEnabled READ micMeterEnabled WRITE setMicMeterEnabled NOTIFY micMeterChanged)
    Q_PROPERTY(bool allowBoost READ allowBoost WRITE setAllowBoost NOTIFY settingsChanged)
    Q_PROPERTY(bool showMonitors READ showMonitors WRITE setShowMonitors NOTIFY settingsChanged)

    Q_PROPERTY(int clockRate READ clockRate NOTIFY studioChanged)
    Q_PROPERTY(int clockQuantum READ clockQuantum NOTIFY studioChanged)
    Q_PROPERTY(int forceRate READ forceRate NOTIFY studioChanged)
    Q_PROPERTY(int forceQuantum READ forceQuantum NOTIFY studioChanged)
    Q_PROPERTY(QString estimatedLatencyMs READ estimatedLatencyMs NOTIFY studioChanged)

    Q_PROPERTY(QVariantList sinks READ sinks NOTIFY devicesChanged)
    Q_PROPERTY(QVariantList sources READ sources NOTIFY devicesChanged)
    Q_PROPERTY(int sinkCount READ sinkCount NOTIFY devicesChanged)
    Q_PROPERTY(int sourceCount READ sourceCount NOTIFY devicesChanged)
    Q_PROPERTY(QString streamFilter READ streamFilter WRITE setStreamFilter NOTIFY streamsChanged)
    Q_PROPERTY(QVariantList playbackStreams READ playbackStreams NOTIFY streamsChanged)
    Q_PROPERTY(QVariantList recordingStreams READ recordingStreams NOTIFY streamsChanged)
    Q_PROPERTY(int totalPlaybackCount READ totalPlaybackCount NOTIFY streamsChanged)
    Q_PROPERTY(int totalRecordingCount READ totalRecordingCount NOTIFY streamsChanged)
    Q_PROPERTY(QVariantList cards READ cards NOTIFY cardsChanged)
    Q_PROPERTY(int cardCount READ cardCount NOTIFY cardsChanged)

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
        std::function<bool(const QString &program, const QStringList &args)> startDetached;
        QString configPath;
        bool enableLiveMonitor = true;
        bool autoLoad = true;
    };

    explicit AudioBackend(QObject *parent = nullptr);
    AudioBackend(const Dependencies &deps, QObject *parent);
    ~AudioBackend() override;

    static Dependencies defaultDependencies();

    QString activeTab() const { return m_activeTab; }
    void setActiveTab(const QString &tab);

    bool busy() const { return m_busyCount > 0; }
    bool logDrawerOpen() const { return m_logDrawerOpen; }
    void setLogDrawerOpen(bool open);
    QString liveLogText() const { return m_liveLogText; }
    QString statusBanner() const { return m_statusBanner; }
    bool statusBannerError() const { return m_statusBannerError; }
    bool windowActive() const { return m_windowActive; }
    void setWindowActive(bool active);

    bool pactlAvailable() const { return m_pactlAvailable; }
    bool wpctlAvailable() const { return m_wpctlAvailable; }
    bool pwMetadataAvailable() const { return m_pwMetadataAvailable; }
    bool parecAvailable() const { return m_parecAvailable; }
    bool easyeffectsAvailable() const { return m_easyeffectsAvailable; }

    bool serverConnected() const { return m_serverConnected; }
    QString serverName() const { return m_serverName; }
    QString serverVersion() const { return m_serverVersion; }
    QString sampleSpec() const { return m_sampleSpec; }
    QString defaultSinkName() const { return m_defaultSinkName; }
    QString defaultSourceName() const { return m_defaultSourceName; }
    int defaultSinkVolume() const { return m_defaultSinkVolume; }
    bool defaultSinkMuted() const { return m_defaultSinkMuted; }
    QString defaultSinkDescription() const { return m_defaultSinkDescription; }
    int defaultSourceVolume() const { return m_defaultSourceVolume; }
    bool defaultSourceMuted() const { return m_defaultSourceMuted; }
    QString defaultSourceDescription() const { return m_defaultSourceDescription; }

    double micPeakLevel() const { return m_micPeakLevel; }
    bool micMeterEnabled() const { return m_micMeterEnabled; }
    void setMicMeterEnabled(bool enabled);
    bool allowBoost() const { return m_allowBoost; }
    void setAllowBoost(bool allow);
    bool showMonitors() const { return m_showMonitors; }
    void setShowMonitors(bool show);

    int clockRate() const { return m_clockRate; }
    int clockQuantum() const { return m_clockQuantum; }
    int forceRate() const { return m_forceRate; }
    int forceQuantum() const { return m_forceQuantum; }
    QString estimatedLatencyMs() const;

    QVariantList sinks() const { return m_sinks; }
    QVariantList sources() const { return m_filteredSources; }
    int sinkCount() const { return m_sinks.size(); }
    int sourceCount() const { return m_filteredSources.size(); }
    QString streamFilter() const { return m_streamFilter; }
    void setStreamFilter(const QString &filter);
    QVariantList playbackStreams() const { return m_filteredPlaybackStreams; }
    QVariantList recordingStreams() const { return m_filteredRecordingStreams; }
    int totalPlaybackCount() const { return m_allPlaybackStreams.size(); }
    int totalRecordingCount() const { return m_allRecordingStreams.size(); }
    QVariantList cards() const { return m_cards; }
    int cardCount() const { return m_cards.size(); }

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void loadDemoData();
    Q_INVOKABLE void clearLiveLog();
    Q_INVOKABLE void clearBanner();
    Q_INVOKABLE void showNotice(const QString &message, bool isError = false);

    // Output & Input Devices
    Q_INVOKABLE void setDefaultSink(const QString &sinkName);
    Q_INVOKABLE void setSinkVolume(const QString &sinkName, int pct);
    Q_INVOKABLE void setSinkMute(const QString &sinkName, bool muted);
    Q_INVOKABLE void toggleDefaultSinkMute();
    Q_INVOKABLE void setSinkPort(const QString &sinkName, const QString &portName);
    Q_INVOKABLE void setDefaultSource(const QString &sourceName);
    Q_INVOKABLE void setSourceVolume(const QString &sourceName, int pct);
    Q_INVOKABLE void setSourceMute(const QString &sourceName, bool muted);
    Q_INVOKABLE void setSourcePort(const QString &sourceName, const QString &portName);
    Q_INVOKABLE void playTestTone(const QString &sinkName, const QString &channel = QStringLiteral("stereo"));

    // Per-App Stream Mixing & Routing
    Q_INVOKABLE void setPlaybackVolume(int index, int pct);
    Q_INVOKABLE void setPlaybackMute(int index, bool muted);
    Q_INVOKABLE void movePlaybackStream(int index, const QString &sinkName);
    Q_INVOKABLE void setRecordingVolume(int index, int pct);
    Q_INVOKABLE void setRecordingMute(int index, bool muted);
    Q_INVOKABLE void moveRecordingStream(int index, const QString &sourceName);

    // Cards, Profiles & Bluetooth Codecs
    Q_INVOKABLE void setCardProfile(const QString &cardName, const QString &profileName);
    Q_INVOKABLE void setCardPortLatencyOffset(const QString &cardName, const QString &portName, int offsetMs);

    // Studio & Engine
    Q_INVOKABLE void setClockForceRate(int rate);
    Q_INVOKABLE void setClockForceQuantum(int quantum);
    Q_INVOKABLE void launchOrInstallEasyEffects();
    Q_INVOKABLE void restartAudioStack();

    // Validators
    static bool isValidNodeName(const QString &name);
    static bool isValidStreamIndex(int id);
    static bool isValidVolumePercent(int pct, bool allowBoost);
    static bool isValidSampleRate(int rate);
    static bool isValidQuantum(int quantum);
    static bool isValidLatencyOffsetMs(int ms);

    // Parsers & Audio DSP Helpers
    static QVariantMap parsePactlInfoJson(const QByteArray &json);
    static QVariantList parsePactlDevicesJson(const QByteArray &json, const QString &defaultName, bool isSource);
    static QVariantList parsePactlStreamsJson(const QByteArray &json, bool isRecording);
    static QVariantList parsePactlCardsJson(const QByteArray &json);
    static QVariantMap parsePwMetadataSettings(const QString &text);
    static double computePcmPeakLevel(const QByteArray &pcm);
    static QByteArray synthesizeTestTonePcm(const QString &channel);

signals:
    void navigationChanged();
    void busyChanged();
    void logChanged();
    void bannerChanged();
    void windowActiveChanged();
    void stateChanged();
    void devicesChanged();
    void micPeakChanged();
    void micMeterChanged();
    void settingsChanged();
    void studioChanged();
    void streamsChanged();
    void cardsChanged();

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
    void loadSettings();
    void saveSettings();
    void queryServerInfo();
    void queryDevices();
    void queryStreams();
    void queryCards();
    void queryPwMetadata();
    void syncDeviceSummaries();
    void rebuildFilteredSources();
    void rebuildFilteredStreams();
    void ensureEventWatcher();
    void updateMicMeterProcess();
    void stopLiveProcesses();

    Dependencies m_deps;
    bool m_demoMode = false;
    QString m_activeTab = QStringLiteral("overview");
    int m_busyCount = 0;
    bool m_logDrawerOpen = false;
    QString m_liveLogText;
    QString m_statusBanner;
    bool m_statusBannerError = false;
    bool m_windowActive = true;

    bool m_pactlAvailable = false;
    bool m_wpctlAvailable = false;
    bool m_pwMetadataAvailable = false;
    bool m_parecAvailable = false;
    bool m_easyeffectsAvailable = false;

    bool m_serverConnected = false;
    QString m_serverName;
    QString m_serverVersion;
    QString m_sampleSpec;
    QString m_defaultSinkName;
    QString m_defaultSourceName;
    int m_defaultSinkVolume = 0;
    bool m_defaultSinkMuted = false;
    QString m_defaultSinkDescription;
    int m_defaultSourceVolume = 0;
    bool m_defaultSourceMuted = false;
    QString m_defaultSourceDescription;

    double m_micPeakLevel = 0.0;
    bool m_micMeterEnabled = true;
    bool m_allowBoost = false;
    bool m_showMonitors = false;

    int m_clockRate = 48000;
    int m_clockQuantum = 1024;
    int m_forceRate = 0;
    int m_forceQuantum = 0;

    QVariantList m_sinks;
    QVariantList m_allSources;
    QVariantList m_filteredSources;
    QString m_streamFilter;
    QVariantList m_allPlaybackStreams;
    QVariantList m_allRecordingStreams;
    QVariantList m_filteredPlaybackStreams;
    QVariantList m_filteredRecordingStreams;
    QVariantList m_cards;

    QTimer *m_refreshDebounce = nullptr;
    QPointer<QProcess> m_subscribeProcess;
    QPointer<QProcess> m_micMeterProcess;
};
