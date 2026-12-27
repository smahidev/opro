#include "backend.h"

#include <QColor>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryDir>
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

QColor blendColor(const QColor &fg, const QColor &bg, double fgWeight) {
    const double w = qBound(0.0, fgWeight, 1.0);
    return QColor::fromRgbF(
        fg.redF() * w + bg.redF() * (1.0 - w),
        fg.greenF() * w + bg.greenF() * (1.0 - w),
        fg.blueF() * w + bg.blueF() * (1.0 - w)
    );
}

QString toRgbaHex(const QColor &c, const QString &alphaHex) {
    return QString("rgba(%1%2%3%4)")
        .arg(c.red(), 2, 16, QChar('0'))
        .arg(c.green(), 2, 16, QChar('0'))
        .arg(c.blue(), 2, 16, QChar('0'))
        .arg(alphaHex);
}

bool copyDirectoryImages(const QString &srcDir, const QString &dstDir) {
    QDir src(srcDir);
    if (!src.exists())
        return false;
    const QStringList filters = {"*.jpg", "*.jpeg", "*.png", "*.webp"};
    const QFileInfoList files = src.entryInfoList(filters, QDir::Files, QDir::Name);
    if (files.isEmpty())
        return false;
    if (!QDir().mkpath(dstDir))
        return false;
    bool copiedAny = false;
    for (const QFileInfo &info : files) {
        const QString target = dstDir + "/" + info.fileName();
        QFile::remove(target);
        if (QFile::copy(info.absoluteFilePath(), target))
            copiedAny = true;
    }
    return copiedAny;
}

bool copyFileAtomic(const QString &srcPath, const QString &dstPath, QString *errorOut) {
    QFile in(srcPath);
    if (!in.open(QIODevice::ReadOnly)) {
        if (errorOut)
            *errorOut = in.errorString();
        return false;
    }
    return writeTextAtomic(dstPath, in.readAll(), errorOut);
}

void copyTreeRecursive(const QString &srcDir, const QString &dstDir) {
    QDir src(srcDir);
    if (!src.exists())
        return;
    QDir().mkpath(dstDir);
    for (const QFileInfo &info : src.entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks)) {
        const QString dstPath = dstDir + "/" + info.fileName();
        if (info.isDir()) {
            copyTreeRecursive(info.absoluteFilePath(), dstPath);
        } else {
            QString err;
            copyFileAtomic(info.absoluteFilePath(), dstPath, &err);
        }
    }
}

bool isSafeArchiveEntry(const QString &rawEntry) {
    QString e = rawEntry.trimmed();
    if (e.isEmpty() || e == "." || e == "./")
        return true;
    if (e.startsWith('/') || e.contains('\\'))
        return false;
    while (e.startsWith("./"))
        e = e.mid(2);
    if (e.isEmpty())
        return true;
    const QStringList parts = e.split('/', Qt::SkipEmptyParts);
    if (parts.isEmpty() || parts.contains("..") || parts.contains("."))
        return false;
    const QString top = parts.first();
    return top == "manifest.json" || top == "config" || top == "hypr";
}

} // namespace

Backend::Paths Backend::defaultPaths() {
    const QString home = QDir::homePath();
    const QString xdgConfig = qEnvironmentVariable("XDG_CONFIG_HOME", home + "/.config");
    const QString xdgData = qEnvironmentVariable("XDG_DATA_HOME", home + "/.local/share");
    const QString xdgState = qEnvironmentVariable("XDG_STATE_HOME", home + "/.local/state");
    const QString localBin = home + "/.local/bin/omarchy-pro-preset";
    return {
        xdgConfig + "/omarchy",
        xdgConfig + "/hypr",
        xdgState + "/omarchy",
        xdgConfig + "/omarchy/themes",
        "/usr/share/omarchy/themes",
        QFileInfo::exists(localBin) ? localBin : QStringLiteral("omarchy-pro-preset"),
        {xdgData + "/applications", QStringLiteral("/usr/share/applications")},
        QStringLiteral("/usr/share/omarchy/default/i18n/locales.json"),
        home,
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

        m_dockPinned.clear();
        const QJsonArray pinnedArr = dock.value("pinned").toArray();
        for (const QJsonValue &v : pinnedArr) {
            const QString id = v.toString().trimmed();
            if (!id.isEmpty() && !m_dockPinned.contains(id))
                m_dockPinned << id;
        }

        if (idle.contains("screensaver"))
            m_idleScreensaverSeconds = qMax(0, idle.value("screensaver").toInt(300));
        if (idle.contains("lock"))
            m_idleLockSeconds = qMax(0, idle.value("lock").toInt(600));
    }

    const QString lang = readTrimmed(m_paths.configDir + "/language");
    if (!lang.isEmpty())
        m_activeLanguage = lang;

    m_textSize = readShellFontSize(m_paths.configDir + "/shell.toml");
    m_animationsEnabled = !QFileInfo::exists(m_paths.stateDir + "/toggles/animations-off");
    m_nightLightEnabled = QFileInfo::exists(m_paths.stateDir + "/toggles/nightlight-on");
    m_stayAwakeEnabled = QFileInfo::exists(m_paths.stateDir + "/toggles/idle-off");
    loadEffectsState();
    loadAutoThemeState();
    loadFeaturesState();
}

