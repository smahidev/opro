#include "backend.h"
#include "humanerrors.h"

#include <QColor>
#include <QCoreApplication>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPoint>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QUrl>
#include <algorithm>
#include <cmath>
#include <tuple>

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

QColor adjustHslColor(const QColor &c, double targetLightness, double minSat = 0.0, double maxSat = 1.0) {
    float h = c.hslHueF();
    if (h < 0.0f)
        h = 0.0f;
    const float s = qBound(static_cast<float>(minSat), c.hslSaturationF(), static_cast<float>(maxSat));
    const float l = qBound(0.02f, static_cast<float>(targetLightness), 0.98f);
    return QColor::fromHslF(h, s, l);
}

QColor tintedSurfaceColor(const QColor &accentSrc, double targetLightness, double satMult = 1.0) {
    float h = accentSrc.hslHueF();
    if (h < 0.0f)
        h = 0.0f;
    const float bgS = qMin(0.35f, qMin(0.22f, accentSrc.hslSaturationF() * 0.30f) * static_cast<float>(satMult));
    return QColor::fromHslF(h, bgS, qBound(0.02f, static_cast<float>(targetLightness), 0.98f));
}

QVariantMap makeVariantMap(const QVariantMap &src, const QString &mode, const QString &familyId, bool exists) {
    QVariantMap out;
    if (exists) {
        out[QStringLiteral("slug")] = src.value(QStringLiteral("slug")).toString();
        out[QStringLiteral("exists")] = true;
        out[QStringLiteral("accent")] = src.value(QStringLiteral("accent")).toString();
        out[QStringLiteral("background")] = src.value(QStringLiteral("background")).toString();
        out[QStringLiteral("foreground")] = src.value(QStringLiteral("foreground")).toString();
        out[QStringLiteral("surface")] = src.value(QStringLiteral("surface")).toString();
        out[QStringLiteral("secondary")] = src.value(QStringLiteral("secondary")).toString();
        out[QStringLiteral("tertiary")] = src.value(QStringLiteral("tertiary")).toString();
        out[QStringLiteral("previewPath")] = src.value(QStringLiteral("previewPath")).toString();
        out[QStringLiteral("wallpaperCount")] = src.value(QStringLiteral("wallpaperCount")).toInt();
        out[QStringLiteral("path")] = src.value(QStringLiteral("path")).toString();
        return out;
    }

    const bool isLight = (mode == QLatin1String("light"));
    const QColor accSrc(src.value(QStringLiteral("accent")).toString());
    const QColor secSrc(src.value(QStringLiteral("secondary")).toString());
    const QColor tertSrc(src.value(QStringLiteral("tertiary")).toString());

    out[QStringLiteral("slug")] = familyId + QLatin1Char('-') + mode;
    out[QStringLiteral("exists")] = false;
    out[QStringLiteral("accent")] = adjustHslColor(accSrc.isValid() ? accSrc : QColor("#5e9eff"), isLight ? 0.44 : 0.64, 0.55, 0.92).name();
    out[QStringLiteral("background")] = tintedSurfaceColor(accSrc.isValid() ? accSrc : QColor("#5e9eff"), isLight ? 0.965 : 0.085).name();
    out[QStringLiteral("foreground")] = adjustHslColor(accSrc.isValid() ? accSrc : QColor("#5e9eff"), isLight ? 0.14 : 0.93, 0.06, 0.25).name();
    out[QStringLiteral("surface")] = isLight ? QStringLiteral("#ffffff") : tintedSurfaceColor(accSrc.isValid() ? accSrc : QColor("#5e9eff"), 0.135).name();
    out[QStringLiteral("secondary")] = adjustHslColor(secSrc.isValid() ? secSrc : accSrc, isLight ? 0.38 : 0.64, 0.45, 0.90).name();
    out[QStringLiteral("tertiary")] = adjustHslColor(tertSrc.isValid() ? tertSrc : accSrc, isLight ? 0.46 : 0.68, 0.45, 0.90).name();
    out[QStringLiteral("previewPath")] = src.value(QStringLiteral("previewPath")).toString();
    out[QStringLiteral("wallpaperCount")] = src.value(QStringLiteral("wallpaperCount")).toInt();
    out[QStringLiteral("path")] = src.value(QStringLiteral("path")).toString();
    return out;
}

void linkOrCopyDirectoryImages(const QString &srcBgDir, const QString &dstBgDir) {
    QDir src(srcBgDir);
    if (!src.exists())
        return;
    const QStringList filters = {QStringLiteral("*.jpg"), QStringLiteral("*.jpeg"), QStringLiteral("*.png"), QStringLiteral("*.webp")};
    const QFileInfoList files = src.entryInfoList(filters, QDir::Files, QDir::Name);
    if (files.isEmpty())
        return;
    QDir().mkpath(dstBgDir);
    for (const QFileInfo &info : files) {
        if (info.fileName().compare(QStringLiteral("omarchy.webp"), Qt::CaseInsensitive) == 0)
            continue;
        const QString target = dstBgDir + QLatin1Char('/') + info.fileName();
        if (QFileInfo::exists(target) || QFileInfo(target).isSymLink())
            continue;
        const QString realSrc = info.canonicalFilePath().isEmpty() ? info.absoluteFilePath() : info.canonicalFilePath();
        if (!QFile::link(realSrc, target))
            QFile::copy(realSrc, target);
    }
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
    const QString localBin = home + "/.local/bin/opro-preset";
    const QString localBackup = home + "/.local/bin/opro-backup";
    QStringList appDirs = {
        xdgData + "/applications",
        xdgData + "/flatpak/exports/share/applications",
        QStringLiteral("/usr/local/share/applications"),
        QStringLiteral("/usr/share/applications"),
        QStringLiteral("/var/lib/flatpak/exports/share/applications"),
        QStringLiteral("/var/lib/snapd/desktop/applications"),
    };
    const QString xdgDataDirs = qEnvironmentVariable("XDG_DATA_DIRS");
    for (const QString &base : xdgDataDirs.split(':', Qt::SkipEmptyParts)) {
        const QString clean = QDir::cleanPath(base) + QStringLiteral("/applications");
        if (!clean.isEmpty() && !appDirs.contains(clean))
            appDirs << clean;
    }
    const bool hasOmarchy = QFileInfo::exists(QStringLiteral("/usr/share/omarchy"))
        && qEnvironmentVariable("OPRO_FORCE_NO_OMARCHY") != QLatin1String("1");
    const bool useOproPaths = !hasOmarchy
        && (QFileInfo::exists(xdgConfig + "/opro/shell.json") || !QFileInfo::exists(xdgConfig + "/omarchy"));
    const QString cfgDir = useOproPaths ? (xdgConfig + "/opro") : (xdgConfig + "/omarchy");
    const QString stDir = useOproPaths ? (xdgState + "/opro") : (xdgState + "/omarchy");
    const QString stockThemes = useOproPaths ? QStringLiteral("/usr/share/opro/themes") : QStringLiteral("/usr/share/omarchy/themes");
    return {
        cfgDir,
        xdgConfig + "/hypr",
        stDir,
        cfgDir + "/themes",
        stockThemes,
        QFileInfo::exists(localBin) ? localBin : QStringLiteral("opro-preset"),
        appDirs,
        QStringLiteral("/usr/share/omarchy/default/i18n/locales.json"),
        home,
        xdgConfig + "/systemd/user",
        QStringLiteral("/etc/ufw/ufw.conf"),
        QStandardPaths::findExecutable(QStringLiteral("ufw")),
        QFileInfo::exists(localBackup) ? localBackup : QStringLiteral("opro-backup"),
        xdgConfig + "/autostart",
        QStringLiteral("/etc/xdg/autostart"),
        xdgConfig + "/mimeapps.list",
        QStringLiteral("/usr/share/applications/mimeapps.list"),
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

QString Backend::familyIdForSlug(const QString &slug) {
    const QString clean = slug.trimmed().toLower();
    if (clean == QLatin1String("catppuccin") || clean == QLatin1String("catppuccin-latte"))
        return QStringLiteral("catppuccin");
    if (clean.endsWith(QLatin1String("-dark")))
        return clean.left(clean.size() - 5);
    if (clean.endsWith(QLatin1String("-light")))
        return clean.left(clean.size() - 6);
    return clean;
}

QString Backend::oproVersion() const {
    return QStringLiteral(OPRO_SUITE_VERSION);
}

QVariantMap Backend::parseUpdateCheckJson(const QString &jsonText) {
    QVariantMap out;
    out[QStringLiteral("ok")] = false;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonText.trimmed().toUtf8());
    if (!doc.isObject())
        return out;
    const QJsonObject obj = doc.object();
    const QString latest = obj.value(QStringLiteral("latestVersion")).toString().trimmed();
    if (latest.isEmpty())
        return out;
    out[QStringLiteral("ok")] = true;
    out[QStringLiteral("currentVersion")] = obj.value(QStringLiteral("currentVersion")).toString().trimmed();
    out[QStringLiteral("latestVersion")] = latest;
    out[QStringLiteral("latestTag")] = obj.value(QStringLiteral("latestTag")).toString().trimmed();
    out[QStringLiteral("updateAvailable")] = obj.value(QStringLiteral("updateAvailable")).toBool(false);
    out[QStringLiteral("releaseUrl")] = obj.value(QStringLiteral("releaseUrl")).toString().trimmed();
    out[QStringLiteral("publishedAt")] = obj.value(QStringLiteral("publishedAt")).toString().trimmed();
    out[QStringLiteral("releaseNotes")] = obj.value(QStringLiteral("releaseNotes")).toString().trimmed();
    return out;
}

QVariantMap Backend::parseUnifiedUpdatesJson(const QString &jsonText) {
    QVariantMap out;
    out[QStringLiteral("ok")] = false;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonText.trimmed().toUtf8());
    if (!doc.isObject())
        return out;
    const QJsonObject obj = doc.object();
    const QJsonObject oproObj = obj.value(QStringLiteral("opro")).toObject();
    const QJsonObject sysObj = obj.value(QStringLiteral("system")).toObject();
    if (oproObj.isEmpty() && sysObj.isEmpty())
        return out;

    const QString latest = oproObj.value(QStringLiteral("latestVersion")).toString().trimmed();
    const bool oproAvail = oproObj.value(QStringLiteral("updateAvailable")).toBool(false);
    const int sysCount = qMax(0, sysObj.value(QStringLiteral("count")).toInt(0));
    const QString pm = obj.value(QStringLiteral("packageManager")).toString().trimmed();
    const QString distroPretty = obj.value(QStringLiteral("distroPretty")).toString().trimmed();

    QStringList parts;
    const int repoCount = qMax(0, sysObj.value(QStringLiteral("repoCount")).toInt(0));
    const int aurCount = qMax(0, sysObj.value(QStringLiteral("aurCount")).toInt(0));
    const int flatpakCount = qMax(0, sysObj.value(QStringLiteral("flatpakCount")).toInt(0));
    const int snapCount = qMax(0, sysObj.value(QStringLiteral("snapCount")).toInt(0));
    if (repoCount > 0)
        parts.append(tr("%1 repo").arg(repoCount));
    if (aurCount > 0)
        parts.append(tr("%1 AUR").arg(aurCount));
    if (flatpakCount > 0)
        parts.append(tr("%1 Flatpak").arg(flatpakCount));
    if (snapCount > 0)
        parts.append(tr("%1 Snap").arg(snapCount));
    QString sysSummary = parts.join(QStringLiteral(" · "));
    if (sysSummary.isEmpty() && sysObj.value(QStringLiteral("omarchyUpdate")).toBool(false))
        sysSummary = tr("System update ready");
    if (sysSummary.isEmpty())
        sysSummary = !distroPretty.isEmpty() ? distroPretty : tr("System packages");

    out[QStringLiteral("ok")] = true;
    out[QStringLiteral("latestVersion")] = latest;
    out[QStringLiteral("updateAvailable")] = oproAvail;
    out[QStringLiteral("releaseUrl")] = oproObj.value(QStringLiteral("releaseUrl")).toString().trimmed();
    out[QStringLiteral("releaseNotes")] = oproObj.value(QStringLiteral("releaseNotes")).toString().trimmed();
    out[QStringLiteral("oproError")] = oproObj.value(QStringLiteral("error")).toString().trimmed();
    out[QStringLiteral("systemCount")] = sysObj.value(QStringLiteral("omarchyUpdate")).toBool(false) ? qMax(1, sysCount) : sysCount;
    out[QStringLiteral("packageManager")] = pm;
    out[QStringLiteral("distroPretty")] = distroPretty;
    out[QStringLiteral("systemSummary")] = sysSummary;
    out[QStringLiteral("systemError")] = sysObj.value(QStringLiteral("error")).toString().trimmed();
    return out;
}

QVariantMap Backend::parseUpdateProgressJson(const QString &jsonText) {
    QVariantMap out;
    out[QStringLiteral("ok")] = false;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonText.trimmed().toUtf8());
    if (!doc.isObject())
        return out;
    const QJsonObject obj = doc.object();
    const int pct = qBound(0, obj.value(QStringLiteral("percent")).toInt(0), 100);
    out[QStringLiteral("ok")] = true;
    out[QStringLiteral("running")] = obj.value(QStringLiteral("running")).toBool(false);
    out[QStringLiteral("phase")] = obj.value(QStringLiteral("phase")).toString(QStringLiteral("idle"));
    out[QStringLiteral("percent")] = pct;
    out[QStringLiteral("label")] = obj.value(QStringLiteral("label")).toString();
    out[QStringLiteral("exitCode")] = obj.value(QStringLiteral("exitCode")).toInt(0);
    out[QStringLiteral("error")] = obj.value(QStringLiteral("error")).toString();
    out[QStringLiteral("startedAt")] = static_cast<qint64>(obj.value(QStringLiteral("startedAt")).toDouble(0));
    out[QStringLiteral("finishedAt")] = static_cast<qint64>(obj.value(QStringLiteral("finishedAt")).toDouble(0));
    return out;
}

QString Backend::updateDistroName() const {
    if (m_hasOmarchy)
        return QStringLiteral("Omarchy");
    if (!m_updateDistroName.isEmpty())
        return m_updateDistroName;
    if (!m_distroPretty.isEmpty())
        return m_distroPretty;
    return QStringLiteral("System");
}

QString Backend::updateButtonLabel() const {
    return tr("Update System & Opro");
}

QString Backend::platformLabel() const {
    if (m_hasOmarchy)
        return QStringLiteral("Omarchy %1").arg(m_omarchyVersion);
    if (!m_distroPretty.isEmpty())
        return m_distroPretty;
    return QStringLiteral("Linux");
}

Backend::Backend(QObject *parent)
    : Backend(defaultPaths(), {}, parent) {}

Backend::Backend(Paths paths, CommandRunner runner, QObject *parent)
    : QObject(parent)
    , m_paths(std::move(paths))
    , m_runner(std::move(runner))
    , m_testMode(static_cast<bool>(m_runner)) {
    m_hasOmarchy = QFileInfo::exists(QStringLiteral("/usr/share/omarchy"))
        && qEnvironmentVariable("OPRO_FORCE_NO_OMARCHY") != QLatin1String("1");
    QFile osr(QStringLiteral("/etc/os-release"));
    if (osr.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!osr.atEnd()) {
            const QString line = QString::fromUtf8(osr.readLine()).trimmed();
            if (line.startsWith(QLatin1String("PRETTY_NAME="))) {
                QString val = line.mid(12).trimmed();
                if (val.startsWith(QLatin1Char('"')) && val.endsWith(QLatin1Char('"')) && val.size() >= 2)
                    val = val.mid(1, val.size() - 2);
                m_distroPretty = val;
                break;
            }
        }
    }
    m_revertTimer.setInterval(1000);
    connect(&m_revertTimer, &QTimer::timeout, this, [this]() {
        if (m_revertSecondsRemaining <= 1) {
            revertDisplayChanges();
            return;
        }
        m_revertSecondsRemaining -= 1;
        emit stateChanged();
    });
    m_updateProgressTimer.setInterval(500);
    connect(&m_updateProgressTimer, &QTimer::timeout, this, &Backend::pollUpdateProgress);
    m_updateElapsedTimer.setInterval(1000);
    connect(&m_updateElapsedTimer, &QTimer::timeout, this, [this]() {
        if (m_updateState == QLatin1String("updating")) {
            m_updateElapsedSeconds += 1;
            emit stateChanged();
        }
    });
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

void Backend::reportError(const QString &message) {
    if (!message.trimmed().isEmpty())
        setError(message);
}

