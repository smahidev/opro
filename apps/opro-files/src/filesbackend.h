#pragma once

#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class FilesBackend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString currentPath READ currentPath NOTIFY directoryChanged)
    Q_PROPERTY(bool canGoBack READ canGoBack NOTIFY directoryChanged)
    Q_PROPERTY(bool canGoForward READ canGoForward NOTIFY directoryChanged)
    Q_PROPERTY(bool canGoUp READ canGoUp NOTIFY directoryChanged)
    Q_PROPERTY(QVariantList breadcrumbs READ breadcrumbs NOTIFY directoryChanged)
    Q_PROPERTY(QVariantList places READ places NOTIFY placesChanged)
    Q_PROPERTY(QVariantList bookmarks READ bookmarks NOTIFY bookmarksChanged)
    Q_PROPERTY(QVariantList drives READ drives NOTIFY placesChanged)

    Q_PROPERTY(QVariantList entries READ entries NOTIFY entriesChanged)
    Q_PROPERTY(int itemCount READ itemCount NOTIFY entriesChanged)
    Q_PROPERTY(int folderCount READ folderCount NOTIFY entriesChanged)
    Q_PROPERTY(int fileCount READ fileCount NOTIFY entriesChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY filterChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY filterChanged)
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY filterChanged)
    Q_PROPERTY(bool sortAscending READ sortAscending NOTIFY filterChanged)
    Q_PROPERTY(QString viewMode READ viewMode WRITE setViewMode NOTIFY prefsChanged)

    Q_PROPERTY(int selectedIndex READ selectedIndex NOTIFY selectionChanged)
    Q_PROPERTY(QString selectedPath READ selectedPath NOTIFY selectionChanged)
    Q_PROPERTY(QVariantMap selectedItem READ selectedItem NOTIFY selectionChanged)
    Q_PROPERTY(QStringList clipboardPaths READ clipboardPaths NOTIFY clipboardChanged)
    Q_PROPERTY(QString clipboardMode READ clipboardMode NOTIFY clipboardChanged)
    Q_PROPERTY(bool hasClipboard READ hasClipboard NOTIFY clipboardChanged)

    Q_PROPERTY(bool quickLookOpen READ quickLookOpen NOTIFY quickLookChanged)
    Q_PROPERTY(QVariantMap quickLookData READ quickLookData NOTIFY quickLookChanged)

    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY statusChanged)
    Q_PROPERTY(bool demoMode READ demoMode NOTIFY directoryChanged)

