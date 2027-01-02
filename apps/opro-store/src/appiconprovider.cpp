#include "appiconprovider.h"

#include <QBuffer>
#include <QColor>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QImageReader>
#include <QPainter>
#include <QPainterPath>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>
#include <utility>

namespace {

QString sanitizeKeyToken(const QString &raw) {
    QString out;
    out.reserve(raw.size());
    for (const QChar c : raw.trimmed().toLower()) {
        if (c.isLetterOrNumber() || c == '-' || c == '_' || c == '.')
            out.append(c);
        else
            out.append('_');
    }
    while (out.contains(QStringLiteral("..")))
        out.replace(QStringLiteral(".."), QStringLiteral("_"));
    return out;
}

QString stripPackageSuffixes(const QString &raw) {
    QString s = raw.trimmed().toLower();
    static const char *suffixes[] = {
        "-nightly", "-desktop", "-browser", "-fresh", "-git", "-bin", "-appimage"
    };
    bool stripped = true;
    while (stripped) {
        stripped = false;
        for (const char *suf : suffixes) {
            const QString q = QLatin1String(suf);
            if (s.endsWith(q) && s.size() > q.size() + 1) {
                s.chop(q.size());
                stripped = true;
                break;
            }
        }
    }
    return s;
}

QStringList aliasesForKey(const QString &key) {
    static const QHash<QString, QStringList> map = {
        {QStringLiteral("visual-studio-code-bin"), {QStringLiteral("vscode"), QStringLiteral("visual-studio-code"), QStringLiteral("com.microsoft.vscode"), QStringLiteral("code")}},
        {QStringLiteral("visual-studio-code"), {QStringLiteral("vscode"), QStringLiteral("com.microsoft.vscode"), QStringLiteral("code")}},
        {QStringLiteral("com.visualstudio.code"), {QStringLiteral("vscode"), QStringLiteral("visual-studio-code"), QStringLiteral("com.microsoft.vscode"), QStringLiteral("code")}},
        {QStringLiteral("code"), {QStringLiteral("vscode"), QStringLiteral("visual-studio-code"), QStringLiteral("com.microsoft.vscode")}},
        {QStringLiteral("libreoffice-fresh"), {QStringLiteral("libreoffice-startcenter"), QStringLiteral("libreoffice-writer"), QStringLiteral("libreoffice")}},
        {QStringLiteral("org.libreoffice.libreoffice"), {QStringLiteral("libreoffice-startcenter"), QStringLiteral("libreoffice-writer"), QStringLiteral("libreoffice")}},
        {QStringLiteral("brave-bin"), {QStringLiteral("brave-browser"), QStringLiteral("brave"), QStringLiteral("brave-desktop")}},
        {QStringLiteral("com.brave.browser"), {QStringLiteral("brave-browser"), QStringLiteral("brave")}},
        {QStringLiteral("zen-browser-bin"), {QStringLiteral("zen-browser"), QStringLiteral("zen")}},
        {QStringLiteral("app.zen_browser.zen"), {QStringLiteral("zen-browser"), QStringLiteral("zen")}},
        {QStringLiteral("telegram-desktop"), {QStringLiteral("telegram"), QStringLiteral("org.telegram.desktop")}},
        {QStringLiteral("org.telegram.desktop"), {QStringLiteral("telegram"), QStringLiteral("telegram-desktop")}},
        {QStringLiteral("obs-studio"), {QStringLiteral("com.obsproject.studio"), QStringLiteral("obs")}},
        {QStringLiteral("com.obsproject.studio"), {QStringLiteral("obs-studio"), QStringLiteral("obs")}},
        {QStringLiteral("heroic-games-launcher-bin"), {QStringLiteral("heroic"), QStringLiteral("com.heroicgameslauncher.hgl")}},
        {QStringLiteral("com.heroicgameslauncher.hgl"), {QStringLiteral("heroic"), QStringLiteral("heroic-games-launcher")}},
        {QStringLiteral("spotify"), {QStringLiteral("spotify-client"), QStringLiteral("com.spotify.client")}},
        {QStringLiteral("com.spotify.client"), {QStringLiteral("spotify"), QStringLiteral("spotify-client")}},
        {QStringLiteral("neovim"), {QStringLiteral("nvim")}},
        {QStringLiteral("nvim"), {QStringLiteral("neovim")}},
        {QStringLiteral("github-cli"), {QStringLiteral("github"), QStringLiteral("gh")}},
        {QStringLiteral("gh"), {QStringLiteral("github-cli"), QStringLiteral("github")}},
        {QStringLiteral("claude-code"), {QStringLiteral("claude")}},
        {QStringLiteral("lmstudio"), {QStringLiteral("lm-studio")}},
        {QStringLiteral("google-chrome"), {QStringLiteral("com.google.chrome"), QStringLiteral("chrome")}},
        {QStringLiteral("chromium"), {QStringLiteral("chromium-browser"), QStringLiteral("org.chromium.chromium")}},
        {QStringLiteral("chromium-browser"), {QStringLiteral("chromium"), QStringLiteral("org.chromium.chromium")}},
        {QStringLiteral("mozillafirefox"), {QStringLiteral("firefox")}},
        {QStringLiteral("docker.io"), {QStringLiteral("docker")}},
        {QStringLiteral("moby-engine"), {QStringLiteral("docker")}},
        {QStringLiteral("steam-installer"), {QStringLiteral("steam")}},
        {QStringLiteral("libreoffice"), {QStringLiteral("libreoffice-startcenter"), QStringLiteral("libreoffice-writer")}},
        {QStringLiteral("org.mozilla.firefox"), {QStringLiteral("firefox")}},
        {QStringLiteral("org.blender.blender"), {QStringLiteral("blender")}},
        {QStringLiteral("org.gimp.gimp"), {QStringLiteral("gimp")}},
        {QStringLiteral("org.inkscape.inkscape"), {QStringLiteral("inkscape")}},
        {QStringLiteral("org.kde.kdenlive"), {QStringLiteral("kdenlive")}},
        {QStringLiteral("com.valvesoftware.steam"), {QStringLiteral("steam")}},
        {QStringLiteral("net.lutris.lutris"), {QStringLiteral("lutris")}},
        {QStringLiteral("org.videolan.vlc"), {QStringLiteral("vlc")}},
        {QStringLiteral("md.obsidian.obsidian"), {QStringLiteral("obsidian")}},
        {QStringLiteral("com.discordapp.discord"), {QStringLiteral("discord")}},
        {QStringLiteral("com.bitwarden.desktop"), {QStringLiteral("bitwarden")}},
        {QStringLiteral("dev.zed.zed"), {QStringLiteral("zed"), QStringLiteral("dev.zed.zed")}},
        {QStringLiteral("android-sdk"), {QStringLiteral("android-studio"), QStringLiteral("android")}},
        {QStringLiteral("jdk"), {QStringLiteral("java")}}
    };
    return map.value(key.toLower());
}

int scoreIconCandidate(const QString &filePath, const QString &suffixLower) {
    const QString low = filePath.toLower();
    if (low.contains(QStringLiteral("/symbolic/")) || low.endsWith(QStringLiteral("-symbolic.svg")))
        return -1;

    int score = 0;
    if (suffixLower == QLatin1String("svg") || suffixLower == QLatin1String("svgz"))
        score += 200;
    else if (suffixLower == QLatin1String("png"))
        score += 120;
    else if (suffixLower == QLatin1String("webp"))
        score += 90;
    else if (suffixLower == QLatin1String("xpm"))
        score += 20;

    if (low.contains(QStringLiteral("/hicolor/")))
        score += 50;
    else if (low.contains(QStringLiteral("/breeze")))
        score += 40;
    else if (low.contains(QStringLiteral("/papirus")))
        score += 40;
    else if (low.contains(QStringLiteral("/adwaita")))
        score += 25;

    if (low.contains(QStringLiteral("/scalable/")))
        score += 100;
    else if (low.contains(QStringLiteral("/256x256/")) || low.contains(QStringLiteral("/512x512/")))
        score += 90;
    else if (low.contains(QStringLiteral("/128x128/")))
        score += 80;
    else if (low.contains(QStringLiteral("/96x96/")) || low.contains(QStringLiteral("/64x64/")))
        score += 70;
    else if (low.contains(QStringLiteral("/48x48/")))
        score += 55;
    else if (low.contains(QStringLiteral("/32x32/")))
        score += 30;
    else if (low.contains(QStringLiteral("/16x16/")) || low.contains(QStringLiteral("/22x22/")))
        score += 10;

    if (low.contains(QStringLiteral("/apps/")))
        score += 30;

    return score;
}

QColor sourceTintColor(const QString &source) {
    if (source == QLatin1String("arch"))
        return QColor(QStringLiteral("#5e9eff"));
    if (source == QLatin1String("apt"))
        return QColor(QStringLiteral("#e95420"));
    if (source == QLatin1String("dnf"))
        return QColor(QStringLiteral("#51a2da"));
    if (source == QLatin1String("zypper"))
        return QColor(QStringLiteral("#73ba25"));
    if (source == QLatin1String("aur"))
        return QColor(QStringLiteral("#bb9af7"));
    if (source == QLatin1String("flatpak"))
        return QColor(QStringLiteral("#38d9f0"));
    if (source == QLatin1String("snap"))
        return QColor(QStringLiteral("#ff9e64"));
    if (source == QLatin1String("mise"))
        return QColor(QStringLiteral("#2ee6a6"));
    return QColor(QStringLiteral("#7aa2f7"));
}

QString monogramForName(const QString &name) {
    QString clean = name.trimmed();
    if (clean.contains('.')) {
        const QString tail = clean.section('.', -1);
        if (!tail.isEmpty() && tail != QLatin1String("desktop"))
            clean = tail;
    }
    if (clean.contains(':')) {
        const QString after = clean.section(':', -1);
        if (!after.isEmpty())
            clean = after;
    }
    QStringList parts = clean.split(QRegularExpression(QStringLiteral("[-_\\s]+")), Qt::SkipEmptyParts);
    QString letters;
    for (const QString &p : parts) {
        if (!p.isEmpty() && p.at(0).isLetterOrNumber())
            letters.append(p.at(0).toUpper());
        if (letters.size() >= 2)
            break;
    }
    if (letters.size() < 2 && clean.size() >= 2) {
        letters.clear();
        for (const QChar c : clean) {
            if (c.isLetterOrNumber()) {
                letters.append(c.toUpper());
                if (letters.size() >= 2)
                    break;
            }
        }
    }
    return letters.isEmpty() ? QStringLiteral("PK") : letters;
}

QString dashboardSvgUrl(const QString &slug) {
    return QStringLiteral("https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/%1.svg").arg(slug);
}

QString deviconSvgUrl(const QString &tech, const QString &variant = QStringLiteral("original")) {
    return QStringLiteral("https://cdn.jsdelivr.net/gh/devicons/devicon@latest/icons/%1/%1-%2.svg").arg(tech, variant);
}

} // namespace