void Backend::loadLocalState() {
    const QString preset = readTrimmed(m_paths.configDir + "/opro-preset").toLower();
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

    const QFileInfo bgLink(m_paths.stateDir + "/current/background");
    if (bgLink.exists()) {
        const QString canon = bgLink.canonicalFilePath();
        m_activeWallpaper = canon.isEmpty() ? bgLink.absoluteFilePath() : canon;
    } else {
        m_activeWallpaper.clear();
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
    loadNightLightState();
    loadFeaturesState();
    loadGesturesState();
    loadDisplayProfiles();

    m_backupScheduleFrequency = QStringLiteral("off");
    m_backupScheduleKeepCount = 10;
    const QString schedRaw = readTrimmed(m_paths.configDir + QStringLiteral("/opro-backup-schedule.json"));
    if (!schedRaw.isEmpty()) {
        const QJsonObject schedObj = QJsonDocument::fromJson(schedRaw.toUtf8()).object();
        const QString freq = schedObj.value(QStringLiteral("frequency")).toString(QStringLiteral("off"));
        if (freq == QLatin1String("daily") || freq == QLatin1String("weekly") || freq == QLatin1String("off"))
            m_backupScheduleFrequency = freq;
        m_backupScheduleKeepCount = qBound(1, schedObj.value(QStringLiteral("keepCount")).toInt(10), 100);
    }

    if (m_paths.ufwBinary.isEmpty()) {
        m_firewallState = QStringLiteral("missing");
    } else {
        const QString ufwRaw = readTrimmed(m_paths.ufwConfPath);
        static const QRegularExpression ufwRe(
            R"(^\s*ENABLED\s*=\s*yes\b)",
            QRegularExpression::MultilineOption | QRegularExpression::CaseInsensitiveOption);
        m_firewallState = ufwRe.match(ufwRaw).hasMatch() ? QStringLiteral("active") : QStringLiteral("inactive");
    }
}

void Backend::loadFeaturesState() {
    m_dockMagnification = 1.36;
    m_snapOuterGap = 14;
    m_islandMedia = true;
    m_islandReminders = true;
    m_islandRecording = true;
    m_lockShowMedia = true;
    m_powerConfirmSeconds = 5;
    m_desktopWidgetsEnabled = false;
    m_desktopWidgetsPosition = "top-right";

    QFile f(m_paths.configDir + "/opro-features.json");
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
    if (obj.contains("desktopWidgetsEnabled"))
        m_desktopWidgetsEnabled = obj.value("desktopWidgetsEnabled").toBool(false);
    if (obj.contains("desktopWidgetsPosition")) {
        const QString pos = obj.value("desktopWidgetsPosition").toString("top-right");
        if (pos == "top-left" || pos == "top-right")
            m_desktopWidgetsPosition = pos;
    }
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
    obj["desktopWidgetsEnabled"] = m_desktopWidgetsEnabled;
    obj["desktopWidgetsPosition"] = m_desktopWidgetsPosition;

    QString err;
    if (!writeJsonAtomic(m_paths.configDir + "/opro-features.json", obj, &err)) {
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

void Backend::setDesktopWidgetsEnabled(bool enabled) {
    m_desktopWidgetsEnabled = enabled;
    saveFeaturesState(tr("desktop widgets"));
}

void Backend::setDesktopWidgetsPosition(const QString &pos) {
    const QString cleaned = (pos == "top-left") ? QStringLiteral("top-left") : QStringLiteral("top-right");
    m_desktopWidgetsPosition = cleaned;
    saveFeaturesState(tr("desktop widgets position"));
}

void Backend::loadAutoThemeState() {
    m_autoThemeEnabled = false;
    m_autoDayTheme = QStringLiteral("opro-glass-light");
    m_autoNightTheme = QStringLiteral("opro-glass-dark");
    m_autoDayHour = 7;
    m_autoNightHour = 19;

    QFile f(m_paths.configDir + "/opro-auto-theme.json");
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

void Backend::loadNightLightState() {
    m_nightLightScheduled = false;
    m_nightLightStartHour = 20;
    m_nightLightEndHour = 7;
    m_nightLightTemperature = 4000;

    QFile f(m_paths.configDir + QStringLiteral("/opro-nightlight.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;

    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    m_nightLightScheduled = obj.value(QStringLiteral("scheduled")).toBool(false);
    m_nightLightStartHour = qBound(0, obj.value(QStringLiteral("startHour")).toInt(20), 23);
    m_nightLightEndHour = qBound(0, obj.value(QStringLiteral("endHour")).toInt(7), 23);
    m_nightLightTemperature = qBound(2500, obj.value(QStringLiteral("temperature")).toInt(4000), 5500);
}

void Backend::loadEffectsState() {
    const QString path = m_paths.hyprDir + "/opro-effects.json";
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
    lua += "-- Generated by Opro Settings (Effects & Motion). Safe to delete to restore preset defaults.\n\n";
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
    if (!writeJsonAtomic(m_paths.hyprDir + "/opro-effects.json", obj, &err)
        || !writeTextAtomic(m_paths.hyprDir + "/opro-effects.lua", generateEffectsLua().toUtf8(), &err)) {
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

            const QColor bgColor = palette.colors.value("background", QColor("#11131a"));
            const QColor accentColor = palette.colors.value("accent", QColor("#5e9eff"));
            const QColor fgColor = palette.colors.value("foreground", QColor("#eef2f9"));
            const QColor surfaceColor = palette.colors.value("lighter_background", palette.colors.value("color0", bgColor));
            const QColor secondaryColor = palette.colors.value("color2", palette.colors.value("color6", accentColor));
            const QColor tertiaryColor = palette.colors.value("color4", palette.colors.value("color5", accentColor));

            QString previewPath;
            int wallpaperCount = 0;
            QDir bgDir(entry.filePath() + "/backgrounds");
            if (bgDir.exists()) {
                const QFileInfoList imgs = bgDir.entryInfoList({"*.jpg", "*.jpeg", "*.png", "*.webp"}, QDir::Files, QDir::Name);
                for (const QFileInfo &img : imgs) {
                    if (img.fileName() == QLatin1String("omarchy.webp"))
                        continue;
                    if (previewPath.isEmpty())
                        previewPath = img.absoluteFilePath();
                    wallpaperCount += 1;
                }
            }
            if (previewPath.isEmpty()) {
                for (const QString &ext : {QStringLiteral("png"), QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("webp")}) {
                    const QString cand = entry.filePath() + "/preview." + ext;
                    if (QFileInfo::exists(cand)) {
                        previewPath = cand;
                        break;
                    }
                }
            }

            QVariantMap map;
            map["slug"] = slug;
            map["familyId"] = familyIdForSlug(slug);
            map["name"] = displayNameForSlug(slug);
            map["mode"] = palette.light ? QStringLiteral("light") : QStringLiteral("dark");
            map["accent"] = accentColor.name();
            map["background"] = bgColor.name();
            map["foreground"] = fgColor.name();
            map["surface"] = surfaceColor.name();
            map["secondary"] = secondaryColor.name();
            map["tertiary"] = tertiaryColor.name();
            map["previewPath"] = previewPath;
            map["wallpaperCount"] = wallpaperCount;
            map["path"] = entry.filePath();
            map["isPro"] = slug.startsWith("opro-");
            themes << map;
        }
    }

    auto proRank = [](const QString &slug) -> int {
        if (slug == QStringLiteral("opro-glass-dark")) return 0;
        if (slug == QStringLiteral("opro-glass-light")) return 1;
        if (slug == QStringLiteral("opro-aurora")) return 2;
        if (slug == QStringLiteral("opro-aurora-light")) return 3;
        if (slug == QStringLiteral("opro-sunset")) return 4;
        if (slug == QStringLiteral("opro-sunset-light")) return 5;
        if (slug == QStringLiteral("opro-minimal-dark")) return 6;
        if (slug == QStringLiteral("opro-minimal-light")) return 7;
        if (slug == QStringLiteral("opro-custom")) return 8;
        return 99;
    };

    std::stable_sort(themes.begin(), themes.end(), [&](const QVariant &a, const QVariant &b) {
        const QString sa = a.toMap().value("slug").toString();
        const QString sb = b.toMap().value("slug").toString();
        const bool aPro = a.toMap().value("isPro").toBool();
        const bool bPro = b.toMap().value("isPro").toBool();
        if (aPro != bPro)
            return aPro;
        if (aPro) {
            const int ra = proRank(sa);
            const int rb = proRank(sb);
            if (ra != rb)
                return ra < rb;
        }
        return a.toMap().value("name").toString() < b.toMap().value("name").toString();
    });

    m_availableThemes = themes;

    QMap<QString, QVariantMap> grouped;
    QStringList familyOrderKeys;
    for (const QVariant &v : themes) {
        const QVariantMap item = v.toMap();
        const QString fid = item.value(QStringLiteral("familyId")).toString();
        if (!grouped.contains(fid)) {
            QVariantMap g;
            g[QStringLiteral("familyId")] = fid;
            g[QStringLiteral("name")] = displayNameForSlug(fid);
            g[QStringLiteral("isPro")] = item.value(QStringLiteral("isPro")).toBool();
            g[QStringLiteral("isActive")] = false;
            g[QStringLiteral("activeMode")] = QString();
            g[QStringLiteral("activeSlug")] = QString();
            g[QStringLiteral("wallpaperCount")] = 0;
            grouped.insert(fid, g);
            familyOrderKeys << fid;
        }
        QVariantMap g = grouped.value(fid);
        if (item.value(QStringLiteral("isPro")).toBool())
            g[QStringLiteral("isPro")] = true;
        g[QStringLiteral("wallpaperCount")] = qMax(
            g.value(QStringLiteral("wallpaperCount")).toInt(),
            item.value(QStringLiteral("wallpaperCount")).toInt()
        );
        const bool isLight = (item.value(QStringLiteral("mode")).toString() == QLatin1String("light"));
        if (isLight && !g.contains(QStringLiteral("light")))
            g[QStringLiteral("light")] = makeVariantMap(item, QStringLiteral("light"), fid, true);
        else if (!isLight && !g.contains(QStringLiteral("dark")))
            g[QStringLiteral("dark")] = makeVariantMap(item, QStringLiteral("dark"), fid, true);

        if (item.value(QStringLiteral("slug")).toString() == m_activeTheme) {
            g[QStringLiteral("isActive")] = true;
            g[QStringLiteral("activeMode")] = isLight ? QStringLiteral("light") : QStringLiteral("dark");
            g[QStringLiteral("activeSlug")] = m_activeTheme;
        }
        grouped[fid] = g;
    }

    QVariantList families;
    m_activeThemeFamilyName = displayNameForSlug(familyIdForSlug(m_activeTheme));
    m_activeThemeMode = m_activeTheme.endsWith(QLatin1String("-light")) ? QStringLiteral("light") : QStringLiteral("dark");

    for (const QString &fid : familyOrderKeys) {
        QVariantMap g = grouped.value(fid);
        const bool hasDark = g.contains(QStringLiteral("dark"));
        const bool hasLight = g.contains(QStringLiteral("light"));
        if (!hasDark && hasLight)
            g[QStringLiteral("dark")] = makeVariantMap(g.value(QStringLiteral("light")).toMap(), QStringLiteral("dark"), fid, false);
        else if (!hasLight && hasDark)
            g[QStringLiteral("light")] = makeVariantMap(g.value(QStringLiteral("dark")).toMap(), QStringLiteral("light"), fid, false);

        if (g.value(QStringLiteral("isActive")).toBool()) {
            m_activeThemeFamilyName = g.value(QStringLiteral("name")).toString();
            m_activeThemeMode = g.value(QStringLiteral("activeMode")).toString();
        }
        families << g;
    }

    auto familyRank = [](const QString &fid) -> int {
        if (fid == QLatin1String("opro-glass")) return 0;
        if (fid == QLatin1String("opro-aurora")) return 1;
        if (fid == QLatin1String("opro-sunset")) return 2;
        if (fid == QLatin1String("opro-minimal")) return 3;
        if (fid == QLatin1String("opro-custom")) return 4;
        return 99;
    };
    std::stable_sort(families.begin(), families.end(), [&](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        const bool aPro = ma.value(QStringLiteral("isPro")).toBool();
        const bool bPro = mb.value(QStringLiteral("isPro")).toBool();
        if (aPro != bPro)
            return aPro;
        if (aPro) {
            const int ra = familyRank(ma.value(QStringLiteral("familyId")).toString());
            const int rb = familyRank(mb.value(QStringLiteral("familyId")).toString());
            if (ra != rb)
                return ra < rb;
        }
        return ma.value(QStringLiteral("name")).toString() < mb.value(QStringLiteral("name")).toString();
    });

    m_themeFamilies = families;
}

void Backend::scanWallpapers() {
    QVariantList list;
    const QString slug = m_activeTheme.trimmed().toLower().replace(' ', '-');
    const QStringList themeCandidates = {
        m_paths.userThemesDir + "/" + slug + "/backgrounds",
        m_paths.userThemesDir + "/" + m_activeTheme + "/backgrounds",
        m_paths.stockThemesDir + "/" + slug + "/backgrounds",
        m_paths.stateDir + "/current/theme/backgrounds",
    };

    QStringList dirsToScan;
    for (const QString &dirPath : themeCandidates) {
        if (QDir(dirPath).exists()) {
            dirsToScan << dirPath;
            break;
        }
    }
    if (!slug.isEmpty()) {
        const QString customDir = m_paths.configDir + "/backgrounds/" + slug;
        if (QDir(customDir).exists())
            dirsToScan << customDir;
    }

    QSet<QString> seenCanon;
    const QStringList filters = {"*.jpg", "*.jpeg", "*.png", "*.webp"};
    for (const QString &dirPath : dirsToScan) {
        QDir dir(dirPath);
        for (const QFileInfo &info : dir.entryInfoList(filters, QDir::Files, QDir::Name)) {
            if (info.fileName() == "omarchy.webp")
                continue;
            QString canon = info.canonicalFilePath();
            if (canon.isEmpty())
                canon = info.absoluteFilePath();
            if (seenCanon.contains(canon))
                continue;
            seenCanon.insert(canon);

            QVariantMap item;
            item["path"] = info.absoluteFilePath();
            QString clean = info.completeBaseName();
            clean.remove(QRegularExpression(R"(^\d+-)"));
            clean.replace('-', ' ');
            item["name"] = displayNameForSlug(clean.replace(' ', '-'));
            item["active"] = (!m_activeWallpaper.isEmpty() && canon == m_activeWallpaper);

            const QSize imgSize = QImageReader(info.absoluteFilePath()).size();
            item["resolution"] = imgSize.isValid()
                ? QStringLiteral("%1×%2").arg(imgSize.width()).arg(imgSize.height())
                : QString();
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

    QString effProgram = program;
    QStringList effArgs = args;
    bool parseBrightnessPct = false;
    if (program == QLatin1String("omarchy") && !m_hasOmarchy && QStandardPaths::findExecutable(program).isEmpty()) {
        const QString localExec = QDir::homePath() + QStringLiteral("/.local/bin/opro-exec");
        if (args == QStringList{QStringLiteral("version")}) {
            return;
        } else if (args == QStringList{QStringLiteral("brightness"), QStringLiteral("display")}) {
            effProgram = QStringLiteral("brightnessctl");
            effArgs = {QStringLiteral("-m")};
            parseBrightnessPct = true;
        } else if (args.size() >= 2 && args.at(0) == QLatin1String("toggle") && args.at(1) == QLatin1String("nightlight")) {
            effProgram = QFileInfo::exists(localExec) ? localExec : QStringLiteral("opro-exec");
            effArgs = {QStringLiteral("nightlight"), QStringLiteral("status")};
        } else {
            return;
        }
    }

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [proc, parseBrightnessPct, onDone = std::move(onDone)](int code, QProcess::ExitStatus status) {
                const bool ok = (status == QProcess::NormalExit && code == 0);
                QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
                if (ok && parseBrightnessPct) {
                    const QStringList parts = out.section(QLatin1Char('\n'), 0, 0).split(QLatin1Char(','));
                    if (parts.size() >= 4)
                        out = parts.at(3).trimmed();
                }
                proc->deleteLater();
                onDone(ok, out);
            });
    connect(proc, &QProcess::errorOccurred, this, [proc](QProcess::ProcessError) {
        if (proc->state() == QProcess::NotRunning)
            proc->deleteLater();
    });
    proc->start(effProgram, effArgs);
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

    QString effProgram = program;
    QStringList effArgs = args;
    if (QStandardPaths::findExecutable(program).isEmpty()) {
        const QString localBin = QDir::homePath() + QStringLiteral("/.local/bin");
        auto resolveLocal = [&localBin](const QString &name) -> QString {
            const QString cand = localBin + QLatin1Char('/') + name;
            return QFileInfo::exists(cand) ? cand : name;
        };

        if (program == QLatin1String("omarchy-shell")) {
            effProgram = resolveLocal(QStringLiteral("opro-shell-ipc"));
        } else if (program == QLatin1String("omarchy") && !args.isEmpty()) {
            const QString a0 = args.at(0);
            const QString a1 = args.size() > 1 ? args.at(1) : QString();
            const QString a2 = args.size() > 2 ? args.at(2) : QString();
            const QString a3 = args.size() > 3 ? args.at(3) : QString();
            if (a0 == QLatin1String("theme") && a1 == QLatin1String("set") && !a2.isEmpty()) {
                effProgram = resolveLocal(QStringLiteral("opro-theme"));
                effArgs = {QStringLiteral("set"), a2, QStringLiteral("--standalone")};
            } else if (a0 == QLatin1String("theme") && a1 == QLatin1String("bg") && a2 == QLatin1String("set") && !a3.isEmpty()) {
                effProgram = resolveLocal(QStringLiteral("opro-theme"));
                effArgs = {QStringLiteral("bg-set"), a3};
            } else if (a0 == QLatin1String("theme") && a1 == QLatin1String("bg") && a2 == QLatin1String("next")) {
                effProgram = resolveLocal(QStringLiteral("opro-theme"));
                effArgs = {QStringLiteral("bg-next")};
            } else if (a0 == QLatin1String("refresh") && a1 == QLatin1String("shell")) {
                effProgram = resolveLocal(QStringLiteral("opro-shell-ipc"));
                effArgs = {QStringLiteral("shell"), QStringLiteral("reloadPlugins")};
            } else if (a0 == QLatin1String("bar") && (a1 == QLatin1String("position") || a1 == QLatin1String("background") || a1 == QLatin1String("use") || a1 == QLatin1String("reset"))) {
                QString err;
                const bool ok = updateShellJson([&a1, &a2](QJsonObject &root) {
                    QJsonObject bar = root.value(QStringLiteral("bar")).toObject();
                    if (a1 == QLatin1String("position") && !a2.isEmpty())
                        bar[QStringLiteral("position")] = a2;
                    else if (a1 == QLatin1String("background") && !a2.isEmpty())
                        bar[QStringLiteral("background")] = a2;
                    else if (a1 == QLatin1String("use") && !a2.isEmpty())
                        bar[QStringLiteral("id")] = a2;
                    else if (a1 == QLatin1String("reset"))
                        bar[QStringLiteral("id")] = QStringLiteral("opro.bar");
                    root[QStringLiteral("bar")] = bar;
                }, &err);
                finish(ok, err);
                return;
            } else if (a0 == QLatin1String("dock") && (a1 == QLatin1String("position") || a1 == QLatin1String("visibility") || a1 == QLatin1String("background")) && !a2.isEmpty()) {
                QString err;
                const bool ok = updateShellJson([&a1, &a2](QJsonObject &root) {
                    QJsonObject dock = root.value(QStringLiteral("dock")).toObject();
                    dock[a1] = a2;
                    root[QStringLiteral("dock")] = dock;
                }, &err);
                finish(ok, err);
                return;
            } else if (a0 == QLatin1String("brightness") && a1 == QLatin1String("display") && args.size() >= 3) {
                effProgram = QStringLiteral("brightnessctl");
                effArgs = {QStringLiteral("set"), args.last()};
            } else if (a0 == QLatin1String("toggle") && a1 == QLatin1String("nightlight")) {
                effProgram = resolveLocal(QStringLiteral("opro"));
                effArgs = {QStringLiteral("nightlight"), QStringLiteral("toggle")};
            } else if (a0 == QLatin1String("powerprofiles") && a1 == QLatin1String("set") && a2 == QLatin1String("autodetect") && !a3.isEmpty()) {
                effProgram = QStringLiteral("powerprofilesctl");
                effArgs = {QStringLiteral("set"), a3};
            }
        }
    }

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [proc, effProgram, finish](int code, QProcess::ExitStatus status) {
                const bool ok = (status == QProcess::NormalExit && code == 0);
                const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
                const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
                proc->deleteLater();
                finish(ok, ok ? QString() : OproErrors::humanizeCommandError(code, err, out, QString(), false, effProgram));
            });
    connect(proc, &QProcess::errorOccurred, this, [proc, effProgram, finish](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            proc->deleteLater();
            finish(false, OproErrors::humanizeCommandError(-1, QString(), QString(), QStringLiteral("FailedToStart"), false, effProgram));
        }
    });
    proc->start(effProgram, effArgs);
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

            const QVariantMap parsed = parseDesktopEntry(QString::fromUtf8(f.readAll()), id);
            const QString type = parsed.value("type").toString();
            const bool hidden = parsed.value("hidden").toBool();
            const bool noDisplay = parsed.value("noDisplay").toBool();
            const QString name = parsed.value("name").toString();
            if (hidden || noDisplay || type != QLatin1String("Application") || name.isEmpty()) {
                byId.remove(id);
                continue;
            }
            QVariantMap entry;
            entry["id"] = id;
            entry["desktopFile"] = id + QStringLiteral(".desktop");
            entry["name"] = name;
            entry["genericName"] = parsed.value("genericName").toString();
            entry["keywords"] = parsed.value("keywords").toString();
            entry["comment"] = parsed.value("comment").toString();
            entry["exec"] = parsed.value("exec").toString();
            entry["icon"] = parsed.value("icon").toString();
            entry["mimeTypes"] = parsed.value("mimeTypes").toStringList();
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

void Backend::scanStartupApps() {
    QMap<QString, QVariantMap> entries;
    auto readDirEntries = [&](const QString &dirPath, bool isUserDir) {
        if (dirPath.isEmpty())
            return;
        QDir dir(dirPath);
        if (!dir.exists())
            return;
        for (const QFileInfo &info : dir.entryInfoList({"*.desktop"}, QDir::Files, QDir::Name)) {
            const QString id = info.completeBaseName();
            if (!isValidDesktopId(id))
                continue;
            QFile f(info.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly))
                continue;
            const QVariantMap parsed = parseDesktopEntry(QString::fromUtf8(f.readAll()), id);
            const bool hadSystem = isUserDir && entries.contains(id);
            QVariantMap item = hadSystem ? entries.value(id) : QVariantMap{};

            const QString parsedName = parsed.value("name").toString().trimmed();
            const QString parsedComment = parsed.value("comment").toString().trimmed();
            const QString parsedExec = parsed.value("exec").toString().trimmed();
            if (!parsedName.isEmpty() || !hadSystem)
                item["name"] = parsedName.isEmpty() ? id : parsedName;
            if (!parsedComment.isEmpty() || !hadSystem)
                item["comment"] = parsedComment;
            if (!parsedExec.isEmpty() || !hadSystem)
                item["exec"] = parsedExec;

            const bool hidden = parsed.value("hidden").toBool();
            const bool autostartDisabled = parsed.contains("autostartEnabled") && !parsed.value("autostartEnabled").toBool();
            item["id"] = id;
            item["enabled"] = !(hidden || autostartDisabled);
            item["source"] = isUserDir ? (hadSystem ? QStringLiteral("override") : QStringLiteral("user"))
                                       : QStringLiteral("system");
            item["removable"] = isUserDir && !hadSystem;
            item["filePath"] = info.absoluteFilePath();
            entries[id] = item;
        }
    };

    readDirEntries(m_paths.systemAutostartDir, false);
    readDirEntries(m_paths.userAutostartDir, true);

    QVariantList list;
    list.reserve(entries.size());
    for (const auto &item : std::as_const(entries))
        list << item;
    std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
    });
    m_startupApps = list;
}

namespace {
struct AssocCategoryDef {
    const char *id;
    const char *primaryMime;
    QStringList mimeTypes;
};

QList<AssocCategoryDef> fileAssocCategories() {
    return {
        {"files", "inode/directory", {"inode/directory"}},
        {"images", "image/png", {"image/png", "image/jpeg", "image/webp", "image/gif", "image/svg+xml", "image/bmp", "image/tiff", "image/avif"}},
        {"video", "video/mp4", {"video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo", "video/mpeg"}},
        {"audio", "audio/mpeg", {"audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/mp4"}},
        {"pdf", "application/pdf", {"application/pdf"}},
        {"markdown", "text/markdown", {"text/markdown", "text/x-markdown"}},
        {"text", "text/plain", {"text/plain", "application/json", "application/xml", "text/x-shellscript", "application/toml"}},
        {"email", "x-scheme-handler/mailto", {"x-scheme-handler/mailto"}}
    };
}

bool desktopMatchesCategory(const QStringList &appMimes, const QStringList &catMimes) {
    for (const QString &appMime : appMimes) {
        const QString clean = appMime.trimmed().toLower();
        if (clean.isEmpty())
            continue;
        if (catMimes.contains(clean))
            return true;
        if (clean.endsWith(QLatin1String("/*"))) {
            const QString prefix = clean.left(clean.size() - 1);
            for (const QString &cm : catMimes) {
                if (cm.startsWith(prefix))
                    return true;
            }
        }
    }
    return false;
}
} // namespace

void Backend::loadFileAssociations() {
    QMap<QString, QString> merged;
    if (!m_paths.systemMimeAppsPath.isEmpty()) {
        QFile sysFile(m_paths.systemMimeAppsPath);
        if (sysFile.open(QIODevice::ReadOnly)) {
            const auto sysDefaults = parseMimeAppsDefaults(QString::fromUtf8(sysFile.readAll()));
            for (auto it = sysDefaults.begin(); it != sysDefaults.end(); ++it)
                merged.insert(it.key(), it.value());
        }
    }
    if (!m_paths.userMimeAppsPath.isEmpty()) {
        QFile usrFile(m_paths.userMimeAppsPath);
        if (usrFile.open(QIODevice::ReadOnly)) {
            const auto usrDefaults = parseMimeAppsDefaults(QString::fromUtf8(usrFile.readAll()));
            for (auto it = usrDefaults.begin(); it != usrDefaults.end(); ++it)
                merged.insert(it.key(), it.value());
        }
    }

    QMap<QString, QString> desktopToName;
    for (const QVariant &v : std::as_const(m_installedApps)) {
        const QVariantMap m = v.toMap();
        desktopToName.insert(m.value("desktopFile").toString(), m.value("name").toString());
    }

    QVariantList result;
    const auto categories = fileAssocCategories();
    for (const AssocCategoryDef &cat : categories) {
        QString currentDesktopId;
        for (const QString &mime : cat.mimeTypes) {
            if (merged.contains(mime)) {
                currentDesktopId = merged.value(mime);
                break;
            }
        }

        QVariantList candidates;
        QSet<QString> seenDesktops;
        for (const QVariant &v : std::as_const(m_installedApps)) {
            const QVariantMap app = v.toMap();
            const QString desktopFile = app.value("desktopFile").toString();
            const QStringList appMimes = app.value("mimeTypes").toStringList();
            if (!desktopMatchesCategory(appMimes, cat.mimeTypes))
                continue;
            if (desktopFile.isEmpty() || seenDesktops.contains(desktopFile))
                continue;
            seenDesktops.insert(desktopFile);
            QVariantMap cand;
            cand["desktopId"] = desktopFile;
            cand["name"] = app.value("name").toString();
            candidates.append(cand);
        }

        if (!currentDesktopId.isEmpty() && !seenDesktops.contains(currentDesktopId)) {
            seenDesktops.insert(currentDesktopId);
            QVariantMap curCand;
            curCand["desktopId"] = currentDesktopId;
            QString curName = desktopToName.value(currentDesktopId);
            if (curName.isEmpty()) {
                curName = currentDesktopId;
                if (curName.endsWith(QLatin1String(".desktop")))
                    curName.chop(8);
            }
            curCand["name"] = curName;
            candidates.append(curCand);
        }

        std::sort(candidates.begin(), candidates.end(), [](const QVariant &a, const QVariant &b) {
            return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
        });

        QString currentName = desktopToName.value(currentDesktopId);
        if (currentName.isEmpty() && !currentDesktopId.isEmpty()) {
            currentName = currentDesktopId;
            if (currentName.endsWith(QLatin1String(".desktop")))
                currentName.chop(8);
        }

        QVariantMap item;
        item["id"] = QString::fromLatin1(cat.id);
        item["primaryMime"] = QString::fromLatin1(cat.primaryMime);
        item["mimeTypes"] = cat.mimeTypes;
        item["currentDesktopId"] = currentDesktopId;
        item["currentName"] = currentName;
        item["candidates"] = candidates;
        result.append(item);
    }

    m_fileAssociations = result;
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
    scanStartupApps();
    loadFileAssociations();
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
    queryAsync("hyprctl", {"monitors", "all", "-j"}, [this](bool ok, const QString &out) {
        if (!ok || out.isEmpty())
            return;
        loadMonitorsFromJson(out.toUtf8());
    });
    queryAsync("omarchy", {"toggle", "nightlight", "--status"}, [this](bool ok, const QString &out) {
        if (!ok || out.isEmpty())
            return;
        const QJsonDocument doc = QJsonDocument::fromJson(out.toUtf8());
        if (doc.isObject() && doc.object().contains(QStringLiteral("enabled"))) {
            const bool en = doc.object().value(QStringLiteral("enabled")).toBool(false);
            if (m_nightLightEnabled != en) {
                m_nightLightEnabled = en;
                emit stateChanged();
            }
        }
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
    m_activeBarId = "opro.bar";
    emit stateChanged();

    runCommand(m_paths.presetCli, {"apply", clean}, tr("desktop layout"));
}

void Backend::setTheme(const QString &slug) {
    const QString clean = slug.trimmed();
    if (clean.isEmpty())
        return;
    m_activeTheme = clean;
    scanThemes();
    scanWallpapers();
    emit stateChanged();
    if (!m_testMode && QStandardPaths::findExecutable(QStringLiteral("omarchy")).isEmpty()) {
        runCommand(QStringLiteral("opro-theme"), {QStringLiteral("set"), clean}, tr("theme"));
    } else {
        runCommand("omarchy", {"theme", "set", clean}, tr("theme"));
    }
}

void Backend::setThemeVariant(const QString &familyId, const QString &targetMode) {
    const QString cleanFamily = familyIdForSlug(familyId);
    const QString cleanMode = normalizeChoice(targetMode, {"dark", "light"}, "dark");
    if (cleanFamily.isEmpty())
        return;

    QVariantMap found;
    for (const QVariant &v : std::as_const(m_themeFamilies)) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("familyId")).toString() == cleanFamily) {
            found = m;
            break;
        }
    }
    if (found.isEmpty()) {
        setTheme(cleanFamily);
        return;
    }

    const QVariantMap targetVar = found.value(cleanMode).toMap();
    if (targetVar.value(QStringLiteral("exists")).toBool()) {
        setTheme(targetVar.value(QStringLiteral("slug")).toString());
        return;
    }

    const QVariantMap oppositeVar = found.value(cleanMode == QLatin1String("light") ? QStringLiteral("dark") : QStringLiteral("light")).toMap();
    const QString sourcePath = oppositeVar.value(QStringLiteral("path")).toString();
    const QString colorsPath = sourcePath.isEmpty() ? QString() : (sourcePath + QStringLiteral("/colors.toml"));
    const Theme::Palette palette = (!colorsPath.isEmpty() && QFileInfo::exists(colorsPath))
        ? Theme::readThemeColors(colorsPath)
        : Theme::Palette{};

    const bool isLight = (cleanMode == QLatin1String("light"));
    const QString oppAcc = oppositeVar.value(QStringLiteral("accent")).toString();
    const QColor accSrc = palette.colors.value(QStringLiteral("accent"),
        QColor(oppAcc.isEmpty() ? QStringLiteral("#5e9eff") : oppAcc));
    const QColor bg = tintedSurfaceColor(accSrc, isLight ? 0.965 : 0.085);
    const QColor darkBg = tintedSurfaceColor(accSrc, isLight ? 0.920 : 0.060);
    const QColor darkerBg = tintedSurfaceColor(accSrc, isLight ? 0.875 : 0.040);
    const QColor lighterBg = isLight ? QColor("#ffffff") : tintedSurfaceColor(accSrc, 0.135);
    const QColor fg = adjustHslColor(accSrc, isLight ? 0.14 : 0.93, 0.06, 0.25);
    const QColor darkFg = adjustHslColor(accSrc, isLight ? 0.34 : 0.65, 0.05, 0.22);
    const QColor lightFg = adjustHslColor(accSrc, isLight ? 0.22 : 0.82, 0.06, 0.24);
    const QColor brightFg = isLight ? adjustHslColor(accSrc, 0.08, 0.08, 0.22) : QColor("#ffffff");
    const QColor muted = adjustHslColor(accSrc, isLight ? 0.48 : 0.46, 0.05, 0.18);
    const QColor acc = adjustHslColor(accSrc, isLight ? 0.44 : 0.64, 0.55, 0.92);
    const QColor selection = blendColor(acc, bg, isLight ? 0.20 : 0.25);

    auto ansiCol = [&](const char *key, const char *fb, double ll, double dl) -> QColor {
        const QColor c = palette.colors.value(QLatin1String(key), QColor(fb));
        return adjustHslColor(c, isLight ? ll : dl, 0.45, 0.92);
    };
    const QColor red = ansiCol("red", "#e05263", 0.46, 0.66);
    const QColor yellow = ansiCol("yellow", "#d4a72c", 0.36, 0.68);
    const QColor orange = ansiCol("orange", "#e67e45", 0.44, 0.66);
    const QColor green = ansiCol("green", "#2bb673", 0.38, 0.64);
    const QColor cyan = ansiCol("cyan", "#1fa3b8", 0.38, 0.66);
    const QColor blue = ansiCol("blue", accSrc.name().toLatin1().constData(), 0.45, 0.66);
    const QColor magenta = ansiCol("magenta", "#9b6bff", 0.48, 0.70);
    const QColor brown = ansiCol("brown", "#8a6858", 0.38, 0.58);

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
        "blue = \"%18\"\n"
        "magenta = \"%19\"\n"
        "brown = \"%20\"\n\n"
        "bright_red = \"%21\"\n"
        "bright_yellow = \"%22\"\n"
        "bright_green = \"%23\"\n"
        "bright_cyan = \"%24\"\n"
        "bright_blue = \"%25\"\n"
        "bright_magenta = \"%26\"\n\n"
        "icon_mark = \"%2\"\n")
        .arg(cleanMode, acc.name(), selection.name(), muted.name(),
             bg.name(), darkBg.name(), darkerBg.name(), lighterBg.name(),
             fg.name(), darkFg.name(), lightFg.name(), brightFg.name(),
             red.name(), yellow.name(), orange.name(), green.name(),
             cyan.name(), blue.name(), magenta.name(), brown.name(),
             adjustHslColor(red, isLight ? 0.52 : 0.74, 0.50, 0.95).name(),
             adjustHslColor(yellow, isLight ? 0.42 : 0.76, 0.50, 0.95).name(),
             adjustHslColor(green, isLight ? 0.44 : 0.72, 0.50, 0.95).name(),
             adjustHslColor(cyan, isLight ? 0.44 : 0.74, 0.50, 0.95).name(),
             adjustHslColor(blue, isLight ? 0.50 : 0.74, 0.50, 0.95).name(),
             adjustHslColor(magenta, isLight ? 0.54 : 0.78, 0.50, 0.95).name());

    const QString targetSlug = cleanFamily + QLatin1Char('-') + cleanMode;
    const QString targetDir = m_paths.userThemesDir + QLatin1Char('/') + targetSlug;
    QString err;
    if (!writeTextAtomic(targetDir + QStringLiteral("/colors.toml"), colorsToml.toUtf8(), &err)) {
        setError(tr("Failed to save theme variant: %1").arg(err));
        return;
    }

    const QString lightMarker = targetDir + QStringLiteral("/light.mode");
    if (isLight) {
        QString markerErr;
        writeTextAtomic(lightMarker, QByteArray(), &markerErr);
    } else {
        QFile::remove(lightMarker);
    }

    if (!sourcePath.isEmpty())
        linkOrCopyDirectoryImages(sourcePath + QStringLiteral("/backgrounds"), targetDir + QStringLiteral("/backgrounds"));

    setTheme(targetSlug);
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
        "# Pro Custom — Generated by Opro Settings (%1 / %2).\n\n"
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

    const QString customDir = m_paths.userThemesDir + "/opro-custom";
    QString err;
    if (!writeTextAtomic(customDir + "/colors.toml", colorsToml.toUtf8(), &err)
        || !writeTextAtomic(customDir + "/shell.toml", shellToml.toUtf8(), &err)) {
        setError(tr("Failed to save custom theme: %1").arg(err));
        return;
    }

    const QString customBgDir = customDir + "/backgrounds";
    if (QDir(customBgDir).entryInfoList({"*.jpg", "*.jpeg", "*.png", "*.webp"}, QDir::Files).isEmpty()) {
        const QString baseSlug = isLight ? "opro-glass-light" : "opro-glass-dark";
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

    m_activeTheme = QStringLiteral("opro-custom");
    scanThemes();
    scanWallpapers();
    emit stateChanged();
    runCommand("omarchy", {"theme", "set", "opro-custom"}, tr("custom theme"));
}

void Backend::setWallpaper(const QString &path) {
    const QString trimmed = path.trimmed();
    if (trimmed.isEmpty())
        return;
    const QFileInfo info(trimmed);
    const QString canon = info.canonicalFilePath();
    m_activeWallpaper = canon.isEmpty() ? trimmed : canon;
    scanWallpapers();
    emit stateChanged();
    runCommand("omarchy", {"theme", "bg", "set", trimmed}, tr("wallpaper"));
}

void Backend::nextWallpaper() {
    runCommand("omarchy", {"theme", "bg", "next"}, tr("wallpaper"));
}

void Backend::importCustomWallpaper(const QString &sourcePath) {
    const QString src = sourcePath.trimmed();
    if (src.isEmpty())
        return;

    const QFileInfo info(src);
    const QString ext = info.suffix().toLower();
    static const QStringList allowedExts = {"jpg", "jpeg", "png", "webp"};
    if (!info.exists() || !info.isFile() || !allowedExts.contains(ext)) {
        setError(tr("Please choose a PNG, JPG, or WebP image."));
        return;
    }

    QString slug = m_activeTheme.trimmed().toLower().replace(' ', '-');
    slug.remove(QRegularExpression(R"([^a-z0-9_-])"));
    if (slug.isEmpty())
        slug = QStringLiteral("opro-glass-dark");

    QString baseName = info.completeBaseName();
    baseName.replace(QRegularExpression(R"([^A-Za-z0-9._-])"), "-");
    if (baseName.isEmpty())
        baseName = QStringLiteral("custom-wallpaper");

    const QString targetPath = m_paths.configDir + "/backgrounds/" + slug + "/" + baseName + "." + ext;
    QString err;
    if (!copyFileAtomic(info.absoluteFilePath(), targetPath, &err)) {
        setError(tr("Could not save custom wallpaper: %1").arg(err));
        return;
    }

    const QFileInfo dstInfo(targetPath);
    const QString canon = dstInfo.canonicalFilePath();
    m_activeWallpaper = canon.isEmpty() ? dstInfo.absoluteFilePath() : canon;
    scanWallpapers();
    emit stateChanged();
    setWallpaper(targetPath);
}

void Backend::openVisualThemePicker() {
    runCommand("omarchy-shell", {"shell", "summon", "opro.image-picker", R"({"source":"themes"})"}, tr("theme gallery"));
}

void Backend::openVisualWallpaperPicker() {
    runCommand("omarchy-shell", {"shell", "summon", "opro.image-picker", R"({"source":"backgrounds"})"}, tr("wallpaper gallery"));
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
    QFile::remove(m_paths.hyprDir + "/opro-effects.json");
    QFile::remove(m_paths.hyprDir + "/opro-effects.lua");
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
    if (clean != "opro.bar" && clean != "omarchy.bar")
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

void Backend::setNightLightSchedule(bool scheduled, int startHour, int endHour, int temperature) {
    const int cleanStart = qBound(0, startHour, 23);
    int cleanEnd = qBound(0, endHour, 23);
    if (cleanStart == cleanEnd)
        cleanEnd = (cleanStart + 12) % 24;
    const int cleanTemp = qBound(2500, temperature, 5500);

    m_nightLightScheduled = scheduled;
    m_nightLightStartHour = cleanStart;
    m_nightLightEndHour = cleanEnd;
    m_nightLightTemperature = cleanTemp;

    QJsonObject obj;
    obj.insert(QStringLiteral("scheduled"), m_nightLightScheduled);
    obj.insert(QStringLiteral("startHour"), m_nightLightStartHour);
    obj.insert(QStringLiteral("endHour"), m_nightLightEndHour);
    obj.insert(QStringLiteral("temperature"), m_nightLightTemperature);

    QString err;
    if (!writeJsonAtomic(m_paths.configDir + QStringLiteral("/opro-nightlight.json"), obj, &err)) {
        setError(err);
        return;
    }

    const QString sunsetConf = m_paths.hyprDir + QStringLiteral("/hyprsunset.conf");
    if (QFileInfo::exists(sunsetConf) && !QFileInfo::exists(sunsetConf + QStringLiteral(".pre-opro")))
        copyFileAtomic(sunsetConf, sunsetConf + QStringLiteral(".pre-opro"), &err);

    const QString sunsetLua = m_paths.hyprDir + QStringLiteral("/opro-nightlight.lua");
    if (m_nightLightScheduled) {
        const QString confBody = QStringLiteral(
            "# Managed by Opro Night Light Schedule\n"
            "profile {\n"
            "    time = %1:00\n"
            "    identity = true\n"
            "}\n\n"
            "profile {\n"
            "    time = %2:00\n"
            "    temperature = %3\n"
            "}\n")
            .arg(m_nightLightEndHour, 2, 10, QChar('0'))
            .arg(m_nightLightStartHour, 2, 10, QChar('0'))
            .arg(m_nightLightTemperature);
        if (!writeTextAtomic(sunsetConf, confBody.toUtf8(), &err)
            || !writeTextAtomic(sunsetLua, QByteArrayLiteral("-- Managed by Opro Night Light Schedule\nif o and o.launch_on_start then o.launch_on_start(\"hyprsunset\") else hl.on(\"hyprland.start\", function() hl.exec_cmd(\"hyprsunset\") end) end\n"), &err)) {
            setError(err);
            return;
        }
    } else {
        const QByteArray offConf(
            "# Makes hyprsunset do nothing to the screen by default\n"
            "profile {\n"
            "    time = 07:00\n"
            "    identity = true\n"
            "}\n");
        if (!writeTextAtomic(sunsetConf, offConf, &err)
            || !writeTextAtomic(sunsetLua, QByteArrayLiteral("-- Opro Night Light schedule disabled\n"), &err)) {
            setError(err);
            return;
        }
    }

    emit stateChanged();

    const QString localBin = QDir::homePath() + QStringLiteral("/.local/bin/opro");
    const QString cli = (!m_testMode && QFileInfo::exists(localBin)) ? localBin : QStringLiteral("opro");
    if (m_nightLightScheduled) {
        runCommand(cli, {
            QStringLiteral("nightlight"), QStringLiteral("enable"),
            QStringLiteral("--start"), QString::number(m_nightLightStartHour),
            QStringLiteral("--end"), QString::number(m_nightLightEndHour),
            QStringLiteral("--temp"), QString::number(m_nightLightTemperature)
        }, tr("night light schedule"));
    } else {
        runCommand(cli, {QStringLiteral("nightlight"), QStringLiteral("disable")}, tr("night light schedule"));
    }
}

void Backend::applyNightLightScheduleNow() {
    const QString localBin = QDir::homePath() + QStringLiteral("/.local/bin/opro");
    const QString cli = (!m_testMode && QFileInfo::exists(localBin)) ? localBin : QStringLiteral("opro");
    runCommand(cli, {QStringLiteral("nightlight"), QStringLiteral("apply")}, tr("night light schedule"));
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

namespace {
QString sanitizeDesktopValue(const QString &raw) {
    QString clean = raw;
    clean.replace('\r', ' ');
    clean.replace('\n', ' ');
    for (int i = 0; i < clean.size(); ++i) {
        if (clean.at(i).unicode() < 0x20 && clean.at(i) != '\t')
            clean[i] = ' ';
    }
    return clean.trimmed();
}

QString upsertDesktopAutostartFlags(const QString &existingContent, const QString &fallbackName,
                                      const QString &fallbackExec, bool enabled) {
    QString normalized = existingContent;
    normalized.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    QStringList lines = normalized.split('\n');
    if (lines.isEmpty() || existingContent.trimmed().isEmpty()) {
        lines = {
            QStringLiteral("[Desktop Entry]"),
            QStringLiteral("Type=Application"),
            QStringLiteral("Name=%1").arg(sanitizeDesktopValue(fallbackName)),
            QStringLiteral("Exec=%1").arg(sanitizeDesktopValue(fallbackExec)),
            QStringLiteral("Hidden=%1").arg(enabled ? QStringLiteral("false") : QStringLiteral("true")),
            QStringLiteral("X-GNOME-Autostart-enabled=%1").arg(enabled ? QStringLiteral("true") : QStringLiteral("false"))
        };
        return lines.join('\n') + QStringLiteral("\n");
    }

    QStringList out;
    bool inDesktopEntry = false;
    bool sawDesktopEntry = false;
    bool wroteHidden = false;
    bool wroteAutostart = false;

    for (const QString &rawLine : lines) {
        const QString trimmed = rawLine.trimmed();
        if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
            if (inDesktopEntry) {
                if (!wroteHidden)
                    out << QStringLiteral("Hidden=%1").arg(enabled ? QStringLiteral("false") : QStringLiteral("true"));
                if (!wroteAutostart)
                    out << QStringLiteral("X-GNOME-Autostart-enabled=%1").arg(enabled ? QStringLiteral("true") : QStringLiteral("false"));
                wroteHidden = true;
                wroteAutostart = true;
            }
            inDesktopEntry = (trimmed == QLatin1String("[Desktop Entry]"));
            if (inDesktopEntry)
                sawDesktopEntry = true;
            out << rawLine;
            continue;
        }
        if (inDesktopEntry) {
            if (trimmed.startsWith(QLatin1String("Hidden="), Qt::CaseInsensitive)) {
                if (!wroteHidden) {
                    out << QStringLiteral("Hidden=%1").arg(enabled ? QStringLiteral("false") : QStringLiteral("true"));
                    wroteHidden = true;
                }
                continue;
            }
            if (trimmed.startsWith(QLatin1String("X-GNOME-Autostart-enabled="), Qt::CaseInsensitive)) {
                if (!wroteAutostart) {
                    out << QStringLiteral("X-GNOME-Autostart-enabled=%1").arg(enabled ? QStringLiteral("true") : QStringLiteral("false"));
                    wroteAutostart = true;
                }
                continue;
            }
        }
        out << rawLine;
    }

    if (sawDesktopEntry && inDesktopEntry) {
        if (!wroteHidden)
            out << QStringLiteral("Hidden=%1").arg(enabled ? QStringLiteral("false") : QStringLiteral("true"));
        if (!wroteAutostart)
            out << QStringLiteral("X-GNOME-Autostart-enabled=%1").arg(enabled ? QStringLiteral("true") : QStringLiteral("false"));
    } else if (!sawDesktopEntry) {
        QStringList prefixed = {
            QStringLiteral("[Desktop Entry]"),
            QStringLiteral("Type=Application"),
            QStringLiteral("Name=%1").arg(sanitizeDesktopValue(fallbackName)),
            QStringLiteral("Exec=%1").arg(sanitizeDesktopValue(fallbackExec)),
            QStringLiteral("Hidden=%1").arg(enabled ? QStringLiteral("false") : QStringLiteral("true")),
            QStringLiteral("X-GNOME-Autostart-enabled=%1").arg(enabled ? QStringLiteral("true") : QStringLiteral("false"))
        };
        return prefixed.join('\n') + QStringLiteral("\n");
    }

    while (!out.isEmpty() && out.last().isEmpty())
        out.removeLast();
    return out.join('\n') + QStringLiteral("\n");
}
} // namespace

bool Backend::isValidDesktopId(const QString &id) {
    if (id.isEmpty() || id.contains(QStringLiteral("..")) || id.contains('/'))
        return false;
    static const QRegularExpression re(QStringLiteral("^[A-Za-z0-9._-]+$"));
    return re.match(id).hasMatch();
}

QVariantMap Backend::parseDesktopEntry(const QString &content, const QString &fallbackId) {
    QVariantMap out;
    bool inDesktopEntry = false;
    bool hidden = false;
    bool noDisplay = false;
    bool hasAutostartEnabled = false;
    bool autostartEnabled = true;
    QString type;
    QString name;
    QString genericName;
    QString keywords;
    QString comment;
    QString exec;
    QString icon;
    QStringList mimeTypes;

    QString normalized = content;
    normalized.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    for (const QString &rawLine : normalized.split('\n')) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty() || line.startsWith('#'))
            continue;
        if (line.startsWith('[') && line.endsWith(']')) {
            inDesktopEntry = (line == QLatin1String("[Desktop Entry]"));
            continue;
        }
        if (!inDesktopEntry)
            continue;

        const int eq = line.indexOf('=');
        if (eq <= 0)
            continue;
        const QString key = line.left(eq).trimmed();
        const QString val = line.mid(eq + 1).trimmed();

        if (key == QLatin1String("Type"))
            type = val;
        else if (key == QLatin1String("Name") && name.isEmpty())
            name = val;
        else if (key == QLatin1String("GenericName") && genericName.isEmpty())
            genericName = val;
        else if (key == QLatin1String("Keywords") && keywords.isEmpty()) {
            QString kw = val;
            kw.replace(';', ' ');
            keywords = kw.trimmed();
        } else if (key == QLatin1String("Comment") && comment.isEmpty())
            comment = val;
        else if (key == QLatin1String("Exec") && exec.isEmpty())
            exec = val;
        else if (key == QLatin1String("Icon") && icon.isEmpty())
            icon = val;
        else if (key == QLatin1String("Hidden"))
            hidden = (val.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
        else if (key == QLatin1String("NoDisplay"))
            noDisplay = (val.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
        else if (key.compare(QLatin1String("X-GNOME-Autostart-enabled"), Qt::CaseInsensitive) == 0) {
            hasAutostartEnabled = true;
            autostartEnabled = (val.compare(QLatin1String("false"), Qt::CaseInsensitive) != 0);
        } else if (key == QLatin1String("MimeType")) {
            for (const QString &part : val.split(';', Qt::SkipEmptyParts)) {
                const QString m = part.trimmed().toLower();
                if (!m.isEmpty())
                    mimeTypes.append(m);
            }
        }
    }

    out["id"] = fallbackId;
    out["type"] = type;
    out["name"] = name;
    out["genericName"] = genericName;
    out["keywords"] = keywords;
    out["comment"] = comment;
    out["exec"] = exec;
    out["icon"] = icon;
    out["hidden"] = hidden;
    out["noDisplay"] = noDisplay;
    if (hasAutostartEnabled)
        out["autostartEnabled"] = autostartEnabled;
    out["mimeTypes"] = mimeTypes;
    return out;
}

QMap<QString, QString> Backend::parseMimeAppsDefaults(const QString &content) {
    QMap<QString, QString> defaults;
    bool inDefaults = false;
    QString normalized = content;
    normalized.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    for (const QString &rawLine : normalized.split('\n')) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty() || line.startsWith('#'))
            continue;
        if (line.startsWith('[') && line.endsWith(']')) {
            inDefaults = (line == QLatin1String("[Default Applications]"));
            continue;
        }
        if (!inDefaults)
            continue;
        const int eq = line.indexOf('=');
        if (eq <= 0)
            continue;
        const QString mime = line.left(eq).trimmed().toLower();
        const QString rhs = line.mid(eq + 1).trimmed();
        for (const QString &candidate : rhs.split(';', Qt::SkipEmptyParts)) {
            const QString clean = candidate.trimmed();
            if (!clean.isEmpty()) {
                defaults.insert(mime, clean);
                break;
            }
        }
    }
    return defaults;
}

