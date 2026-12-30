#include "filesbackend.h"

#include <QClipboard>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUrl>

#include <algorithm>
#include <cmath>

namespace {
QString normalizeCleanPath(const QString &raw, const QString &homeDir) {
    QString p = raw.trimmed();
    if (p.isEmpty())
        return homeDir;
    if (p == QLatin1String("~"))
        p = homeDir;
    else if (p.startsWith(QLatin1String("~/")))
        p = homeDir + p.mid(1);
    return QDir::cleanPath(QFileInfo(p).absoluteFilePath());
}

QString formatShortDate(const QDateTime &dt) {
    if (!dt.isValid())
        return {};
    const QDate today = QDate::currentDate();
    if (dt.date() == today)
        return dt.toString(QStringLiteral("HH:mm"));
    if (dt.date().year() == today.year())
        return dt.toString(QStringLiteral("MMM d HH:mm"));
    return dt.toString(QStringLiteral("yyyy-MM-dd"));
}

bool removeRecursive(const QString &path, QString *errOut) {
    QFileInfo fi(path);
    if (!fi.exists() && !fi.isSymLink())
        return true;
    if (fi.isDir() && !fi.isSymLink()) {
        QDir dir(path);
        if (!dir.removeRecursively()) {
            if (errOut)
                *errOut = QStringLiteral("Could not remove directory: %1").arg(fi.fileName());
            return false;
        }
        return true;
    }
    if (!QFile::remove(path)) {
        if (errOut)
            *errOut = QStringLiteral("Could not remove file: %1").arg(fi.fileName());
        return false;
    }
    return true;
}

bool hasInvalidUtf8OrNull(const QByteArray &bytes) {
    if (bytes.contains('\0'))
        return true;
    const QString decoded = QString::fromUtf8(bytes);
    // Reject binary blobs that decode to replacement characters extensively.
    int replCount = 0;
    for (QChar ch : decoded) {
        if (ch == QChar(0xFFFD))
            ++replCount;
    }
    return !bytes.isEmpty() && replCount > qMax(2, static_cast<int>(bytes.size() / 64));
}

QVariantMap makePlace(const QString &name, const QString &path, const QString &glyph) {
    QVariantMap m;
    m.insert(QStringLiteral("name"), name);
    m.insert(QStringLiteral("path"), path);
    m.insert(QStringLiteral("glyph"), glyph);
    return m;
}
} // namespace

FilesBackend::Dependencies FilesBackend::defaultDependencies() {
    Dependencies d;
    d.homeDir = QDir::homePath();
    const QString xdgConfig = qEnvironmentVariable("XDG_CONFIG_HOME");
    d.configDir = xdgConfig.isEmpty() ? d.homeDir + QStringLiteral("/.config/opro") : xdgConfig + QStringLiteral("/opro");
    const QString xdgData = qEnvironmentVariable("XDG_DATA_HOME");
    d.trashDir = (xdgData.isEmpty() ? d.homeDir + QStringLiteral("/.local/share") : xdgData) + QStringLiteral("/Trash/files");
    d.autoLoad = true;
    d.openExternalFn = [](const QString &path) {
        return QDesktopServices::openUrl(QUrl::fromLocalFile(path));
    };
    d.openTerminalFn = [](const QString &dirPath) {
        const QString oproExec = QStandardPaths::findExecutable(QStringLiteral("opro-exec"));
        if (!oproExec.isEmpty()) {
            return QProcess::startDetached(oproExec, {QStringLiteral("terminal")}, dirPath);
        }
        const QStringList terms = {QStringLiteral("ghostty"), QStringLiteral("kitty"),
                                   QStringLiteral("alacritty"), QStringLiteral("foot"),
                                   QStringLiteral("wezterm"), QStringLiteral("konsole"),
                                   QStringLiteral("gnome-terminal"), QStringLiteral("xterm")};
        for (const QString &t : terms) {
            if (!QStandardPaths::findExecutable(t).isEmpty())
                return QProcess::startDetached(t, {}, dirPath);
        }
        return false;
    };
    d.copyClipboardFn = [](const QString &text) {
        if (auto *cb = QGuiApplication::clipboard())
            cb->setText(text);
    };
    return d;
}

FilesBackend::FilesBackend(Dependencies deps, QObject *parent)
    : QObject(parent), m_deps(std::move(deps)) {
    if (m_deps.homeDir.isEmpty())
        m_deps.homeDir = QDir::homePath();
    if (m_deps.configDir.isEmpty())
        m_deps.configDir = m_deps.homeDir + QStringLiteral("/.config/opro");
    if (m_deps.trashDir.isEmpty())
        m_deps.trashDir = m_deps.homeDir + QStringLiteral("/.local/share/Trash/files");

    m_watchDebounce.setSingleShot(true);
    m_watchDebounce.setInterval(150);
    connect(&m_watchDebounce, &QTimer::timeout, this, [this]() {
        if (!m_demoMode && !m_currentPath.isEmpty())
            refresh();
    });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this]() {
        if (!m_demoMode)
            m_watchDebounce.start();
    });

    loadPrefs();
    loadBookmarks();
    if (m_deps.autoLoad) {
        refreshPlaces();
        navigate(m_deps.homeDir);
    }
}

QString FilesBackend::formatBytes(qint64 bytes) {
    if (bytes < 0)
        return QStringLiteral("—");
    if (bytes < 1024)
        return QStringLiteral("%1 B").arg(bytes);
    const char *units[] = {"KB", "MB", "GB", "TB", "PB"};
    double val = static_cast<double>(bytes);
    int idx = -1;
    while (val >= 1024.0 && idx < 4) {
        val /= 1024.0;
        ++idx;
    }
    const int prec = (val >= 100.0 || idx == 0) ? 0 : 1;
    return QStringLiteral("%1 %2").arg(QString::number(val, 'f', prec), QString::fromLatin1(units[idx]));
}

