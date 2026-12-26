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
#include <algorithm>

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

bool writeTextAtomic(const QString &path, const QByteArray &data, QString *errorOut) {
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

    if (file.write(data) != data.size() || !file.commit()) {
        if (errorOut)
            *errorOut = file.errorString();
        return false;
    }
    return true;
}

bool writeJsonAtomic(const QString &path, const QJsonObject &obj, QString *errorOut) {
    return writeTextAtomic(path, QJsonDocument(obj).toJson(QJsonDocument::Indented), errorOut);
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
        xdgConfig + "/hypr",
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
    loadEffectsState();
}

void Backend::loadEffectsState() {
    const QString path = m_paths.hyprDir + "/omarchy-pro-effects.json";
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return;

    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    m_animationPreset = normalizeChoice(obj.value("animationPreset").toString(m_animationPreset),
                                        {"snappy", "fluid", "relaxed", "off"}, "fluid");
    m_blurEnabled = obj.value("blurEnabled").toBool(m_blurEnabled);
    m_blurStrength = qBound(2, obj.value("blurStrength").toInt(m_blurStrength), 12);
    m_shadowEnabled = obj.value("shadowEnabled").toBool(m_shadowEnabled);
    m_cornerRadius = qBound(0, obj.value("cornerRadius").toInt(m_cornerRadius), 20);
    m_windowGaps = qBound(0, obj.value("windowGaps").toInt(m_windowGaps), 20);
    m_activeOpacity = qBound(0.75, obj.value("activeOpacity").toDouble(m_activeOpacity), 1.0);
    m_inactiveOpacity = qBound(0.70, obj.value("inactiveOpacity").toDouble(m_inactiveOpacity), 1.0);
    m_naturalScroll = obj.value("naturalScroll").toBool(m_naturalScroll);
    m_scrollFactor = qBound(0.2, obj.value("scrollFactor").toDouble(m_scrollFactor), 1.5);
    m_animationsEnabled = (m_animationPreset != "off");
}