QString Backend::updateMimeAppsContent(const QString &existing, const QStringList &mimeTypes, const QString &desktopFile) {
    QString normalized = existing;
    normalized.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    QStringList lines = normalized.isEmpty() ? QStringList{} : normalized.split('\n');
    while (!lines.isEmpty() && lines.last().isEmpty())
        lines.removeLast();

    QSet<QString> targetMimes;
    QStringList orderedMimes;
    for (const QString &m : mimeTypes) {
        const QString clean = m.trimmed().toLower();
        if (!clean.isEmpty() && !targetMimes.contains(clean)) {
            targetMimes.insert(clean);
            orderedMimes.append(clean);
        }
    }

    QStringList out;
    QSet<QString> written;
    bool inDefaults = false;
    bool sawDefaults = false;

    auto appendRemaining = [&]() {
        for (const QString &mime : orderedMimes) {
            if (!written.contains(mime)) {
                out << QStringLiteral("%1=%2").arg(mime, desktopFile);
                written.insert(mime);
            }
        }
    };

    for (const QString &rawLine : lines) {
        const QString trimmed = rawLine.trimmed();
        if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
            if (inDefaults)
                appendRemaining();
            inDefaults = (trimmed == QLatin1String("[Default Applications]"));
            if (inDefaults)
                sawDefaults = true;
            out << rawLine;
            continue;
        }
        if (inDefaults && !trimmed.isEmpty() && !trimmed.startsWith('#')) {
            const int eq = trimmed.indexOf('=');
            if (eq > 0) {
                const QString key = trimmed.left(eq).trimmed().toLower();
                if (targetMimes.contains(key)) {
                    if (!written.contains(key)) {
                        out << QStringLiteral("%1=%2").arg(key, desktopFile);
                        written.insert(key);
                    }
                    continue;
                }
            }
        }
        out << rawLine;
    }

    if (inDefaults) {
        appendRemaining();
    } else if (!sawDefaults) {
        if (!out.isEmpty() && !out.last().isEmpty())
            out << QString();
        out << QStringLiteral("[Default Applications]");
        appendRemaining();
    }

    return out.join('\n') + QStringLiteral("\n");
}