void Backend::loadFeaturesState() {
    m_dockMagnification = 1.36;
    m_snapOuterGap = 14;
    m_islandMedia = true;
    m_islandReminders = true;
    m_islandRecording = true;
    m_lockShowMedia = true;
    m_powerConfirmSeconds = 5;

    QFile f(m_paths.configDir + "/pro-features.json");
    if (!f.open(QIODevice::ReadOnly))
        return;

    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    if (obj.contains("dockMagnification"))
        m_dockMagnification = qBound(1.0, obj.value("dockMagnification").toDouble(1.36), 1.5);
    if (obj.contains("snapOuterGap"))
        m_snapOuterGap = qBound(4, obj.value("snapOuterGap").toInt(14), 36);
    if (obj.contains("islandMedia"))
        m_islandMedia = obj.value("islandMedia").toBool(true);
    if (obj.contains("islandReminders"))
        m_islandReminders = obj.value("islandReminders").toBool(true);
    if (obj.contains("islandRecording"))
        m_islandRecording = obj.value("islandRecording").toBool(true);
    if (obj.contains("lockShowMedia"))
        m_lockShowMedia = obj.value("lockShowMedia").toBool(true);
    if (obj.contains("powerConfirmSeconds"))
        m_powerConfirmSeconds = qBound(0, obj.value("powerConfirmSeconds").toInt(5), 15);
}

bool Backend::saveFeaturesState(const QString &label) {
    QJsonObject obj;
    obj["dockMagnification"] = QString::number(m_dockMagnification, 'f', 2).toDouble();
    obj["snapOuterGap"] = m_snapOuterGap;
    obj["islandMedia"] = m_islandMedia;
    obj["islandReminders"] = m_islandReminders;
    obj["islandRecording"] = m_islandRecording;
    obj["lockShowMedia"] = m_lockShowMedia;
    obj["powerConfirmSeconds"] = m_powerConfirmSeconds;

    QString err;
    if (!writeJsonAtomic(m_paths.configDir + "/pro-features.json", obj, &err)) {
        setError(err);
        return false;
    }
    emit stateChanged();
    setStatus(tr("Updated %1").arg(label));
    return true;
}

void Backend::setDockMagnification(double scale) {
    const double bounded = qBound(1.0, scale, 1.5);
    m_dockMagnification = QString::number(bounded, 'f', 2).toDouble();
    saveFeaturesState(tr("dock magnification"));
}

void Backend::setSnapOuterGap(int px) {
    m_snapOuterGap = qBound(4, px, 36);
    saveFeaturesState(tr("snap outer gap"));
}

void Backend::setIslandFlags(bool media, bool reminders, bool recording) {
    m_islandMedia = media;
    m_islandReminders = reminders;
    m_islandRecording = recording;
    saveFeaturesState(tr("Dynamic Island options"));
}

void Backend::setLockShowMedia(bool show) {
    m_lockShowMedia = show;
    saveFeaturesState(tr("lock screen media toggle"));
}

void Backend::setPowerConfirmSeconds(int seconds) {
    m_powerConfirmSeconds = qBound(0, seconds, 15);
    saveFeaturesState(tr("Power HUD confirmation"));
}

void Backend::loadAutoThemeState() {
    m_autoThemeEnabled = false;
    m_autoDayTheme = QStringLiteral("pro-glass-light");
    m_autoNightTheme = QStringLiteral("pro-glass-dark");
    m_autoDayHour = 7;
    m_autoNightHour = 19;

    QFile f(m_paths.configDir + "/pro-auto-theme.json");
    if (!f.open(QIODevice::ReadOnly))
        return;

    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    m_autoThemeEnabled = obj.value("enabled").toBool(false);
    const QString dayT = obj.value("dayTheme").toString().trimmed();
    if (!dayT.isEmpty())
        m_autoDayTheme = dayT;
    const QString nightT = obj.value("nightTheme").toString().trimmed();
    if (!nightT.isEmpty())
        m_autoNightTheme = nightT;
    m_autoDayHour = qBound(0, obj.value("dayStartHour").toInt(7), 23);
    m_autoNightHour = qBound(0, obj.value("nightStartHour").toInt(19), 23);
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

    if (obj.contains("keyboardLayouts") && obj.value("keyboardLayouts").isArray()) {
        QStringList layouts;
        static const QRegularExpression layoutRe(R"(^[a-z]{2,4}$)");
        for (const QJsonValue &v : obj.value("keyboardLayouts").toArray()) {
            const QString code = v.toString().trimmed().toLower();
            if (layoutRe.match(code).hasMatch() && !layouts.contains(code))
                layouts << code;
        }
        if (!layouts.isEmpty())
            m_keyboardLayouts = layouts;
    }

    if (obj.contains("keyboardSwitchOption")) {
        const QString opt = obj.value("keyboardSwitchOption").toString().trimmed();
        const QStringList allowed = {"", "grp:alt_shift_toggle", "grp:alts_toggle", "grp:caps_toggle", "grp:win_space_toggle"};
        if (allowed.contains(opt))
            m_keyboardSwitchOption = opt;
    }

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
    if (!m_keyboardLayouts.isEmpty()) {
        const QString joined = m_keyboardLayouts.join(',');
        static const QRegularExpression safeJoined(R"(^[a-z0-9_,-]+$)");
        if (safeJoined.match(joined).hasMatch()) {
            lua += QString("    kb_layout = \"%1\",\n").arg(joined);
            if (m_keyboardLayouts.size() > 1 && !m_keyboardSwitchOption.isEmpty()) {
                lua += QString("    kb_options = \"omarchy:shift_caps_compose,%1\",\n").arg(m_keyboardSwitchOption);
            }
        }
    }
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
    QJsonArray layoutsArr;
    for (const QString &l : m_keyboardLayouts)
        layoutsArr.append(l);
    obj["keyboardLayouts"] = layoutsArr;
    obj["keyboardSwitchOption"] = m_keyboardSwitchOption;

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

void Backend::scanApplications() {
    QMap<QString, QVariantMap> byId;
    // Iterate in reverse so earlier entries (user applications dir) win on ID collisions.
    for (int i = m_paths.applicationsDirs.size() - 1; i >= 0; --i) {
        QDir dir(m_paths.applicationsDirs.at(i));
        if (!dir.exists())
            continue;
        for (const QFileInfo &info : dir.entryInfoList({"*.desktop"}, QDir::Files, QDir::Name)) {
            QFile f(info.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly))
                continue;
            const QString id = info.completeBaseName();
            if (id.isEmpty())
                continue;

            bool inDesktopEntry = false;
            bool isApp = false;
            bool hidden = false;
            QString name;
            QString comment;
            while (!f.atEnd()) {
                const QString line = QString::fromUtf8(f.readLine()).trimmed();
                if (line.isEmpty() || line.startsWith('#'))
                    continue;
                if (line.startsWith('[')) {
                    inDesktopEntry = (line == "[Desktop Entry]");
                    continue;
                }
                if (!inDesktopEntry)
                    continue;
                if (line == "Type=Application")
                    isApp = true;
                else if (line.compare("NoDisplay=true", Qt::CaseInsensitive) == 0
                         || line.compare("Hidden=true", Qt::CaseInsensitive) == 0)
                    hidden = true;
                else if (line.startsWith("Name=") && name.isEmpty())
                    name = line.mid(5).trimmed();
                else if (line.startsWith("Comment=") && comment.isEmpty())
                    comment = line.mid(8).trimmed();
            }

            if (hidden || !isApp || name.isEmpty()) {
                byId.remove(id);
                continue;
            }
            QVariantMap entry;
            entry["id"] = id;
            entry["name"] = name;
            entry["comment"] = comment;
            entry["pinned"] = m_dockPinned.contains(id);
            byId[id] = entry;
        }
    }

    QVariantList list;
    list.reserve(byId.size());
    for (const auto &entry : std::as_const(byId))
        list << entry;
    std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
    });
    m_installedApps = list;
}