QString Backend::generateEffectsLua() const {
    const int gapsOut = m_windowGaps + 4;
    const int blurPasses = m_blurStrength >= 8 ? 3 : 2;
    const bool animOn = (m_animationPreset != "off");

    QString speedGlobal = "5.0";
    QString speedWin = "3.2";
    QString speedOut = "1.8";
    QString speedWs = "3.0";
    if (m_animationPreset == "snappy") {
        speedGlobal = "3.4";
        speedWin = "2.1";
        speedOut = "1.2";
        speedWs = "2.0";
    } else if (m_animationPreset == "relaxed") {
        speedGlobal = "7.0";
        speedWin = "4.6";
        speedOut = "2.6";
        speedWs = "4.2";
    }

    QString lua;
    lua += "-- Generated by Pro Settings (Effects & Motion). Safe to delete to restore preset defaults.\n\n";
    lua += "hl.config({\n";
    lua += "  general = {\n";
    lua += QString("    gaps_in = %1,\n").arg(m_windowGaps);
    lua += QString("    gaps_out = %1,\n").arg(gapsOut);
    lua += "  },\n\n";
    lua += "  decoration = {\n";
    lua += QString("    rounding = %1,\n").arg(m_cornerRadius);
    lua += QString("    active_opacity = %1,\n").arg(QString::number(m_activeOpacity, 'f', 2));
    lua += QString("    inactive_opacity = %1,\n").arg(QString::number(m_inactiveOpacity, 'f', 2));
    lua += "    shadow = {\n";
    lua += QString("      enabled = %1,\n").arg(m_shadowEnabled ? "true" : "false");
    lua += "      range = 20,\n";
    lua += "      render_power = 3,\n";
    lua += "    },\n";
    lua += "    blur = {\n";
    lua += QString("      enabled = %1,\n").arg(m_blurEnabled ? "true" : "false");
    lua += QString("      size = %1,\n").arg(m_blurStrength);
    lua += QString("      passes = %1,\n").arg(blurPasses);
    lua += "      new_optimizations = true,\n";
    lua += "      xray = false,\n";
    lua += "      contrast = 1.0,\n";
    lua += "      brightness = 0.85,\n";
    lua += "      noise = 0.015,\n";
    lua += "      vibrancy = 0.35,\n";
    lua += "      vibrancy_darkness = 0.30,\n";
    lua += "      popups = true,\n";
    lua += "    },\n";
    lua += "  },\n\n";
    lua += "  animations = {\n";
    lua += QString("    enabled = %1,\n").arg(animOn ? "true" : "false");
    lua += "  },\n\n";
    lua += "  input = {\n";
    lua += "    touchpad = {\n";
    lua += QString("      natural_scroll = %1,\n").arg(m_naturalScroll ? "true" : "false");
    lua += QString("      scroll_factor = %1,\n").arg(QString::number(m_scrollFactor, 'f', 2));
    lua += "    },\n";
    lua += "  },\n";
    lua += "})\n";

    if (animOn) {
        lua += "\n";
        lua += "hl.curve(\"proSpring\", { type = \"bezier\", points = { { 0.16, 1 }, { 0.3, 1 } } })\n";
        lua += "hl.curve(\"proSmooth\", { type = \"bezier\", points = { { 0.22, 1 }, { 0.36, 1 } } })\n";
        lua += "hl.curve(\"proExit\", { type = \"bezier\", points = { { 0.4, 0 }, { 1, 1 } } })\n";
        lua += QString("hl.animation({ leaf = \"global\", enabled = true, speed = %1, bezier = \"proSmooth\" })\n").arg(speedGlobal);
        lua += QString("hl.animation({ leaf = \"windows\", enabled = true, speed = %1, bezier = \"proSpring\" })\n").arg(speedWin);
        lua += QString("hl.animation({ leaf = \"windowsIn\", enabled = true, speed = %1, bezier = \"proSpring\", style = \"popin 90%\" })\n").arg(speedWin);
        lua += QString("hl.animation({ leaf = \"windowsOut\", enabled = true, speed = %1, bezier = \"proExit\", style = \"popin 92%\" })\n").arg(speedOut);
        lua += QString("hl.animation({ leaf = \"windowsMove\", enabled = true, speed = %1, bezier = \"proSpring\" })\n").arg(speedWin);
        lua += QString("hl.animation({ leaf = \"workspaces\", enabled = true, speed = %1, bezier = \"proSmooth\", style = \"slide\" })\n").arg(speedWs);
    }

    return lua;
}

bool Backend::saveEffectsAndReload(const QString &label) {
    QJsonObject obj;
    obj["animationPreset"] = m_animationPreset;
    obj["blurEnabled"] = m_blurEnabled;
    obj["blurStrength"] = m_blurStrength;
    obj["shadowEnabled"] = m_shadowEnabled;
    obj["cornerRadius"] = m_cornerRadius;
    obj["windowGaps"] = m_windowGaps;
    obj["activeOpacity"] = m_activeOpacity;
    obj["inactiveOpacity"] = m_inactiveOpacity;
    obj["naturalScroll"] = m_naturalScroll;
    obj["scrollFactor"] = m_scrollFactor;

    QString err;
    if (!writeJsonAtomic(m_paths.hyprDir + "/omarchy-pro-effects.json", obj, &err)
        || !writeTextAtomic(m_paths.hyprDir + "/omarchy-pro-effects.lua", generateEffectsLua().toUtf8(), &err)) {
        setError(tr("Failed to save %1: %2").arg(label, err));
        return false;
    }

    emit stateChanged();
    runCommand("hyprctl", {"reload"}, label);
    return true;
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

    std::stable_sort(themes.begin(), themes.end(), [](const QVariant &a, const QVariant &b) {
        const bool aPro = a.toMap().value("isPro").toBool();
        const bool bPro = b.toMap().value("isPro").toBool();
        if (aPro != bPro)
            return aPro;
        return a.toMap().value("name").toString() < b.toMap().value("name").toString();
    });

    m_availableThemes = themes;
}