void Backend::setStartupAppEnabled(const QString &id, bool enabled) {
    if (!isValidDesktopId(id) || m_paths.userAutostartDir.isEmpty()) {
        setError(tr("Invalid startup entry ID: %1").arg(id));
        return;
    }

    QVariantMap target;
    for (const QVariant &v : std::as_const(m_startupApps)) {
        const QVariantMap item = v.toMap();
        if (item.value("id").toString() == id) {
            target = item;
            break;
        }
    }
    if (target.isEmpty()) {
        setError(tr("Startup entry not found: %1").arg(id));
        return;
    }

    QString existingContent;
    QFile existingFile(target.value("filePath").toString());
    if (existingFile.open(QIODevice::ReadOnly))
        existingContent = QString::fromUtf8(existingFile.readAll());

    const QString name = target.value("name").toString().isEmpty() ? id : target.value("name").toString();
    const QString updated = upsertDesktopAutostartFlags(existingContent, name, target.value("exec").toString(), enabled);
    QString err;
    const QString destPath = m_paths.userAutostartDir + "/" + id + QStringLiteral(".desktop");
    if (!writeTextAtomic(destPath, updated.toUtf8(), &err)) {
        setError(tr("Failed to save startup entry: %1").arg(err));
        return;
    }

    scanStartupApps();
    setStatus(enabled ? tr("Enabled %1 at login").arg(name) : tr("Disabled %1 at login").arg(name));
    emit stateChanged();
}

void Backend::addStartupAppFromInstalled(const QString &desktopId) {
    if (!isValidDesktopId(desktopId) || m_paths.userAutostartDir.isEmpty()) {
        setError(tr("Invalid application ID: %1").arg(desktopId));
        return;
    }

    QString srcPath;
    for (const QString &dirPath : std::as_const(m_paths.applicationsDirs)) {
        const QString cand = dirPath + "/" + desktopId + QStringLiteral(".desktop");
        if (QFileInfo::exists(cand)) {
            srcPath = cand;
            break;
        }
    }
    if (srcPath.isEmpty()) {
        setError(tr("Application entry not found: %1").arg(desktopId));
        return;
    }

    QFile srcFile(srcPath);
    if (!srcFile.open(QIODevice::ReadOnly)) {
        setError(tr("Could not read application entry: %1").arg(srcFile.errorString()));
        return;
    }
    const QVariantMap parsed = parseDesktopEntry(QString::fromUtf8(srcFile.readAll()), desktopId);
    const QString name = sanitizeDesktopValue(parsed.value("name").toString().isEmpty() ? desktopId : parsed.value("name").toString());
    const QString comment = sanitizeDesktopValue(parsed.value("comment").toString());
    const QString exec = sanitizeDesktopValue(parsed.value("exec").toString());
    const QString icon = sanitizeDesktopValue(parsed.value("icon").toString());
    if (exec.isEmpty()) {
        setError(tr("Selected application has no executable command."));
        return;
    }

    QStringList lines = {
        QStringLiteral("[Desktop Entry]"),
        QStringLiteral("Type=Application"),
        QStringLiteral("Name=%1").arg(name)
    };
    if (!comment.isEmpty())
        lines << QStringLiteral("Comment=%1").arg(comment);
    lines << QStringLiteral("Exec=%1").arg(exec);
    if (!icon.isEmpty())
        lines << QStringLiteral("Icon=%1").arg(icon);
    lines << QStringLiteral("Terminal=false");
    lines << QStringLiteral("Hidden=false");
    lines << QStringLiteral("X-GNOME-Autostart-enabled=true");

    QString err;
    const QString destPath = m_paths.userAutostartDir + "/" + desktopId + QStringLiteral(".desktop");
    if (!writeTextAtomic(destPath, (lines.join('\n') + QStringLiteral("\n")).toUtf8(), &err)) {
        setError(tr("Failed to add startup entry: %1").arg(err));
        return;
    }

    scanStartupApps();
    setStatus(tr("Added %1 to login startup").arg(name));
    emit stateChanged();
}

void Backend::addCustomStartupApp(const QString &name, const QString &command, const QString &comment) {
    if (m_paths.userAutostartDir.isEmpty())
        return;
    const QString cleanName = sanitizeDesktopValue(name);
    const QString cleanCmd = sanitizeDesktopValue(command);
    const QString cleanComment = sanitizeDesktopValue(comment);
    if (cleanName.isEmpty() || cleanCmd.isEmpty()) {
        setError(tr("Startup name and command are required."));
        return;
    }

    QString slug = cleanName.toLower();
    slug.replace(QRegularExpression(QStringLiteral("[^a-z0-9-]+")), QStringLiteral("-"));
    slug.replace(QRegularExpression(QStringLiteral("^-+|-+$")), QString());
    if (slug.isEmpty())
        slug = QStringLiteral("app");
    const QString baseId = QStringLiteral("opro-startup-%1").arg(slug);
    QString finalId = baseId;
    int suffix = 2;
    while (QFileInfo::exists(m_paths.userAutostartDir + "/" + finalId + QStringLiteral(".desktop"))) {
        finalId = QStringLiteral("%1-%2").arg(baseId).arg(suffix++);
    }

    QStringList lines = {
        QStringLiteral("[Desktop Entry]"),
        QStringLiteral("Type=Application"),
        QStringLiteral("Name=%1").arg(cleanName)
    };
    if (!cleanComment.isEmpty())
        lines << QStringLiteral("Comment=%1").arg(cleanComment);
    lines << QStringLiteral("Exec=%1").arg(cleanCmd);
    lines << QStringLiteral("Terminal=false");
    lines << QStringLiteral("Hidden=false");
    lines << QStringLiteral("X-GNOME-Autostart-enabled=true");

    QString err;
    const QString destPath = m_paths.userAutostartDir + "/" + finalId + QStringLiteral(".desktop");
    if (!writeTextAtomic(destPath, (lines.join('\n') + QStringLiteral("\n")).toUtf8(), &err)) {
        setError(tr("Failed to add startup entry: %1").arg(err));
        return;
    }

    scanStartupApps();
    setStatus(tr("Added %1 to login startup").arg(cleanName));
    emit stateChanged();
}

void Backend::removeStartupApp(const QString &id) {
    if (!isValidDesktopId(id) || m_paths.userAutostartDir.isEmpty()) {
        setError(tr("Invalid startup entry ID: %1").arg(id));
        return;
    }

    QVariantMap target;
    for (const QVariant &v : std::as_const(m_startupApps)) {
        const QVariantMap item = v.toMap();
        if (item.value("id").toString() == id) {
            target = item;
            break;
        }
    }
    if (target.isEmpty()) {
        setError(tr("Startup entry not found: %1").arg(id));
        return;
    }
    if (target.value("source").toString() != QLatin1String("user")) {
        setError(tr("System startup entries cannot be deleted; toggle them off instead."));
        return;
    }

    const QString filePath = m_paths.userAutostartDir + "/" + id + QStringLiteral(".desktop");
    if (!QFile::remove(filePath)) {
        setError(tr("Failed to remove startup entry: %1").arg(id));
        return;
    }

    const QString displayName = target.value("name").toString().isEmpty() ? id : target.value("name").toString();
    scanStartupApps();
    setStatus(tr("Removed %1 from login startup").arg(displayName));
    emit stateChanged();
}