void Backend::refreshPinnedFlags() {
    for (int i = 0; i < m_installedApps.size(); ++i) {
        QVariantMap map = m_installedApps.at(i).toMap();
        map["pinned"] = m_dockPinned.contains(map.value("id").toString());
        m_installedApps[i] = map;
    }
}

void Backend::saveDockPins(const QString &label) {
    QString err;
    const bool ok = updateShellJson([this](QJsonObject &root) {
        QJsonObject dock = root.value("dock").toObject();
        QJsonArray arr;
        for (const QString &id : m_dockPinned)
            arr.append(id);
        dock["pinned"] = arr;
        root["dock"] = dock;
    }, &err);

    if (!ok) {
        setError(tr("Failed to save dock pins: %1").arg(err));
        return;
    }

    refreshPinnedFlags();
    emit stateChanged();

    if (m_dockPinned.isEmpty()) {
        runCommand("omarchy", {"refresh", "shell"}, label);
    } else {
        QStringList args = {"dock", "pinned"};
        args.append(m_dockPinned);
        runCommand("omarchy", args, label);
    }
}

void Backend::scanLanguages() {
    QVariantList langs;
    QFile f(m_paths.localesJsonPath);
    if (!m_paths.localesJsonPath.isEmpty() && f.open(QIODevice::ReadOnly)) {
        const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
        for (auto it = root.begin(); it != root.end(); ++it) {
            const QJsonObject meta = it.value().toObject();
            const QString code = it.key().trimmed();
            const QString nativeName = meta.value("name").toString(code);
            const QString englishName = meta.value("englishName").toString(nativeName);
            QVariantMap item;
            item["code"] = code;
            item["name"] = nativeName;
            item["englishName"] = englishName;
            item["label"] = (nativeName == englishName)
                                ? QString("%1 (%2)").arg(englishName, code)
                                : QString("%1 — %2 (%3)").arg(englishName, nativeName, code);
            langs << item;
        }
    }

    if (langs.isEmpty()) {
        const QList<QPair<QString, QString>> fallback = {
            {"en", "English"},
            {"fr", "French — Français"},
            {"de", "German — Deutsch"},
            {"es", "Spanish — Español"},
            {"ar", "Arabic — العربية"},
            {"da", "Danish — Dansk"},
            {"pt-BR", "Portuguese (Brazil) — Português"},
            {"ja", "Japanese — 日本語"},
        };
        for (const auto &p : fallback) {
            QVariantMap item;
            item["code"] = p.first;
            item["name"] = p.second;
            item["englishName"] = p.second;
            item["label"] = QString("%1 (%2)").arg(p.second, p.first);
            langs << item;
        }
    }

    std::sort(langs.begin(), langs.end(), [](const QVariant &a, const QVariant &b) {
        const QString ac = a.toMap().value("code").toString();
        const QString bc = b.toMap().value("code").toString();
        if (ac == "en" || bc == "en")
            return ac == "en";
        return a.toMap().value("englishName").toString().compare(
                   b.toMap().value("englishName").toString(), Qt::CaseInsensitive) < 0;
    });

    m_availableLanguages = langs;
}

