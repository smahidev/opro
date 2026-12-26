#include "backend.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>

#include "theme.h"

namespace {

QString readTrimmed(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.readAll()).trimmed();
}

QString normalizeChoice(const QString &value, const QStringList &allowed, const QString &fallback) {
    const QString clean = value.trimmed().toLower();
    return allowed.contains(clean) ? clean : fallback;
}

bool writeJsonAtomic(const QString &path, const QJsonObject &obj, QString *errorOut) {
    const QFileInfo info(path);
    if (!QDir().mkpath(info.absolutePath())) {
        if (errorOut)
            *errorOut = QString("Could not create directory %1").arg(info.absolutePath());
        return false;
    }

    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        if (errorOut)
            *errorOut = file.errorString();
        return false;
    }

    const QByteArray data = QJsonDocument(obj).toJson(QJsonDocument::Indented);
    if (file.write(data) != data.size() || !file.commit()) {
        if (errorOut)
            *errorOut = file.errorString();
        return false;
    }
    return true;
}

int readShellFontSize(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return 12;
    const QString text = QString::fromUtf8(f.readAll());
    static const QRegularExpression re(R"(^\s*base-size\s*=\s*(\d+))", QRegularExpression::MultilineOption);
    const auto m = re.match(text);
    if (m.hasMatch())
        return qBound(9, m.captured(1).toInt(), 20);
    return 12;
}

} // namespace

Backend::Paths Backend::defaultPaths() {
    const QString home = QDir::homePath();
    const QString xdgConfig = qEnvironmentVariable("XDG_CONFIG_HOME", home + "/.config");
    const QString xdgState = qEnvironmentVariable("XDG_STATE_HOME", home + "/.local/state");
    const QString localBin = home + "/.local/bin/omarchy-pro-preset";
    return {
        xdgConfig + "/omarchy",
        xdgState + "/omarchy",
        xdgConfig + "/omarchy/themes",
        "/usr/share/omarchy/themes",
        QFileInfo::exists(localBin) ? localBin : QStringLiteral("omarchy-pro-preset"),
    };
}

QString Backend::displayNameForSlug(const QString &slug) {
    QStringList parts = slug.split('-', Qt::SkipEmptyParts);
    for (QString &p : parts) {
        if (!p.isEmpty())
            p[0] = p[0].toUpper();
    }
    return parts.join(' ');
}

Backend::Backend(QObject *parent)
    : Backend(defaultPaths(), {}, parent) {}

Backend::Backend(Paths paths, CommandRunner runner, QObject *parent)
    : QObject(parent)
    , m_paths(std::move(paths))
    , m_runner(std::move(runner))
    , m_testMode(static_cast<bool>(m_runner)) {
    refresh();
}

Backend::~Backend() = default;

void Backend::setBusy(bool value) {
    if (m_busy == value)
        return;
    m_busy = value;
    emit busyChanged();
}

void Backend::setStatus(const QString &msg) {
    m_statusMessage = msg;
    m_errorMessage.clear();
    emit statusChanged();
}

void Backend::setError(const QString &err) {
    m_errorMessage = err;
    emit statusChanged();
}

void Backend::clearFeedback() {
    if (m_statusMessage.isEmpty() && m_errorMessage.isEmpty())
        return;
    m_statusMessage.clear();
    m_errorMessage.clear();
    emit statusChanged();
}