void Backend::setFileAssociation(const QString &categoryId, const QString &desktopFile) {
    const QString cleanDesktop = desktopFile.trimmed();
    static const QRegularExpression desktopRe(QStringLiteral("^[A-Za-z0-9._-]+\\.desktop$"));
    if (cleanDesktop.isEmpty() || cleanDesktop.contains(QStringLiteral("..")) || !desktopRe.match(cleanDesktop).hasMatch()) {
        setError(tr("Invalid desktop application file: %1").arg(desktopFile));
        return;
    }

    AssocCategoryDef chosen{};
    bool found = false;
    for (const AssocCategoryDef &cat : fileAssocCategories()) {
        if (QLatin1String(cat.id) == categoryId.trimmed()) {
            chosen = cat;
            found = true;
            break;
        }
    }
    if (!found) {
        setError(tr("Unknown file category: %1").arg(categoryId));
        return;
    }

    if (!m_paths.userMimeAppsPath.isEmpty()) {
        QString existing;
        QFile f(m_paths.userMimeAppsPath);
        if (f.open(QIODevice::ReadOnly))
            existing = QString::fromUtf8(f.readAll());
        const QString updated = updateMimeAppsContent(existing, chosen.mimeTypes, cleanDesktop);
        QString err;
        if (!writeTextAtomic(m_paths.userMimeAppsPath, updated.toUtf8(), &err)) {
            setError(tr("Failed to save default applications: %1").arg(err));
            return;
        }
    }

    QStringList args{QStringLiteral("default"), cleanDesktop};
    args.append(chosen.mimeTypes);
    runCommand(QStringLiteral("xdg-mime"), args, tr("file association"), [this](bool ok, const QString &) {
        if (!ok)
            return;
        loadFileAssociations();
        emit stateChanged();
    });

    loadFileAssociations();
    setStatus(tr("Updated default app for %1").arg(categoryId));
    emit stateChanged();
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
    manifest["format"] = "opro-profile";
    manifest["version"] = 1;
    manifest["preset"] = m_activePreset;
    manifest["theme"] = m_activeTheme;
    manifest["exportedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
    QString err;
    writeJsonAtomic(stageRoot + "/manifest.json", manifest, &err);

    for (const char *name : {
             "opro-preset", "shell.json", "language", "opro-features.json", "opro-auto-theme.json",
             "opro-nightlight.json", "opro-display-profiles.json", "opro-backup-schedule.json",
             "opro-backup-jobs.json"
         }) {
        const QString src = m_paths.configDir + "/" + QLatin1String(name);
        if (QFileInfo::exists(src))
            copyFileAtomic(src, stageRoot + "/config/" + QLatin1String(name), &err);
    }
    for (const char *bname : {"branding/about.txt", "branding/screensaver.txt"}) {
        const QString src = m_paths.configDir + "/" + QLatin1String(bname);
        if (QFileInfo::exists(src))
            copyFileAtomic(src, stageRoot + "/config/" + QLatin1String(bname), &err);
    }
    const QString fastfetchSrc = QFileInfo(m_paths.configDir).absolutePath() + QStringLiteral("/fastfetch/config.jsonc");
    if (QFileInfo::exists(fastfetchSrc))
        copyFileAtomic(fastfetchSrc, stageRoot + QStringLiteral("/config/fastfetch/config.jsonc"), &err);
    for (const char *name : {"opro-effects.json", "opro-effects.lua", "opro-nightlight.lua", "hyprsunset.conf"}) {
        const QString src = m_paths.hyprDir + "/" + QLatin1String(name);
        if (QFileInfo::exists(src))
            copyFileAtomic(src, stageRoot + "/hypr/" + QLatin1String(name), &err);
    }
    QDir themesDir(m_paths.userThemesDir);
    for (const QString &tname : themesDir.entryList({QStringLiteral("opro-custom*")}, QDir::Dirs | QDir::NoDotAndDotDot)) {
        copyTreeRecursive(m_paths.userThemesDir + "/" + tname, stageRoot + "/config/themes/" + tname);
    }

    const QString stamp = QDateTime::currentDateTime().toString("yyyyMMdd-HHmmss");
    const QString destFile = baseDir + QString("/opro-profile-%1.tar.gz").arg(stamp);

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
                                || QJsonDocument::fromJson(mf.readAll()).object().value("format").toString() != "opro-profile") {
                                delete extractDir;
                                setBusy(false);
                                setError(tr("Not a valid opro profile archive."));
                                return;
                            }

                            QString err;
                            for (const char *name : {
                                     "opro-preset", "shell.json", "language", "opro-features.json", "opro-auto-theme.json",
                                     "opro-nightlight.json", "opro-display-profiles.json", "opro-backup-schedule.json",
                                     "opro-backup-jobs.json"
                                 }) {
                                const QString src = rootPath + "/config/" + QLatin1String(name);
                                if (QFileInfo::exists(src))
                                    copyFileAtomic(src, m_paths.configDir + "/" + QLatin1String(name), &err);
                            }
                            for (const char *bname : {"branding/about.txt", "branding/screensaver.txt"}) {
                                const QString src = rootPath + "/config/" + QLatin1String(bname);
                                if (QFileInfo::exists(src))
                                    copyFileAtomic(src, m_paths.configDir + "/" + QLatin1String(bname), &err);
                            }
                            const QString fastfetchDst = QFileInfo(m_paths.configDir).absolutePath() + QStringLiteral("/fastfetch/config.jsonc");
                            if (QFileInfo::exists(rootPath + QStringLiteral("/config/fastfetch/config.jsonc")))
                                copyFileAtomic(rootPath + QStringLiteral("/config/fastfetch/config.jsonc"), fastfetchDst, &err);
                            for (const char *name : {"opro-effects.json", "opro-effects.lua", "opro-nightlight.lua", "hyprsunset.conf"}) {
                                const QString src = rootPath + "/hypr/" + QLatin1String(name);
                                if (QFileInfo::exists(src))
                                    copyFileAtomic(src, m_paths.hyprDir + "/" + QLatin1String(name), &err);
                            }
                            QDir stageThemes(rootPath + "/config/themes");
                            for (const QString &tname : stageThemes.entryList({QStringLiteral("opro-custom*")}, QDir::Dirs | QDir::NoDotAndDotDot)) {
                                copyTreeRecursive(stageThemes.filePath(tname), m_paths.userThemesDir + "/" + tname);
                            }

                            delete extractDir;
                            setBusy(false);
                            loadLocalState();
                            scanThemes();
                            scanWallpapers();
                            scanApplications();
                            scanStartupApps();
                            loadFileAssociations();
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
    if (clean == QLatin1String("omarchy.monitor")) {
        launchSuiteApp(QStringLiteral("opro-monitor"));
        return;
    }
    if (clean == QLatin1String("omarchy.bluetooth")) {
        launchSuiteApp(QStringLiteral("opro-devices"), {QStringLiteral("--bluetooth")});
        return;
    }
    if (clean == QLatin1String("omarchy.power") || clean == QLatin1String("opro.power")) {
        runCommand(QStringLiteral("omarchy-shell"), {QStringLiteral("shell"), QStringLiteral("toggle"), QStringLiteral("opro.power")}, tr("power menu"));
        return;
    }
    runCommand("omarchy-shell", {"shell", "toggle", clean}, clean);
}

void Backend::runSystemUpdate() {
    runUnifiedUpdate();
}

void Backend::initUpdatePhases(bool includeSystem) {
    m_updatePhases.clear();
    auto mk = [](const QString &id, const QString &label, const QString &state) {
        return QVariantMap{
            {QStringLiteral("id"), id},
            {QStringLiteral("label"), label},
            {QStringLiteral("state"), state},
        };
    };
    if (includeSystem) {
        m_updatePhases << mk(QStringLiteral("system"), tr("System packages"), QStringLiteral("active"))
                       << mk(QStringLiteral("opro"), tr("Opro Suite"), QStringLiteral("pending"))
                       << mk(QStringLiteral("refresh"), tr("Refresh shell"), QStringLiteral("pending"));
    } else {
        m_updatePhases << mk(QStringLiteral("download"), tr("Download"), QStringLiteral("active"))
                       << mk(QStringLiteral("verify"), tr("Verify"), QStringLiteral("pending"))
                       << mk(QStringLiteral("install"), tr("Install"), QStringLiteral("pending"))
                       << mk(QStringLiteral("refresh"), tr("Refresh"), QStringLiteral("pending"));
    }
}

void Backend::setActiveUpdatePhase(const QString &phaseId) {
    int targetIdx = -1;
    for (int i = 0; i < m_updatePhases.size(); ++i) {
        if (m_updatePhases[i].toMap().value(QStringLiteral("id")).toString() == phaseId) {
            targetIdx = i;
            break;
        }
    }
    if (targetIdx < 0)
        return;
    for (int i = 0; i < m_updatePhases.size(); ++i) {
        QVariantMap m = m_updatePhases[i].toMap();
        m[QStringLiteral("state")] = (i < targetIdx) ? QStringLiteral("done")
            : (i == targetIdx ? QStringLiteral("active") : QStringLiteral("pending"));
        m_updatePhases[i] = m;
    }
}

void Backend::finishUpdatePhases(bool success) {
    for (int i = 0; i < m_updatePhases.size(); ++i) {
        QVariantMap m = m_updatePhases[i].toMap();
        if (success)
            m[QStringLiteral("state")] = QStringLiteral("done");
        else if (m.value(QStringLiteral("state")).toString() == QLatin1String("active"))
            m[QStringLiteral("state")] = QStringLiteral("error");
        m_updatePhases[i] = m;
    }
}

void Backend::pollUpdateProgress() {
    if (m_testMode)
        return;
    const QString cacheHome = qEnvironmentVariable("XDG_CACHE_HOME", QDir::homePath() + QStringLiteral("/.cache"));
    const QString progPath = cacheHome + QStringLiteral("/opro/update-progress.json");
    QFile f(progPath);
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QVariantMap parsed = parseUpdateProgressJson(QString::fromUtf8(f.readAll()));
    if (!parsed.value(QStringLiteral("ok")).toBool())
        return;

    const bool running = parsed.value(QStringLiteral("running")).toBool();
    const QString phase = parsed.value(QStringLiteral("phase")).toString();
    const int pct = parsed.value(QStringLiteral("percent")).toInt();
    const QString label = parsed.value(QStringLiteral("label")).toString();
    const qint64 startedAt = parsed.value(QStringLiteral("startedAt")).toLongLong();

    if (running) {
        m_updatePollSawRunning = true;
        m_updateState = QStringLiteral("updating");
        m_updateProgress = qMax(m_updateProgress, static_cast<double>(pct) / 100.0);
        if (phase == QLatin1String("prepare") || phase == QLatin1String("system"))
            setActiveUpdatePhase(QStringLiteral("system"));
        else if (phase == QLatin1String("opro"))
            setActiveUpdatePhase(QStringLiteral("opro"));
        else if (phase == QLatin1String("refresh"))
            setActiveUpdatePhase(QStringLiteral("refresh"));
        if (!label.isEmpty())
            m_updateStepLabel = label;
        if (startedAt > 0) {
            const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
            m_updateElapsedSeconds = static_cast<int>(qMax<qint64>(0, nowSec - startedAt));
        }
        emit stateChanged();
        return;
    }

    if (m_updatePollSawRunning && (phase == QLatin1String("done") || phase == QLatin1String("error"))) {
        m_updatePollSawRunning = false;
        m_updateProgressTimer.stop();
        m_updateElapsedTimer.stop();
        m_updateProgress = 1.0;
        const bool ok = (phase == QLatin1String("done") && parsed.value(QStringLiteral("exitCode")).toInt() == 0);
        finishUpdatePhases(ok);
        if (ok) {
            m_updateState = QStringLiteral("updated");
            m_updateStepLabel = label.isEmpty() ? tr("All updates complete") : label;
            setStatus(tr("System and Opro updated cleanly."));
            checkForOproUpdates(true);
        } else {
            m_updateState = QStringLiteral("error");
            m_updateStepLabel = tr("Update failed");
            m_updateSummary = parsed.value(QStringLiteral("error")).toString();
            setError(m_updateSummary.isEmpty() ? tr("Update could not finish.") : m_updateSummary);
        }
        emit stateChanged();
    }
}

void Backend::runAllUpdates() {
    runUnifiedUpdate();
}

void Backend::handleUpdateStreamLine(const QString &rawLine) {
    const QString trimmed = rawLine.trimmed();
    if (trimmed.isEmpty())
        return;
    if (trimmed.startsWith(QLatin1String("@@OPRO_AUTH_PROMPT"))) {
        m_updateAuthVisible = true;
        m_updateAuthError = false;
        m_updateAuthMessage = trimmed.mid(18).trimmed();
        if (m_updateAuthMessage.isEmpty())
            m_updateAuthMessage = tr("Administrator password required");
        emit stateChanged();
        return;
    }
    if (trimmed.startsWith(QLatin1String("@@OPRO_AUTH_RETRY"))) {
        m_updateAuthVisible = true;
        m_updateAuthError = true;
        m_updateAuthMessage = trimmed.mid(17).trimmed();
        if (m_updateAuthMessage.isEmpty())
            m_updateAuthMessage = tr("Incorrect password. Please try again.");
        emit stateChanged();
        return;
    }
    if (trimmed == QLatin1String("@@OPRO_REBOOT_REQUIRED")) {
        m_updateRebootRequired = true;
        emit stateChanged();
        return;
    }
    static const QRegularExpression evRe(QStringLiteral("^\\s*@@OPRO_PROGRESS\\s+(\\d{1,3})\\s+(\\S+)\\s+(.+)$"));
    const auto m = evRe.match(trimmed);
    if (m.hasMatch()) {
        const int pct = qBound(0, m.captured(1).toInt(), 100);
        m_updateProgress = qMax(m_updateProgress, static_cast<double>(pct) / 100.0);
        setActiveUpdatePhase(m.captured(2).trimmed());
        m_updateStepLabel = m.captured(3).trimmed();
        emit stateChanged();
        return;
    }
    if (!m_updateLog.isEmpty())
        m_updateLog.append(QLatin1Char('\n'));
    m_updateLog.append(trimmed);
    if (m_updateLog.size() > 64000)
        m_updateLog = m_updateLog.right(48000);
    emit stateChanged();
}

void Backend::submitUpdatePassword(const QString &password) {
    m_updateAuthVisible = false;
    m_updateAuthError = false;
    emit stateChanged();
    if (!m_updateProcess)
        return;
    const QByteArray payload = password.toUtf8() + '\n';
    m_updateProcess->write(payload);
}

void Backend::cancelUpdateAuth() {
    m_updateAuthVisible = false;
    m_updateAuthError = false;
    emit stateChanged();
    if (m_updateProcess)
        m_updateProcess->write("@@OPRO_AUTH_CANCEL\n");
    cancelUnifiedUpdate();
}

void Backend::cancelUnifiedUpdate() {
    if (!m_updateProcess)
        return;
    m_updateCancelled = true;
    m_updateProcess->terminate();
    QProcess *proc = m_updateProcess.data();
    QTimer::singleShot(1500, proc, [proc]() {
        if (proc->state() != QProcess::NotRunning)
            proc->kill();
    });
}

void Backend::rebootSystem() {
    if (m_testMode)
        return;
    if (m_hasOmarchy && !QStandardPaths::findExecutable(QStringLiteral("omarchy-system")).isEmpty()) {
        QProcess::startDetached(QStringLiteral("omarchy-system"), {QStringLiteral("reboot")});
        return;
    }
    QProcess::startDetached(QStringLiteral("systemctl"), {QStringLiteral("reboot")});
}

void Backend::runUnifiedUpdate() {
    if (m_updateState == QLatin1String("updating"))
        return;

    if (!m_hasOmarchy && m_systemUpdatesCount == 0 && updateAvailable()) {
        installOproUpdate();
        return;
    }

    m_updateState = QStringLiteral("updating");
    m_updateProgress = 0.05;
    m_updateElapsedSeconds = 0;
    m_updateStepLabel = tr("Preparing system & Opro update…");
    m_updateSummary.clear();
    m_updateLog.clear();
    m_updatePollSawRunning = false;
    m_updateAuthVisible = false;
    m_updateAuthError = false;
    m_updateRebootRequired = false;
    m_updateCancelled = false;
    initUpdatePhases(true);
    setBusy(true);
    emit stateChanged();

    if (m_testMode) {
        m_updateProgress = 1.0;
        finishUpdatePhases(true);
        m_updateState = QStringLiteral("updated");
        setBusy(false);
        emit stateChanged();
        return;
    }

    const QString localUp = QDir::homePath() + QStringLiteral("/.local/bin/opro-updates");
    const QString upBin = QFileInfo::exists(localUp) ? localUp : QStandardPaths::findExecutable(QStringLiteral("opro-updates"));
    if (upBin.isEmpty()) {
        setBusy(false);
        m_updateState = QStringLiteral("error");
        m_updateSummary = tr("Couldn't find the Opro updater CLI on this system.");
        setError(m_updateSummary);
        emit stateChanged();
        return;
    }

    m_updateElapsedTimer.start();
    auto *proc = new QProcess(this);
    m_updateProcess = proc;
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc]() {
        while (proc->canReadLine())
            handleUpdateStreamLine(QString::fromUtf8(proc->readLine()));
    });
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc](int code, QProcess::ExitStatus status) {
                const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
                if (!tail.isEmpty()) {
                    for (const QString &line : tail.split(QLatin1Char('\n'), Qt::SkipEmptyParts))
                        handleUpdateStreamLine(line);
                }
                proc->deleteLater();
                m_updateProcess = nullptr;
                m_updateElapsedTimer.stop();
                m_updateAuthVisible = false;
                setBusy(false);
                if (m_updateCancelled) {
                    finishUpdatePhases(false);
                    m_updateState = QStringLiteral("error");
                    m_updateStepLabel = tr("Update cancelled");
                    m_updateSummary = tr("Update was cancelled.");
                    setError(m_updateSummary);
                } else if (status == QProcess::NormalExit && code == 0) {
                    m_updateProgress = 1.0;
                    m_updateStepLabel = tr("All updates complete");
                    finishUpdatePhases(true);
                    m_updateState = QStringLiteral("updated");
                    setStatus(tr("System and Opro updated cleanly."));
                    checkForOproUpdates(true);
                } else {
                    finishUpdatePhases(false);
                    m_updateStepLabel = tr("Update failed");
                    m_updateState = QStringLiteral("error");
                    m_updateSummary = (code == 126 || code == 127)
                        ? tr("Administrator permission was cancelled.")
                        : tr("Update could not finish. Check the update log for details.");
                    setError(m_updateSummary);
                }
                emit stateChanged();
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart && m_updateProcess == proc) {
            proc->deleteLater();
            m_updateProcess = nullptr;
            m_updateElapsedTimer.stop();
            finishUpdatePhases(false);
            setBusy(false);
            m_updateState = QStringLiteral("error");
            m_updateSummary = tr("Couldn't find the Opro updater CLI on this system.");
            setError(m_updateSummary);
            emit stateChanged();
        }
    });
    proc->start(upBin, {QStringLiteral("--run-all"), QStringLiteral("--gui-stream")});
}

void Backend::runDoctor() {
    m_doctorOutput = tr("Running health check…");
    emit stateChanged();

    if (m_testMode) {
        m_doctorOutput = QStringLiteral("ok: all checks passed");
        emit stateChanged();
        return;
    }

    const QString localBin = QDir::homePath() + "/.local/bin/opro";
    const QString cmd = QFileInfo::exists(localBin) ? localBin : QStringLiteral("opro");
    queryAsync(cmd, {"doctor"}, [this](bool, const QString &out) {
        m_doctorOutput = out.isEmpty() ? tr("Health check finished with no output.") : out;
        emit stateChanged();
    });
}