void Backend::scanWallpapers() {
    QVariantList list;
    const QString slug = m_activeTheme.trimmed().toLower().replace(' ', '-');
    const QStringList candidates = {
        m_paths.userThemesDir + "/" + slug + "/backgrounds",
        m_paths.userThemesDir + "/" + m_activeTheme + "/backgrounds",
        m_paths.stockThemesDir + "/" + slug + "/backgrounds",
        m_paths.stateDir + "/current/theme/backgrounds",
    };

    QString chosenDir;
    for (const QString &dirPath : candidates) {
        if (QDir(dirPath).exists()) {
            chosenDir = dirPath;
            break;
        }
    }

    if (!chosenDir.isEmpty()) {
        QDir dir(chosenDir);
        const QStringList filters = {"*.jpg", "*.jpeg", "*.png", "*.webp"};
        for (const QFileInfo &info : dir.entryInfoList(filters, QDir::Files, QDir::Name)) {
            if (info.fileName() == "omarchy.webp")
                continue;
            QVariantMap item;
            item["path"] = info.absoluteFilePath();
            QString clean = info.completeBaseName();
            clean.remove(QRegularExpression(R"(^\d+-)"));
            clean.replace('-', ' ');
            item["name"] = displayNameForSlug(clean.replace(' ', '-'));
            list << item;
        }
    }

    m_availableWallpapers = list;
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
    connect(proc, &QProcess::errorOccurred, this, [proc](QProcess::ProcessError) {
        if (proc->state() == QProcess::NotRunning)
            proc->deleteLater();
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
    scanWallpapers();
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
    queryAsync("wpctl", {"get-volume", "@DEFAULT_AUDIO_SINK@"}, [this](bool ok, const QString &out) {
        if (!ok || out.isEmpty())
            return;
        m_audioMuted = out.contains("MUTED", Qt::CaseInsensitive);
        static const QRegularExpression re(R"(([0-9]*\.?[0-9]+))");
        const auto m = re.match(out);
        if (m.hasMatch())
            m_volumePercent = qBound(0, qRound(m.captured(1).toDouble() * 100.0), 100);
        emit stateChanged();
    });
    queryAsync("omarchy", {"brightness", "display"}, [this](bool ok, const QString &out) {
        if (!ok || out.isEmpty())
            return;
        static const QRegularExpression re(R"((\d{1,3}))");
        const auto m = re.match(out);
        if (m.hasMatch()) {
            m_brightnessPercent = qBound(5, m.captured(1).toInt(), 100);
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
    scanWallpapers();
    emit stateChanged();
    runCommand("omarchy", {"theme", "set", clean}, tr("theme"));
}

void Backend::setWallpaper(const QString &path) {
    if (path.trimmed().isEmpty())
        return;
    runCommand("omarchy", {"theme", "bg", "set", path}, tr("wallpaper"));
}

void Backend::nextWallpaper() {
    runCommand("omarchy", {"theme", "bg", "next"}, tr("wallpaper"));
}

void Backend::setAnimationPreset(const QString &preset) {
    const QString clean = normalizeChoice(preset, {"snappy", "fluid", "relaxed", "off"}, "");
    if (clean.isEmpty())
        return;
    m_animationPreset = clean;
    m_animationsEnabled = (clean != "off");
    saveEffectsAndReload(tr("animation style"));
}

void Backend::setBlur(bool enabled, int strength) {
    m_blurEnabled = enabled;
    m_blurStrength = qBound(2, strength, 12);
    saveEffectsAndReload(tr("glass blur"));
}

void Backend::setShadowEnabled(bool enabled) {
    m_shadowEnabled = enabled;
    saveEffectsAndReload(tr("drop shadows"));
}

void Backend::setCornerRadius(int px) {
    m_cornerRadius = qBound(0, px, 20);
    saveEffectsAndReload(tr("corner radius"));
}

void Backend::setWindowGaps(int px) {
    m_windowGaps = qBound(0, px, 20);
    saveEffectsAndReload(tr("window gaps"));
}

void Backend::setOpacities(double active, double inactive) {
    m_activeOpacity = qBound(0.75, active, 1.0);
    m_inactiveOpacity = qBound(0.70, inactive, 1.0);
    saveEffectsAndReload(tr("window opacity"));
}

void Backend::setTouchpad(bool naturalScroll, double scrollFactor) {
    m_naturalScroll = naturalScroll;
    m_scrollFactor = qBound(0.2, scrollFactor, 1.5);
    saveEffectsAndReload(tr("touchpad settings"));
}

void Backend::resetEffects() {
    m_animationPreset = "fluid";
    m_animationsEnabled = true;
    m_blurEnabled = true;
    m_blurStrength = 6;
    m_shadowEnabled = true;
    m_cornerRadius = 12;
    m_windowGaps = 6;
    m_activeOpacity = 0.97;
    m_inactiveOpacity = 0.92;
    m_naturalScroll = true;
    m_scrollFactor = 0.4;
    QFile::remove(m_paths.hyprDir + "/omarchy-pro-effects.json");
    QFile::remove(m_paths.hyprDir + "/omarchy-pro-effects.lua");
    emit stateChanged();
    runCommand("hyprctl", {"reload"}, tr("default effects"));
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
    m_animationPreset = m_animationsEnabled ? "fluid" : "off";
    saveEffectsAndReload(tr("animations"));
}

void Backend::setTextSize(int size) {
    const int clamped = qBound(9, size, 20);
    m_textSize = clamped;
    emit stateChanged();
    runCommand("omarchy", {"display", "text", "size", QString::number(clamped)}, tr("text size"));
}

void Backend::setVolume(int percent) {
    const int clamped = qBound(0, percent, 100);
    m_volumePercent = clamped;
    m_audioMuted = false;
    emit stateChanged();
    runCommand("wpctl", {"set-volume", "@DEFAULT_AUDIO_SINK@", QString("%1%").arg(clamped)}, tr("volume"));
}

void Backend::toggleMute() {
    m_audioMuted = !m_audioMuted;
    emit stateChanged();
    runCommand("wpctl", {"set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"}, tr("audio mute"));
}

void Backend::setBrightness(int percent) {
    const int clamped = qBound(5, percent, 100);
    m_brightnessPercent = clamped;
    emit stateChanged();
    runCommand("omarchy", {"brightness", "display", "--no-osd", QString("%1%").arg(clamped)}, tr("brightness"));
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

void Backend::setDefaultBrowser(const QString &name) {
    const QString clean = name.trimmed().toLower();
    if (clean.isEmpty())
        return;
    m_defaultBrowser = clean;
    emit stateChanged();
    runCommand("omarchy", {"default", "browser", clean}, tr("default browser"));
}

void Backend::setDefaultTerminal(const QString &name) {
    const QString clean = name.trimmed().toLower();
    if (clean.isEmpty())
        return;
    m_defaultTerminal = clean;
    emit stateChanged();
    runCommand("omarchy", {"default", "terminal", clean}, tr("default terminal"));
}

void Backend::setDefaultEditor(const QString &name) {
    const QString clean = name.trimmed().toLower();
    if (clean.isEmpty())
        return;
    m_defaultEditor = clean;
    emit stateChanged();
    runCommand("omarchy", {"default", "editor", clean}, tr("default editor"));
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

void Backend::runDoctor() {
    m_doctorOutput = tr("Running health check…");
    emit stateChanged();

    if (m_testMode) {
        m_doctorOutput = QStringLiteral("ok: all checks passed");
        emit stateChanged();
        return;
    }

    const QString localBin = QDir::homePath() + "/.local/bin/omarchy-pro";
    const QString cmd = QFileInfo::exists(localBin) ? localBin : QStringLiteral("omarchy-pro");
    queryAsync(cmd, {"doctor"}, [this](bool, const QString &out) {
        m_doctorOutput = out.isEmpty() ? tr("Health check finished with no output.") : out;
        emit stateChanged();
    });
}

void Backend::resetToOmarchyDefaults() {
    m_activeBarId = "omarchy.bar";
    emit stateChanged();
    runCommand("omarchy", {"refresh", "shell"}, tr("default Omarchy shell"));
}