void Backend::loadLocalState() {
    const QString preset = readTrimmed(m_paths.configDir + "/pro-preset").toLower();
    if (preset == "hybrid" || preset == "macos" || preset == "windows")
        m_activePreset = preset;

    const QString currentTheme = readTrimmed(m_paths.stateDir + "/current/theme.name");
    if (!currentTheme.isEmpty()) {
        m_activeTheme = currentTheme;
    } else {
        const QFileInfo linkInfo(m_paths.stateDir + "/current/theme");
        if (linkInfo.isSymLink())
            m_activeTheme = QFileInfo(linkInfo.symLinkTarget()).fileName();
    }

    const QString shellJsonPath = m_paths.configDir + "/shell.json";
    QFile f(shellJsonPath);
    if (f.open(QIODevice::ReadOnly)) {
        const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
        const QJsonObject bar = root.value("bar").toObject();
        const QJsonObject dock = root.value("dock").toObject();
        const QJsonObject idle = root.value("idle").toObject();

        m_activeBarId = bar.value("id").toString("omarchy.bar");
        m_barPosition = normalizeChoice(bar.value("position").toString("top"),
                                        {"top", "bottom", "left", "right"}, "top");
        m_barBackground = normalizeChoice(bar.value("background").toString("glassy"),
                                          {"opaque", "glassy", "none"}, "glassy");

        m_dockPosition = normalizeChoice(dock.value("position").toString("bottom"),
                                         {"top", "bottom", "left", "right"}, "bottom");
        m_dockVisibility = normalizeChoice(dock.value("visibility").toString("first-app"),
                                           {"always", "first-app", "hidden", "off"}, "first-app");
        m_dockBackground = normalizeChoice(dock.value("background").toString("glassy"),
                                           {"auto", "glassy", "none"}, "glassy");

        if (idle.contains("screensaver"))
            m_idleScreensaverSeconds = qMax(0, idle.value("screensaver").toInt(300));
        if (idle.contains("lock"))
            m_idleLockSeconds = qMax(0, idle.value("lock").toInt(600));
    }

    m_textSize = readShellFontSize(m_paths.configDir + "/shell.toml");
    m_animationsEnabled = !QFileInfo::exists(m_paths.stateDir + "/toggles/animations-off");
    m_nightLightEnabled = QFileInfo::exists(m_paths.stateDir + "/toggles/nightlight-on");
    m_stayAwakeEnabled = QFileInfo::exists(m_paths.stateDir + "/toggles/idle-off");
}

void Backend::scanThemes() {
    QVariantList themes;
    QStringList seen;
    const QStringList dirs = {m_paths.userThemesDir, m_paths.stockThemesDir};

    for (const QString &base : dirs) {
        QDir dir(base);
        if (!dir.exists())
            continue;
        for (const QFileInfo &entry : dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
            const QString slug = entry.fileName();
            if (seen.contains(slug))
                continue;
            const QString colorsPath = entry.filePath() + "/colors.toml";
            if (!QFileInfo::exists(colorsPath))
                continue;

            const Theme::Palette palette = Theme::readThemeColors(colorsPath);
            seen << slug;

            QVariantMap map;
            map["slug"] = slug;
            map["name"] = displayNameForSlug(slug);
            map["mode"] = palette.light ? QStringLiteral("light") : QStringLiteral("dark");
            map["accent"] = palette.colors.value("accent", QColor("#5e9eff")).name();
            map["background"] = palette.colors.value("background", QColor("#11131a")).name();
            map["foreground"] = palette.colors.value("foreground", QColor("#eef2f9")).name();
            map["isPro"] = slug.startsWith("pro-");
            themes << map;
        }
    }

    // Put Pro themes first so users immediately see the curated Dark/Light pairs.
    std::stable_sort(themes.begin(), themes.end(), [](const QVariant &a, const QVariant &b) {
        const bool aPro = a.toMap().value("isPro").toBool();
        const bool bPro = b.toMap().value("isPro").toBool();
        if (aPro != bPro)
            return aPro;
        return a.toMap().value("name").toString() < b.toMap().value("name").toString();
    });

    m_availableThemes = themes;
}

bool Backend::updateShellJson(const std::function<void(QJsonObject &)> &mutator, QString *errorOut) {
    const QString path = m_paths.configDir + "/shell.json";
    QJsonObject root;
    QFile existing(path);
    if (existing.open(QIODevice::ReadOnly)) {
        const auto doc = QJsonDocument::fromJson(existing.readAll());
        if (doc.isObject())
            root = doc.object();
    }
    if (!root.contains("version"))
        root["version"] = 1;
    mutator(root);
    return writeJsonAtomic(path, root, errorOut);
}

void Backend::queryAsync(const QString &program, const QStringList &args,
                         std::function<void(bool, const QString &)> onDone) {
    if (m_testMode)
        return;

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [proc, onDone = std::move(onDone)](int code, QProcess::ExitStatus status) {
                const bool ok = (status == QProcess::NormalExit && code == 0);
                const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
                proc->deleteLater();
                onDone(ok, out);
            });
    connect(proc, &QProcess::errorOccurred, this, [proc, onDone](QProcess::ProcessError) {
        if (proc->state() == QProcess::NotRunning) {
            proc->deleteLater();
        }
    });
    proc->start(program, args);
}