QVariantMap FilesBackend::classifyExtension(const QString &fileName, bool isDir) {
    QVariantMap out;
    if (isDir) {
        out.insert(QStringLiteral("category"), QStringLiteral("folder"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("📁"));
        return out;
    }
    const QString ext = QFileInfo(fileName).suffix().toLower();
    if (QStringList{QStringLiteral("png"), QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("webp"),
                    QStringLiteral("gif"), QStringLiteral("svg"), QStringLiteral("bmp"), QStringLiteral("avif"),
                    QStringLiteral("ico"), QStringLiteral("tiff")}.contains(ext)) {
        out.insert(QStringLiteral("category"), QStringLiteral("image"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("🖼"));
    } else if (QStringList{QStringLiteral("cpp"), QStringLiteral("cc"), QStringLiteral("c"), QStringLiteral("h"),
                           QStringLiteral("hpp"), QStringLiteral("py"), QStringLiteral("js"), QStringLiteral("ts"),
                           QStringLiteral("qml"), QStringLiteral("rs"), QStringLiteral("go"), QStringLiteral("sh"),
                           QStringLiteral("lua"), QStringLiteral("json"), QStringLiteral("yaml"), QStringLiteral("yml"),
                           QStringLiteral("toml"), QStringLiteral("xml"), QStringLiteral("html"), QStringLiteral("css"),
                           QStringLiteral("cmake"), QStringLiteral("sql")}.contains(ext)) {
        out.insert(QStringLiteral("category"), QStringLiteral("code"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("⌘"));
    } else if (QStringList{QStringLiteral("txt"), QStringLiteral("md"), QStringLiteral("log"), QStringLiteral("ini"),
                           QStringLiteral("conf"), QStringLiteral("cfg"), QStringLiteral("csv"), QStringLiteral("rst")}.contains(ext)) {
        out.insert(QStringLiteral("category"), QStringLiteral("text"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("📄"));
    } else if (QStringList{QStringLiteral("pdf"), QStringLiteral("doc"), QStringLiteral("docx"), QStringLiteral("odt"),
                           QStringLiteral("ods"), QStringLiteral("odp"), QStringLiteral("epub")}.contains(ext)) {
        out.insert(QStringLiteral("category"), QStringLiteral("document"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("📕"));
    } else if (QStringList{QStringLiteral("mp3"), QStringLiteral("flac"), QStringLiteral("wav"), QStringLiteral("ogg"),
                           QStringLiteral("m4a"), QStringLiteral("opus"), QStringLiteral("aac")}.contains(ext)) {
        out.insert(QStringLiteral("category"), QStringLiteral("audio"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("🎵"));
    } else if (QStringList{QStringLiteral("mp4"), QStringLiteral("mkv"), QStringLiteral("webm"), QStringLiteral("mov"),
                           QStringLiteral("avi"), QStringLiteral("wmv")}.contains(ext)) {
        out.insert(QStringLiteral("category"), QStringLiteral("video"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("🎬"));
    } else if (QStringList{QStringLiteral("zip"), QStringLiteral("tar"), QStringLiteral("gz"), QStringLiteral("xz"),
                           QStringLiteral("zst"), QStringLiteral("bz2"), QStringLiteral("7z"), QStringLiteral("rar"),
                           QStringLiteral("deb"), QStringLiteral("rpm"), QStringLiteral("iso")}.contains(ext)) {
        out.insert(QStringLiteral("category"), QStringLiteral("archive"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("📦"));
    } else {
        out.insert(QStringLiteral("category"), QStringLiteral("file"));
        out.insert(QStringLiteral("glyph"), QStringLiteral("📃"));
    }
    return out;
}

bool FilesBackend::isPreviewableText(const QString &filePath, const QByteArray &sample) {
    if (sample.isEmpty())
        return true;
    if (sample.size() > 65536)
        return false;
    if (hasInvalidUtf8OrNull(sample))
        return false;
    const QString ext = QFileInfo(filePath).suffix().toLower();
    if (QStringList{QStringLiteral("txt"), QStringLiteral("md"), QStringLiteral("json"), QStringLiteral("yaml"),
                    QStringLiteral("yml"), QStringLiteral("toml"), QStringLiteral("ini"), QStringLiteral("conf"),
                    QStringLiteral("cfg"), QStringLiteral("log"), QStringLiteral("csv"), QStringLiteral("xml"),
                    QStringLiteral("html"), QStringLiteral("css"), QStringLiteral("js"), QStringLiteral("ts"),
                    QStringLiteral("py"), QStringLiteral("sh"), QStringLiteral("lua"), QStringLiteral("qml"),
                    QStringLiteral("c"), QStringLiteral("cpp"), QStringLiteral("h"), QStringLiteral("hpp"),
                    QStringLiteral("rs"), QStringLiteral("go"), QStringLiteral("sql"), QStringLiteral("desktop"),
                    QStringLiteral("qrc"), QStringLiteral("spec"), QStringLiteral("svg")}.contains(ext)) {
        return true;
    }
    QMimeDatabase db;
    const QMimeType mime = db.mimeTypeForFileNameAndData(filePath, sample);
    if (mime.name().startsWith(QLatin1String("text/")) || mime.inherits(QStringLiteral("text/plain")))
        return true;
    // Fallback for extensionless UTF-8 config/source files
    return !hasInvalidUtf8OrNull(sample);
}

QString FilesBackend::resolveUniqueCopyPath(const QString &targetDir, const QString &baseName) {
    QDir dir(targetDir);
    QString candidate = dir.filePath(baseName);
    if (!QFileInfo::exists(candidate))
        return candidate;

    const QFileInfo fi(baseName);
    const QString suffix = fi.completeSuffix();
    const QString stem = suffix.isEmpty() ? baseName : baseName.left(baseName.size() - suffix.size() - 1);
    const QString ext = suffix.isEmpty() ? QString() : (QStringLiteral(".") + suffix);

    for (int i = 1; i < 1000; ++i) {
        const QString copyLabel = (i == 1) ? QStringLiteral(" (copy)") : QStringLiteral(" (copy %1)").arg(i);
        candidate = dir.filePath(stem + copyLabel + ext);
        if (!QFileInfo::exists(candidate))
            return candidate;
    }
    return dir.filePath(stem + QStringLiteral(" (copy %1)").arg(QDateTime::currentMSecsSinceEpoch()) + ext);
}

bool FilesBackend::canGoUp() const {
    if (m_currentPath.isEmpty() || m_currentPath == QLatin1String("/"))
        return false;
    const QString parent = QDir::cleanPath(QFileInfo(m_currentPath).absolutePath());
    return parent != m_currentPath;
}

QString FilesBackend::selectedPath() const {
    if (m_selectedIndex < 0 || m_selectedIndex >= m_filteredEntries.size())
        return {};
    return m_filteredEntries.at(m_selectedIndex).toMap().value(QStringLiteral("path")).toString();
}

QVariantMap FilesBackend::selectedItem() const {
    if (m_selectedIndex < 0 || m_selectedIndex >= m_filteredEntries.size())
        return {};
    return m_filteredEntries.at(m_selectedIndex).toMap();
}

void FilesBackend::setStatus(const QString &msg) {
    m_statusMessage = msg;
    m_errorMessage.clear();
    emit statusChanged();
}

void FilesBackend::setError(const QString &msg) {
    m_errorMessage = msg;
    m_statusMessage.clear();
    emit statusChanged();
}

void FilesBackend::clearMessages() {
    if (!m_statusMessage.isEmpty() || !m_errorMessage.isEmpty()) {
        m_statusMessage.clear();
        m_errorMessage.clear();
        emit statusChanged();
    }
}

bool FilesBackend::writeJsonAtomic(const QString &filePath, const QByteArray &data) const {
    const QFileInfo fi(filePath);
    QDir().mkpath(fi.absolutePath());
    QSaveFile sf(filePath);
    if (!sf.open(QIODevice::WriteOnly))
        return false;
    if (sf.write(data) != data.size())
        return false;
    return sf.commit();
}

void FilesBackend::loadPrefs() {
    QFile f(m_deps.configDir + QStringLiteral("/files-prefs.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    const QString vm = obj.value(QStringLiteral("viewMode")).toString();
    if (vm == QLatin1String("list") || vm == QLatin1String("grid"))
        m_viewMode = vm;
    if (obj.contains(QStringLiteral("showHidden")))
        m_showHidden = obj.value(QStringLiteral("showHidden")).toBool(false);
    const QString sb = obj.value(QStringLiteral("sortBy")).toString();
    if (sb == QLatin1String("name") || sb == QLatin1String("size") || sb == QLatin1String("modified") || sb == QLatin1String("type"))
        m_sortBy = sb;
    if (obj.contains(QStringLiteral("sortAscending")))
        m_sortAscending = obj.value(QStringLiteral("sortAscending")).toBool(true);
}

void FilesBackend::savePrefs() {
    QJsonObject obj;
    obj.insert(QStringLiteral("viewMode"), m_viewMode);
    obj.insert(QStringLiteral("showHidden"), m_showHidden);
    obj.insert(QStringLiteral("sortBy"), m_sortBy);
    obj.insert(QStringLiteral("sortAscending"), m_sortAscending);
    writeJsonAtomic(m_deps.configDir + QStringLiteral("/files-prefs.json"),
                    QJsonDocument(obj).toJson(QJsonDocument::Indented));
}

void FilesBackend::loadBookmarks() {
    m_bookmarks.clear();
    QFile f(m_deps.configDir + QStringLiteral("/files-bookmarks.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonArray arr = QJsonDocument::fromJson(f.readAll()).array();
    for (const QJsonValue &v : arr) {
        const QString p = v.toString();
        if (p.isEmpty())
            continue;
        QVariantMap bm;
        bm.insert(QStringLiteral("name"), QFileInfo(p).fileName().isEmpty() ? p : QFileInfo(p).fileName());
        bm.insert(QStringLiteral("path"), p);
        m_bookmarks.append(bm);
    }
}

void FilesBackend::saveBookmarks() {
    QJsonArray arr;
    for (const QVariant &v : m_bookmarks)
        arr.append(v.toMap().value(QStringLiteral("path")).toString());
    writeJsonAtomic(m_deps.configDir + QStringLiteral("/files-bookmarks.json"),
                    QJsonDocument(arr).toJson(QJsonDocument::Indented));
}

void FilesBackend::refreshPlaces() {
    m_places.clear();
    const QString h = m_deps.homeDir;
    m_places.append(makePlace(tr("Home"), h, QStringLiteral("🏠")));
    const struct { const char *sub; const char *label; const char *glyph; } stdDirs[] = {
        {"Desktop", QT_TR_NOOP("Desktop"), "🖥"},
        {"Documents", QT_TR_NOOP("Documents"), "📄"},
        {"Downloads", QT_TR_NOOP("Downloads"), "⬇"},
        {"Pictures", QT_TR_NOOP("Pictures"), "🖼"},
        {"Music", QT_TR_NOOP("Music"), "🎵"},
        {"Videos", QT_TR_NOOP("Videos"), "🎬"},
    };
    for (const auto &sd : stdDirs) {
        const QString p = h + QLatin1Char('/') + QString::fromLatin1(sd.sub);
        if (QDir(p).exists())
            m_places.append(makePlace(tr(sd.label), p, QString::fromUtf8(sd.glyph)));
    }
    QDir().mkpath(m_deps.trashDir);
    m_places.append(makePlace(tr("Trash"), m_deps.trashDir, QStringLiteral("🗑")));
    m_places.append(makePlace(tr("Root"), QStringLiteral("/"), QStringLiteral("💽")));

    m_drives.clear();
    QSet<QString> seenRoots;
    QSet<QString> seenDevices;
    for (const QStorageInfo &st : QStorageInfo::mountedVolumes()) {
        if (!st.isValid() || !st.isReady() || st.bytesTotal() <= 0)
            continue;
        const QString fs = QString::fromLatin1(st.fileSystemType());
        if (fs == QLatin1String("tmpfs") || fs == QLatin1String("devtmpfs") || fs == QLatin1String("squashfs") || fs == QLatin1String("efivarfs"))
            continue;
        const QString root = st.rootPath();
        const QString devKey = QString::fromLatin1(st.device()) + QLatin1Char('|') + QString::number(st.bytesTotal());
        if (seenRoots.contains(root) || seenDevices.contains(devKey))
            continue;
        seenRoots.insert(root);
        seenDevices.insert(devKey);
        const qint64 total = st.bytesTotal();
        const qint64 avail = st.bytesAvailable();
        const qint64 used = qMax<qint64>(0, total - avail);
        const double ratio = total > 0 ? static_cast<double>(used) / static_cast<double>(total) : 0.0;
        QString label = st.displayName();
        if (label.isEmpty() || label == root)
            label = (root == QLatin1String("/")) ? tr("System") : QFileInfo(root).fileName();
        QVariantMap dm;
        dm.insert(QStringLiteral("name"), label);
        dm.insert(QStringLiteral("path"), root);
        dm.insert(QStringLiteral("usedText"), formatBytes(used));
        dm.insert(QStringLiteral("totalText"), formatBytes(total));
        dm.insert(QStringLiteral("ratio"), ratio);
        m_drives.append(dm);
    }
    emit placesChanged();
}

void FilesBackend::rebuildBreadcrumbs() {
    m_breadcrumbs.clear();
    if (m_currentPath.isEmpty())
        return;
    if (m_currentPath == QLatin1String("/")) {
        QVariantMap rootCrumb;
        rootCrumb.insert(QStringLiteral("name"), QStringLiteral("/"));
        rootCrumb.insert(QStringLiteral("path"), QStringLiteral("/"));
        m_breadcrumbs.append(rootCrumb);
        return;
    }
    QVariantMap rootCrumb;
    rootCrumb.insert(QStringLiteral("name"), QStringLiteral("/"));
    rootCrumb.insert(QStringLiteral("path"), QStringLiteral("/"));
    m_breadcrumbs.append(rootCrumb);

    const QStringList parts = m_currentPath.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    QString acc;
    for (const QString &part : parts) {
        acc += QLatin1Char('/') + part;
        QVariantMap c;
        c.insert(QStringLiteral("name"), part);
        c.insert(QStringLiteral("path"), acc);
        m_breadcrumbs.append(c);
    }
}

void FilesBackend::updateWatcher(const QString &path) {
    const QStringList oldDirs = m_watcher.directories();
    if (!oldDirs.isEmpty())
        m_watcher.removePaths(oldDirs);
    if (!m_demoMode && QDir(path).exists())
        m_watcher.addPath(path);
}

void FilesBackend::navigate(const QString &rawPath) {
    const QString target = normalizeCleanPath(rawPath, m_deps.homeDir);
    const QFileInfo fi(target);
    if (!fi.exists()) {
        setError(tr("Folder does not exist: %1").arg(target));
        return;
    }
    if (!fi.isDir()) {
        const QString parent = fi.absolutePath();
        navigate(parent);
        selectPath(fi.absoluteFilePath());
        return;
    }
    m_demoMode = false;
    clearMessages();
    if (m_historyIndex + 1 < m_history.size())
        m_history = m_history.mid(0, m_historyIndex + 1);
    if (m_history.isEmpty() || m_history.last() != target) {
        m_history.append(target);
        m_historyIndex = static_cast<int>(m_history.size()) - 1;
    }
    m_currentPath = target;
    if (m_places.isEmpty())
        refreshPlaces();
    m_searchQuery.clear();
    emit filterChanged();
    rebuildBreadcrumbs();
    readDirectory(target);
    updateWatcher(target);
    emit directoryChanged();
}

void FilesBackend::goBack() {
    if (!canGoBack())
        return;
    --m_historyIndex;
    m_currentPath = m_history.at(m_historyIndex);
    rebuildBreadcrumbs();
    readDirectory(m_currentPath);
    updateWatcher(m_currentPath);
    emit directoryChanged();
}

void FilesBackend::goForward() {
    if (!canGoForward())
        return;
    ++m_historyIndex;
    m_currentPath = m_history.at(m_historyIndex);
    rebuildBreadcrumbs();
    readDirectory(m_currentPath);
    updateWatcher(m_currentPath);
    emit directoryChanged();
}

void FilesBackend::goUp() {
    if (!canGoUp())
        return;
    const QString parent = QDir::cleanPath(QFileInfo(m_currentPath).absolutePath());
    navigate(parent);
}

void FilesBackend::refresh() {
    if (m_demoMode) {
        loadDemoData();
        return;
    }
    if (m_currentPath.isEmpty())
        return;
    const QString prevSelected = selectedPath();
    refreshPlaces();
    readDirectory(m_currentPath);
    if (!prevSelected.isEmpty())
        selectPath(prevSelected);
}

void FilesBackend::readDirectory(const QString &path) {
    m_allEntries.clear();
    QDir dir(path);
    const QFileInfoList infos = dir.entryInfoList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot);
    for (const QFileInfo &fi : infos) {
        const bool isDir = fi.isDir();
        const QVariantMap cls = classifyExtension(fi.fileName(), isDir);
        const QDateTime mod = fi.lastModified();
        QVariantMap item;
        item.insert(QStringLiteral("name"), fi.fileName());
        item.insert(QStringLiteral("path"), fi.absoluteFilePath());
        item.insert(QStringLiteral("isDir"), isDir);
        item.insert(QStringLiteral("isSymlink"), fi.isSymLink());
        item.insert(QStringLiteral("isHidden"), fi.fileName().startsWith(QLatin1Char('.')));
        item.insert(QStringLiteral("sizeBytes"), isDir ? qint64(0) : fi.size());
        item.insert(QStringLiteral("sizeText"), isDir ? QStringLiteral("—") : formatBytes(fi.size()));
        item.insert(QStringLiteral("modifiedText"), formatShortDate(mod));
        item.insert(QStringLiteral("modifiedEpoch"), mod.toSecsSinceEpoch());
        item.insert(QStringLiteral("category"), cls.value(QStringLiteral("category")).toString());
        item.insert(QStringLiteral("glyph"), cls.value(QStringLiteral("glyph")).toString());
        item.insert(QStringLiteral("extension"), isDir ? QString() : fi.suffix().toUpper());
        item.insert(QStringLiteral("thumbnailUrl"), QString());
        if (!isDir && cls.value(QStringLiteral("category")).toString() == QLatin1String("image") && fi.size() < 10LL * 1024 * 1024) {
            item.insert(QStringLiteral("thumbnailUrl"), QUrl::fromLocalFile(fi.absoluteFilePath()).toString());
        }
        m_allEntries.append(item);
    }
    applyFilterAndSort();
}

void FilesBackend::applyFilterAndSort() {
    m_filteredEntries.clear();
    m_folderCount = 0;
    m_fileCount = 0;
    const QString needle = m_searchQuery.trimmed().toLower();
    for (const QVariant &v : m_allEntries) {
        const QVariantMap m = v.toMap();
        if (!m_showHidden && m.value(QStringLiteral("isHidden")).toBool())
            continue;
        if (!needle.isEmpty() && !m.value(QStringLiteral("name")).toString().toLower().contains(needle))
            continue;
        m_filteredEntries.append(m);
        if (m.value(QStringLiteral("isDir")).toBool())
            ++m_folderCount;
        else
            ++m_fileCount;
    }

    const QString sortKey = m_sortBy;
    const bool asc = m_sortAscending;
    std::sort(m_filteredEntries.begin(), m_filteredEntries.end(), [&](const QVariant &va, const QVariant &vb) {
        const QVariantMap a = va.toMap();
        const QVariantMap b = vb.toMap();
        const bool aDir = a.value(QStringLiteral("isDir")).toBool();
        const bool bDir = b.value(QStringLiteral("isDir")).toBool();
        if (aDir != bDir)
            return aDir; // folders always first

        int cmp = 0;
        if (sortKey == QLatin1String("size")) {
            const qint64 sa = a.value(QStringLiteral("sizeBytes")).toLongLong();
            const qint64 sb = b.value(QStringLiteral("sizeBytes")).toLongLong();
            cmp = (sa < sb) ? -1 : (sa > sb ? 1 : 0);
        } else if (sortKey == QLatin1String("modified")) {
            const qint64 ma = a.value(QStringLiteral("modifiedEpoch")).toLongLong();
            const qint64 mb = b.value(QStringLiteral("modifiedEpoch")).toLongLong();
            cmp = (ma < mb) ? -1 : (ma > mb ? 1 : 0);
        } else if (sortKey == QLatin1String("type")) {
            cmp = QString::compare(a.value(QStringLiteral("category")).toString(),
                                   b.value(QStringLiteral("category")).toString(), Qt::CaseInsensitive);
        }
        if (cmp == 0) {
            cmp = QString::compare(a.value(QStringLiteral("name")).toString(),
                                   b.value(QStringLiteral("name")).toString(), Qt::CaseInsensitive);
        }
        return asc ? (cmp < 0) : (cmp > 0);
    });

    if (m_filteredEntries.isEmpty())
        m_selectedIndex = -1;
    else if (m_selectedIndex >= m_filteredEntries.size())
        m_selectedIndex = static_cast<int>(m_filteredEntries.size()) - 1;

    emit entriesChanged();
    emit selectionChanged();
}

void FilesBackend::setSearchQuery(const QString &query) {
    if (m_searchQuery == query)
        return;
    m_searchQuery = query;
    emit filterChanged();
    applyFilterAndSort();
}

void FilesBackend::setShowHidden(bool show) {
    if (m_showHidden == show)
        return;
    m_showHidden = show;
    savePrefs();
    emit filterChanged();
    applyFilterAndSort();
}

void FilesBackend::setSortBy(const QString &field) {
    if (field != QLatin1String("name") && field != QLatin1String("size") &&
        field != QLatin1String("modified") && field != QLatin1String("type"))
        return;
    if (m_sortBy == field) {
        m_sortAscending = !m_sortAscending;
    } else {
        m_sortBy = field;
        m_sortAscending = (field == QLatin1String("name") || field == QLatin1String("type"));
    }
    savePrefs();
    emit filterChanged();
    applyFilterAndSort();
}

void FilesBackend::toggleSortOrder() {
    m_sortAscending = !m_sortAscending;
    savePrefs();
    emit filterChanged();
    applyFilterAndSort();
}

void FilesBackend::setViewMode(const QString &mode) {
    if ((mode != QLatin1String("list") && mode != QLatin1String("grid")) || m_viewMode == mode)
        return;
    m_viewMode = mode;
    savePrefs();
    emit prefsChanged();
}

void FilesBackend::selectIndex(int index) {
    if (index < -1 || index >= m_filteredEntries.size())
        return;
    m_selectedIndex = index;
    emit selectionChanged();
    if (m_quickLookOpen && index >= 0) {
        m_quickLookData = buildQuickLook(selectedPath());
        emit quickLookChanged();
    }
}

void FilesBackend::selectPath(const QString &path) {
    for (int i = 0; i < m_filteredEntries.size(); ++i) {
        if (m_filteredEntries.at(i).toMap().value(QStringLiteral("path")).toString() == path) {
            selectIndex(i);
            return;
        }
    }
}

void FilesBackend::openItem(const QString &path) {
    if (path.isEmpty())
        return;
    if (m_demoMode) {
        setStatus(tr("Demo mode: opened %1").arg(QFileInfo(path).fileName()));
        return;
    }
    QFileInfo fi(path);
    if (!fi.exists()) {
        setError(tr("Item does not exist: %1").arg(fi.fileName()));
        return;
    }
    if (fi.isDir()) {
        closeQuickLook();
        navigate(fi.absoluteFilePath());
        return;
    }
    if (m_deps.openExternalFn && !m_deps.openExternalFn(fi.absoluteFilePath()))
        setError(tr("Could not open %1").arg(fi.fileName()));
}

void FilesBackend::openSelected() {
    const QString p = selectedPath();
    if (!p.isEmpty())
        openItem(p);
}

void FilesBackend::openInTerminal(const QString &path) {
    QString dir = path.isEmpty() ? m_currentPath : path;
    QFileInfo fi(dir);
    if (!fi.isDir())
        dir = fi.absolutePath();
    if (m_deps.openTerminalFn)
        m_deps.openTerminalFn(dir);
}

QString FilesBackend::formatPermissions(const QFileInfo &fi) {
    const auto p = fi.permissions();
    QString s;
    s += fi.isDir() ? 'd' : (fi.isSymLink() ? 'l' : '-');
    s += (p & QFileDevice::ReadOwner) ? 'r' : '-';
    s += (p & QFileDevice::WriteOwner) ? 'w' : '-';
    s += (p & QFileDevice::ExeOwner) ? 'x' : '-';
    s += (p & QFileDevice::ReadGroup) ? 'r' : '-';
    s += (p & QFileDevice::WriteGroup) ? 'w' : '-';
    s += (p & QFileDevice::ExeGroup) ? 'x' : '-';
    s += (p & QFileDevice::ReadOther) ? 'r' : '-';
    s += (p & QFileDevice::WriteOther) ? 'w' : '-';
    s += (p & QFileDevice::ExeOther) ? 'x' : '-';
    return s;
}

QVariantMap FilesBackend::buildQuickLook(const QString &path) const {
    QVariantMap out;
    if (m_demoMode) {
        for (const QVariant &v : m_filteredEntries) {
            const QVariantMap m = v.toMap();
            if (m.value(QStringLiteral("path")).toString() == path) {
                out.insert(QStringLiteral("path"), path);
                out.insert(QStringLiteral("name"), m.value(QStringLiteral("name")).toString());
                out.insert(QStringLiteral("sizeText"), m.value(QStringLiteral("sizeText")).toString());
                out.insert(QStringLiteral("modifiedText"), m.value(QStringLiteral("modifiedText")).toString());
                out.insert(QStringLiteral("glyph"), m.value(QStringLiteral("glyph")).toString());
                out.insert(QStringLiteral("mimeType"), QStringLiteral("text/markdown"));
                out.insert(QStringLiteral("permissions"), QStringLiteral("-rw-r--r--"));
                if (m.value(QStringLiteral("isDir")).toBool()) {
                    out.insert(QStringLiteral("kind"), QStringLiteral("directory"));
                    out.insert(QStringLiteral("dirCount"), 6);
                    out.insert(QStringLiteral("dirChildren"), QStringList{
                        QStringLiteral("architecture.md"), QStringLiteral("roadmap.md"), QStringLiteral("design-tokens.json")});
                } else {
                    out.insert(QStringLiteral("kind"), QStringLiteral("text"));
                    out.insert(QStringLiteral("textContent"),
                               QStringLiteral("# Opro Release Notes\n\n- Frosted glass desktop suite\n- Native Opro Files with Spacebar Quick Look\n- Desktop Widgets wallpaper layer\n"));
                    out.insert(QStringLiteral("textTruncated"), false);
                    out.insert(QStringLiteral("lineCount"), 5);
                }
                return out;
            }
        }
    }

    QFileInfo fi(path);
    QMimeDatabase db;
    const QMimeType mime = db.mimeTypeForFile(path);
    const QVariantMap cls = classifyExtension(fi.fileName(), fi.isDir());
    out.insert(QStringLiteral("path"), fi.absoluteFilePath());
    out.insert(QStringLiteral("name"), fi.fileName());
    out.insert(QStringLiteral("sizeText"), fi.isDir() ? QStringLiteral("—") : formatBytes(fi.size()));
    out.insert(QStringLiteral("modifiedText"), fi.lastModified().toString(QStringLiteral("yyyy-MM-dd HH:mm")));
    out.insert(QStringLiteral("mimeType"), mime.name());
    out.insert(QStringLiteral("permissions"), formatPermissions(fi));
    out.insert(QStringLiteral("glyph"), cls.value(QStringLiteral("glyph")).toString());
    out.insert(QStringLiteral("imageUrl"), QString());
    out.insert(QStringLiteral("imageDimensions"), QString());
    out.insert(QStringLiteral("textContent"), QString());
    out.insert(QStringLiteral("textTruncated"), false);
    out.insert(QStringLiteral("lineCount"), 0);
    out.insert(QStringLiteral("dirChildren"), QStringList());
    out.insert(QStringLiteral("dirCount"), 0);

    if (fi.isDir()) {
        QDir d(path);
        const QStringList children = d.entryList(QDir::AllEntries | QDir::NoDotAndDotDot, QDir::DirsFirst | QDir::Name);
        out.insert(QStringLiteral("kind"), QStringLiteral("directory"));
        out.insert(QStringLiteral("dirCount"), static_cast<int>(children.size()));
        out.insert(QStringLiteral("dirChildren"), children.mid(0, 18));
        return out;
    }

    if (cls.value(QStringLiteral("category")).toString() == QLatin1String("image")) {
        QImageReader reader(path);
        const QSize sz = reader.size();
        out.insert(QStringLiteral("kind"), QStringLiteral("image"));
        out.insert(QStringLiteral("imageUrl"), QUrl::fromLocalFile(fi.absoluteFilePath()).toString());
        if (sz.isValid())
            out.insert(QStringLiteral("imageDimensions"), QStringLiteral("%1 × %2").arg(sz.width()).arg(sz.height()));
        return out;
    }

    QFile f(path);
    if (f.open(QIODevice::ReadOnly)) {
        const qint64 maxPreview = 65536;
        const QByteArray sample = f.read(maxPreview);
        const bool truncated = fi.size() > maxPreview;
        if (isPreviewableText(path, sample)) {
            const QString txt = QString::fromUtf8(sample);
            out.insert(QStringLiteral("kind"), QStringLiteral("text"));
            out.insert(QStringLiteral("textContent"), txt);
            out.insert(QStringLiteral("textTruncated"), truncated);
            out.insert(QStringLiteral("lineCount"), static_cast<int>(txt.count(QLatin1Char('\n')) + (txt.isEmpty() ? 0 : 1)));
            return out;
        }
    }

    out.insert(QStringLiteral("kind"), QStringLiteral("info"));
    return out;
}

void FilesBackend::toggleQuickLook() {
    if (m_quickLookOpen) {
        closeQuickLook();
        return;
    }
    const QString p = selectedPath();
    if (!p.isEmpty())
        openQuickLook(p);
    else if (!m_filteredEntries.isEmpty()) {
        selectIndex(0);
        openQuickLook(selectedPath());
    }
}

void FilesBackend::openQuickLook(const QString &path) {
    if (path.isEmpty())
        return;
    if (!m_demoMode && !QFileInfo::exists(path)) {
        setError(tr("Item does not exist: %1").arg(QFileInfo(path).fileName()));
        return;
    }
    selectPath(path);
    m_quickLookData = buildQuickLook(path);
    m_quickLookOpen = true;
    emit quickLookChanged();
}

void FilesBackend::closeQuickLook() {
    if (!m_quickLookOpen)
        return;
    m_quickLookOpen = false;
    emit quickLookChanged();
}

void FilesBackend::stepQuickLook(int delta) {
    if (m_filteredEntries.isEmpty())
        return;
    int next = m_selectedIndex + delta;
    if (next < 0)
        next = 0;
    if (next >= m_filteredEntries.size())
        next = static_cast<int>(m_filteredEntries.size()) - 1;
    selectIndex(next);
}

bool FilesBackend::createFolder(const QString &rawName) {
    const QString name = rawName.trimmed();
    if (name.isEmpty() || name.contains(QLatin1Char('/'))) {
        setError(tr("Enter a valid folder name"));
        return false;
    }
    const QString fullPath = QDir(m_currentPath).filePath(name);
    if (QFileInfo::exists(fullPath)) {
        setError(tr("Already exists: %1").arg(name));
        return false;
    }
    if (!QDir(m_currentPath).mkdir(name)) {
        setError(tr("Could not create folder: %1").arg(name));
        return false;
    }
    refresh();
    selectPath(fullPath);
    setStatus(tr("Created folder %1").arg(name));
    return true;
}

bool FilesBackend::createFile(const QString &rawName) {
    const QString name = rawName.trimmed();
    if (name.isEmpty() || name.contains(QLatin1Char('/'))) {
        setError(tr("Enter a valid file name"));
        return false;
    }
    const QString fullPath = QDir(m_currentPath).filePath(name);
    if (QFileInfo::exists(fullPath)) {
        setError(tr("Already exists: %1").arg(name));
        return false;
    }
    QFile f(fullPath);
    if (!f.open(QIODevice::WriteOnly)) {
        setError(tr("Could not create file: %1").arg(name));
        return false;
    }
    f.close();
    refresh();
    selectPath(fullPath);
    setStatus(tr("Created file %1").arg(name));
    return true;
}

bool FilesBackend::renameItem(const QString &oldPath, const QString &rawNewName) {
    const QString newName = rawNewName.trimmed();
    if (newName.isEmpty() || newName.contains(QLatin1Char('/'))) {
        setError(tr("Enter a valid name"));
        return false;
    }
    const QFileInfo fi(oldPath);
    if (!fi.exists()) {
        setError(tr("Item does not exist: %1").arg(fi.fileName()));
        return false;
    }
    const QString newPath = fi.dir().filePath(newName);
    if (oldPath == newPath)
        return true;
    if (QFileInfo::exists(newPath)) {
        setError(tr("Already exists: %1").arg(newName));
        return false;
    }
    if (!QFile::rename(oldPath, newPath)) {
        setError(tr("Could not rename %1").arg(fi.fileName()));
        return false;
    }
    refresh();
    selectPath(newPath);
    setStatus(tr("Renamed to %1").arg(newName));
    return true;
}

void FilesBackend::copyPath(const QString &path) {
    if (path.isEmpty())
        return;
    m_clipboardPaths = {path};
    m_clipboardMode = QStringLiteral("copy");
    emit clipboardChanged();
    setStatus(tr("Copied %1").arg(QFileInfo(path).fileName()));
}

void FilesBackend::cutPath(const QString &path) {
    if (path.isEmpty())
        return;
    m_clipboardPaths = {path};
    m_clipboardMode = QStringLiteral("cut");
    emit clipboardChanged();
    setStatus(tr("Ready to move %1").arg(QFileInfo(path).fileName()));
}

bool FilesBackend::copyEntryRecursive(const QString &src, const QString &dst, QString *errOut) {
    QFileInfo sfi(src);
    if (sfi.isDir() && !sfi.isSymLink()) {
        if (!QDir().mkpath(dst)) {
            if (errOut)
                *errOut = QStringLiteral("Could not create folder: %1").arg(QFileInfo(dst).fileName());
            return false;
        }
        QDir srcDir(src);
        for (const QFileInfo &child : srcDir.entryInfoList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot)) {
            const QString childDst = QDir(dst).filePath(child.fileName());
            if (!copyEntryRecursive(child.absoluteFilePath(), childDst, errOut))
                return false;
        }
        return true;
    }
    if (sfi.isSymLink()) {
        return QFile::link(sfi.symLinkTarget(), dst);
    }
    if (!QFile::copy(src, dst)) {
        if (errOut)
            *errOut = QStringLiteral("Could not copy %1").arg(sfi.fileName());
        return false;
    }
    return true;
}

bool FilesBackend::pasteHere() {
    if (!hasClipboard() || m_currentPath.isEmpty())
        return false;
    QString lastDst;
    for (const QString &src : m_clipboardPaths) {
        QFileInfo sfi(src);
        if (!sfi.exists()) {
            setError(tr("Source no longer exists: %1").arg(sfi.fileName()));
            return false;
        }
        QString dst = QDir(m_currentPath).filePath(sfi.fileName());
        if (m_clipboardMode == QLatin1String("copy")) {
            dst = resolveUniqueCopyPath(m_currentPath, sfi.fileName());
            QString err;
            if (!copyEntryRecursive(src, dst, &err)) {
                setError(err.isEmpty() ? tr("Could not copy %1").arg(sfi.fileName()) : err);
                return false;
            }
            lastDst = dst;
        } else if (m_clipboardMode == QLatin1String("cut")) {
            if (QFileInfo::exists(dst))
                dst = resolveUniqueCopyPath(m_currentPath, sfi.fileName());
            if (!QFile::rename(src, dst)) {
                QString err;
                if (!copyEntryRecursive(src, dst, &err) || !removeRecursive(src, &err)) {
                    setError(err.isEmpty() ? tr("Could not move %1").arg(sfi.fileName()) : err);
                    return false;
                }
            }
            lastDst = dst;
        }
    }
    if (m_clipboardMode == QLatin1String("cut")) {
        m_clipboardPaths.clear();
        m_clipboardMode.clear();
        emit clipboardChanged();
    }
    refresh();
    if (!lastDst.isEmpty())
        selectPath(lastDst);
    setStatus(tr("Pasted %1").arg(QFileInfo(lastDst).fileName()));
    return true;
}

bool FilesBackend::trashItem(const QString &path) {
    QFileInfo fi(path);
    if (!fi.exists() && !fi.isSymLink())
        return false;
    QDir().mkpath(m_deps.trashDir);
    const QString dst = resolveUniqueCopyPath(m_deps.trashDir, fi.fileName());
    if (!QFile::rename(path, dst)) {
        QString err;
        if (!copyEntryRecursive(path, dst, &err) || !removeRecursive(path, &err)) {
            setError(tr("Could not move %1 to Trash").arg(fi.fileName()));
            return false;
        }
    }
    if (m_quickLookOpen && m_quickLookData.value(QStringLiteral("path")).toString() == path)
        closeQuickLook();
    refresh();
    setStatus(tr("Moved %1 to Trash").arg(fi.fileName()));
    return true;
}

bool FilesBackend::deletePermanently(const QString &path) {
    QFileInfo fi(path);
    QString err;
    if (!removeRecursive(path, &err)) {
        setError(err.isEmpty() ? tr("Could not delete %1").arg(fi.fileName()) : err);
        return false;
    }
    if (m_quickLookOpen && m_quickLookData.value(QStringLiteral("path")).toString() == path)
        closeQuickLook();
    refresh();
    setStatus(tr("Deleted %1").arg(fi.fileName()));
    return true;
}

void FilesBackend::copyPathToClipboard(const QString &path) {
    if (path.isEmpty())
        return;
    if (m_deps.copyClipboardFn)
        m_deps.copyClipboardFn(path);
    setStatus(tr("Copied path to clipboard"));
}

bool FilesBackend::isBookmarked(const QString &path) const {
    for (const QVariant &v : m_bookmarks) {
        if (v.toMap().value(QStringLiteral("path")).toString() == path)
            return true;
    }
    return false;
}

void FilesBackend::addBookmark(const QString &path) {
    const QString clean = normalizeCleanPath(path, m_deps.homeDir);
    if (clean.isEmpty() || isBookmarked(clean))
        return;
    QVariantMap bm;
    bm.insert(QStringLiteral("name"), QFileInfo(clean).fileName().isEmpty() ? clean : QFileInfo(clean).fileName());
    bm.insert(QStringLiteral("path"), clean);
    m_bookmarks.append(bm);
    saveBookmarks();
    emit bookmarksChanged();
    setStatus(tr("Pinned %1").arg(bm.value(QStringLiteral("name")).toString()));
}

void FilesBackend::removeBookmark(const QString &path) {
    for (int i = 0; i < m_bookmarks.size(); ++i) {
        if (m_bookmarks.at(i).toMap().value(QStringLiteral("path")).toString() == path) {
            m_bookmarks.removeAt(i);
            saveBookmarks();
            emit bookmarksChanged();
            return;
        }
    }
}

void FilesBackend::loadDemoData() {
    m_demoMode = true;
    m_currentPath = m_deps.homeDir + QStringLiteral("/Projects/opro");
    m_history = {m_deps.homeDir, m_currentPath};
    m_historyIndex = 1;
    rebuildBreadcrumbs();

    m_places = {
        makePlace(tr("Home"), m_deps.homeDir, QStringLiteral("🏠")),
        makePlace(tr("Documents"), m_deps.homeDir + QStringLiteral("/Documents"), QStringLiteral("📄")),
        makePlace(tr("Downloads"), m_deps.homeDir + QStringLiteral("/Downloads"), QStringLiteral("⬇")),
        makePlace(tr("Pictures"), m_deps.homeDir + QStringLiteral("/Pictures"), QStringLiteral("🖼")),
        makePlace(tr("Trash"), m_deps.trashDir, QStringLiteral("🗑")),
    };
    m_bookmarks = {
        makePlace(QStringLiteral("opro"), m_currentPath, QStringLiteral("★")),
        makePlace(QStringLiteral("Themes"), m_deps.homeDir + QStringLiteral("/.config/opro/themes"), QStringLiteral("★")),
    };
    m_drives = {
        QVariantMap{{QStringLiteral("name"), tr("System")}, {QStringLiteral("path"), QStringLiteral("/")},
                    {QStringLiteral("usedText"), QStringLiteral("68 GB")}, {QStringLiteral("totalText"), QStringLiteral("512 GB")},
                    {QStringLiteral("ratio"), 0.13}},
        QVariantMap{{QStringLiteral("name"), QStringLiteral("NVMe Data")}, {QStringLiteral("path"), QStringLiteral("/mnt/data")},
                    {QStringLiteral("usedText"), QStringLiteral("320 GB")}, {QStringLiteral("totalText"), QStringLiteral("1.0 TB")},
                    {QStringLiteral("ratio"), 0.32}},
    };

    auto makeDemo = [&](const QString &name, bool isDir, qint64 bytes, const QString &mod, qint64 epoch) {
        const QVariantMap cls = classifyExtension(name, isDir);
        QVariantMap m;
        m.insert(QStringLiteral("name"), name);
        m.insert(QStringLiteral("path"), m_currentPath + QLatin1Char('/') + name);
        m.insert(QStringLiteral("isDir"), isDir);
        m.insert(QStringLiteral("isSymlink"), false);
        m.insert(QStringLiteral("isHidden"), false);
        m.insert(QStringLiteral("sizeBytes"), bytes);
        m.insert(QStringLiteral("sizeText"), isDir ? QStringLiteral("—") : formatBytes(bytes));
        m.insert(QStringLiteral("modifiedText"), mod);
        m.insert(QStringLiteral("modifiedEpoch"), epoch);
        m.insert(QStringLiteral("category"), cls.value(QStringLiteral("category")).toString());
        m.insert(QStringLiteral("glyph"), cls.value(QStringLiteral("glyph")).toString());
        m.insert(QStringLiteral("extension"), isDir ? QString() : QFileInfo(name).suffix().toUpper());
        m.insert(QStringLiteral("thumbnailUrl"), QString());
        return m;
    };

    m_allEntries = {
        makeDemo(QStringLiteral("docs"), true, 0, QStringLiteral("10:42"), 1767091320),
        makeDemo(QStringLiteral("presets"), true, 0, QStringLiteral("09:15"), 1767086100),
        makeDemo(QStringLiteral("themes"), true, 0, QStringLiteral("Dec 29"), 1767000000),
        makeDemo(QStringLiteral("README.md"), false, 18420, QStringLiteral("10:12"), 1767089520),
        makeDemo(QStringLiteral("CMakeLists.txt"), false, 2140, QStringLiteral("09:50"), 1767088200),
        makeDemo(QStringLiteral("hero-wallpaper.png"), false, 4194304, QStringLiteral("Dec 29"), 1766998000),
        makeDemo(QStringLiteral("release-notes.pdf"), false, 540200, QStringLiteral("Dec 28"), 1766910000),
        makeDemo(QStringLiteral("opro-2.3.0.tar.gz"), false, 11240000, QStringLiteral("Dec 28"), 1766900000),
        makeDemo(QStringLiteral("startup-chime.flac"), false, 2480000, QStringLiteral("Dec 27"), 1766820000),
        makeDemo(QStringLiteral("demo-walkthrough.mp4"), false, 38400000, QStringLiteral("Dec 26"), 1766740000),
    };
    applyFilterAndSort();
    selectIndex(3);
    emit placesChanged();
    emit bookmarksChanged();
    emit directoryChanged();
}