void Backend::refresh() {
    loadLocalState();
    scanThemes();
    scanWallpapers();
    scanApplications();
    scanLanguages();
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

void Backend::createAndApplyCustomTheme(const QString &accentHex, const QString &mode, const QString &surface) {
    const QColor accent(accentHex.trimmed());
    if (!accent.isValid()) {
        setError(tr("Invalid accent color: %1").arg(accentHex));
        return;
    }

    const QString cleanMode = normalizeChoice(mode, {"dark", "light"}, "dark");
    const QString cleanSurface = normalizeChoice(surface, {"glass", "minimal"}, "glass");
    const bool isLight = (cleanMode == "light");
    const bool isGlass = (cleanSurface == "glass");

    const QColor bg = isLight ? (isGlass ? QColor("#f5f7fb") : QColor("#f7f7f8"))
                              : (isGlass ? QColor("#11131a") : QColor("#121316"));
    const QColor darkBg = isLight ? QColor("#e7ebf2") : QColor("#0c0e14");
    const QColor darkerBg = isLight ? QColor("#d8dee9") : QColor("#08090e");
    const QColor lighterBg = isLight ? QColor("#ffffff") : QColor("#1c202c");
    const QColor fg = isLight ? QColor("#1a1f2c") : QColor("#eef2f9");
    const QColor darkFg = isLight ? QColor("#4f596b") : QColor("#9aa5b8");
    const QColor lightFg = isLight ? QColor("#2e3646") : QColor("#d4dce9");
    const QColor brightFg = isLight ? QColor("#0f141e") : QColor("#ffffff");
    const QColor muted = isLight ? QColor("#7b879a") : QColor("#636d83");
    const QColor selection = blendColor(accent, bg, isLight ? 0.18 : 0.24);
    const QColor popupBg = isLight ? QColor("#ffffff") : (isGlass ? QColor("#161923") : QColor("#18191e"));
    const QColor tooltipBg = isLight ? QColor("#1a1f2c") : QColor("#0c0e14");
    const QColor errColor = isLight ? QColor("#c82d3f") : QColor("#ff6b7a");
    const QString acc = accent.name();
    const QString accBright = accent.lighter(isLight ? 115 : 118).name();

    const QString colorsToml = QString(
        "mode = \"%1\"\n\n"
        "accent = \"%2\"\n"
        "selection = \"%3\"\n"
        "muted = \"%4\"\n\n"
        "background = \"%5\"\n"
        "dark_background = \"%6\"\n"
        "darker_background = \"%7\"\n"
        "lighter_background = \"%8\"\n\n"
        "foreground = \"%9\"\n"
        "dark_foreground = \"%10\"\n"
        "light_foreground = \"%11\"\n"
        "bright_foreground = \"%12\"\n\n"
        "red = \"%13\"\n"
        "yellow = \"%14\"\n"
        "orange = \"%15\"\n"
        "green = \"%16\"\n"
        "cyan = \"%17\"\n"
        "blue = \"%2\"\n"
        "magenta = \"%18\"\n"
        "brown = \"%19\"\n\n"
        "bright_red = \"%20\"\n"
        "bright_yellow = \"%21\"\n"
        "bright_green = \"%22\"\n"
        "bright_cyan = \"%23\"\n"
        "bright_blue = \"%24\"\n"
        "bright_magenta = \"%25\"\n\n"
        "icon_mark = \"%2\"\n")
        .arg(cleanMode, acc, selection.name(), muted.name(), bg.name(), darkBg.name(),
             darkerBg.name(), lighterBg.name(), fg.name(), darkFg.name(), lightFg.name(),
             brightFg.name(), errColor.name(),
             isLight ? "#a66d00" : "#f5c451",
             isLight ? "#c24e1c" : "#ff9666",
             isLight ? "#1a7f4b" : "#4cd98e",
             isLight ? "#0b7285" : "#4fd1e8",
             isLight ? "#7e3af2" : "#c98bff",
             isLight ? "#6e4e42" : "#8c6d62",
             isLight ? "#dc3545" : "#ff8591",
             isLight ? "#b87a00" : "#ffd573",
             isLight ? "#1f9458" : "#6ee7a8",
             isLight ? "#0c8599" : "#72dff2",
             accBright,
             isLight ? "#9061f9" : "#d8a8ff");

    const double barAlpha = isGlass ? (isLight ? 0.78 : 0.72) : 0.96;
    const double popupAlpha = isGlass ? (isLight ? 0.90 : 0.86) : 0.98;
    const double launcherAlpha = isGlass ? (isLight ? 0.92 : 0.88) : 0.97;
    const double borderAlpha = isGlass ? (isLight ? 0.16 : 0.22) : 0.30;
    const double scaleVal = isGlass ? 1.08 : 1.04;
    const int barH = isGlass ? 34 : 32;
    const QString selText = (accent.lightnessF() > 0.62) ? "#11131a" : "#ffffff";
    const QString scrimCol = isLight ? "#dfe5f0" : "#08090e";

    const QString shellToml = QString(
        "# Pro Custom — Generated by Pro Settings (%1 / %2).\n\n"
        "[bar]\n"
        "background       = \"%3\"\n"
        "background-alpha = %4\n"
        "text             = \"%5\"\n"
        "active           = \"%6\"\n"
        "scale-with-font  = true\n"
        "size-horizontal  = %7\n"
        "size-vertical    = %8\n"
        "icon-size        = 14\n"
        "icon-canvas      = 18\n"
        "icon-slot        = 28\n"
        "status-slot      = 28\n\n"
        "[hyprland]\n"
        "active-border            = \"%9\"\n"
        "active-border-foreground = \"%10\"\n\n"
        "[controls]\n"
        "normal-color        = \"%5\"\n"
        "normal-fill-alpha   = 0.06\n"
        "normal-border       = \"%5\"\n"
        "normal-border-width = 1\n"
        "normal-border-alpha = 0.16\n"
        "hover-cursor-color        = \"%5\"\n"
        "hover-cursor-fill-alpha   = 0.12\n"
        "hover-cursor-border       = \"%5\"\n"
        "hover-cursor-border-width = 1\n"
        "hover-cursor-border-alpha = 0.28\n"
        "focus-color        = \"%6\"\n"
        "focus-fill-alpha   = 0.16\n"
        "focus-border       = \"%6\"\n"
        "focus-border-width = 1\n"
        "focus-border-alpha = 0.55\n"
        "selected-color        = \"%6\"\n"
        "selected-fill-alpha   = 0.22\n"
        "selected-border       = \"%6\"\n"
        "selected-border-width = 1\n"
        "selected-border-alpha = 0.42\n"
        "pressed-fill-alpha   = 0.26\n"
        "selection-fill-alpha = 0.32\n\n"
        "[spacing]\n"
        "scale             = %11\n"
        "scale-with-font   = true\n"
        "control-gap       = 8\n"
        "control-padding-x = 12\n"
        "control-padding-y = 7\n"
        "control-height    = 32\n"
        "popup-row-height  = 34\n"
        "row-gap           = 8\n"
        "row-padding-x     = 14\n"
        "panel-gap         = 14\n"
        "panel-padding     = 18\n"
        "popup-padding     = 14\n\n"
        "[font]\n"
        "base-size = %12\n\n"
        "[popups]\n"
        "background       = \"%13\"\n"
        "background-alpha = %14\n"
        "text             = \"%5\"\n"
        "border           = \"%5\"\n"
        "border-alpha     = %15\n"
        "border-width     = 1\n\n"
        "[tooltip]\n"
        "background       = \"%16\"\n"
        "background-alpha = 0.94\n"
        "text             = \"#eef2f9\"\n"
        "border           = \"%5\"\n"
        "border-alpha     = 0.22\n\n"
        "[notifications]\n"
        "background       = \"%13\"\n"
        "background-alpha = %14\n"
        "text             = \"%5\"\n"
        "border           = \"%5\"\n"
        "border-alpha     = %15\n"
        "border-width     = 1\n"
        "countdown        = \"%6\"\n\n"
        "[launcher]\n"
        "background                = \"%13\"\n"
        "background-alpha          = %17\n"
        "text                      = \"%5\"\n"
        "border                    = \"%5\"\n"
        "border-alpha              = %15\n"
        "scrim                     = \"%18\"\n"
        "scrim-alpha               = 0.45\n"
        "selected-background       = \"%6\"\n"
        "selected-background-alpha = 0.22\n"
        "selected-text             = \"%19\"\n"
        "selected-border           = \"%6\"\n"
        "selected-border-alpha     = 0.45\n\n"
        "[menu]\n"
        "background                = \"%13\"\n"
        "background-alpha          = %17\n"
        "text                      = \"%5\"\n"
        "border                    = \"%5\"\n"
        "border-alpha              = %15\n"
        "scrim                     = \"%18\"\n"
        "scrim-alpha               = 0.45\n"
        "selected-background       = \"%6\"\n"
        "selected-background-alpha = 0.22\n"
        "selected-text             = \"%19\"\n"
        "selected-border           = \"%6\"\n"
        "selected-border-alpha     = 0.45\n\n"
        "[polkit]\n"
        "background       = \"%13\"\n"
        "background-alpha = %14\n"
        "text             = \"%5\"\n"
        "text-error       = \"%20\"\n"
        "border           = \"%6\"\n"
        "border-error     = \"%20\"\n"
        "border-alpha     = 0.45\n"
        "scrim            = \"%18\"\n"
        "scrim-alpha      = 0.55\n"
        "accent           = \"%6\"\n\n"
        "[lock]\n"
        "background       = \"%3\"\n"
        "background-alpha = %4\n"
        "text             = \"%5\"\n"
        "placeholder      = \"%21\"\n"
        "text-error       = \"%20\"\n"
        "border           = \"%5\"\n"
        "border-active    = \"%6\"\n"
        "border-error     = \"%20\"\n"
        "border-alpha     = 0.35\n"
        "selection        = \"%6\"\n"
        "selection-alpha  = 0.42\n\n"
        "[image-picker]\n"
        "text                    = \"%5\"\n"
        "selected-border         = \"%6\"\n"
        "selected-border-alpha   = 1.0\n"
        "unselected-border       = \"%5\"\n"
        "unselected-border-alpha = 0.26\n")
        .arg(cleanMode, cleanSurface, bg.name())
        .arg(barAlpha, 0, 'f', 2)
        .arg(fg.name(), acc)
        .arg(barH)
        .arg(barH + 2)
        .arg(toRgbaHex(accent, "bb"), toRgbaHex(fg, "44"))
        .arg(scaleVal, 0, 'f', 2)
        .arg(m_textSize)
        .arg(popupBg.name())
        .arg(popupAlpha, 0, 'f', 2)
        .arg(borderAlpha, 0, 'f', 2)
        .arg(tooltipBg.name())
        .arg(launcherAlpha, 0, 'f', 2)
        .arg(scrimCol, selText, errColor.name(), darkFg.name());

    const QString customDir = m_paths.userThemesDir + "/pro-custom";
    QString err;
    if (!writeTextAtomic(customDir + "/colors.toml", colorsToml.toUtf8(), &err)
        || !writeTextAtomic(customDir + "/shell.toml", shellToml.toUtf8(), &err)) {
        setError(tr("Failed to save custom theme: %1").arg(err));
        return;
    }

    const QString customBgDir = customDir + "/backgrounds";
    if (QDir(customBgDir).entryInfoList({"*.jpg", "*.jpeg", "*.png", "*.webp"}, QDir::Files).isEmpty()) {
        const QString baseSlug = isLight ? "pro-glass-light" : "pro-glass-dark";
        const QStringList bgCandidates = {
            m_paths.userThemesDir + "/" + baseSlug + "/backgrounds",
            m_paths.userThemesDir + "/" + m_activeTheme + "/backgrounds",
            m_paths.stockThemesDir + "/" + m_activeTheme + "/backgrounds",
        };
        for (const QString &cand : bgCandidates) {
            if (copyDirectoryImages(cand, customBgDir))
                break;
        }
    }

    m_activeTheme = QStringLiteral("pro-custom");
    scanThemes();
    scanWallpapers();
    emit stateChanged();
    runCommand("omarchy", {"theme", "set", "pro-custom"}, tr("custom theme"));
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

void Backend::pinDockApp(const QString &desktopId) {
    const QString clean = desktopId.trimmed();
    if (clean.isEmpty() || m_dockPinned.contains(clean))
        return;
    m_dockPinned << clean;
    saveDockPins(tr("dock pins"));
}

void Backend::unpinDockApp(const QString &desktopId) {
    const QString clean = desktopId.trimmed();
    if (!m_dockPinned.removeAll(clean))
        return;
    saveDockPins(tr("dock pins"));
}

void Backend::moveDockPin(const QString &desktopId, int delta) {
    const int idx = m_dockPinned.indexOf(desktopId.trimmed());
    if (idx < 0)
        return;
    const int next = qBound(0, idx + delta, m_dockPinned.size() - 1);
    if (next == idx)
        return;
    m_dockPinned.move(idx, next);
    saveDockPins(tr("dock order"));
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

void Backend::setLanguage(const QString &code) {
    const QString clean = code.trimmed();
    static const QRegularExpression codeRe(R"(^[a-z]{2,3}(-[A-Za-z]{2,4})?$)");
    if (!codeRe.match(clean).hasMatch()) {
        setError(tr("Invalid language code: %1").arg(code));
        return;
    }
    m_activeLanguage = clean;
    emit stateChanged();
    runCommand("omarchy", {"language", clean}, tr("display language"));
}

void Backend::toggleKeyboardLayout(const QString &layout) {
    const QString clean = layout.trimmed().toLower();
    static const QRegularExpression layoutRe(R"(^[a-z]{2,4}$)");
    if (!layoutRe.match(clean).hasMatch())
        return;

    if (m_keyboardLayouts.contains(clean)) {
        if (m_keyboardLayouts.size() <= 1) {
            setError(tr("At least one keyboard layout must stay enabled."));
            return;
        }
        m_keyboardLayouts.removeAll(clean);
    } else {
        m_keyboardLayouts << clean;
    }
    saveEffectsAndReload(tr("keyboard layouts"));
}

void Backend::setKeyboardSwitchOption(const QString &opt) {
    const QString clean = opt.trimmed();
    const QStringList allowed = {"", "grp:alt_shift_toggle", "grp:alts_toggle", "grp:caps_toggle", "grp:win_space_toggle"};
    if (!allowed.contains(clean))
        return;
    m_keyboardSwitchOption = clean;
    saveEffectsAndReload(tr("layout switch shortcut"));
}

void Backend::exportProfile(const QString &destinationDir) {
    const QString baseDir = destinationDir.trimmed().isEmpty()
                                ? (m_paths.exportDir.isEmpty() ? QDir::homePath() : m_paths.exportDir)
                                : destinationDir.trimmed();
    if (!QDir().mkpath(baseDir)) {
        setError(tr("Could not create export folder: %1").arg(baseDir));
        return;
    }

    auto *stage = new QTemporaryDir();
    if (!stage->isValid()) {
        delete stage;
        setError(tr("Could not create temporary staging directory."));
        return;
    }

    const QString stageRoot = stage->path();
    QDir().mkpath(stageRoot + "/config");
    QDir().mkpath(stageRoot + "/hypr");

    QJsonObject manifest;
    manifest["format"] = "omarchy-pro-profile";
    manifest["version"] = 1;
    manifest["preset"] = m_activePreset;
    manifest["theme"] = m_activeTheme;
    manifest["exportedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
    QString err;
    writeJsonAtomic(stageRoot + "/manifest.json", manifest, &err);

    for (const char *name : {"pro-preset", "shell.json", "language", "pro-features.json", "pro-auto-theme.json"}) {
        const QString src = m_paths.configDir + "/" + QLatin1String(name);
        if (QFileInfo::exists(src))
            copyFileAtomic(src, stageRoot + "/config/" + QLatin1String(name), &err);
    }
    for (const char *name : {"omarchy-pro-effects.json", "omarchy-pro-effects.lua"}) {
        const QString src = m_paths.hyprDir + "/" + QLatin1String(name);
        if (QFileInfo::exists(src))
            copyFileAtomic(src, stageRoot + "/hypr/" + QLatin1String(name), &err);
    }
    if (QDir(m_paths.userThemesDir + "/pro-custom").exists()) {
        copyTreeRecursive(m_paths.userThemesDir + "/pro-custom", stageRoot + "/config/themes/pro-custom");
    }

    const QString stamp = QDateTime::currentDateTime().toString("yyyyMMdd-HHmmss");
    const QString destFile = baseDir + QString("/omarchy-pro-profile-%1.tar.gz").arg(stamp);

    setBusy(true);
    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc, stage, destFile](int code, QProcess::ExitStatus status) {
                const QString stderrText = QString::fromUtf8(proc->readAllStandardError()).trimmed();
                proc->deleteLater();
                delete stage;
                setBusy(false);
                if (status == QProcess::NormalExit && code == 0 && QFileInfo::exists(destFile)) {
                    m_lastExportPath = destFile;
                    setStatus(tr("Exported profile to %1").arg(destFile));
                    emit stateChanged();
                } else {
                    setError(stderrText.isEmpty() ? tr("Failed to export profile archive.") : stderrText);
                }
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, stage](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            proc->deleteLater();
            delete stage;
            setBusy(false);
            setError(tr("Command not found: %1").arg("tar"));
        }
    });
    proc->start("tar", {"-czf", destFile, "-C", stageRoot, "."});
}

void Backend::importProfile(const QString &archivePath) {
    const QString clean = archivePath.trimmed();
    if (clean.isEmpty() || !QFileInfo::exists(clean)) {
        setError(tr("Profile archive not found: %1").arg(clean));
        return;
    }
    if (!clean.endsWith(".tar.gz", Qt::CaseInsensitive) && !clean.endsWith(".tgz", Qt::CaseInsensitive)) {
        setError(tr("Select a .tar.gz or .tgz profile archive."));
        return;
    }

    setBusy(true);
    auto *listProc = new QProcess(this);
    connect(listProc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, listProc, clean](int code, QProcess::ExitStatus status) {
                const QString output = QString::fromUtf8(listProc->readAllStandardOutput());
                const QString stderrText = QString::fromUtf8(listProc->readAllStandardError()).trimmed();
                listProc->deleteLater();

                if (status != QProcess::NormalExit || code != 0) {
                    setBusy(false);
                    setError(stderrText.isEmpty() ? tr("Could not read profile archive.") : stderrText);
                    return;
                }

                for (const QString &line : output.split('\n', Qt::SkipEmptyParts)) {
                    if (!isSafeArchiveEntry(line)) {
                        setBusy(false);
                        setError(tr("Archive contains unsafe paths."));
                        return;
                    }
                }

                auto *extractDir = new QTemporaryDir();
                if (!extractDir->isValid()) {
                    delete extractDir;
                    setBusy(false);
                    setError(tr("Could not create temporary staging directory."));
                    return;
                }

                auto *extractProc = new QProcess(this);
                connect(extractProc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
                        [this, extractProc, extractDir](int exCode, QProcess::ExitStatus exStatus) {
                            const QString exErr = QString::fromUtf8(extractProc->readAllStandardError()).trimmed();
                            const QString rootPath = extractDir->path();
                            extractProc->deleteLater();

                            if (exStatus != QProcess::NormalExit || exCode != 0) {
                                delete extractDir;
                                setBusy(false);
                                setError(exErr.isEmpty() ? tr("Failed to extract profile archive.") : exErr);
                                return;
                            }

                            QFile mf(rootPath + "/manifest.json");
                            if (!mf.open(QIODevice::ReadOnly)
                                || QJsonDocument::fromJson(mf.readAll()).object().value("format").toString() != "omarchy-pro-profile") {
                                delete extractDir;
                                setBusy(false);
                                setError(tr("Not a valid omarchy-pro profile archive."));
                                return;
                            }

                            QString err;
                            for (const char *name : {"pro-preset", "shell.json", "language", "pro-features.json", "pro-auto-theme.json"}) {
                                const QString src = rootPath + "/config/" + QLatin1String(name);
                                if (QFileInfo::exists(src))
                                    copyFileAtomic(src, m_paths.configDir + "/" + QLatin1String(name), &err);
                            }
                            for (const char *name : {"omarchy-pro-effects.json", "omarchy-pro-effects.lua"}) {
                                const QString src = rootPath + "/hypr/" + QLatin1String(name);
                                if (QFileInfo::exists(src))
                                    copyFileAtomic(src, m_paths.hyprDir + "/" + QLatin1String(name), &err);
                            }
                            if (QDir(rootPath + "/config/themes/pro-custom").exists()) {
                                copyTreeRecursive(rootPath + "/config/themes/pro-custom", m_paths.userThemesDir + "/pro-custom");
                            }

                            delete extractDir;
                            setBusy(false);
                            loadLocalState();
                            scanThemes();
                            scanWallpapers();
                            scanApplications();
                            emit stateChanged();
                            runCommand("hyprctl", {"reload"}, tr("imported profile"));
                        });
                connect(extractProc, &QProcess::errorOccurred, this, [this, extractProc, extractDir](QProcess::ProcessError error) {
                    if (error == QProcess::FailedToStart) {
                        extractProc->deleteLater();
                        delete extractDir;
                        setBusy(false);
                        setError(tr("Command not found: %1").arg("tar"));
                    }
                });
                extractProc->start("tar", {"-xzf", clean, "-C", extractDir->path()});
            });
    connect(listProc, &QProcess::errorOccurred, this, [this, listProc](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            listProc->deleteLater();
            setBusy(false);
            setError(tr("Command not found: %1").arg("tar"));
        }
    });
    listProc->start("tar", {"-tzf", clean});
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