void Backend::checkForOproUpdates(bool silent) {
    if (m_updateState == QLatin1String("checking") || m_updateState == QLatin1String("updating"))
        return;

    m_updateState = QStringLiteral("checking");
    m_updateSummary.clear();
    emit stateChanged();

    if (m_testMode) {
        m_updateState = QStringLiteral("up-to-date");
        emit stateChanged();
        return;
    }

    const QString localUpBin = QDir::homePath() + QStringLiteral("/.local/bin/opro-updates");
    const QString upBin = QFileInfo::exists(localUpBin) ? localUpBin : QStandardPaths::findExecutable(QStringLiteral("opro-updates"));
    const bool useUnified = !upBin.isEmpty();
    const QString localBin = QDir::homePath() + QStringLiteral("/.local/bin/opro");
    const QString cmd = useUnified ? upBin : (QFileInfo::exists(localBin) ? localBin : QStringLiteral("opro"));
    QStringList args;
    if (useUnified) {
        args << QStringLiteral("--json");
        if (!silent)
            args << QStringLiteral("--refresh");
    } else {
        args << QStringLiteral("update") << QStringLiteral("--check") << QStringLiteral("--json");
    }

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc, silent, useUnified](int code, QProcess::ExitStatus status) {
                const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
                const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
                proc->deleteLater();
                if (status != QProcess::NormalExit || code != 0) {
                    m_updateState = QStringLiteral("error");
                    m_updateSummary = err.isEmpty()
                        ? tr("Couldn't check for updates right now. Check your internet connection and try again.")
                        : OproErrors::humanizeCommandError(code, err, out, QString(), false, useUnified ? QStringLiteral("opro-updates") : QStringLiteral("opro"));
                    if (!silent)
                        setError(m_updateSummary);
                    emit stateChanged();
                    return;
                }
                const QVariantMap parsed = useUnified ? parseUnifiedUpdatesJson(out) : parseUpdateCheckJson(out);
                if (!parsed.value(QStringLiteral("ok")).toBool()) {
                    m_updateState = QStringLiteral("error");
                    m_updateSummary = tr("Couldn't read update information from GitHub. Please try again later.");
                    if (!silent)
                        setError(m_updateSummary);
                    emit stateChanged();
                    return;
                }
                if (useUnified) {
                    m_systemUpdatesCount = parsed.value(QStringLiteral("systemCount")).toInt();
                    m_systemPackageManager = parsed.value(QStringLiteral("packageManager")).toString();
                    m_systemUpdateSummary = parsed.value(QStringLiteral("systemSummary")).toString();
                    const QString dp = parsed.value(QStringLiteral("distroPretty")).toString();
                    if (!dp.isEmpty())
                        m_updateDistroName = dp;
                }
                m_latestOproVersion = parsed.value(QStringLiteral("latestVersion")).toString();
                m_updateReleaseUrl = parsed.value(QStringLiteral("releaseUrl")).toString();
                const QString notes = parsed.value(QStringLiteral("releaseNotes")).toString();
                const QString oproErr = parsed.value(QStringLiteral("oproError")).toString();
                if (parsed.value(QStringLiteral("updateAvailable")).toBool()) {
                    m_updateState = QStringLiteral("available");
                    m_updateSummary = notes;
                    if (!silent)
                        setStatus(tr("Opro v%1 is available to install.").arg(m_latestOproVersion));
                } else if (useUnified && !oproErr.isEmpty()) {
                    m_updateState = QStringLiteral("error");
                    m_updateSummary = oproErr;
                    if (!silent)
                        setError(m_updateSummary);
                } else {
                    m_updateState = QStringLiteral("up-to-date");
                    m_updateSummary.clear();
                    if (!silent)
                        setStatus(m_systemUpdatesCount > 0
                                      ? tr("%1 system update(s) available.").arg(m_systemUpdatesCount)
                                      : tr("You're running the latest version of Opro (v%1).").arg(oproVersion()));
                }
                emit stateChanged();
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, silent](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            proc->deleteLater();
            m_updateState = QStringLiteral("error");
            m_updateSummary = tr("Couldn't find the Opro updater CLI on this system.");
            if (!silent)
                setError(m_updateSummary);
            emit stateChanged();
        }
    });
    proc->start(cmd, args);
}

void Backend::installOproUpdate() {
    if (m_updateState == QLatin1String("updating"))
        return;

    m_updateState = QStringLiteral("updating");
    m_updateProgress = 0.06;
    m_updateElapsedSeconds = 0;
    m_updateStepLabel = tr("Downloading latest Opro release…");
    m_updateLog.clear();
    initUpdatePhases(false);
    setBusy(true);
    emit stateChanged();

    if (m_testMode) {
        m_updateProgress = 1.0;
        finishUpdatePhases(true);
        m_updateState = QStringLiteral("updated");
        m_updateLog = QStringLiteral("Test update complete");
        setBusy(false);
        emit stateChanged();
        return;
    }

    m_updateElapsedTimer.start();
    const QString localBin = QDir::homePath() + QStringLiteral("/.local/bin/opro");
    const QString cmd = QFileInfo::exists(localBin) ? localBin : QStringLiteral("opro");
    auto *proc = new QProcess(this);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("OPRO_PROGRESS_EVENTS"), QStringLiteral("1"));
    proc->setProcessEnvironment(env);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    auto appendChunk = [this](const QString &chunk) {
        if (chunk.isEmpty())
            return;
        static const QRegularExpression evRe(QStringLiteral("^\\s*@@OPRO_PROGRESS\\s+(\\d{1,3})\\s+(\\S+)\\s+(.+)$"));
        const QStringList lines = chunk.split(QLatin1Char('\n'));
        for (const QString &rawLine : lines) {
            const QString trimmed = rawLine.trimmed();
            if (trimmed.isEmpty())
                continue;
            const auto m = evRe.match(trimmed);
            if (m.hasMatch()) {
                const int pct = qBound(0, m.captured(1).toInt(), 100);
                m_updateProgress = qMax(m_updateProgress, static_cast<double>(pct) / 100.0);
                setActiveUpdatePhase(m.captured(2).trimmed());
                m_updateStepLabel = m.captured(3).trimmed();
                continue;
            }
            if (!m_updateLog.isEmpty())
                m_updateLog.append(QLatin1Char('\n'));
            m_updateLog.append(trimmed);
        }
        if (m_updateLog.size() > 64000)
            m_updateLog = m_updateLog.right(48000);
        emit stateChanged();
    };
    connect(proc, &QProcess::readyReadStandardOutput, this, [proc, appendChunk]() {
        appendChunk(QString::fromUtf8(proc->readAllStandardOutput()));
    });
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc, appendChunk](int code, QProcess::ExitStatus status) {
                appendChunk(QString::fromUtf8(proc->readAllStandardOutput()));
                proc->deleteLater();
                m_updateElapsedTimer.stop();
                setBusy(false);
                if (status == QProcess::NormalExit && code == 0) {
                    m_updateProgress = 1.0;
                    m_updateStepLabel = tr("All updates complete");
                    finishUpdatePhases(true);
                    m_updateState = QStringLiteral("updated");
                    setStatus(tr("Opro updated to v%1 — restart Opro Settings to use the new version.")
                                  .arg(m_latestOproVersion.isEmpty() ? oproVersion() : m_latestOproVersion));
                } else {
                    finishUpdatePhases(false);
                    m_updateStepLabel = tr("Update failed");
                    m_updateState = QStringLiteral("error");
                    m_updateSummary = tr("Opro update could not finish. Check the update log for details.");
                    setError(m_updateSummary);
                }
                emit stateChanged();
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            proc->deleteLater();
            m_updateElapsedTimer.stop();
            finishUpdatePhases(false);
            setBusy(false);
            m_updateState = QStringLiteral("error");
            m_updateSummary = tr("Couldn't find the Opro updater CLI on this system.");
            setError(m_updateSummary);
            emit stateChanged();
        }
    });
    proc->start(cmd, {QStringLiteral("update"), QStringLiteral("--from-release"), QStringLiteral("--yes")});
}

void Backend::openUpdateReleaseNotes() {
    if (m_updateReleaseUrl.isEmpty())
        return;
    const QUrl url(m_updateReleaseUrl);
    if (!url.isValid() || (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http")))
        return;
    if (!m_testMode)
        QDesktopServices::openUrl(url);
}

void Backend::restartApp() {
    if (m_testMode)
        return;
    const QString exe = QCoreApplication::applicationFilePath();
    const QStringList args = QCoreApplication::arguments().mid(1);
    if (QProcess::startDetached(exe, args))
        QCoreApplication::quit();
}

void Backend::resetToOmarchyDefaults() {
    m_activeBarId = "omarchy.bar";
    emit stateChanged();
    runCommand("omarchy", {"refresh", "shell"}, tr("default Omarchy shell"));
}

void Backend::setBackupSchedule(const QString &frequency, int keepCount) {
    const QString cleanFreq = (frequency == QLatin1String("daily") || frequency == QLatin1String("weekly"))
        ? frequency
        : QStringLiteral("off");
    const int cleanKeep = qBound(1, keepCount, 100);

    QJsonObject obj;
    obj.insert(QStringLiteral("version"), 1);
    obj.insert(QStringLiteral("frequency"), cleanFreq);
    obj.insert(QStringLiteral("keepCount"), cleanKeep);

    QString err;
    if (!writeJsonAtomic(m_paths.configDir + QStringLiteral("/opro-backup-schedule.json"), obj, &err)) {
        setError(err);
        return;
    }

    m_backupScheduleFrequency = cleanFreq;
    m_backupScheduleKeepCount = cleanKeep;

    const QString systemdDir = !m_paths.systemdUserDir.isEmpty()
        ? m_paths.systemdUserDir
        : (m_paths.configDir + QStringLiteral("/../systemd/user"));
    const QString servicePath = systemdDir + QStringLiteral("/opro-backup-auto.service");
    const QString timerPath = systemdDir + QStringLiteral("/opro-backup-auto.timer");

    if (cleanFreq == QLatin1String("off")) {
        QFile::remove(servicePath);
        QFile::remove(timerPath);
        emit stateChanged();
        runCommand(QStringLiteral("systemctl"),
                   {QStringLiteral("--user"), QStringLiteral("disable"), QStringLiteral("--now"),
                    QStringLiteral("opro-backup-auto.timer")},
                   tr("automatic backups"));
        return;
    }

    const QString backupBin = !m_paths.backupBinary.isEmpty() ? m_paths.backupBinary : QStringLiteral("opro-backup");
    const QByteArray svcUnit = QStringLiteral(
        "[Unit]\n"
        "Description=Opro Automatic Desktop & Config Backup\n\n"
        "[Service]\n"
        "Type=oneshot\n"
        "ExecStart=%1 --create-config-backup --label auto --keep %2 --notify\n")
                                   .arg(backupBin)
                                   .arg(cleanKeep)
                                   .toUtf8();
    const QByteArray timerUnit = QStringLiteral(
        "[Unit]\n"
        "Description=Run Opro Automatic Desktop Backup (%1)\n\n"
        "[Timer]\n"
        "OnCalendar=%1\n"
        "Persistent=true\n\n"
        "[Install]\n"
        "WantedBy=timers.target\n")
                                     .arg(cleanFreq)
                                     .toUtf8();

    if (!writeTextAtomic(servicePath, svcUnit, &err) || !writeTextAtomic(timerPath, timerUnit, &err)) {
        setError(err);
        return;
    }

    emit stateChanged();
    runCommandQueue({
        {QStringLiteral("systemctl"), {QStringLiteral("--user"), QStringLiteral("daemon-reload")}, tr("systemd reload")},
        {QStringLiteral("systemctl"),
         {QStringLiteral("--user"), QStringLiteral("enable"), QStringLiteral("--now"), QStringLiteral("opro-backup-auto.timer")},
         tr("automatic backups")}
    });
}

void Backend::applyFirewallSafetyProfile(const QString &profile) {
    if (m_firewallState == QLatin1String("missing")) {
        setError(tr("ufw is not installed on this system."));
        return;
    }

    const QString clean = profile.trimmed().toLower();
    QString script;
    if (clean == QLatin1String("public")) {
        script = QStringLiteral("ufw default deny incoming && ufw default allow outgoing && ufw --force enable");
    } else if (clean == QLatin1String("home")) {
        script = QStringLiteral("ufw default deny incoming && ufw default allow outgoing && ufw allow ssh && ufw --force enable");
    } else {
        setError(tr("Unknown firewall profile: %1").arg(profile));
        return;
    }

    runCommand(QStringLiteral("pkexec"),
               {QStringLiteral("/bin/sh"), QStringLiteral("-c"), script},
               tr("firewall safety profile"),
               [this](bool ok, const QString &) {
                   if (ok) {
                       m_firewallState = QStringLiteral("active");
                       emit stateChanged();
                   }
               });
}

void Backend::launchSuiteApp(const QString &appName, const QStringList &args) {
    static const QStringList allowed = {
        QStringLiteral("opro-settings"),
        QStringLiteral("opro-store"),
        QStringLiteral("opro-devices"),
        QStringLiteral("opro-monitor"),
        QStringLiteral("opro-backup"),
        QStringLiteral("opro-network"),
        QStringLiteral("opro-disks"),
        QStringLiteral("opro-audio")
    };
    const QString cleanApp = appName.trimmed();
    if (!allowed.contains(cleanApp)) {
        setError(tr("Unsupported suite application: %1").arg(appName));
        return;
    }

    static const QRegularExpression flagRe(R"(^--[a-z0-9-]+$)");
    QStringList cleanArgs;
    for (const QString &a : args) {
        const QString trimmed = a.trimmed();
        if (!trimmed.isEmpty() && flagRe.match(trimmed).hasMatch())
            cleanArgs << trimmed;
    }

    if (m_testMode) {
        runCommand(cleanApp, cleanArgs, cleanApp);
        return;
    }

    const QString localExe = QDir::homePath() + QStringLiteral("/.local/bin/") + cleanApp;
    const QString exe = QFileInfo::exists(localExe) ? localExe : cleanApp;
    if (QProcess::startDetached(exe, cleanArgs))
        setStatus(tr("Launched %1").arg(cleanApp));
    else
        setError(tr("Failed to launch %1").arg(cleanApp));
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

void Backend::setAutoThemeHours(bool enabled, int dayHour, int nightHour) {
    const int cleanDayH = qBound(0, dayHour, 23);
    const int cleanNightH = qBound(0, nightHour, 23);

    m_autoThemeEnabled = enabled;
    m_autoDayHour = cleanDayH;
    m_autoNightHour = cleanNightH;

    QJsonObject obj;
    obj["enabled"] = m_autoThemeEnabled;
    obj["mode"] = QStringLiteral("follow-current");
    obj["dayTheme"] = m_autoDayTheme;
    obj["nightTheme"] = m_autoNightTheme;
    obj["dayStartHour"] = m_autoDayHour;
    obj["nightStartHour"] = m_autoNightHour;

    QString err;
    if (!writeJsonAtomic(m_paths.configDir + "/opro-auto-theme.json", obj, &err)) {
        setError(err);
        return;
    }

    emit stateChanged();

    const QString localBin = QDir::homePath() + "/.local/bin/opro";
    const QString cli = (!m_testMode && QFileInfo::exists(localBin)) ? localBin : QStringLiteral("opro");
    if (m_autoThemeEnabled) {
        runCommand(cli, {
            "auto-theme", "enable",
            "--day-hour", QString::number(m_autoDayHour),
            "--night-hour", QString::number(m_autoNightHour)
        }, tr("auto day/night theme schedule"));
    } else {
        runCommand(cli, {"auto-theme", "disable"}, tr("auto day/night theme schedule"));
    }
}

void Backend::setAutoThemeSchedule(bool enabled, const QString &dayTheme, const QString &nightTheme,
                                   int dayHour, int nightHour) {
    const QString cleanDay = dayTheme.trimmed().isEmpty() ? QStringLiteral("opro-glass-light") : dayTheme.trimmed();
    const QString cleanNight = nightTheme.trimmed().isEmpty() ? QStringLiteral("opro-glass-dark") : nightTheme.trimmed();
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
    if (!writeJsonAtomic(m_paths.configDir + "/opro-auto-theme.json", obj, &err)) {
        setError(err);
        return;
    }

    emit stateChanged();

    const QString localBin = QDir::homePath() + "/.local/bin/opro";
    const QString cli = (!m_testMode && QFileInfo::exists(localBin)) ? localBin : QStringLiteral("opro");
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
    const QString localBin = QDir::homePath() + "/.local/bin/opro";
    const QString cli = (!m_testMode && QFileInfo::exists(localBin)) ? localBin : QStringLiteral("opro");
    runCommand(cli, {"auto-theme", "apply"}, tr("auto theme sync"));
}

bool Backend::isValidMonitorName(const QString &name) {
    static const QRegularExpression re(QStringLiteral("^[A-Za-z0-9._-]+$"));
    return !name.isEmpty() && re.match(name).hasMatch();
}

bool Backend::isValidModeString(const QString &mode) {
    static const QRegularExpression re(QStringLiteral("^[0-9]+x[0-9]+(@[0-9]+(\\.[0-9]+)?)?$"));
    return !mode.isEmpty() && re.match(mode).hasMatch();
}

bool Backend::isValidScale(double scale) {
    return scale >= 0.5 && scale <= 4.0;
}

bool Backend::isValidRotationDegrees(int degrees) {
    return degrees == 0 || degrees == 90 || degrees == 180 || degrees == 270;
}

QVariantList Backend::parseMonitorsJson(const QByteArray &json) {
    const QJsonArray arr = QJsonDocument::fromJson(json).array();
    QVariantList out;
    static const QRegularExpression internalRe(QStringLiteral("^(eDP|LVDS|DSI)-"));
    static const QRegularExpression modeRe(QStringLiteral("^(\\d+x\\d+)@(\\d+(?:\\.\\d+)?)Hz$"));

    auto formatRateToken = [](double rate) -> QString {
        const double rounded = std::round(rate * 100.0) / 100.0;
        if (std::abs(rounded - std::round(rounded)) < 0.005)
            return QString::number(qRound(rounded));
        return QString::number(rounded, 'f', 2);
    };

    for (const QJsonValue &val : arr) {
        const QJsonObject m = val.toObject();
        const QString name = m.value(QStringLiteral("name")).toString();
        if (name.isEmpty())
            continue;

        const int width = m.value(QStringLiteral("width")).toInt();
        const int height = m.value(QStringLiteral("height")).toInt();
        const double refresh = m.value(QStringLiteral("refreshRate")).toDouble(60.0);
        const double rawScale = m.value(QStringLiteral("scale")).toDouble(1.0);
        const double scale = rawScale > 0.0 ? rawScale : 1.0;
        const int transform = qBound(0, m.value(QStringLiteral("transform")).toInt(0), 7);
        const int rotationDeg = (transform % 4) * 90;

        int logicalW = width > 0 ? qMax(1, qRound(static_cast<double>(width) / scale)) : 1920;
        int logicalH = height > 0 ? qMax(1, qRound(static_cast<double>(height) / scale)) : 1080;
        if ((transform % 2) == 1)
            qSwap(logicalW, logicalH);

        QString mirrorOf = m.value(QStringLiteral("mirrorOf")).toString().trimmed();
        if (mirrorOf.compare(QStringLiteral("none"), Qt::CaseInsensitive) == 0)
            mirrorOf.clear();

        const QString currentMode = (width > 0 && height > 0)
            ? QStringLiteral("%1x%2@%3").arg(width).arg(height).arg(formatRateToken(refresh))
            : QString();

        struct ModeEntry {
            QString token;
            qint64 area = 0;
            double rate = 0.0;
        };
        QList<ModeEntry> parsedModes;
        QSet<QString> seenModes;
        const QJsonArray rawModes = m.value(QStringLiteral("availableModes")).toArray();
        for (const QJsonValue &mv : rawModes) {
            const auto match = modeRe.match(mv.toString().trimmed());
            if (!match.hasMatch())
                continue;
            const QString sz = match.captured(1);
            const double rr = match.captured(2).toDouble();
            const QString tok = QStringLiteral("%1@%2").arg(sz, formatRateToken(rr));
            if (seenModes.contains(tok))
                continue;
            seenModes.insert(tok);
            const QStringList wh = sz.split('x');
            const qint64 area = wh.value(0).toLongLong() * wh.value(1).toLongLong();
            parsedModes.append({tok, area, rr});
        }
        if (!currentMode.isEmpty() && !seenModes.contains(currentMode)) {
            seenModes.insert(currentMode);
            parsedModes.append({currentMode, static_cast<qint64>(width) * height, refresh});
        }
        std::sort(parsedModes.begin(), parsedModes.end(), [](const ModeEntry &a, const ModeEntry &b) {
            if (a.area != b.area)
                return a.area > b.area;
            return a.rate > b.rate;
        });
        QStringList modeStrings;
        modeStrings.reserve(parsedModes.size());
        for (const ModeEntry &me : parsedModes)
            modeStrings.append(me.token);

        QVariantMap item;
        item.insert(QStringLiteral("name"), name);
        item.insert(QStringLiteral("description"), m.value(QStringLiteral("description")).toString());
        item.insert(QStringLiteral("make"), m.value(QStringLiteral("make")).toString());
        item.insert(QStringLiteral("model"), m.value(QStringLiteral("model")).toString());
        item.insert(QStringLiteral("width"), width);
        item.insert(QStringLiteral("height"), height);
        item.insert(QStringLiteral("refreshRate"), refresh);
        item.insert(QStringLiteral("x"), m.value(QStringLiteral("x")).toInt());
        item.insert(QStringLiteral("y"), m.value(QStringLiteral("y")).toInt());
        item.insert(QStringLiteral("scale"), scale);
        item.insert(QStringLiteral("transform"), transform);
        item.insert(QStringLiteral("rotationDeg"), rotationDeg);
        item.insert(QStringLiteral("logicalWidth"), logicalW);
        item.insert(QStringLiteral("logicalHeight"), logicalH);
        item.insert(QStringLiteral("focused"), m.value(QStringLiteral("focused")).toBool());
        item.insert(QStringLiteral("disabled"), m.value(QStringLiteral("disabled")).toBool());
        item.insert(QStringLiteral("isInternal"), internalRe.match(name).hasMatch());
        item.insert(QStringLiteral("mirrorOf"), mirrorOf);
        item.insert(QStringLiteral("isMirrored"), !mirrorOf.isEmpty());
        item.insert(QStringLiteral("currentMode"), currentMode);
        item.insert(QStringLiteral("resolution"), QStringLiteral("%1×%2 @ %3 Hz")
                                                      .arg(width)
                                                      .arg(height)
                                                      .arg(qRound(refresh)));
        item.insert(QStringLiteral("availableModes"), modeStrings);
        out.append(item);
    }
    return out;
}

QVariantList Backend::normalizeMonitorLayout(const QVariantList &items) {
    if (items.isEmpty())
        return {};

    struct RectItem {
        QVariantMap map;
        int x = 0;
        int y = 0;
        int w = 1280;
        int h = 720;
    };
    QList<RectItem> rects;
    rects.reserve(items.size());
    for (const QVariant &v : items) {
        QVariantMap m = v.toMap();
        RectItem r;
        r.map = m;
        r.x = m.value(QStringLiteral("x")).toInt();
        r.y = m.value(QStringLiteral("y")).toInt();
        r.w = qMax(100, m.value(QStringLiteral("logicalWidth"), m.value(QStringLiteral("width"), 1280)).toInt());
        r.h = qMax(100, m.value(QStringLiteral("logicalHeight"), m.value(QStringLiteral("height"), 720)).toInt());
        rects.append(r);
    }

    const int snapThreshold = 40;
    for (int i = 1; i < rects.size(); ++i) {
        int bestDx = snapThreshold + 1;
        int snapX = rects[i].x;
        int bestDy = snapThreshold + 1;
        int snapY = rects[i].y;

        for (int j = 0; j < i; ++j) {
            const RectItem &ref = rects[j];
            const int xCandidates[] = {
                ref.x + ref.w,          // snap left edge to ref right edge
                ref.x - rects[i].w,     // snap right edge to ref left edge
                ref.x,                  // align left edges
                ref.x + ref.w - rects[i].w // align right edges
            };
            for (int cx : xCandidates) {
                const int d = qAbs(cx - rects[i].x);
                if (d < bestDx) {
                    bestDx = d;
                    snapX = cx;
                }
            }

            const int yCandidates[] = {
                ref.y + ref.h,          // snap top edge to ref bottom edge
                ref.y - rects[i].h,     // snap bottom edge to ref top edge
                ref.y,                  // align top edges
                ref.y + ref.h - rects[i].h // align bottom edges
            };
            for (int cy : yCandidates) {
                const int d = qAbs(cy - rects[i].y);
                if (d < bestDy) {
                    bestDy = d;
                    snapY = cy;
                }
            }
        }
        if (bestDx <= snapThreshold)
            rects[i].x = snapX;
        if (bestDy <= snapThreshold)
            rects[i].y = snapY;
    }

    // Resolve any remaining overlap by shifting along the minimum penetration axis.
    for (int iter = 0; iter < 32; ++iter) {
        bool moved = false;
        for (int i = 0; i < rects.size(); ++i) {
            for (int j = i + 1; j < rects.size(); ++j) {
                const RectItem &a = rects[i];
                RectItem &b = rects[j];
                const bool overlaps = a.x < b.x + b.w && b.x < a.x + a.w
                    && a.y < b.y + b.h && b.y < a.y + a.h;
                if (!overlaps)
                    continue;

                const int shiftRight = (a.x + a.w) - b.x;
                const int shiftLeft = (a.x - b.w) - b.x;
                const int shiftDown = (a.y + a.h) - b.y;
                const int shiftUp = (a.y - b.h) - b.y;

                struct Cand { int dx; int dy; int cost; };
                const Cand cands[] = {
                    {shiftRight, 0, qAbs(shiftRight)},
                    {shiftLeft, 0, qAbs(shiftLeft)},
                    {0, shiftDown, qAbs(shiftDown)},
                    {0, shiftUp, qAbs(shiftUp)}
                };
                Cand best = cands[0];
                for (const Cand &c : cands) {
                    if (c.cost < best.cost)
                        best = c;
                }
                b.x += best.dx;
                b.y += best.dy;
                moved = true;
            }
        }
        if (!moved)
            break;
    }

    int minX = rects[0].x;
    int minY = rects[0].y;
    for (const RectItem &r : rects) {
        minX = qMin(minX, r.x);
        minY = qMin(minY, r.y);
    }

    QVariantList out;
    out.reserve(rects.size());
    for (RectItem &r : rects) {
        r.x -= minX;
        r.y -= minY;
        r.map.insert(QStringLiteral("x"), r.x);
        r.map.insert(QStringLiteral("y"), r.y);
        out.append(r.map);
    }
    return out;
}

QVariantList Backend::arrangeSideBySide(const QVariantList &monitors, bool vertical) {
    QList<QVariantMap> active;
    for (const QVariant &v : monitors) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("disabled")).toBool() || m.value(QStringLiteral("isMirrored")).toBool())
            continue;
        active.append(m);
    }
    std::sort(active.begin(), active.end(), [vertical](const QVariantMap &a, const QVariantMap &b) {
        const int ka = vertical ? a.value(QStringLiteral("y")).toInt() : a.value(QStringLiteral("x")).toInt();
        const int kb = vertical ? b.value(QStringLiteral("y")).toInt() : b.value(QStringLiteral("x")).toInt();
        if (ka != kb)
            return ka < kb;
        return a.value(QStringLiteral("name")).toString() < b.value(QStringLiteral("name")).toString();
    });

    int cursor = 0;
    QVariantList out;
    for (QVariantMap &m : active) {
        const int lw = qMax(100, m.value(QStringLiteral("logicalWidth"), m.value(QStringLiteral("width"), 1280)).toInt());
        const int lh = qMax(100, m.value(QStringLiteral("logicalHeight"), m.value(QStringLiteral("height"), 720)).toInt());
        if (vertical) {
            m.insert(QStringLiteral("x"), 0);
            m.insert(QStringLiteral("y"), cursor);
            cursor += lh;
        } else {
            m.insert(QStringLiteral("x"), cursor);
            m.insert(QStringLiteral("y"), 0);
            cursor += lw;
        }
        out.append(m);
    }
    return out;
}