void Backend::runCommand(const QString &program, const QStringList &args, const QString &label,
                         std::function<void(bool, const QString &)> after) {
    setBusy(true);
    auto finish = [this, label, after = std::move(after)](bool ok, const QString &err) {
        setBusy(false);
        if (ok) {
            setStatus(tr("Updated %1").arg(label));
        } else {
            setError(err.isEmpty() ? tr("Failed to update %1").arg(label) : err);
        }
        if (after)
            after(ok, err);
        emit stateChanged();
    };

    if (m_runner) {
        m_runner(program, args, label, std::move(finish));
        return;
    }

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [proc, finish](int code, QProcess::ExitStatus status) {
                const bool ok = (status == QProcess::NormalExit && code == 0);
                const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
                proc->deleteLater();
                finish(ok, err);
            });
    connect(proc, &QProcess::errorOccurred, this, [proc, program, finish](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            proc->deleteLater();
            finish(false, tr("Command not found: %1").arg(program));
        }
    });
    proc->start(program, args);
}

void Backend::refresh() {
    loadLocalState();
    scanThemes();
    emit stateChanged();

    if (m_testMode)
        return;

    queryAsync("omarchy", {"version"}, [this](bool ok, const QString &out) {
        if (ok && !out.isEmpty()) {
            m_omarchyVersion = out;
            emit stateChanged();
        }
    });
    queryAsync("powerprofilesctl", {"get"}, [this](bool ok, const QString &out) {
        if (ok && !out.isEmpty()) {
            m_powerProfile = out;
            emit stateChanged();
        }
    });
    queryAsync("hyprctl", {"monitors", "-j"}, [this](bool ok, const QString &out) {
        if (!ok || out.isEmpty())
            return;
        const QJsonArray arr = QJsonDocument::fromJson(out.toUtf8()).array();
        QVariantList list;
        for (const QJsonValue &val : arr) {
            const QJsonObject m = val.toObject();
            QVariantMap item;
            item["name"] = m.value("name").toString();
            item["description"] = m.value("description").toString();
            item["resolution"] = QString("%1×%2 @ %3 Hz")
                                     .arg(m.value("width").toInt())
                                     .arg(m.value("height").toInt())
                                     .arg(qRound(m.value("refreshRate").toDouble()));
            item["scale"] = m.value("scale").toDouble(1.0);
            list << item;
        }
        m_monitors = list;
        emit stateChanged();
    });
}

void Backend::applyPreset(const QString &preset) {
    const QString clean = normalizeChoice(preset, {"hybrid", "macos", "windows"}, "");
    if (clean.isEmpty()) {
        setError(tr("Unknown preset: %1").arg(preset));
        return;
    }
    m_activePreset = clean;
    if (clean == "windows") {
        m_barPosition = "bottom";
        m_dockVisibility = "off";
    } else if (clean == "macos") {
        m_barPosition = "top";
        m_dockVisibility = "always";
    } else {
        m_barPosition = "top";
        m_dockVisibility = "first-app";
    }
    m_activeBarId = "pro.bar";
    emit stateChanged();

    runCommand(m_paths.presetCli, {"apply", clean}, tr("desktop layout"));
}

void Backend::setTheme(const QString &slug) {
    const QString clean = slug.trimmed();
    if (clean.isEmpty())
        return;
    m_activeTheme = clean;
    emit stateChanged();
    runCommand("omarchy", {"theme", "set", clean}, tr("theme"));
}

void Backend::setBarPosition(const QString &pos) {
    const QString clean = normalizeChoice(pos, {"top", "bottom", "left", "right"}, "");
    if (clean.isEmpty())
        return;
    m_barPosition = clean;
    emit stateChanged();
    runCommand("omarchy", {"bar", "position", clean}, tr("bar position"));
}

void Backend::setBarBackground(const QString &bg) {
    const QString clean = normalizeChoice(bg, {"opaque", "glassy", "none"}, "");
    if (clean.isEmpty())
        return;
    m_barBackground = clean;
    emit stateChanged();
    runCommand("omarchy", {"bar", "background", clean}, tr("bar style"));
}

void Backend::setActiveBar(const QString &id) {
    const QString clean = id.trimmed();
    if (clean != "pro.bar" && clean != "omarchy.bar")
        return;
    m_activeBarId = clean;
    emit stateChanged();
    if (clean == "omarchy.bar")
        runCommand("omarchy", {"bar", "reset"}, tr("status bar"));
    else
        runCommand("omarchy", {"bar", "use", clean}, tr("status bar"));
}

void Backend::setDockPosition(const QString &pos) {
    const QString clean = normalizeChoice(pos, {"top", "bottom", "left", "right"}, "");
    if (clean.isEmpty())
        return;
    m_dockPosition = clean;
    emit stateChanged();
    runCommand("omarchy", {"dock", "position", clean}, tr("dock position"));
}

