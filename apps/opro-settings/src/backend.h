#pragma once

#include <QImage>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <functional>

// Owns Opro Settings state and delegates every desktop mutation asynchronously
// to Omarchy CLI tools and atomic config writes (never waitForFinished).
class Backend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString activePreset READ activePreset NOTIFY stateChanged)
    Q_PROPERTY(QString activeTheme READ activeTheme NOTIFY stateChanged)
    Q_PROPERTY(QString activeThemeFamilyName READ activeThemeFamilyName NOTIFY stateChanged)
    Q_PROPERTY(QString activeThemeMode READ activeThemeMode NOTIFY stateChanged)
    Q_PROPERTY(QString activeWallpaper READ activeWallpaper NOTIFY stateChanged)
    Q_PROPERTY(QVariantList availableThemes READ availableThemes NOTIFY stateChanged)
    Q_PROPERTY(QVariantList themeFamilies READ themeFamilies NOTIFY stateChanged)
    Q_PROPERTY(QVariantList availableWallpapers READ availableWallpapers NOTIFY stateChanged)
    Q_PROPERTY(bool autoThemeEnabled READ autoThemeEnabled NOTIFY stateChanged)
    Q_PROPERTY(QString autoDayTheme READ autoDayTheme NOTIFY stateChanged)
    Q_PROPERTY(QString autoNightTheme READ autoNightTheme NOTIFY stateChanged)
    Q_PROPERTY(int autoDayHour READ autoDayHour NOTIFY stateChanged)
    Q_PROPERTY(int autoNightHour READ autoNightHour NOTIFY stateChanged)
    Q_PROPERTY(QString extractedAccent READ extractedAccent NOTIFY stateChanged)

    // Deep Feature Controls (persisted to ~/.config/omarchy/opro-features.json)
    Q_PROPERTY(double dockMagnification READ dockMagnification NOTIFY stateChanged)
    Q_PROPERTY(int snapOuterGap READ snapOuterGap NOTIFY stateChanged)
    Q_PROPERTY(bool islandMedia READ islandMedia NOTIFY stateChanged)
    Q_PROPERTY(bool islandReminders READ islandReminders NOTIFY stateChanged)
    Q_PROPERTY(bool islandRecording READ islandRecording NOTIFY stateChanged)
    Q_PROPERTY(bool lockShowMedia READ lockShowMedia NOTIFY stateChanged)
    Q_PROPERTY(int powerConfirmSeconds READ powerConfirmSeconds NOTIFY stateChanged)
    Q_PROPERTY(bool desktopWidgetsEnabled READ desktopWidgetsEnabled NOTIFY stateChanged)
    Q_PROPERTY(QString desktopWidgetsPosition READ desktopWidgetsPosition NOTIFY stateChanged)

    // Effects & Motion (persisted to opro-effects.json + opro-effects.lua)
    Q_PROPERTY(QString animationPreset READ animationPreset NOTIFY stateChanged)
    Q_PROPERTY(bool blurEnabled READ blurEnabled NOTIFY stateChanged)
    Q_PROPERTY(int blurStrength READ blurStrength NOTIFY stateChanged)
    Q_PROPERTY(bool shadowEnabled READ shadowEnabled NOTIFY stateChanged)
    Q_PROPERTY(int cornerRadius READ cornerRadius NOTIFY stateChanged)
    Q_PROPERTY(int windowGaps READ windowGaps NOTIFY stateChanged)
    Q_PROPERTY(double activeOpacity READ activeOpacity NOTIFY stateChanged)
    Q_PROPERTY(double inactiveOpacity READ inactiveOpacity NOTIFY stateChanged)

    // Touchpad / Input
    Q_PROPERTY(bool naturalScroll READ naturalScroll NOTIFY stateChanged)
    Q_PROPERTY(double scrollFactor READ scrollFactor NOTIFY stateChanged)

    Q_PROPERTY(QString barPosition READ barPosition NOTIFY stateChanged)
    Q_PROPERTY(QString barBackground READ barBackground NOTIFY stateChanged)
    Q_PROPERTY(QString activeBarId READ activeBarId NOTIFY stateChanged)

    Q_PROPERTY(QString dockPosition READ dockPosition NOTIFY stateChanged)
    Q_PROPERTY(QString dockVisibility READ dockVisibility NOTIFY stateChanged)
    Q_PROPERTY(QString dockBackground READ dockBackground NOTIFY stateChanged)
    Q_PROPERTY(QStringList dockPinned READ dockPinned NOTIFY stateChanged)
    Q_PROPERTY(QVariantList installedApps READ installedApps NOTIFY stateChanged)

    Q_PROPERTY(QString activeLanguage READ activeLanguage NOTIFY stateChanged)
    Q_PROPERTY(QVariantList availableLanguages READ availableLanguages NOTIFY stateChanged)
    Q_PROPERTY(QStringList keyboardLayouts READ keyboardLayouts NOTIFY stateChanged)
    Q_PROPERTY(QString keyboardSwitchOption READ keyboardSwitchOption NOTIFY stateChanged)
    Q_PROPERTY(QString lastExportPath READ lastExportPath NOTIFY stateChanged)

    Q_PROPERTY(QString windowCorners READ windowCorners NOTIFY stateChanged)
    Q_PROPERTY(QString windowTransparency READ windowTransparency NOTIFY stateChanged)
    Q_PROPERTY(QString workspaceLayout READ workspaceLayout NOTIFY stateChanged)
    Q_PROPERTY(bool animationsEnabled READ animationsEnabled NOTIFY stateChanged)
    Q_PROPERTY(int textSize READ textSize NOTIFY stateChanged)

    // Live Audio & Brightness
    Q_PROPERTY(int volumePercent READ volumePercent NOTIFY stateChanged)
    Q_PROPERTY(bool audioMuted READ audioMuted NOTIFY stateChanged)
    Q_PROPERTY(int brightnessPercent READ brightnessPercent NOTIFY stateChanged)

    Q_PROPERTY(bool nightLightEnabled READ nightLightEnabled NOTIFY stateChanged)
    Q_PROPERTY(bool nightLightScheduled READ nightLightScheduled NOTIFY stateChanged)
    Q_PROPERTY(int nightLightStartHour READ nightLightStartHour NOTIFY stateChanged)
    Q_PROPERTY(int nightLightEndHour READ nightLightEndHour NOTIFY stateChanged)
    Q_PROPERTY(int nightLightTemperature READ nightLightTemperature NOTIFY stateChanged)
    Q_PROPERTY(bool stayAwakeEnabled READ stayAwakeEnabled NOTIFY stateChanged)
    Q_PROPERTY(QString powerProfile READ powerProfile NOTIFY stateChanged)
    Q_PROPERTY(int idleScreensaverSeconds READ idleScreensaverSeconds NOTIFY stateChanged)
    Q_PROPERTY(int idleLockSeconds READ idleLockSeconds NOTIFY stateChanged)

    Q_PROPERTY(QVariantList monitors READ monitors NOTIFY stateChanged)
    Q_PROPERTY(QString selectedMonitorName READ selectedMonitorName NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap selectedMonitor READ selectedMonitor NOTIFY stateChanged)
    Q_PROPERTY(QString internalMonitorName READ internalMonitorName NOTIFY stateChanged)
    Q_PROPERTY(bool internalMonitorEnabled READ internalMonitorEnabled NOTIFY stateChanged)
    Q_PROPERTY(bool mirrorModeEnabled READ mirrorModeEnabled NOTIFY stateChanged)
    Q_PROPERTY(bool hasExternalMonitor READ hasExternalMonitor NOTIFY stateChanged)
    Q_PROPERTY(QVariantList displayProfiles READ displayProfiles NOTIFY stateChanged)
    Q_PROPERTY(int revertSecondsRemaining READ revertSecondsRemaining NOTIFY stateChanged)
    Q_PROPERTY(QString pendingRevertSummary READ pendingRevertSummary NOTIFY stateChanged)
    Q_PROPERTY(QString defaultBrowser READ defaultBrowser NOTIFY stateChanged)
    Q_PROPERTY(QString defaultTerminal READ defaultTerminal NOTIFY stateChanged)
    Q_PROPERTY(QString defaultEditor READ defaultEditor NOTIFY stateChanged)
    Q_PROPERTY(QVariantList startupApps READ startupApps NOTIFY stateChanged)
    Q_PROPERTY(QVariantList fileAssociations READ fileAssociations NOTIFY stateChanged)
    Q_PROPERTY(QString gesture3Up READ gesture3Up NOTIFY stateChanged)
    Q_PROPERTY(QString gesture3Down READ gesture3Down NOTIFY stateChanged)
    Q_PROPERTY(QString gesture4Up READ gesture4Up NOTIFY stateChanged)
    Q_PROPERTY(QVariantList customShortcuts READ customShortcuts NOTIFY stateChanged)
    Q_PROPERTY(QString oproVersion READ oproVersion CONSTANT)
    Q_PROPERTY(bool hasOmarchy READ hasOmarchy NOTIFY stateChanged)
    Q_PROPERTY(QString platformLabel READ platformLabel NOTIFY stateChanged)
    Q_PROPERTY(QString omarchyVersion READ omarchyVersion NOTIFY stateChanged)
    Q_PROPERTY(QString doctorOutput READ doctorOutput NOTIFY stateChanged)
    Q_PROPERTY(QString updateState READ updateState NOTIFY stateChanged)
    Q_PROPERTY(QString latestOproVersion READ latestOproVersion NOTIFY stateChanged)
    Q_PROPERTY(QString updateReleaseUrl READ updateReleaseUrl NOTIFY stateChanged)
    Q_PROPERTY(QString updateSummary READ updateSummary NOTIFY stateChanged)
    Q_PROPERTY(QString updateLog READ updateLog NOTIFY stateChanged)
    Q_PROPERTY(bool updateAvailable READ updateAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool updateChecking READ updateChecking NOTIFY stateChanged)
    Q_PROPERTY(bool updateRunning READ updateRunning NOTIFY stateChanged)
    Q_PROPERTY(int systemUpdatesCount READ systemUpdatesCount NOTIFY stateChanged)
    Q_PROPERTY(QString systemPackageManager READ systemPackageManager NOTIFY stateChanged)
    Q_PROPERTY(QString systemUpdateSummary READ systemUpdateSummary NOTIFY stateChanged)
    Q_PROPERTY(int totalUpdatesCount READ totalUpdatesCount NOTIFY stateChanged)
    Q_PROPERTY(bool hasAnyUpdates READ hasAnyUpdates NOTIFY stateChanged)
    Q_PROPERTY(double updateProgress READ updateProgress NOTIFY stateChanged)
    Q_PROPERTY(QString updateStepLabel READ updateStepLabel NOTIFY stateChanged)
    Q_PROPERTY(int updateElapsedSeconds READ updateElapsedSeconds NOTIFY stateChanged)
    Q_PROPERTY(QVariantList updatePhases READ updatePhases NOTIFY stateChanged)
    Q_PROPERTY(QString updateButtonLabel READ updateButtonLabel NOTIFY stateChanged)
    Q_PROPERTY(QString updateDistroName READ updateDistroName NOTIFY stateChanged)
    Q_PROPERTY(bool updateAuthVisible READ updateAuthVisible NOTIFY stateChanged)
    Q_PROPERTY(QString updateAuthMessage READ updateAuthMessage NOTIFY stateChanged)
    Q_PROPERTY(bool updateAuthError READ updateAuthError NOTIFY stateChanged)
    Q_PROPERTY(bool updateRebootRequired READ updateRebootRequired NOTIFY stateChanged)
    Q_PROPERTY(QString backupScheduleFrequency READ backupScheduleFrequency NOTIFY stateChanged)
    Q_PROPERTY(int backupScheduleKeepCount READ backupScheduleKeepCount NOTIFY stateChanged)
    Q_PROPERTY(QString firewallState READ firewallState NOTIFY stateChanged)

    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY statusChanged)