QVariantMap Backend::selectedMonitor() const {
    for (const QVariant &v : m_monitors) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("name")).toString() == m_selectedMonitorName)
            return m;
    }
    return m_monitors.isEmpty() ? QVariantMap() : m_monitors.first().toMap();
}

void Backend::updateMonitorDerivedFlags() {
    QString internalName;
    bool internalOn = true;
    bool anyExternal = false;
    bool anyMirrored = false;
    bool hasSelected = false;
    QString focusedName;
    QString firstActiveName;

    for (const QVariant &v : m_monitors) {
        const QVariantMap m = v.toMap();
        const QString name = m.value(QStringLiteral("name")).toString();
        const bool disabled = m.value(QStringLiteral("disabled")).toBool();
        const bool isInt = m.value(QStringLiteral("isInternal")).toBool();
        const bool isMirrored = m.value(QStringLiteral("isMirrored")).toBool();
        if (isInt && internalName.isEmpty()) {
            internalName = name;
            internalOn = !disabled;
        } else if (!isInt && !disabled) {
            anyExternal = true;
        }
        if (isMirrored)
            anyMirrored = true;
        if (name == m_selectedMonitorName)
            hasSelected = true;
        if (m.value(QStringLiteral("focused")).toBool() && !disabled && focusedName.isEmpty())
            focusedName = name;
        if (!disabled && firstActiveName.isEmpty())
            firstActiveName = name;
    }

    m_internalMonitorName = internalName;
    m_internalMonitorEnabled = internalOn;
    m_hasExternalMonitor = anyExternal;
    m_mirrorModeEnabled = anyMirrored;
    if (!hasSelected) {
        if (!focusedName.isEmpty())
            m_selectedMonitorName = focusedName;
        else if (!firstActiveName.isEmpty())
            m_selectedMonitorName = firstActiveName;
        else if (!m_monitors.isEmpty())
            m_selectedMonitorName = m_monitors.first().toMap().value(QStringLiteral("name")).toString();
        else
            m_selectedMonitorName.clear();
    }
}

void Backend::loadMonitorsFromJson(const QByteArray &json) {
    m_monitors = parseMonitorsJson(json);
    updateMonitorDerivedFlags();
    emit stateChanged();
}

void Backend::selectMonitor(const QString &name) {
    if (m_selectedMonitorName == name)
        return;
    for (const QVariant &v : m_monitors) {
        if (v.toMap().value(QStringLiteral("name")).toString() == name) {
            m_selectedMonitorName = name;
            emit stateChanged();
            return;
        }
    }
}

QVariantList Backend::snapDraftLayout(const QVariantList &draftItems) const {
    return normalizeMonitorLayout(draftItems);
}

void Backend::refreshMonitorsAsync() {
    if (m_testMode)
        return;
    queryAsync(QStringLiteral("hyprctl"), {QStringLiteral("monitors"), QStringLiteral("all"), QStringLiteral("-j")},
               [this](bool ok, const QString &out) {
                   if (ok && !out.isEmpty())
                       loadMonitorsFromJson(out.toUtf8());
               });
}

void Backend::beginRevertGuard(const QString &summary) {
    if (m_preChangeMonitors.isEmpty())
        m_preChangeMonitors = m_monitors;
    m_pendingRevertSummary = summary;
    m_revertSecondsRemaining = 15;
    if (!m_testMode)
        m_revertTimer.start();
    emit stateChanged();
}

void Backend::keepDisplayChanges() {
    m_revertTimer.stop();
    m_revertSecondsRemaining = 0;
    m_pendingRevertSummary.clear();
    m_preChangeMonitors.clear();
    setStatus(tr("Display changes kept"));
    emit stateChanged();
}

void Backend::runCommandQueue(const QList<std::tuple<QString, QStringList, QString>> &queue,
                              std::function<void()> onAllDone) {
    if (queue.isEmpty()) {
        if (onAllDone)
            onAllDone();
        return;
    }
    const auto head = queue.first();
    const QList<std::tuple<QString, QStringList, QString>> tail = queue.mid(1);
    runCommand(std::get<0>(head), std::get<1>(head), std::get<2>(head),
               [this, tail, onAllDone](bool, const QString &) {
                   runCommandQueue(tail, onAllDone);
               });
}

void Backend::applyMonitorMode(const QString &name, const QString &mode) {
    if (!isValidMonitorName(name) || !isValidModeString(mode)) {
        setError(tr("Invalid display mode request: %1 (%2)").arg(name, mode));
        return;
    }
    beginRevertGuard(tr("Changed %1 mode to %2").arg(name, mode));
    for (int i = 0; i < m_monitors.size(); ++i) {
        QVariantMap m = m_monitors[i].toMap();
        if (m.value(QStringLiteral("name")).toString() == name) {
            m.insert(QStringLiteral("currentMode"), mode);
            const QStringList parts = mode.split('@');
            const QStringList wh = parts.value(0).split('x');
            if (wh.size() == 2) {
                const int w = wh[0].toInt();
                const int h = wh[1].toInt();
                const double rr = parts.size() > 1 ? parts[1].toDouble() : m.value(QStringLiteral("refreshRate"), 60.0).toDouble();
                const double s = qMax(0.5, m.value(QStringLiteral("scale"), 1.0).toDouble());
                const int tf = m.value(QStringLiteral("transform")).toInt();
                int lw = qMax(1, qRound(static_cast<double>(w) / s));
                int lh = qMax(1, qRound(static_cast<double>(h) / s));
                if ((tf % 2) == 1)
                    qSwap(lw, lh);
                m.insert(QStringLiteral("width"), w);
                m.insert(QStringLiteral("height"), h);
                m.insert(QStringLiteral("refreshRate"), rr);
                m.insert(QStringLiteral("logicalWidth"), lw);
                m.insert(QStringLiteral("logicalHeight"), lh);
                m.insert(QStringLiteral("resolution"), QStringLiteral("%1×%2 @ %3 Hz").arg(w).arg(h).arg(qRound(rr)));
                m_monitors[i] = m;
            }
            break;
        }
    }
    emit stateChanged();

    runCommand(QStringLiteral("omarchy"),
               {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("resolution"),
                QStringLiteral("--monitor"), name, mode},
               tr("display resolution"),
               [this](bool, const QString &) { refreshMonitorsAsync(); });
}

void Backend::applyMonitorScale(const QString &name, double scale) {
    if (!isValidMonitorName(name) || !isValidScale(scale)) {
        setError(tr("Invalid display scale request: %1").arg(scale));
        return;
    }
    const QString scaleStr = QString::number(scale, 'g', 4);
    beginRevertGuard(tr("Changed %1 scale to %2x").arg(name, scaleStr));
    for (int i = 0; i < m_monitors.size(); ++i) {
        QVariantMap m = m_monitors[i].toMap();
        if (m.value(QStringLiteral("name")).toString() == name) {
            const int w = m.value(QStringLiteral("width")).toInt();
            const int h = m.value(QStringLiteral("height")).toInt();
            const int tf = m.value(QStringLiteral("transform")).toInt();
            int lw = qMax(1, qRound(static_cast<double>(w) / scale));
            int lh = qMax(1, qRound(static_cast<double>(h) / scale));
            if ((tf % 2) == 1)
                qSwap(lw, lh);
            m.insert(QStringLiteral("scale"), scale);
            m.insert(QStringLiteral("logicalWidth"), lw);
            m.insert(QStringLiteral("logicalHeight"), lh);
            m_monitors[i] = m;
            break;
        }
    }
    emit stateChanged();

    runCommand(QStringLiteral("omarchy"),
               {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("scaling"),
                QStringLiteral("--monitor"), name, scaleStr},
               tr("display scale"),
               [this](bool, const QString &) { refreshMonitorsAsync(); });
}

void Backend::applyMonitorRotation(const QString &name, int degrees) {
    if (!isValidMonitorName(name) || !isValidRotationDegrees(degrees)) {
        setError(tr("Invalid display orientation: %1").arg(degrees));
        return;
    }
    beginRevertGuard(tr("Rotated %1 to %2°").arg(name).arg(degrees));
    const int transform = degrees / 90;
    for (int i = 0; i < m_monitors.size(); ++i) {
        QVariantMap m = m_monitors[i].toMap();
        if (m.value(QStringLiteral("name")).toString() == name) {
            const int w = m.value(QStringLiteral("width")).toInt();
            const int h = m.value(QStringLiteral("height")).toInt();
            const double s = qMax(0.5, m.value(QStringLiteral("scale"), 1.0).toDouble());
            int lw = qMax(1, qRound(static_cast<double>(w) / s));
            int lh = qMax(1, qRound(static_cast<double>(h) / s));
            if ((transform % 2) == 1)
                qSwap(lw, lh);
            m.insert(QStringLiteral("transform"), transform);
            m.insert(QStringLiteral("rotationDeg"), degrees);
            m.insert(QStringLiteral("logicalWidth"), lw);
            m.insert(QStringLiteral("logicalHeight"), lh);
            m_monitors[i] = m;
            break;
        }
    }
    emit stateChanged();

    runCommand(QStringLiteral("omarchy"),
               {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("rotate"),
                QStringLiteral("--monitor"), name, QString::number(degrees)},
               tr("display orientation"),
               [this](bool, const QString &) { refreshMonitorsAsync(); });
}

void Backend::applyMonitorLayout(const QVariantList &layoutItems) {
    const QVariantList normalized = normalizeMonitorLayout(layoutItems);
    QStringList args;
    QHash<QString, QPoint> newPos;
    for (const QVariant &v : normalized) {
        const QVariantMap m = v.toMap();
        const QString name = m.value(QStringLiteral("name")).toString();
        if (!isValidMonitorName(name)) {
            setError(tr("Refused unsafe display name: %1").arg(name));
            return;
        }
        const int x = m.value(QStringLiteral("x")).toInt();
        const int y = m.value(QStringLiteral("y")).toInt();
        args << QStringLiteral("%1=%2x%3").arg(name).arg(x).arg(y);
        newPos.insert(name, QPoint(x, y));
    }
    if (args.isEmpty())
        return;

    beginRevertGuard(tr("Updated multi-monitor layout arrangement"));
    for (int i = 0; i < m_monitors.size(); ++i) {
        QVariantMap m = m_monitors[i].toMap();
        const QString name = m.value(QStringLiteral("name")).toString();
        if (newPos.contains(name)) {
            m.insert(QStringLiteral("x"), newPos[name].x());
            m.insert(QStringLiteral("y"), newPos[name].y());
            m_monitors[i] = m;
        }
    }
    emit stateChanged();

    runCommand(QStringLiteral("omarchy-hyprland-monitor-layout"), args, tr("display layout"),
               [this](bool, const QString &) { refreshMonitorsAsync(); });
}

void Backend::alignDisplays(bool vertical) {
    const QVariantList arranged = arrangeSideBySide(m_monitors, vertical);
    if (arranged.size() < 2) {
        setStatus(tr("Connect at least two active displays to auto-arrange"));
        return;
    }
    applyMonitorLayout(arranged);
}

void Backend::setInternalMonitorEnabled(bool enabled) {
    if (!enabled && !m_hasExternalMonitor) {
        setError(tr("Cannot disable internal display while no external monitor is active."));
        return;
    }
    m_internalMonitorEnabled = enabled;
    emit stateChanged();
    runCommand(QStringLiteral("omarchy"),
               {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("internal"),
                enabled ? QStringLiteral("on") : QStringLiteral("off")},
               tr("internal display"),
               [this](bool, const QString &) { refreshMonitorsAsync(); });
}