void Backend::setDockVisibility(const QString &vis) {
    const QString clean = normalizeChoice(vis, {"always", "first-app", "hidden", "off"}, "");
    if (clean.isEmpty())
        return;
    m_dockVisibility = clean;
    emit stateChanged();
    runCommand("omarchy", {"dock", "visibility", clean}, tr("dock visibility"));
}

void Backend::setDockBackground(const QString &bg) {
    const QString clean = normalizeChoice(bg, {"auto", "glassy", "none"}, "");
    if (clean.isEmpty())
        return;
    m_dockBackground = clean;
    emit stateChanged();
    runCommand("omarchy", {"dock", "background", clean}, tr("dock background"));
}

void Backend::setWindowCorners(const QString &mode) {
    const QString clean = normalizeChoice(mode, {"theme", "sharp", "rounded"}, "");
    if (clean.isEmpty())
        return;
    m_windowCorners = clean;
    emit stateChanged();
    runCommand("omarchy", {"hyprland", "corners", clean}, tr("window corners"));
}

void Backend::setWindowTransparency(const QString &mode) {
    const QString clean = normalizeChoice(mode, {"opaque", "transparent", "glassy"}, "");
    if (clean.isEmpty())
        return;
    m_windowTransparency = clean;
    emit stateChanged();
    runCommand("omarchy", {"hyprland", "window", "transparency", clean}, tr("window transparency"));
}

void Backend::setWorkspaceLayout(const QString &layout) {
    const QString clean = normalizeChoice(layout, {"dwindle", "floating", "scrolling"}, "");
    if (clean.isEmpty())
        return;
    m_workspaceLayout = clean;
    emit stateChanged();
    runCommand("omarchy", {"hyprland", "workspace", "layout", "default", clean}, tr("workspace mode"));
}

void Backend::toggleAnimations() {
    m_animationsEnabled = !m_animationsEnabled;
    emit stateChanged();
    runCommand("omarchy", {"toggle", "animations", m_animationsEnabled ? "off" : "on"}, tr("animations"));
}

void Backend::setTextSize(int size) {
    const int clamped = qBound(9, size, 20);
    m_textSize = clamped;
    emit stateChanged();
    runCommand("omarchy", {"display", "text", "size", QString::number(clamped)}, tr("text size"));
}

void Backend::toggleNightLight() {
    m_nightLightEnabled = !m_nightLightEnabled;
    emit stateChanged();
    runCommand("omarchy", {"toggle", "nightlight"}, tr("night light"));
}

void Backend::toggleStayAwake() {
    m_stayAwakeEnabled = !m_stayAwakeEnabled;
    emit stateChanged();
    runCommand("omarchy", {"toggle", "idle", m_stayAwakeEnabled ? "stay-awake" : "allow-idle"},
               tr("keep awake"));
}

void Backend::setPowerProfile(const QString &profile) {
    const QString clean = normalizeChoice(profile, {"power-saver", "balanced", "performance"}, "");
    if (clean.isEmpty())
        return;
    m_powerProfile = clean;
    emit stateChanged();
    runCommand("omarchy", {"powerprofiles", "set", "autodetect", clean}, tr("power mode"));
}

void Backend::setIdleTimeouts(int screensaverSec, int lockSec) {
    const int ss = qMax(0, screensaverSec);
    const int lk = qMax(0, lockSec);
    QString err;
    const bool ok = updateShellJson([ss, lk](QJsonObject &root) {
        QJsonObject idle = root.value("idle").toObject();
        idle["screensaver"] = ss;
        idle["lock"] = lk;
        root["idle"] = idle;
    }, &err);

    if (!ok) {
        setError(tr("Failed to save idle timeouts: %1").arg(err));
        return;
    }

    m_idleScreensaverSeconds = ss;
    m_idleLockSeconds = lk;
    setStatus(tr("Saved idle timeouts"));
    emit stateChanged();
}

void Backend::openPanel(const QString &panelId) {
    const QString clean = panelId.trimmed();
    if (clean.isEmpty())
        return;
    runCommand("omarchy-shell", {"shell", "toggle", clean}, clean);
}

void Backend::runSystemUpdate() {
    runCommand("omarchy-launch-floating-terminal-with-presentation", {"omarchy", "update"},
               tr("system update"));
}

void Backend::resetToOmarchyDefaults() {
    m_activeBarId = "omarchy.bar";
    emit stateChanged();
    runCommand("omarchy", {"refresh", "shell"}, tr("default Omarchy shell"));
}
