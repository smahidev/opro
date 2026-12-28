#pragma once

#include <QHash>
#include <QImage>
#include <QMutex>
#include <QQuickImageProvider>
#include <QSize>
#include <QString>
#include <QStringList>

#include <memory>

class AppIconResolver {
public:
    struct Config {
        QStringList applicationDirs;
        QStringList iconRoots;
        QString cacheDir;
    };

    static Config defaultConfig();

    explicit AppIconResolver(Config config = defaultConfig());

    void rebuildLocalIndex();

    QString resolveLocalIcon(const QString &source, const QString &name, const QString &iconHint = {}) const;
    QString resolveDesktopId(const QString &source, const QString &name, const QString &iconHint = {}) const;
    QImage renderIcon(const QString &source, const QString &name, const QString &iconHint,
                      const QSize &requestedSize) const;
    bool saveCachedIcon(const QString &cacheKey, const QByteArray &bytes, const QString &urlHint = {});

    static QString safeCacheKey(const QString &source, const QString &name, const QString &iconHint = {});
    static QString remoteIconUrlFor(const QString &source, const QString &name, const QString &iconHint = {},
                                    const QString &explicitUrl = {});

private:
    struct DesktopInfo {
        QString desktopId;
        QString icon;
        QString exec;
        QString wmClass;
    };

    QStringList candidateKeysFor(const QString &source, const QString &name, const QString &iconHint) const;
    QString lookupIconUnlocked(const QString &source, const QString &name, const QString &iconHint) const;
    static QImage renderFallbackBadge(const QString &source, const QString &name, const QSize &size);

    Config m_cfg;
    mutable QMutex m_mutex;
    QHash<QString, DesktopInfo> m_desktopIndex;
    QHash<QString, QString> m_iconFiles;
    QHash<QString, int> m_iconScores;
    QHash<QString, QString> m_cacheFiles;
};

class AppIconProvider : public QQuickImageProvider {
public:
    explicit AppIconProvider(std::shared_ptr<AppIconResolver> resolver);

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

private:
    std::shared_ptr<AppIconResolver> m_resolver;
};