QString Backend::computeAccentFromImage(const QImage &image, bool lightMode) {
    const QString fallback = lightMode ? QStringLiteral("#1d63eb") : QStringLiteral("#5e9eff");
    if (image.isNull())
        return fallback;

    const QImage scaled = image.scaled(96, 54, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                               .convertToFormat(QImage::Format_RGB32);
    struct Bucket {
        double weight = 0.0;
        double sumR = 0.0;
        double sumG = 0.0;
        double sumB = 0.0;
    };
    constexpr int kBins = 36;
    Bucket bins[kBins];

    for (int y = 0; y < scaled.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(scaled.constScanLine(y));
        for (int x = 0; x < scaled.width(); ++x) {
            const QColor c(line[x]);
            const float l = c.lightnessF();
            const float s = c.hslSaturationF();
            const float h = c.hslHueF();
            if (h < 0.0f || s < 0.18f || l < 0.14f || l > 0.90f)
                continue;

            const double weight = static_cast<double>(s) * (1.0 - std::abs(static_cast<double>(l) - 0.5) * 0.8);
            const int idx = qBound(0, static_cast<int>(h * kBins), kBins - 1);
            bins[idx].weight += weight;
            bins[idx].sumR += c.redF() * weight;
            bins[idx].sumG += c.greenF() * weight;
            bins[idx].sumB += c.blueF() * weight;
        }
    }

    int bestIdx = -1;
    double bestW = 0.0;
    for (int i = 0; i < kBins; ++i) {
        if (bins[i].weight > bestW) {
            bestW = bins[i].weight;
            bestIdx = i;
        }
    }
    if (bestIdx < 0 || bestW <= 0.0)
        return fallback;

    const QColor avg = QColor::fromRgbF(
        bins[bestIdx].sumR / bestW,
        bins[bestIdx].sumG / bestW,
        bins[bestIdx].sumB / bestW
    );
    const float hue = qMax(0.0f, avg.hslHueF());
    const float sat = qBound(0.45f, avg.hslSaturationF(), 0.88f);
    const float light = lightMode
        ? qBound(0.38f, avg.lightnessF(), 0.52f)
        : qBound(0.56f, avg.lightnessF(), 0.72f);

    return QColor::fromHslF(hue, sat, light).name(QColor::HexRgb);
}

QString Backend::extractAccentFromWallpaper(const QString &wallpaperPath, const QString &mode) {
    QString targetPath = wallpaperPath.trimmed();
    if (targetPath.isEmpty()) {
        const QFileInfo linkInfo(m_paths.stateDir + "/current/background");
        if (linkInfo.exists())
            targetPath = linkInfo.canonicalFilePath();
    }
    if (targetPath.isEmpty() && !m_availableWallpapers.isEmpty()) {
        targetPath = m_availableWallpapers.first().toMap().value("path").toString();
    }

    const QImage img(targetPath);
    if (img.isNull()) {
        setError(tr("Could not read wallpaper image."));
        return {};
    }

    const bool lightMode = (mode.trimmed().toLower() == "light");
    m_extractedAccent = computeAccentFromImage(img, lightMode);
    emit stateChanged();
    setStatus(tr("Matched wallpaper accent %1").arg(m_extractedAccent));
    return m_extractedAccent;
}

void Backend::setAutoThemeSchedule(bool enabled, const QString &dayTheme, const QString &nightTheme,
                                   int dayHour, int nightHour) {
    const QString cleanDay = dayTheme.trimmed().isEmpty() ? QStringLiteral("pro-glass-light") : dayTheme.trimmed();
    const QString cleanNight = nightTheme.trimmed().isEmpty() ? QStringLiteral("pro-glass-dark") : nightTheme.trimmed();
    const int cleanDayH = qBound(0, dayHour, 23);
    const int cleanNightH = qBound(0, nightHour, 23);

    m_autoThemeEnabled = enabled;
    m_autoDayTheme = cleanDay;
    m_autoNightTheme = cleanNight;
    m_autoDayHour = cleanDayH;
    m_autoNightHour = cleanNightH;

    QJsonObject obj;
    obj["enabled"] = m_autoThemeEnabled;
    obj["dayTheme"] = m_autoDayTheme;
    obj["nightTheme"] = m_autoNightTheme;
    obj["dayStartHour"] = m_autoDayHour;
    obj["nightStartHour"] = m_autoNightHour;

    QString err;
    if (!writeJsonAtomic(m_paths.configDir + "/pro-auto-theme.json", obj, &err)) {
        setError(err);
        return;
    }

    emit stateChanged();

    const QString localBin = QDir::homePath() + "/.local/bin/omarchy-pro";
    const QString cli = (!m_testMode && QFileInfo::exists(localBin)) ? localBin : QStringLiteral("omarchy-pro");
    if (m_autoThemeEnabled) {
        runCommand(cli, {
            "auto-theme", "enable",
            "--day", m_autoDayTheme,
            "--night", m_autoNightTheme,
            "--day-hour", QString::number(m_autoDayHour),
            "--night-hour", QString::number(m_autoNightHour)
        }, tr("auto day/night theme schedule"));
    } else {
        runCommand(cli, {"auto-theme", "disable"}, tr("auto day/night theme schedule"));
    }
}

void Backend::applyAutoThemeNow() {
    const QString localBin = QDir::homePath() + "/.local/bin/omarchy-pro";
    const QString cli = (!m_testMode && QFileInfo::exists(localBin)) ? localBin : QStringLiteral("omarchy-pro");
    runCommand(cli, {"auto-theme", "apply"}, tr("auto theme sync"));
}