public:
    struct Paths {
        QString configDir;
        QString hyprDir;
        QString stateDir;
        QString userThemesDir;
        QString stockThemesDir;
        QString presetCli;
        QStringList applicationsDirs = {};
        QString localesJsonPath = {};
        QString exportDir = {};
        QString systemdUserDir = {};
        QString ufwConfPath = QStringLiteral("/etc/ufw/ufw.conf");
        QString ufwBinary = {};
        QString backupBinary = {};
        QString userAutostartDir = {};
        QString systemAutostartDir = {};
        QString userMimeAppsPath = {};
        QString systemMimeAppsPath = {};
    };

    // Callback used by tests to capture commands instead of mutating the host.
    using CommandRunner = std::function<void(const QString &program, const QStringList &args,
                                             const QString &label, std::function<void(bool, const QString &)> done)>;

    explicit Backend(QObject *parent = nullptr);
    explicit Backend(Paths paths, CommandRunner runner = {}, QObject *parent = nullptr);
    ~Backend() override;

    QString activePreset() const { return m_activePreset; }
    QString activeTheme() const { return m_activeTheme; }
    QString activeThemeFamilyName() const { return m_activeThemeFamilyName; }
    QString activeThemeMode() const { return m_activeThemeMode; }
    QString activeWallpaper() const { return m_activeWallpaper; }
    QVariantList availableThemes() const { return m_availableThemes; }
    QVariantList themeFamilies() const { return m_themeFamilies; }
    QVariantList availableWallpapers() const { return m_availableWallpapers; }
    bool autoThemeEnabled() const { return m_autoThemeEnabled; }
    QString autoDayTheme() const { return m_autoDayTheme; }
    QString autoNightTheme() const { return m_autoNightTheme; }
    int autoDayHour() const { return m_autoDayHour; }
    int autoNightHour() const { return m_autoNightHour; }
    QString extractedAccent() const { return m_extractedAccent; }

    double dockMagnification() const { return m_dockMagnification; }
    int snapOuterGap() const { return m_snapOuterGap; }
    bool islandMedia() const { return m_islandMedia; }
    bool islandReminders() const { return m_islandReminders; }
    bool islandRecording() const { return m_islandRecording; }
    bool lockShowMedia() const { return m_lockShowMedia; }
    int powerConfirmSeconds() const { return m_powerConfirmSeconds; }
    bool desktopWidgetsEnabled() const { return m_desktopWidgetsEnabled; }
    QString desktopWidgetsPosition() const { return m_desktopWidgetsPosition; }

    QString animationPreset() const { return m_animationPreset; }
    bool blurEnabled() const { return m_blurEnabled; }
    int blurStrength() const { return m_blurStrength; }
    bool shadowEnabled() const { return m_shadowEnabled; }
    int cornerRadius() const { return m_cornerRadius; }
    int windowGaps() const { return m_windowGaps; }
    double activeOpacity() const { return m_activeOpacity; }
    double inactiveOpacity() const { return m_inactiveOpacity; }

    bool naturalScroll() const { return m_naturalScroll; }
    double scrollFactor() const { return m_scrollFactor; }

    QString barPosition() const { return m_barPosition; }
    QString barBackground() const { return m_barBackground; }
    QString activeBarId() const { return m_activeBarId; }

    QString dockPosition() const { return m_dockPosition; }
    QString dockVisibility() const { return m_dockVisibility; }
    QString dockBackground() const { return m_dockBackground; }
    QStringList dockPinned() const { return m_dockPinned; }
    QVariantList installedApps() const { return m_installedApps; }

    QString activeLanguage() const { return m_activeLanguage; }
    QVariantList availableLanguages() const { return m_availableLanguages; }
    QStringList keyboardLayouts() const { return m_keyboardLayouts; }
    QString keyboardSwitchOption() const { return m_keyboardSwitchOption; }
    QString lastExportPath() const { return m_lastExportPath; }

    QString windowCorners() const { return m_windowCorners; }
    QString windowTransparency() const { return m_windowTransparency; }
    QString workspaceLayout() const { return m_workspaceLayout; }
    bool animationsEnabled() const { return m_animationsEnabled; }
    int textSize() const { return m_textSize; }

    int volumePercent() const { return m_volumePercent; }
    bool audioMuted() const { return m_audioMuted; }
    int brightnessPercent() const { return m_brightnessPercent; }

    bool nightLightEnabled() const { return m_nightLightEnabled; }
    bool nightLightScheduled() const { return m_nightLightScheduled; }
    int nightLightStartHour() const { return m_nightLightStartHour; }
    int nightLightEndHour() const { return m_nightLightEndHour; }
    int nightLightTemperature() const { return m_nightLightTemperature; }
    bool stayAwakeEnabled() const { return m_stayAwakeEnabled; }
    QString powerProfile() const { return m_powerProfile; }
    int idleScreensaverSeconds() const { return m_idleScreensaverSeconds; }
    int idleLockSeconds() const { return m_idleLockSeconds; }

    QVariantList monitors() const { return m_monitors; }
    QString selectedMonitorName() const { return m_selectedMonitorName; }
    QVariantMap selectedMonitor() const;
    QString internalMonitorName() const { return m_internalMonitorName; }
    bool internalMonitorEnabled() const { return m_internalMonitorEnabled; }
    bool mirrorModeEnabled() const { return m_mirrorModeEnabled; }
    bool hasExternalMonitor() const { return m_hasExternalMonitor; }
    QVariantList displayProfiles() const { return m_displayProfiles; }
    int revertSecondsRemaining() const { return m_revertSecondsRemaining; }
    QString pendingRevertSummary() const { return m_pendingRevertSummary; }
    QString defaultBrowser() const { return m_defaultBrowser; }
    QString defaultTerminal() const { return m_defaultTerminal; }
    QString defaultEditor() const { return m_defaultEditor; }
    QVariantList startupApps() const { return m_startupApps; }
    QVariantList fileAssociations() const { return m_fileAssociations; }
    QString gesture3Up() const { return m_gesture3Up; }
    QString gesture3Down() const { return m_gesture3Down; }
    QString gesture4Up() const { return m_gesture4Up; }
    QVariantList customShortcuts() const { return m_customShortcuts; }
    QString oproVersion() const;
    bool hasOmarchy() const { return m_hasOmarchy; }
    QString platformLabel() const;
    QString omarchyVersion() const { return m_omarchyVersion; }
    QString doctorOutput() const { return m_doctorOutput; }
    QString updateState() const { return m_updateState; }
    QString latestOproVersion() const { return m_latestOproVersion; }
    QString updateReleaseUrl() const { return m_updateReleaseUrl; }
    QString updateSummary() const { return m_updateSummary; }
    QString updateLog() const { return m_updateLog; }
    bool updateAvailable() const { return m_updateState == QLatin1String("available"); }
    bool updateChecking() const { return m_updateState == QLatin1String("checking"); }
    bool updateRunning() const { return m_updateState == QLatin1String("updating"); }
    int systemUpdatesCount() const { return m_systemUpdatesCount; }
    QString systemPackageManager() const { return m_systemPackageManager; }
    QString systemUpdateSummary() const { return m_systemUpdateSummary; }
    int totalUpdatesCount() const { return m_systemUpdatesCount + (updateAvailable() ? 1 : 0); }
    bool hasAnyUpdates() const { return totalUpdatesCount() > 0; }
    double updateProgress() const { return m_updateProgress; }
    QString updateStepLabel() const { return m_updateStepLabel; }
    int updateElapsedSeconds() const { return m_updateElapsedSeconds; }
    QVariantList updatePhases() const { return m_updatePhases; }
    QString updateButtonLabel() const;
    QString updateDistroName() const;
    bool updateAuthVisible() const { return m_updateAuthVisible; }
    QString updateAuthMessage() const { return m_updateAuthMessage; }
    bool updateAuthError() const { return m_updateAuthError; }
    bool updateRebootRequired() const { return m_updateRebootRequired; }
    QString backupScheduleFrequency() const { return m_backupScheduleFrequency; }
    int backupScheduleKeepCount() const { return m_backupScheduleKeepCount; }
    QString firewallState() const { return m_firewallState; }

    bool busy() const { return m_busy; }
    QString statusMessage() const { return m_statusMessage; }
    QString errorMessage() const { return m_errorMessage; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void applyPreset(const QString &preset);
    Q_INVOKABLE void setTheme(const QString &slug);
    Q_INVOKABLE void setThemeVariant(const QString &familyId, const QString &targetMode);
    Q_INVOKABLE void createAndApplyCustomTheme(const QString &accentHex, const QString &mode, const QString &surface);
    Q_INVOKABLE QString extractAccentFromWallpaper(const QString &wallpaperPath = QString(), const QString &mode = QStringLiteral("dark"));
    Q_INVOKABLE void setAutoThemeSchedule(bool enabled, const QString &dayTheme, const QString &nightTheme, int dayHour, int nightHour);
    Q_INVOKABLE void setAutoThemeHours(bool enabled, int dayHour, int nightHour);
    Q_INVOKABLE void applyAutoThemeNow();
    Q_INVOKABLE void setWallpaper(const QString &path);
    Q_INVOKABLE void nextWallpaper();
    Q_INVOKABLE void importCustomWallpaper(const QString &sourcePath);
    Q_INVOKABLE void openVisualThemePicker();
    Q_INVOKABLE void openVisualWallpaperPicker();

    Q_INVOKABLE void setAnimationPreset(const QString &preset);
    Q_INVOKABLE void setBlur(bool enabled, int strength);
    Q_INVOKABLE void setShadowEnabled(bool enabled);
    Q_INVOKABLE void setCornerRadius(int px);
    Q_INVOKABLE void setWindowGaps(int px);
    Q_INVOKABLE void setOpacities(double active, double inactive);
    Q_INVOKABLE void setTouchpad(bool naturalScroll, double scrollFactor);
    Q_INVOKABLE void resetEffects();

    Q_INVOKABLE void setBarPosition(const QString &pos);
    Q_INVOKABLE void setBarBackground(const QString &bg);
    Q_INVOKABLE void setActiveBar(const QString &id);
    Q_INVOKABLE void setDockPosition(const QString &pos);
    Q_INVOKABLE void setDockVisibility(const QString &vis);
    Q_INVOKABLE void setDockBackground(const QString &bg);
    Q_INVOKABLE void pinDockApp(const QString &desktopId);
    Q_INVOKABLE void unpinDockApp(const QString &desktopId);
    Q_INVOKABLE void moveDockPin(const QString &desktopId, int delta);
    Q_INVOKABLE void setDockMagnification(double scale);
    Q_INVOKABLE void setSnapOuterGap(int px);
    Q_INVOKABLE void setIslandFlags(bool media, bool reminders, bool recording);
    Q_INVOKABLE void setLockShowMedia(bool show);
    Q_INVOKABLE void setPowerConfirmSeconds(int seconds);
    Q_INVOKABLE void setDesktopWidgetsEnabled(bool enabled);
    Q_INVOKABLE void setDesktopWidgetsPosition(const QString &pos);
    Q_INVOKABLE void setWindowCorners(const QString &mode);
    Q_INVOKABLE void setWindowTransparency(const QString &mode);
    Q_INVOKABLE void setWorkspaceLayout(const QString &layout);
    Q_INVOKABLE void toggleAnimations();
    Q_INVOKABLE void setTextSize(int size);

    Q_INVOKABLE void setVolume(int percent);
    Q_INVOKABLE void toggleMute();
    Q_INVOKABLE void setBrightness(int percent);

    Q_INVOKABLE void toggleNightLight();
    Q_INVOKABLE void setNightLightSchedule(bool scheduled, int startHour, int endHour, int temperature);
    Q_INVOKABLE void applyNightLightScheduleNow();
    Q_INVOKABLE void toggleStayAwake();
    Q_INVOKABLE void setPowerProfile(const QString &profile);
    Q_INVOKABLE void setIdleTimeouts(int screensaverSec, int lockSec);

    Q_INVOKABLE void setDefaultBrowser(const QString &name);
    Q_INVOKABLE void setDefaultTerminal(const QString &name);
    Q_INVOKABLE void setDefaultEditor(const QString &name);
    Q_INVOKABLE void setStartupAppEnabled(const QString &id, bool enabled);
    Q_INVOKABLE void addStartupAppFromInstalled(const QString &desktopId);
    Q_INVOKABLE void addCustomStartupApp(const QString &name, const QString &command, const QString &comment = QString());
    Q_INVOKABLE void removeStartupApp(const QString &id);
    Q_INVOKABLE void setFileAssociation(const QString &categoryId, const QString &desktopFile);
    Q_INVOKABLE void setGestureAction(const QString &slot, const QString &action);
    Q_INVOKABLE void addCustomShortcut(const QString &keys, const QString &label, const QString &command);
    Q_INVOKABLE void removeCustomShortcut(const QString &id);

    Q_INVOKABLE void setLanguage(const QString &code);
    Q_INVOKABLE void toggleKeyboardLayout(const QString &layout);
    Q_INVOKABLE void setKeyboardSwitchOption(const QString &opt);

    Q_INVOKABLE void exportProfile(const QString &destinationDir = QString());
    Q_INVOKABLE void importProfile(const QString &archivePath);

    Q_INVOKABLE void loadMonitorsFromJson(const QByteArray &json);
    Q_INVOKABLE void selectMonitor(const QString &name);
    Q_INVOKABLE QVariantList snapDraftLayout(const QVariantList &draftItems) const;
    Q_INVOKABLE void applyMonitorMode(const QString &name, const QString &mode);
    Q_INVOKABLE void applyMonitorScale(const QString &name, double scale);
    Q_INVOKABLE void applyMonitorRotation(const QString &name, int degrees);
    Q_INVOKABLE void applyMonitorLayout(const QVariantList &layoutItems);
    Q_INVOKABLE void alignDisplays(bool vertical);
    Q_INVOKABLE void setInternalMonitorEnabled(bool enabled);
    Q_INVOKABLE void setMirrorMode(bool enabled);
    Q_INVOKABLE void identifyDisplays();
    Q_INVOKABLE void keepDisplayChanges();
    Q_INVOKABLE void revertDisplayChanges();
    Q_INVOKABLE void saveDisplayProfile(const QString &profileName);
    Q_INVOKABLE void applyDisplayProfile(const QString &profileName);
    Q_INVOKABLE void deleteDisplayProfile(const QString &profileName);

    Q_INVOKABLE void openPanel(const QString &panelId);
    Q_INVOKABLE void runSystemUpdate();
    Q_INVOKABLE void runAllUpdates();
    Q_INVOKABLE void runUnifiedUpdate();
    Q_INVOKABLE void submitUpdatePassword(const QString &password);
    Q_INVOKABLE void cancelUpdateAuth();
    Q_INVOKABLE void cancelUnifiedUpdate();
    Q_INVOKABLE void rebootSystem();
    Q_INVOKABLE void runDoctor();
    Q_INVOKABLE void checkForOproUpdates(bool silent = false);
    Q_INVOKABLE void installOproUpdate();
    Q_INVOKABLE void openUpdateReleaseNotes();
    Q_INVOKABLE void restartApp();
    Q_INVOKABLE void setBackupSchedule(const QString &frequency, int keepCount = 10);
    Q_INVOKABLE void applyFirewallSafetyProfile(const QString &profile);
    Q_INVOKABLE void launchSuiteApp(const QString &appName, const QStringList &args = {});
    Q_INVOKABLE void resetToOmarchyDefaults();
    Q_INVOKABLE void clearFeedback();
    Q_INVOKABLE void reportError(const QString &message);

    static Paths defaultPaths();
    static QString displayNameForSlug(const QString &slug);
    static QString familyIdForSlug(const QString &slug);
    static QVariantMap parseUpdateCheckJson(const QString &jsonText);
    static QVariantMap parseUnifiedUpdatesJson(const QString &jsonText);
    static QVariantMap parseUpdateProgressJson(const QString &jsonText);
    static QString computeAccentFromImage(const QImage &image, bool lightMode = false);
    static bool isValidMonitorName(const QString &name);
    static bool isValidModeString(const QString &mode);
    static bool isValidScale(double scale);
    static bool isValidRotationDegrees(int degrees);
    static QVariantList parseMonitorsJson(const QByteArray &json);
    static QVariantList normalizeMonitorLayout(const QVariantList &items);
    static QVariantList arrangeSideBySide(const QVariantList &monitors, bool vertical = false);
    static bool isValidDesktopId(const QString &id);
    static QVariantMap parseDesktopEntry(const QString &content, const QString &fallbackId);
    static QMap<QString, QString> parseMimeAppsDefaults(const QString &content);
    static QString updateMimeAppsContent(const QString &existing, const QStringList &mimeTypes, const QString &desktopFile);

signals:
    void stateChanged();
    void busyChanged();
    void statusChanged();

private:
    void loadLocalState();
    void loadEffectsState();
    void loadAutoThemeState();
    void loadNightLightState();
    void loadFeaturesState();
    void loadGesturesState();
    bool saveGesturesAndReload(const QString &label);
    QString generateGesturesLua() const;
    void loadDisplayProfiles();
    bool saveDisplayProfilesFile(const QString &label);
    void updateMonitorDerivedFlags();
    void refreshMonitorsAsync();
    void beginRevertGuard(const QString &summary);
    void runCommandQueue(const QList<std::tuple<QString, QStringList, QString>> &queue,
                         std::function<void()> onAllDone = {});
    bool saveFeaturesState(const QString &label);
    bool saveEffectsAndReload(const QString &label);
    QString generateEffectsLua() const;
    void scanThemes();
    void scanWallpapers();
    void scanApplications();
    void scanStartupApps();
    void loadFileAssociations();
    void scanLanguages();
    void refreshPinnedFlags();
    void saveDockPins(const QString &label);
    bool updateShellJson(const std::function<void(QJsonObject &)> &mutator, QString *errorOut);
    void runCommand(const QString &program, const QStringList &args, const QString &label,
                    std::function<void(bool, const QString &)> after = {});
    void queryAsync(const QString &program, const QStringList &args,
                    std::function<void(bool, const QString &)> onDone);
    void setBusy(bool value);
    void setStatus(const QString &msg);
    void setError(const QString &err);

    Paths m_paths;
    CommandRunner m_runner;
    bool m_testMode = false;

    QString m_activePreset = "hybrid";
    QString m_activeTheme = "opro-glass-dark";
    QString m_activeThemeFamilyName = "Opro Glass";
    QString m_activeThemeMode = "dark";
    QString m_activeWallpaper;
    QVariantList m_availableThemes;
    QVariantList m_themeFamilies;
    QVariantList m_availableWallpapers;
    bool m_autoThemeEnabled = false;
    QString m_autoDayTheme = "opro-glass-light";
    QString m_autoNightTheme = "opro-glass-dark";
    int m_autoDayHour = 7;
    int m_autoNightHour = 19;
    QString m_extractedAccent = "#5e9eff";

    double m_dockMagnification = 1.36;
    int m_snapOuterGap = 14;
    bool m_islandMedia = true;
    bool m_islandReminders = true;
    bool m_islandRecording = true;
    bool m_lockShowMedia = true;
    int m_powerConfirmSeconds = 5;
    bool m_desktopWidgetsEnabled = false;
    QString m_desktopWidgetsPosition = "top-right";

    QString m_animationPreset = "fluid";
    bool m_blurEnabled = true;
    int m_blurStrength = 6;
    bool m_shadowEnabled = true;
    int m_cornerRadius = 12;
    int m_windowGaps = 6;
    double m_activeOpacity = 0.97;
    double m_inactiveOpacity = 0.92;

    bool m_naturalScroll = true;
    double m_scrollFactor = 0.4;

    QString m_barPosition = "top";
    QString m_barBackground = "glassy";
    QString m_activeBarId = "opro.bar";

    QString m_dockPosition = "bottom";
    QString m_dockVisibility = "first-app";
    QString m_dockBackground = "glassy";
    QStringList m_dockPinned;
    QVariantList m_installedApps;

    QString m_activeLanguage = "en";
    QVariantList m_availableLanguages;
    QStringList m_keyboardLayouts = {"us"};
    QString m_keyboardSwitchOption = "grp:alt_shift_toggle";
    QString m_gesture3Up = "overview";
    QString m_gesture3Down = "launcher";
    QString m_gesture4Up = "drawer";
    QVariantList m_customShortcuts;
    QString m_lastExportPath;

    QString m_windowCorners = "rounded";
    QString m_windowTransparency = "glassy";
    QString m_workspaceLayout = "dwindle";
    bool m_animationsEnabled = true;
    int m_textSize = 12;

    int m_volumePercent = 65;
    bool m_audioMuted = false;
    int m_brightnessPercent = 80;

    bool m_nightLightEnabled = false;
    bool m_nightLightScheduled = false;
    int m_nightLightStartHour = 20;
    int m_nightLightEndHour = 7;
    int m_nightLightTemperature = 4000;
    bool m_stayAwakeEnabled = false;
    QString m_powerProfile = "balanced";
    int m_idleScreensaverSeconds = 300;
    int m_idleLockSeconds = 600;

    QVariantList m_monitors;
    QString m_selectedMonitorName;
    QString m_internalMonitorName;
    bool m_internalMonitorEnabled = true;
    bool m_mirrorModeEnabled = false;
    bool m_hasExternalMonitor = false;
    QVariantList m_displayProfiles;
    QVariantList m_preChangeMonitors;
    int m_revertSecondsRemaining = 0;
    QString m_pendingRevertSummary;
    QTimer m_revertTimer;
    QString m_defaultBrowser = "chromium";
    QString m_defaultTerminal = "foot";
    QString m_defaultEditor = "plain";
    QVariantList m_startupApps;
    QVariantList m_fileAssociations;
    QString m_omarchyVersion = "4.6";
    bool m_hasOmarchy = false;
    QString m_distroPretty;
    QString m_doctorOutput;
    QString m_updateState = QStringLiteral("idle");
    QString m_latestOproVersion;
    QString m_updateReleaseUrl;
    QString m_updateSummary;
    QString m_updateLog;
    int m_systemUpdatesCount = 0;
    QString m_systemPackageManager;
    QString m_systemUpdateSummary;
    double m_updateProgress = 0.0;
    QString m_updateStepLabel;
    int m_updateElapsedSeconds = 0;
    QVariantList m_updatePhases;
    QString m_updateDistroName;
    QTimer m_updateProgressTimer;
    QTimer m_updateElapsedTimer;
    bool m_updatePollSawRunning = false;
    bool m_updateAuthVisible = false;
    QString m_updateAuthMessage;
    bool m_updateAuthError = false;
    bool m_updateRebootRequired = false;
    bool m_updateCancelled = false;
    QPointer<QProcess> m_updateProcess;
    void initUpdatePhases(bool includeSystem);
    void setActiveUpdatePhase(const QString &phaseId);
    void finishUpdatePhases(bool success);
    void pollUpdateProgress();
    void handleUpdateStreamLine(const QString &rawLine);
    QString m_backupScheduleFrequency = QStringLiteral("off");
    int m_backupScheduleKeepCount = 10;
    QString m_firewallState = QStringLiteral("missing");

    bool m_busy = false;
    QString m_statusMessage;
    QString m_errorMessage;
};
