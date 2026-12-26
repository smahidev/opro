#pragma once

#include <QObject>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <functional>

// Owns Pro Settings state and delegates every desktop mutation asynchronously
// to Omarchy CLI tools and atomic shell.json writes (never waitForFinished).
class Backend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString activePreset READ activePreset NOTIFY stateChanged)
    Q_PROPERTY(QString activeTheme READ activeTheme NOTIFY stateChanged)
    Q_PROPERTY(QVariantList availableThemes READ availableThemes NOTIFY stateChanged)

    Q_PROPERTY(QString barPosition READ barPosition NOTIFY stateChanged)
    Q_PROPERTY(QString barBackground READ barBackground NOTIFY stateChanged)
    Q_PROPERTY(QString activeBarId READ activeBarId NOTIFY stateChanged)

    Q_PROPERTY(QString dockPosition READ dockPosition NOTIFY stateChanged)
    Q_PROPERTY(QString dockVisibility READ dockVisibility NOTIFY stateChanged)
    Q_PROPERTY(QString dockBackground READ dockBackground NOTIFY stateChanged)

    Q_PROPERTY(QString windowCorners READ windowCorners NOTIFY stateChanged)
    Q_PROPERTY(QString windowTransparency READ windowTransparency NOTIFY stateChanged)
    Q_PROPERTY(QString workspaceLayout READ workspaceLayout NOTIFY stateChanged)
    Q_PROPERTY(bool animationsEnabled READ animationsEnabled NOTIFY stateChanged)
    Q_PROPERTY(int textSize READ textSize NOTIFY stateChanged)

    Q_PROPERTY(bool nightLightEnabled READ nightLightEnabled NOTIFY stateChanged)
    Q_PROPERTY(bool stayAwakeEnabled READ stayAwakeEnabled NOTIFY stateChanged)
    Q_PROPERTY(QString powerProfile READ powerProfile NOTIFY stateChanged)
    Q_PROPERTY(int idleScreensaverSeconds READ idleScreensaverSeconds NOTIFY stateChanged)
    Q_PROPERTY(int idleLockSeconds READ idleLockSeconds NOTIFY stateChanged)

    Q_PROPERTY(QVariantList monitors READ monitors NOTIFY stateChanged)
    Q_PROPERTY(QString defaultBrowser READ defaultBrowser NOTIFY stateChanged)
    Q_PROPERTY(QString defaultTerminal READ defaultTerminal NOTIFY stateChanged)
    Q_PROPERTY(QString defaultEditor READ defaultEditor NOTIFY stateChanged)
    Q_PROPERTY(QString omarchyVersion READ omarchyVersion NOTIFY stateChanged)

    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY statusChanged)

public:
    struct Paths {
        QString configDir;
        QString stateDir;
        QString userThemesDir;
        QString stockThemesDir;
        QString presetCli;
    };

    // Callback used by tests to capture commands instead of mutating the host.
    using CommandRunner = std::function<void(const QString &program, const QStringList &args,
                                             const QString &label, std::function<void(bool, const QString &)> done)>;

    explicit Backend(QObject *parent = nullptr);
    explicit Backend(Paths paths, CommandRunner runner = {}, QObject *parent = nullptr);
    ~Backend() override;

    QString activePreset() const { return m_activePreset; }
    QString activeTheme() const { return m_activeTheme; }
    QVariantList availableThemes() const { return m_availableThemes; }

    QString barPosition() const { return m_barPosition; }
    QString barBackground() const { return m_barBackground; }
    QString activeBarId() const { return m_activeBarId; }

    QString dockPosition() const { return m_dockPosition; }
    QString dockVisibility() const { return m_dockVisibility; }
    QString dockBackground() const { return m_dockBackground; }

    QString windowCorners() const { return m_windowCorners; }
    QString windowTransparency() const { return m_windowTransparency; }
    QString workspaceLayout() const { return m_workspaceLayout; }
    bool animationsEnabled() const { return m_animationsEnabled; }
    int textSize() const { return m_textSize; }

    bool nightLightEnabled() const { return m_nightLightEnabled; }
    bool stayAwakeEnabled() const { return m_stayAwakeEnabled; }
    QString powerProfile() const { return m_powerProfile; }
    int idleScreensaverSeconds() const { return m_idleScreensaverSeconds; }
    int idleLockSeconds() const { return m_idleLockSeconds; }

    QVariantList monitors() const { return m_monitors; }
    QString defaultBrowser() const { return m_defaultBrowser; }
    QString defaultTerminal() const { return m_defaultTerminal; }
    QString defaultEditor() const { return m_defaultEditor; }
    QString omarchyVersion() const { return m_omarchyVersion; }

    bool busy() const { return m_busy; }
    QString statusMessage() const { return m_statusMessage; }
    QString errorMessage() const { return m_errorMessage; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void applyPreset(const QString &preset);
    Q_INVOKABLE void setTheme(const QString &slug);
    Q_INVOKABLE void setBarPosition(const QString &pos);
    Q_INVOKABLE void setBarBackground(const QString &bg);
    Q_INVOKABLE void setActiveBar(const QString &id);
    Q_INVOKABLE void setDockPosition(const QString &pos);
    Q_INVOKABLE void setDockVisibility(const QString &vis);
    Q_INVOKABLE void setDockBackground(const QString &bg);
    Q_INVOKABLE void setWindowCorners(const QString &mode);
    Q_INVOKABLE void setWindowTransparency(const QString &mode);
    Q_INVOKABLE void setWorkspaceLayout(const QString &layout);
    Q_INVOKABLE void toggleAnimations();
    Q_INVOKABLE void setTextSize(int size);
    Q_INVOKABLE void toggleNightLight();
    Q_INVOKABLE void toggleStayAwake();
    Q_INVOKABLE void setPowerProfile(const QString &profile);
    Q_INVOKABLE void setIdleTimeouts(int screensaverSec, int lockSec);
    Q_INVOKABLE void openPanel(const QString &panelId);
    Q_INVOKABLE void runSystemUpdate();
    Q_INVOKABLE void resetToOmarchyDefaults();
    Q_INVOKABLE void clearFeedback();

    static Paths defaultPaths();
    static QString displayNameForSlug(const QString &slug);

signals:
    void stateChanged();
    void busyChanged();
    void statusChanged();

private:
    void loadLocalState();
    void scanThemes();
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
    QString m_activeTheme = "pro-glass-dark";
    QVariantList m_availableThemes;

    QString m_barPosition = "top";
    QString m_barBackground = "glassy";
    QString m_activeBarId = "pro.bar";

    QString m_dockPosition = "bottom";
    QString m_dockVisibility = "first-app";
    QString m_dockBackground = "glassy";

    QString m_windowCorners = "rounded";
    QString m_windowTransparency = "glassy";
    QString m_workspaceLayout = "dwindle";
    bool m_animationsEnabled = true;
    int m_textSize = 12;

    bool m_nightLightEnabled = false;
    bool m_stayAwakeEnabled = false;
    QString m_powerProfile = "balanced";
    int m_idleScreensaverSeconds = 300;
    int m_idleLockSeconds = 600;

    QVariantList m_monitors;
    QString m_defaultBrowser = "omarchy-browser";
    QString m_defaultTerminal = "foot";
    QString m_defaultEditor = "plain";
    QString m_omarchyVersion = "4.6";

    bool m_busy = false;
    QString m_statusMessage;
    QString m_errorMessage;
};