void Backend::setMirrorMode(bool enabled) {
    if (enabled && (!m_hasExternalMonitor || m_internalMonitorName.isEmpty())) {
        setError(tr("Mirror mode requires both an internal display and an external monitor."));
        return;
    }
    m_mirrorModeEnabled = enabled;
    emit stateChanged();
    runCommand(QStringLiteral("omarchy"),
               {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("internal"),
                QStringLiteral("mirror"), enabled ? QStringLiteral("on") : QStringLiteral("off")},
               tr("display mirroring"),
               [this](bool, const QString &) { refreshMonitorsAsync(); });
}

void Backend::identifyDisplays() {
    QStringList parts;
    int idx = 1;
    for (const QVariant &v : m_monitors) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("disabled")).toBool())
            continue;
        parts << QStringLiteral("%1: %2 (%3×%4)")
                     .arg(idx++)
                     .arg(m.value(QStringLiteral("name")).toString())
                     .arg(m.value(QStringLiteral("width")).toInt())
                     .arg(m.value(QStringLiteral("height")).toInt());
    }
    const QString summary = parts.isEmpty() ? tr("No active displays detected") : parts.join(QStringLiteral("  ·  "));
    runCommand(QStringLiteral("omarchy-notification-send"),
               {QStringLiteral("-g"), QStringLiteral("󰍹"), summary},
               tr("display identification"));
    setStatus(summary);
}

void Backend::revertDisplayChanges() {
    m_revertTimer.stop();
    m_revertSecondsRemaining = 0;
    m_pendingRevertSummary.clear();

    const QVariantList snapshot = m_preChangeMonitors;
    m_preChangeMonitors.clear();
    if (snapshot.isEmpty()) {
        emit stateChanged();
        return;
    }

    QHash<QString, QVariantMap> curByName;
    for (const QVariant &v : m_monitors)
        curByName.insert(v.toMap().value(QStringLiteral("name")).toString(), v.toMap());

    QList<std::tuple<QString, QStringList, QString>> queue;
    QStringList layoutArgs;

    for (const QVariant &v : snapshot) {
        const QVariantMap prev = v.toMap();
        const QString name = prev.value(QStringLiteral("name")).toString();
        if (!isValidMonitorName(name))
            continue;
        const QVariantMap cur = curByName.value(name);
        if (!prev.value(QStringLiteral("disabled")).toBool() && !prev.value(QStringLiteral("isMirrored")).toBool()) {
            layoutArgs << QStringLiteral("%1=%2x%3")
                              .arg(name)
                              .arg(prev.value(QStringLiteral("x")).toInt())
                              .arg(prev.value(QStringLiteral("y")).toInt());
        }
        const QString prevMode = prev.value(QStringLiteral("currentMode")).toString();
        if (!prevMode.isEmpty() && prevMode != cur.value(QStringLiteral("currentMode")).toString()
            && isValidModeString(prevMode)) {
            queue.append({QStringLiteral("omarchy"),
                          {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("resolution"),
                           QStringLiteral("--monitor"), name, prevMode},
                          tr("revert resolution")});
        }
        const double prevScale = prev.value(QStringLiteral("scale"), 1.0).toDouble();
        if (std::abs(prevScale - cur.value(QStringLiteral("scale"), 1.0).toDouble()) > 0.005
            && isValidScale(prevScale)) {
            queue.append({QStringLiteral("omarchy"),
                          {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("scaling"),
                           QStringLiteral("--monitor"), name, QString::number(prevScale, 'g', 4)},
                          tr("revert scale")});
        }
        const int prevDeg = prev.value(QStringLiteral("rotationDeg")).toInt();
        if (prevDeg != cur.value(QStringLiteral("rotationDeg")).toInt() && isValidRotationDegrees(prevDeg)) {
            queue.append({QStringLiteral("omarchy"),
                          {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("rotate"),
                           QStringLiteral("--monitor"), name, QString::number(prevDeg)},
                          tr("revert orientation")});
        }
    }
    if (layoutArgs.size() > 1) {
        queue.append({QStringLiteral("omarchy-hyprland-monitor-layout"), layoutArgs, tr("revert layout")});
    }

    m_monitors = snapshot;
    updateMonitorDerivedFlags();
    emit stateChanged();

    runCommandQueue(queue, [this]() {
        setStatus(tr("Reverted display changes"));
        refreshMonitorsAsync();
    });
}

void Backend::loadDisplayProfiles() {
    m_displayProfiles.clear();
    QFile f(m_paths.configDir + QStringLiteral("/opro-display-profiles.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
    const QJsonArray arr = root.value(QStringLiteral("profiles")).toArray();
    for (const QJsonValue &v : arr) {
        const QJsonObject obj = v.toObject();
        const QString name = obj.value(QStringLiteral("name")).toString().trimmed();
        if (name.isEmpty())
            continue;
        QVariantMap prof;
        prof.insert(QStringLiteral("name"), name);
        prof.insert(QStringLiteral("savedAt"), obj.value(QStringLiteral("savedAt")).toString());
        prof.insert(QStringLiteral("monitors"), obj.value(QStringLiteral("monitors")).toArray().toVariantList());
        m_displayProfiles.append(prof);
    }
}

bool Backend::saveDisplayProfilesFile(const QString &label) {
    QJsonArray arr;
    for (const QVariant &v : m_displayProfiles) {
        const QVariantMap prof = v.toMap();
        QJsonObject obj;
        obj.insert(QStringLiteral("name"), prof.value(QStringLiteral("name")).toString());
        obj.insert(QStringLiteral("savedAt"), prof.value(QStringLiteral("savedAt")).toString());
        obj.insert(QStringLiteral("monitors"), QJsonArray::fromVariantList(prof.value(QStringLiteral("monitors")).toList()));
        arr.append(obj);
    }
    QJsonObject root;
    root.insert(QStringLiteral("version"), 1);
    root.insert(QStringLiteral("profiles"), arr);

    QString err;
    if (!writeJsonAtomic(m_paths.configDir + QStringLiteral("/opro-display-profiles.json"), root, &err)) {
        setError(err.isEmpty() ? label : err);
        return false;
    }
    return true;
}

void Backend::saveDisplayProfile(const QString &profileName) {
    const QString clean = profileName.trimmed();
    if (clean.isEmpty()) {
        setError(tr("Enter a profile name first."));
        return;
    }
    if (m_monitors.isEmpty()) {
        setError(tr("No connected displays to save into a profile."));
        return;
    }

    QVariantList mons;
    for (const QVariant &v : m_monitors) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("disabled")).toBool() || m.value(QStringLiteral("isMirrored")).toBool())
            continue;
        QVariantMap entry;
        entry.insert(QStringLiteral("name"), m.value(QStringLiteral("name")).toString());
        entry.insert(QStringLiteral("mode"), m.value(QStringLiteral("currentMode")).toString());
        entry.insert(QStringLiteral("x"), m.value(QStringLiteral("x")).toInt());
        entry.insert(QStringLiteral("y"), m.value(QStringLiteral("y")).toInt());
        entry.insert(QStringLiteral("scale"), m.value(QStringLiteral("scale"), 1.0).toDouble());
        entry.insert(QStringLiteral("rotationDeg"), m.value(QStringLiteral("rotationDeg")).toInt(0));
        mons.append(entry);
    }

    QVariantMap prof;
    prof.insert(QStringLiteral("name"), clean);
    prof.insert(QStringLiteral("savedAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate));
    prof.insert(QStringLiteral("monitors"), mons);

    bool replaced = false;
    for (int i = 0; i < m_displayProfiles.size(); ++i) {
        if (m_displayProfiles[i].toMap().value(QStringLiteral("name")).toString().compare(clean, Qt::CaseInsensitive) == 0) {
            m_displayProfiles[i] = prof;
            replaced = true;
            break;
        }
    }
    if (!replaced)
        m_displayProfiles.append(prof);

    if (saveDisplayProfilesFile(tr("display profile"))) {
        setStatus(tr("Saved display profile '%1'").arg(clean));
        emit stateChanged();
    }
}

void Backend::applyDisplayProfile(const QString &profileName) {
    QVariantMap chosen;
    for (const QVariant &v : m_displayProfiles) {
        const QVariantMap p = v.toMap();
        if (p.value(QStringLiteral("name")).toString() == profileName) {
            chosen = p;
            break;
        }
    }
    if (chosen.isEmpty()) {
        setError(tr("Display profile not found: %1").arg(profileName));
        return;
    }

    QSet<QString> connectedNames;
    for (const QVariant &v : m_monitors)
        connectedNames.insert(v.toMap().value(QStringLiteral("name")).toString());

    const QVariantList savedMons = chosen.value(QStringLiteral("monitors")).toList();
    QList<std::tuple<QString, QStringList, QString>> queue;
    QStringList layoutArgs;

    for (const QVariant &v : savedMons) {
        const QVariantMap sm = v.toMap();
        const QString name = sm.value(QStringLiteral("name")).toString();
        if (!isValidMonitorName(name) || !connectedNames.contains(name))
            continue;
        const QString mode = sm.value(QStringLiteral("mode")).toString();
        if (isValidModeString(mode)) {
            queue.append({QStringLiteral("omarchy"),
                          {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("resolution"),
                           QStringLiteral("--monitor"), name, mode},
                          tr("profile resolution")});
        }
        const double scale = sm.value(QStringLiteral("scale"), 1.0).toDouble();
        if (isValidScale(scale)) {
            queue.append({QStringLiteral("omarchy"),
                          {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("scaling"),
                           QStringLiteral("--monitor"), name, QString::number(scale, 'g', 4)},
                          tr("profile scale")});
        }
        const int deg = sm.value(QStringLiteral("rotationDeg")).toInt();
        if (isValidRotationDegrees(deg)) {
            queue.append({QStringLiteral("omarchy"),
                          {QStringLiteral("hyprland"), QStringLiteral("monitor"), QStringLiteral("rotate"),
                           QStringLiteral("--monitor"), name, QString::number(deg)},
                          tr("profile orientation")});
        }
        layoutArgs << QStringLiteral("%1=%2x%3")
                          .arg(name)
                          .arg(sm.value(QStringLiteral("x")).toInt())
                          .arg(sm.value(QStringLiteral("y")).toInt());
    }
    if (layoutArgs.size() > 1) {
        queue.append({QStringLiteral("omarchy-hyprland-monitor-layout"), layoutArgs, tr("profile layout")});
    }
    if (queue.isEmpty()) {
        setError(tr("None of the displays in profile '%1' are currently connected.").arg(profileName));
        return;
    }

    beginRevertGuard(tr("Applied display profile '%1'").arg(profileName));
    runCommandQueue(queue, [this, profileName]() {
        setStatus(tr("Applied display profile '%1'").arg(profileName));
        refreshMonitorsAsync();
    });
}

void Backend::deleteDisplayProfile(const QString &profileName) {
    for (int i = 0; i < m_displayProfiles.size(); ++i) {
        if (m_displayProfiles[i].toMap().value(QStringLiteral("name")).toString() == profileName) {
            m_displayProfiles.removeAt(i);
            if (saveDisplayProfilesFile(tr("delete display profile"))) {
                setStatus(tr("Deleted display profile '%1'").arg(profileName));
                emit stateChanged();
            }
            return;
        }
    }
}

namespace {
QString gestureLuaCommand(const QString &action, bool hasOmarchy) {
    const QString ipcPrefix = hasOmarchy
        ? QStringLiteral("omarchy-shell shell toggle ")
        : QStringLiteral("\"$HOME/.local/bin/opro-shell-ipc\" shell toggle ");
    if (action == QLatin1String("overview"))
        return ipcPrefix + QStringLiteral("opro.overview");
    if (action == QLatin1String("launcher"))
        return ipcPrefix + QStringLiteral("opro.launcher");
    if (action == QLatin1String("drawer"))
        return ipcPrefix + QStringLiteral("opro.drawer");
    if (action == QLatin1String("capture"))
        return ipcPrefix + QStringLiteral("opro.capture");
    return {};
}

QString luaQuoteSingle(const QString &s) {
    QString out = s;
    out.replace('\\', QStringLiteral("\\\\"));
    out.replace('"', QStringLiteral("\\\""));
    out.replace('\n', ' ');
    out.replace('\r', ' ');
    return QStringLiteral("\"") + out + QStringLiteral("\"");
}
} // namespace

void Backend::loadGesturesState() {
    m_gesture3Up = QStringLiteral("overview");
    m_gesture3Down = QStringLiteral("launcher");
    m_gesture4Up = QStringLiteral("drawer");
    m_customShortcuts.clear();

    const QString raw = readTrimmed(m_paths.hyprDir + QStringLiteral("/opro-gestures.json"));
    if (raw.isEmpty())
        return;
    const QJsonDocument doc = QJsonDocument::fromJson(raw.toUtf8());
    if (!doc.isObject())
        return;
    const QJsonObject obj = doc.object();
    const QStringList valid{"overview", "launcher", "drawer", "capture", "off"};
    const QString g3u = obj.value(QStringLiteral("gesture3Up")).toString();
    const QString g3d = obj.value(QStringLiteral("gesture3Down")).toString();
    const QString g4u = obj.value(QStringLiteral("gesture4Up")).toString();
    if (valid.contains(g3u)) m_gesture3Up = g3u;
    if (valid.contains(g3d)) m_gesture3Down = g3d;
    if (valid.contains(g4u)) m_gesture4Up = g4u;

    const QJsonArray arr = obj.value(QStringLiteral("customShortcuts")).toArray();
    for (const QJsonValue &v : arr) {
        if (!v.isObject()) continue;
        const QJsonObject o = v.toObject();
        const QString id = o.value(QStringLiteral("id")).toString().trimmed();
        const QString keys = o.value(QStringLiteral("keys")).toString().trimmed();
        const QString label = o.value(QStringLiteral("label")).toString().trimmed();
        const QString cmd = o.value(QStringLiteral("command")).toString().trimmed();
        if (!keys.isEmpty() && !cmd.isEmpty()) {
            m_customShortcuts.append(QVariantMap{
                {QStringLiteral("id"), id.isEmpty() ? QStringLiteral("cs-%1").arg(m_customShortcuts.size() + 1) : id},
                {QStringLiteral("keys"), keys},
                {QStringLiteral("label"), label.isEmpty() ? keys : label},
                {QStringLiteral("command"), cmd},
            });
        }
    }
}

QString Backend::generateGesturesLua() const {
    QStringList lines;
    lines << QStringLiteral("-- Generated by Opro Settings -> Input & Shortcuts (do not edit manually)");
    const QList<std::tuple<int, QString, QString>> slotsList{
        {3, QStringLiteral("up"), m_gesture3Up},
        {3, QStringLiteral("down"), m_gesture3Down},
        {4, QStringLiteral("up"), m_gesture4Up},
    };
    for (const auto &entry : slotsList) {
        const int fingers = std::get<0>(entry);
        const QString dir = std::get<1>(entry);
        const QString action = std::get<2>(entry);
        lines << QStringLiteral("hl.gesture({ fingers = %1, direction = \"%2\", action = \"unset\" })")
                     .arg(fingers)
                     .arg(dir);
        const QString cmd = gestureLuaCommand(action, m_hasOmarchy);
        if (!cmd.isEmpty()) {
            lines << QStringLiteral(
                         "hl.gesture({ fingers = %1, direction = \"%2\", action = function() hl.exec_cmd(%3) end })")
                         .arg(fingers)
                         .arg(dir)
                         .arg(luaQuoteSingle(cmd));
        }
    }
    if (!m_customShortcuts.isEmpty()) {
        lines << QString();
        for (const QVariant &v : m_customShortcuts) {
            const QVariantMap m = v.toMap();
            const QString keys = m.value(QStringLiteral("keys")).toString().trimmed();
            const QString cmd = m.value(QStringLiteral("command")).toString().trimmed();
            if (keys.isEmpty() || cmd.isEmpty())
                continue;
            lines << QStringLiteral("hl.bind(%1, hl.dsp.exec_cmd(%2))")
                         .arg(luaQuoteSingle(keys))
                         .arg(luaQuoteSingle(cmd));
        }
    }
    return lines.join('\n') + '\n';
}

bool Backend::saveGesturesAndReload(const QString &label) {
    QJsonObject obj;
    obj[QStringLiteral("gesture3Up")] = m_gesture3Up;
    obj[QStringLiteral("gesture3Down")] = m_gesture3Down;
    obj[QStringLiteral("gesture4Up")] = m_gesture4Up;
    QJsonArray arr;
    for (const QVariant &v : m_customShortcuts) {
        const QVariantMap m = v.toMap();
        QJsonObject o;
        o[QStringLiteral("id")] = m.value(QStringLiteral("id")).toString();
        o[QStringLiteral("keys")] = m.value(QStringLiteral("keys")).toString();
        o[QStringLiteral("label")] = m.value(QStringLiteral("label")).toString();
        o[QStringLiteral("command")] = m.value(QStringLiteral("command")).toString();
        arr.append(o);
    }
    obj[QStringLiteral("customShortcuts")] = arr;

    QDir().mkpath(m_paths.hyprDir);
    QString err;
    if (!writeTextAtomic(m_paths.hyprDir + QStringLiteral("/opro-gestures.json"),
                         QJsonDocument(obj).toJson(QJsonDocument::Indented), &err)
        || !writeTextAtomic(m_paths.hyprDir + QStringLiteral("/opro-gestures.lua"),
                            generateGesturesLua().toUtf8(), &err)) {
        setError(tr("Failed to save %1: %2").arg(label, err));
        return false;
    }
    if (!m_testMode) {
        runCommand(QStringLiteral("hyprctl"), {QStringLiteral("reload")}, label);
    } else {
        setStatus(tr("Updated %1").arg(label));
    }
    emit stateChanged();
    return true;
}

void Backend::setGestureAction(const QString &slot, const QString &action) {
    const QString cleanSlot = slot.trimmed().toLower();
    const QString cleanAct = normalizeChoice(action, {"overview", "launcher", "drawer", "capture", "off"}, "");
    if (cleanAct.isEmpty())
        return;
    if (cleanSlot == QLatin1String("3up"))
        m_gesture3Up = cleanAct;
    else if (cleanSlot == QLatin1String("3down"))
        m_gesture3Down = cleanAct;
    else if (cleanSlot == QLatin1String("4up"))
        m_gesture4Up = cleanAct;
    else
        return;
    saveGesturesAndReload(tr("touchpad gestures"));
}

void Backend::addCustomShortcut(const QString &keys, const QString &label, const QString &command) {
    const QString k = keys.trimmed();
    const QString c = command.trimmed();
    const QString l = label.trimmed().isEmpty() ? k : label.trimmed();
    if (k.isEmpty() || c.isEmpty()) {
        setError(tr("Enter both a key combination and a command."));
        return;
    }
    const QString id = QStringLiteral("cs-%1").arg(QDateTime::currentMSecsSinceEpoch());
    m_customShortcuts.append(QVariantMap{
        {QStringLiteral("id"), id},
        {QStringLiteral("keys"), k},
        {QStringLiteral("label"), l},
        {QStringLiteral("command"), c},
    });
    saveGesturesAndReload(tr("custom shortcuts"));
}

void Backend::removeCustomShortcut(const QString &id) {
    for (int i = 0; i < m_customShortcuts.size(); ++i) {
        if (m_customShortcuts[i].toMap().value(QStringLiteral("id")).toString() == id) {
            m_customShortcuts.removeAt(i);
            saveGesturesAndReload(tr("custom shortcuts"));
            return;
        }
    }
}