AppIconResolver::Config AppIconResolver::defaultConfig() {
    const QString home = QDir::homePath();
    const QString xdgData = qEnvironmentVariable("XDG_DATA_HOME", home + QStringLiteral("/.local/share"));
    QString cacheLoc = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    if (cacheLoc.isEmpty())
        cacheLoc = home + QStringLiteral("/.cache/opro-store");

    Config cfg;
    cfg.applicationDirs = {
        xdgData + QStringLiteral("/applications"),
        QStringLiteral("/usr/share/applications"),
        xdgData + QStringLiteral("/flatpak/exports/share/applications"),
        QStringLiteral("/var/lib/flatpak/exports/share/applications"),
        QStringLiteral("/var/lib/snapd/desktop/applications")
    };
    cfg.iconRoots = {
        xdgData + QStringLiteral("/icons"),
        QStringLiteral("/usr/share/icons"),
        QStringLiteral("/var/lib/flatpak/exports/share/icons"),
        QStringLiteral("/var/lib/flatpak/appstream/flathub/x86_64/active/icons"),
        QStringLiteral("/usr/share/swcatalog/icons"),
        QStringLiteral("/usr/share/pixmaps"),
        QStringLiteral("/var/lib/snapd/desktop/icons")
    };
    cfg.cacheDir = cacheLoc + QStringLiteral("/icons");
    return cfg;
}