public:
    struct Dependencies {
        QString homeDir;
        QString configDir;
        QString trashDir;
        bool autoLoad = true;
        std::function<bool(const QString &path)> openExternalFn;
        std::function<bool(const QString &dirPath)> openTerminalFn;
        std::function<void(const QString &text)> copyClipboardFn;
    };

    static Dependencies defaultDependencies();

    explicit FilesBackend(Dependencies deps = defaultDependencies(), QObject *parent = nullptr);
    ~FilesBackend() override = default;

    // Pure testable helpers
    static QString formatBytes(qint64 bytes);
    static QVariantMap classifyExtension(const QString &fileName, bool isDir);
    static bool isPreviewableText(const QString &filePath, const QByteArray &sample);
    static QString resolveUniqueCopyPath(const QString &targetDir, const QString &baseName);

    QString currentPath() const { return m_currentPath; }
    bool canGoBack() const { return m_historyIndex > 0; }
    bool canGoForward() const { return m_historyIndex + 1 < m_history.size(); }
    bool canGoUp() const;
    QVariantList breadcrumbs() const { return m_breadcrumbs; }
    QVariantList places() const { return m_places; }
    QVariantList bookmarks() const { return m_bookmarks; }
    QVariantList drives() const { return m_drives; }

    QVariantList entries() const { return m_filteredEntries; }
    int itemCount() const { return static_cast<int>(m_filteredEntries.size()); }
    int folderCount() const { return m_folderCount; }
    int fileCount() const { return m_fileCount; }
    QString searchQuery() const { return m_searchQuery; }
    bool showHidden() const { return m_showHidden; }
    QString sortBy() const { return m_sortBy; }
    bool sortAscending() const { return m_sortAscending; }
    QString viewMode() const { return m_viewMode; }

    int selectedIndex() const { return m_selectedIndex; }
    QString selectedPath() const;
    QVariantMap selectedItem() const;
    QStringList clipboardPaths() const { return m_clipboardPaths; }
    QString clipboardMode() const { return m_clipboardMode; }
    bool hasClipboard() const { return !m_clipboardPaths.isEmpty() && !m_clipboardMode.isEmpty(); }

    bool quickLookOpen() const { return m_quickLookOpen; }
    QVariantMap quickLookData() const { return m_quickLookData; }

    QString statusMessage() const { return m_statusMessage; }
    QString errorMessage() const { return m_errorMessage; }
    bool demoMode() const { return m_demoMode; }

    Q_INVOKABLE void navigate(const QString &path);
    Q_INVOKABLE void goBack();
    Q_INVOKABLE void goForward();
    Q_INVOKABLE void goUp();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void loadDemoData();

    Q_INVOKABLE void setSearchQuery(const QString &query);
    Q_INVOKABLE void setShowHidden(bool show);
    Q_INVOKABLE void setSortBy(const QString &field);
    Q_INVOKABLE void toggleSortOrder();
    Q_INVOKABLE void setViewMode(const QString &mode);

    Q_INVOKABLE void selectIndex(int index);
    Q_INVOKABLE void selectPath(const QString &path);
    Q_INVOKABLE void openItem(const QString &path);
    Q_INVOKABLE void openSelected();
    Q_INVOKABLE void openInTerminal(const QString &path = {});

    Q_INVOKABLE void toggleQuickLook();
    Q_INVOKABLE void openQuickLook(const QString &path);
    Q_INVOKABLE void closeQuickLook();
    Q_INVOKABLE void stepQuickLook(int delta);

    Q_INVOKABLE bool createFolder(const QString &name);
    Q_INVOKABLE bool createFile(const QString &name);
    Q_INVOKABLE bool renameItem(const QString &oldPath, const QString &newName);
    Q_INVOKABLE void copyPath(const QString &path);
    Q_INVOKABLE void cutPath(const QString &path);
    Q_INVOKABLE bool pasteHere();
    Q_INVOKABLE bool trashItem(const QString &path);
    Q_INVOKABLE bool deletePermanently(const QString &path);
    Q_INVOKABLE void copyPathToClipboard(const QString &path);

    Q_INVOKABLE void addBookmark(const QString &path);
    Q_INVOKABLE void removeBookmark(const QString &path);
    Q_INVOKABLE bool isBookmarked(const QString &path) const;

signals:
    void directoryChanged();
    void placesChanged();
    void bookmarksChanged();
    void entriesChanged();
    void filterChanged();
    void prefsChanged();
    void selectionChanged();
    void clipboardChanged();
    void quickLookChanged();
    void statusChanged();

private:
    void setStatus(const QString &msg);
    void setError(const QString &msg);
    void clearMessages();
    void loadPrefs();
    void savePrefs();
    void loadBookmarks();
    void saveBookmarks();
    void refreshPlaces();
    void rebuildBreadcrumbs();
    void readDirectory(const QString &path);
    void applyFilterAndSort();
    void updateWatcher(const QString &path);
    bool writeJsonAtomic(const QString &filePath, const QByteArray &data) const;
    static bool copyEntryRecursive(const QString &src, const QString &dst, QString *errOut);
    static QString formatPermissions(const QFileInfo &fi);
    QVariantMap buildQuickLook(const QString &path) const;

    Dependencies m_deps;
    bool m_demoMode = false;

    QString m_currentPath;
    QStringList m_history;
    int m_historyIndex = -1;
    QVariantList m_breadcrumbs;
    QVariantList m_places;
    QVariantList m_bookmarks;
    QVariantList m_drives;

    QVariantList m_allEntries;
    QVariantList m_filteredEntries;
    int m_folderCount = 0;
    int m_fileCount = 0;
    QString m_searchQuery;
    bool m_showHidden = false;
    QString m_sortBy = QStringLiteral("name");
    bool m_sortAscending = true;
    QString m_viewMode = QStringLiteral("list");

    int m_selectedIndex = -1;
    QStringList m_clipboardPaths;
    QString m_clipboardMode;

    bool m_quickLookOpen = false;
    QVariantMap m_quickLookData;

    QString m_statusMessage;
    QString m_errorMessage;

    QFileSystemWatcher m_watcher;
    QTimer m_watchDebounce;
};