AppIconResolver::AppIconResolver(Config config) : m_cfg(std::move(config)) {
    rebuildLocalIndex();
}

void AppIconResolver::rebuildLocalIndex() {
    QHash<QString, DesktopInfo> desktopIdx;
    QHash<QString, QString> iconFiles;
    QHash<QString, int> iconScores;
    QHash<QString, QString> cacheFiles;

    // 1. Desktop entries
    for (int i = m_cfg.applicationDirs.size() - 1; i >= 0; --i) {
        QDir dir(m_cfg.applicationDirs.at(i));
        if (!dir.exists())
            continue;
        for (const QFileInfo &info : dir.entryInfoList({QStringLiteral("*.desktop")}, QDir::Files)) {
            QFile f(info.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly))
                continue;

            bool inEntry = false;
            bool hidden = false;
            bool noDisplay = false;
            QString type;
            DesktopInfo d;
            while (!f.atEnd()) {
                const QString line = QString::fromUtf8(f.readLine()).trimmed();
                if (line.isEmpty() || line.startsWith('#'))
                    continue;
                if (line.startsWith('[')) {
                    inEntry = (line == QLatin1String("[Desktop Entry]"));
                    continue;
                }
                if (!inEntry)
                    continue;
                if (line.startsWith(QLatin1String("Type=")) && type.isEmpty())
                    type = line.mid(5).trimmed();
                else if (line.startsWith(QLatin1String("Hidden=")))
                    hidden = (line.mid(7).trimmed().compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
                else if (line.startsWith(QLatin1String("NoDisplay=")))
                    noDisplay = (line.mid(10).trimmed().compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
                else if (line.startsWith(QLatin1String("Icon=")) && d.icon.isEmpty())
                    d.icon = line.mid(5).trimmed();
                else if (line.startsWith(QLatin1String("Exec=")) && d.exec.isEmpty())
                    d.exec = line.mid(5).trimmed();
                else if (line.startsWith(QLatin1String("StartupWMClass=")) && d.wmClass.isEmpty())
                    d.wmClass = line.mid(15).trimmed();
            }
            if (!hidden && !noDisplay && (type.isEmpty() || type == QLatin1String("Application")))
                d.desktopId = info.completeBaseName();
            if (d.icon.isEmpty() && d.desktopId.isEmpty())
                continue;

            const QString id = info.completeBaseName().toLower();
            desktopIdx.insert(id, d);
            if (!d.wmClass.isEmpty())
                desktopIdx.insert(d.wmClass.toLower(), d);
            if (!d.exec.isEmpty()) {
                QString cmd = d.exec.section(' ', 0, 0);
                cmd = QFileInfo(cmd).fileName().toLower();
                if (!cmd.isEmpty() && cmd != QLatin1String("env") && cmd != QLatin1String("sh") && cmd != QLatin1String("bash"))
                    desktopIdx.insert(cmd, d);
            }
            if (id.contains('.')) {
                const QString tail = id.section('.', -1);
                if (!tail.isEmpty() && !desktopIdx.contains(tail))
                    desktopIdx.insert(tail, d);
            }
        }
    }

    // 2. Local icon directories
    const QStringList nameFilters = {
        QStringLiteral("*.svg"), QStringLiteral("*.svgz"),
        QStringLiteral("*.png"), QStringLiteral("*.webp"), QStringLiteral("*.xpm")
    };
    for (const QString &root : std::as_const(m_cfg.iconRoots)) {
        if (root.isEmpty() || !QDir(root).exists())
            continue;
        QDirIterator it(root, nameFilters, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString path = it.next();
            const QFileInfo fi(path);
            const QString suffix = fi.suffix().toLower();
            const int score = scoreIconCandidate(path, suffix);
            if (score < 0)
                continue;
            const QString key = fi.completeBaseName().toLower();
            if (!iconScores.contains(key) || score > iconScores.value(key)) {
                iconScores.insert(key, score);
                iconFiles.insert(key, path);
            }
        }
    }

    // 3. Cached downloaded icons
    if (!m_cfg.cacheDir.isEmpty() && QDir(m_cfg.cacheDir).exists()) {
        QDir cdir(m_cfg.cacheDir);
        for (const QFileInfo &fi : cdir.entryInfoList({QStringLiteral("*.svg"), QStringLiteral("*.png")}, QDir::Files)) {
            cacheFiles.insert(fi.completeBaseName(), fi.absoluteFilePath());
        }
    }

    QMutexLocker locker(&m_mutex);
    m_desktopIndex = std::move(desktopIdx);
    m_iconFiles = std::move(iconFiles);
    m_iconScores = std::move(iconScores);
    m_cacheFiles = std::move(cacheFiles);
}

QString AppIconResolver::safeCacheKey(const QString &source, const QString &name, const QString &iconHint) {
    const QString cleanHint = sanitizeKeyToken(iconHint);
    const QString cleanSrc = sanitizeKeyToken(source);
    const QString cleanName = sanitizeKeyToken(name);
    QString base = cleanHint.isEmpty() ? cleanName : cleanHint;
    if (base.isEmpty())
        base = QStringLiteral("pkg");
    return (cleanSrc.isEmpty() ? QStringLiteral("app") : cleanSrc) + QStringLiteral("_") + base;
}

QStringList AppIconResolver::candidateKeysFor(const QString &source, const QString &name, const QString &iconHint) const {
    QStringList out;
    auto pushKey = [&out](const QString &k) {
        const QString clean = k.trimmed().toLower();
        if (!clean.isEmpty() && !out.contains(clean))
            out.append(clean);
    };

    if (!iconHint.isEmpty()) {
        if (QFileInfo(iconHint).isAbsolute())
            pushKey(iconHint);
        const QString base = QFileInfo(iconHint).completeBaseName();
        if (!base.isEmpty())
            pushKey(base);
        pushKey(iconHint);
    }

    QString pkgName = name.trimmed().toLower();
    if (source == QLatin1String("mise") && pkgName.contains(':')) {
        const QString afterColon = pkgName.section(':', 1);
        if (!afterColon.isEmpty())
            pushKey(afterColon);
    }
    pushKey(pkgName);
    const QString stripped = stripPackageSuffixes(pkgName);
    pushKey(stripped);

    for (const QString &al : aliasesForKey(pkgName))
        pushKey(al);
    for (const QString &al : aliasesForKey(stripped))
        pushKey(al);

    if (pkgName.contains('.')) {
        const QString tail = pkgName.section('.', -1);
        pushKey(tail);
        for (const QString &al : aliasesForKey(tail))
            pushKey(al);
    }
    return out;
}

QString AppIconResolver::lookupIconUnlocked(const QString &source, const QString &name, const QString &iconHint) const {
    const QString keyForHint = safeCacheKey(source, name, iconHint);
    if (m_cacheFiles.contains(keyForHint) && QFileInfo::exists(m_cacheFiles.value(keyForHint)))
        return m_cacheFiles.value(keyForHint);
    const QString keyForName = safeCacheKey(source, name, {});
    if (m_cacheFiles.contains(keyForName) && QFileInfo::exists(m_cacheFiles.value(keyForName)))
        return m_cacheFiles.value(keyForName);

    const QStringList candidates = candidateKeysFor(source, name, iconHint);
    for (const QString &cand : candidates) {
        if (cand.startsWith('/') && QFileInfo::exists(cand))
            return cand;
        if (m_iconFiles.contains(cand) && QFileInfo::exists(m_iconFiles.value(cand)))
            return m_iconFiles.value(cand);
    }

    for (const QString &cand : candidates) {
        if (!m_desktopIndex.contains(cand))
            continue;
        const QString dIcon = m_desktopIndex.value(cand).icon;
        if (dIcon.isEmpty())
            continue;
        if (dIcon.startsWith('/') && QFileInfo::exists(dIcon))
            return dIcon;
        const QString dLow = dIcon.toLower();
        if (m_iconFiles.contains(dLow) && QFileInfo::exists(m_iconFiles.value(dLow)))
            return m_iconFiles.value(dLow);
        const QString dBase = QFileInfo(dLow).completeBaseName();
        if (m_iconFiles.contains(dBase) && QFileInfo::exists(m_iconFiles.value(dBase)))
            return m_iconFiles.value(dBase);
    }

    return {};
}

QString AppIconResolver::resolveLocalIcon(const QString &source, const QString &name, const QString &iconHint) const {
    QMutexLocker locker(&m_mutex);
    return lookupIconUnlocked(source, name, iconHint);
}

QString AppIconResolver::resolveDesktopId(const QString &source, const QString &name, const QString &iconHint) const {
    QMutexLocker locker(&m_mutex);
    const QStringList candidates = candidateKeysFor(source, name, iconHint);
    for (const QString &cand : candidates) {
        if (!m_desktopIndex.contains(cand))
            continue;
        const QString dId = m_desktopIndex.value(cand).desktopId;
        if (!dId.isEmpty())
            return dId;
    }
    return {};
}

QString AppIconResolver::remoteIconUrlFor(const QString &source, const QString &name, const QString &iconHint,
                                          const QString &explicitUrl) {
    if (!explicitUrl.isEmpty()) {
        const QUrl u(explicitUrl.trimmed());
        const QString host = u.host().toLower();
        if (u.scheme() == QLatin1String("https")
            && (host == QLatin1String("cdn.jsdelivr.net")
                || host == QLatin1String("dl.flathub.org")
                || host == QLatin1String("dashboard.snapcraft.io")
                || host == QLatin1String("assets.ubuntu.com"))) {
            return u.toString();
        }
    }

    static const QHash<QString, QString> iconUrls = {
        {QStringLiteral("firefox"), dashboardSvgUrl(QStringLiteral("firefox"))},
        {QStringLiteral("org.mozilla.firefox"), dashboardSvgUrl(QStringLiteral("firefox"))},
        {QStringLiteral("brave"), dashboardSvgUrl(QStringLiteral("brave"))},
        {QStringLiteral("com.brave.browser"), dashboardSvgUrl(QStringLiteral("brave"))},
        {QStringLiteral("zen"), dashboardSvgUrl(QStringLiteral("zen-browser"))},
        {QStringLiteral("zen-browser"), dashboardSvgUrl(QStringLiteral("zen-browser"))},
        {QStringLiteral("chromium"), dashboardSvgUrl(QStringLiteral("chromium"))},
        {QStringLiteral("chrome"), dashboardSvgUrl(QStringLiteral("google-chrome"))},
        {QStringLiteral("google-chrome"), dashboardSvgUrl(QStringLiteral("google-chrome"))},
        {QStringLiteral("vscode"), dashboardSvgUrl(QStringLiteral("vscode"))},
        {QStringLiteral("visual-studio-code"), dashboardSvgUrl(QStringLiteral("vscode"))},
        {QStringLiteral("code"), dashboardSvgUrl(QStringLiteral("vscode"))},
        {QStringLiteral("zed"), deviconSvgUrl(QStringLiteral("zed"))},
        {QStringLiteral("neovim"), deviconSvgUrl(QStringLiteral("neovim"))},
        {QStringLiteral("nvim"), deviconSvgUrl(QStringLiteral("neovim"))},
        {QStringLiteral("docker"), dashboardSvgUrl(QStringLiteral("docker"))},
        {QStringLiteral("lazygit"), dashboardSvgUrl(QStringLiteral("git"))},
        {QStringLiteral("git"), dashboardSvgUrl(QStringLiteral("git"))},
        {QStringLiteral("github-cli"), dashboardSvgUrl(QStringLiteral("github"))},
        {QStringLiteral("github"), dashboardSvgUrl(QStringLiteral("github"))},
        {QStringLiteral("gh"), dashboardSvgUrl(QStringLiteral("github"))},
        {QStringLiteral("ollama"), dashboardSvgUrl(QStringLiteral("ollama"))},
        {QStringLiteral("lm-studio"), dashboardSvgUrl(QStringLiteral("lm-studio"))},
        {QStringLiteral("lmstudio"), dashboardSvgUrl(QStringLiteral("lm-studio"))},
        {QStringLiteral("claude"), dashboardSvgUrl(QStringLiteral("claude-ai"))},
        {QStringLiteral("claude-code"), dashboardSvgUrl(QStringLiteral("claude-ai"))},
        {QStringLiteral("opencode"), dashboardSvgUrl(QStringLiteral("openai"))},
        {QStringLiteral("blender"), dashboardSvgUrl(QStringLiteral("blender"))},
        {QStringLiteral("gimp"), dashboardSvgUrl(QStringLiteral("gimp"))},
        {QStringLiteral("inkscape"), deviconSvgUrl(QStringLiteral("inkscape"))},
        {QStringLiteral("kdenlive"), dashboardSvgUrl(QStringLiteral("kdenlive"))},
        {QStringLiteral("obs-studio"), dashboardSvgUrl(QStringLiteral("obs-studio"))},
        {QStringLiteral("obs"), dashboardSvgUrl(QStringLiteral("obs-studio"))},
        {QStringLiteral("steam"), dashboardSvgUrl(QStringLiteral("steam"))},
        {QStringLiteral("heroic"), dashboardSvgUrl(QStringLiteral("heroic"))},
        {QStringLiteral("lutris"), dashboardSvgUrl(QStringLiteral("lutris"))},
        {QStringLiteral("spotify"), dashboardSvgUrl(QStringLiteral("spotify"))},
        {QStringLiteral("vlc"), dashboardSvgUrl(QStringLiteral("vlc"))},
        {QStringLiteral("mpv"), dashboardSvgUrl(QStringLiteral("mpv"))},
        {QStringLiteral("obsidian"), dashboardSvgUrl(QStringLiteral("obsidian"))},
        {QStringLiteral("libreoffice"), dashboardSvgUrl(QStringLiteral("libreoffice"))},
        {QStringLiteral("discord"), dashboardSvgUrl(QStringLiteral("discord"))},
        {QStringLiteral("bitwarden"), dashboardSvgUrl(QStringLiteral("bitwarden"))},
        {QStringLiteral("telegram"), dashboardSvgUrl(QStringLiteral("telegram"))},
        {QStringLiteral("signal"), dashboardSvgUrl(QStringLiteral("signal"))},
        {QStringLiteral("slack"), dashboardSvgUrl(QStringLiteral("slack"))},
        {QStringLiteral("thunderbird"), dashboardSvgUrl(QStringLiteral("thunderbird"))},
        {QStringLiteral("syncthing"), dashboardSvgUrl(QStringLiteral("syncthing"))},
        {QStringLiteral("tailscale"), dashboardSvgUrl(QStringLiteral("tailscale"))},
        {QStringLiteral("wireshark"), dashboardSvgUrl(QStringLiteral("wireshark"))},
        {QStringLiteral("postman"), dashboardSvgUrl(QStringLiteral("postman"))},
        {QStringLiteral("dbeaver"), dashboardSvgUrl(QStringLiteral("dbeaver"))},
        {QStringLiteral("alacritty"), dashboardSvgUrl(QStringLiteral("alacritty"))},
        {QStringLiteral("kitty"), dashboardSvgUrl(QStringLiteral("kitty"))},
        {QStringLiteral("ghostty"), dashboardSvgUrl(QStringLiteral("ghostty"))},
        {QStringLiteral("godot"), dashboardSvgUrl(QStringLiteral("godot"))},
        {QStringLiteral("krita"), deviconSvgUrl(QStringLiteral("krita"))},
        // Mise runtimes & dev CLI tools
        {QStringLiteral("node"), dashboardSvgUrl(QStringLiteral("nodejs"))},
        {QStringLiteral("nodejs"), dashboardSvgUrl(QStringLiteral("nodejs"))},
        {QStringLiteral("python"), dashboardSvgUrl(QStringLiteral("python"))},
        {QStringLiteral("go"), deviconSvgUrl(QStringLiteral("go"))},
        {QStringLiteral("golang"), deviconSvgUrl(QStringLiteral("go"))},
        {QStringLiteral("rust"), deviconSvgUrl(QStringLiteral("rust"))},
        {QStringLiteral("bun"), deviconSvgUrl(QStringLiteral("bun"))},
        {QStringLiteral("deno"), dashboardSvgUrl(QStringLiteral("deno"))},
        {QStringLiteral("java"), deviconSvgUrl(QStringLiteral("java"))},
        {QStringLiteral("jdk"), deviconSvgUrl(QStringLiteral("java"))},
        {QStringLiteral("flutter"), dashboardSvgUrl(QStringLiteral("flutter"))},
        {QStringLiteral("ruby"), deviconSvgUrl(QStringLiteral("ruby"))},
        {QStringLiteral("zig"), deviconSvgUrl(QStringLiteral("zig"))},
        {QStringLiteral("uv"), dashboardSvgUrl(QStringLiteral("astral-uv"))},
        {QStringLiteral("kubectl"), deviconSvgUrl(QStringLiteral("kubernetes"))},
        {QStringLiteral("kubernetes"), deviconSvgUrl(QStringLiteral("kubernetes"))},
        {QStringLiteral("terraform"), dashboardSvgUrl(QStringLiteral("terraform"))},
        {QStringLiteral("android"), dashboardSvgUrl(QStringLiteral("android"))},
        {QStringLiteral("android-sdk"), dashboardSvgUrl(QStringLiteral("android"))},
        {QStringLiteral("php"), deviconSvgUrl(QStringLiteral("php"))},
        {QStringLiteral("elixir"), deviconSvgUrl(QStringLiteral("elixir"))},
        {QStringLiteral("postgresql"), dashboardSvgUrl(QStringLiteral("postgres"))},
        {QStringLiteral("redis"), dashboardSvgUrl(QStringLiteral("redis"))},
        {QStringLiteral("nginx"), dashboardSvgUrl(QStringLiteral("nginx"))},
        {QStringLiteral("cmake"), deviconSvgUrl(QStringLiteral("cmake"))},
        {QStringLiteral("helm"), deviconSvgUrl(QStringLiteral("helm"))},
        {QStringLiteral("ansible"), dashboardSvgUrl(QStringLiteral("ansible"))}
    };

    const QString hintLow = iconHint.trimmed().toLower();
    if (!hintLow.isEmpty() && iconUrls.contains(hintLow))
        return iconUrls.value(hintLow);

    QString clean = name.trimmed().toLower();
    if (source == QLatin1String("mise") && clean.contains(':')) {
        const QString tail = clean.section(':', 1);
        if (!tail.isEmpty() && iconUrls.contains(tail))
            return iconUrls.value(tail);
    }
    if (iconUrls.contains(clean))
        return iconUrls.value(clean);

    const QString stripped = stripPackageSuffixes(clean);
    if (iconUrls.contains(stripped))
        return iconUrls.value(stripped);

    for (const QString &al : aliasesForKey(clean)) {
        if (iconUrls.contains(al))
            return iconUrls.value(al);
    }
    for (const QString &al : aliasesForKey(stripped)) {
        if (iconUrls.contains(al))
            return iconUrls.value(al);
    }
    if (clean.contains('.')) {
        const QString tail = clean.section('.', -1);
        if (iconUrls.contains(tail))
            return iconUrls.value(tail);
    }

    if (source == QLatin1String("flatpak")) {
        static const QRegularExpression rdnsRe(QStringLiteral("^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+){2,}$"));
        const QString rawId = name.trimmed();
        if (rdnsRe.match(rawId).hasMatch())
            return QStringLiteral("https://dl.flathub.org/repo/appstream/x86_64/icons/128x128/%1.png").arg(rawId);
    }

    return {};
}

bool AppIconResolver::saveCachedIcon(const QString &cacheKey, const QByteArray &bytes, const QString &urlHint) {
    if (m_cfg.cacheDir.isEmpty() || bytes.isEmpty() || bytes.size() > 512 * 1024)
        return false;

    const QString safeKey = sanitizeKeyToken(cacheKey);
    if (safeKey.isEmpty())
        return false;

    QString ext;
    QByteArray outBytes;
    const QString trimmedText = QString::fromUtf8(bytes.left(2048)).trimmed().toLower();
    const bool looksSvg = urlHint.endsWith(QLatin1String(".svg"), Qt::CaseInsensitive)
                          || trimmedText.startsWith(QLatin1String("<svg"))
                          || (trimmedText.startsWith(QLatin1String("<?xml"))
                              && bytes.toLower().contains("<svg"));

    if (looksSvg) {
        const QString fullLower = QString::fromUtf8(bytes).toLower();
        if (!fullLower.contains(QLatin1String("<svg"))
            || fullLower.contains(QLatin1String("<script"))
            || fullLower.contains(QLatin1String("onload="))
            || fullLower.contains(QLatin1String("onerror="))) {
            return false;
        }
        ext = QStringLiteral("svg");
        outBytes = bytes;
    } else {
        const QImage decoded = QImage::fromData(bytes);
        if (decoded.isNull() || decoded.width() <= 0 || decoded.height() <= 0)
            return false;
        ext = QStringLiteral("png");
        if (bytes.startsWith("\x89PNG\r\n\x1a\n")) {
            outBytes = bytes;
        } else {
            QByteArray encoded;
            QBuffer buf(&encoded);
            buf.open(QIODevice::WriteOnly);
            if (!decoded.save(&buf, "PNG"))
                return false;
            outBytes = encoded;
        }
    }

    if (!QDir().mkpath(m_cfg.cacheDir))
        return false;

    const QString target = m_cfg.cacheDir + QStringLiteral("/") + safeKey + QStringLiteral(".") + ext;
    QSaveFile file(target);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    if (file.write(outBytes) != outBytes.size() || !file.commit())
        return false;

    QMutexLocker locker(&m_mutex);
    m_cacheFiles.insert(safeKey, target);
    return true;
}

QImage AppIconResolver::renderFallbackBadge(const QString &source, const QString &name, const QSize &size) {
    QImage out(size, QImage::Format_ARGB32_Premultiplied);
    out.fill(Qt::transparent);

    const QColor tint = sourceTintColor(source);
    QColor bgTint = tint;
    bgTint.setAlphaF(0.22);
    QColor borderTint = tint;
    borderTint.setAlphaF(0.55);

    QPainter p(&out);
    p.setRenderHint(QPainter::Antialiasing, true);

    const QRectF rect(1.5, 1.5, size.width() - 3.0, size.height() - 3.0);
    const qreal r = std::max<qreal>(6.0, size.width() * 0.22);
    p.setBrush(bgTint);
    p.setPen(QPen(borderTint, 1.25));
    p.drawRoundedRect(rect, r, r);

    QFont f(QStringLiteral("sans-serif"));
    f.setBold(true);
    f.setPixelSize(std::max(10, qRound(size.height() * 0.38)));
    p.setFont(f);
    p.setPen(tint.lighter(115));
    p.drawText(rect, Qt::AlignCenter, monogramForName(name));
    p.end();
    return out;
}

QImage AppIconResolver::renderIcon(const QString &source, const QString &name, const QString &iconHint,
                                   const QSize &requestedSize) const {
    const QSize targetSize(
        requestedSize.width() > 0 ? requestedSize.width() : 64,
        requestedSize.height() > 0 ? requestedSize.height() : 64);

    const QString path = resolveLocalIcon(source, name, iconHint);
    if (!path.isEmpty()) {
        QImageReader reader(path);
        const QSize orig = reader.size();
        if (orig.isValid())
            reader.setScaledSize(orig.scaled(targetSize, Qt::KeepAspectRatio));
        else
            reader.setScaledSize(targetSize);
        const QImage loaded = reader.read();
        if (!loaded.isNull() && loaded.width() > 0 && loaded.height() > 0) {
            QImage canvas(targetSize, QImage::Format_ARGB32_Premultiplied);
            canvas.fill(Qt::transparent);
            QImage scaled = (loaded.size() == targetSize)
                                ? loaded
                                : loaded.scaled(targetSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
            QPainter p(&canvas);
            p.setRenderHint(QPainter::SmoothPixmapTransform, true);
            const int x = (targetSize.width() - scaled.width()) / 2;
            const int y = (targetSize.height() - scaled.height()) / 2;
            p.drawImage(x, y, scaled);
            p.end();
            return canvas;
        }
    }

    return renderFallbackBadge(source, name, targetSize);
}

AppIconProvider::AppIconProvider(std::shared_ptr<AppIconResolver> resolver)
    : QQuickImageProvider(QQuickImageProvider::Image)
    , m_resolver(std::move(resolver)) {}

QImage AppIconProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize) {
    const QSize targetSize(
        requestedSize.width() > 0 ? requestedSize.width() : 64,
        requestedSize.height() > 0 ? requestedSize.height() : 64);

    const qsizetype qPos = id.indexOf('?');
    const QString pathPart = qPos >= 0 ? id.left(qPos) : id;
    const QString queryPart = qPos >= 0 ? id.mid(qPos + 1) : QString();

    const qsizetype slash = pathPart.indexOf('/');
    const QString source = QUrl::fromPercentEncoding((slash >= 0 ? pathPart.left(slash) : pathPart).toUtf8());
    const QString name = slash >= 0 ? QUrl::fromPercentEncoding(pathPart.mid(slash + 1).toUtf8()) : QString();

    QUrlQuery query(queryPart);
    const QString iconHint = QUrl::fromPercentEncoding(query.queryItemValue(QStringLiteral("icon")).toUtf8());

    QImage img = m_resolver
                     ? m_resolver->renderIcon(source, name, iconHint, targetSize)
                     : QImage(targetSize, QImage::Format_ARGB32_Premultiplied);
    if (size)
        *size = img.size();
    return img;
}
