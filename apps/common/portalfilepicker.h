#pragma once

#include "filepicker.h"

#include <QByteArray>
#include <QPointer>
#include <QVariantMap>

class QDBusPendingCallWatcher;
class QDBusServiceWatcher;

/// Async xdg-desktop-portal (org.freedesktop.portal.FileChooser) picker over session D-Bus.
class PortalFilePicker : public FilePicker {
    Q_OBJECT

public:
    explicit PortalFilePicker(QObject *parent = nullptr);
    ~PortalFilePicker() override;

    void openFile(const QString &title, const QString &startDir, Callback cb) override;
    void openDirectory(const QString &title, const QString &startDir, Callback cb) override;
    void saveFile(const QString &title, const QString &startDir, const QString &suggestedName, Callback cb) override;

    static QString decodeFileUri(const QString &uri);
    static QByteArray encodePortalPath(const QString &dir);
    static QString sanitizeRequestToken(const QString &raw);

private slots:
    void onPortalResponse(uint response, const QVariantMap &results);

private:
    void startRequest(const QString &method,
                      const QString &title,
                      const QString &startDir,
                      const QString &suggestedName,
                      bool directoryMode,
                      Callback cb);
    bool subscribeToPath(const QString &objectPath);
    void disconnectSubscription();
    void finishRequest(const QString &path, const QString &error);

    bool m_active = false;
    Callback m_callback;
    QString m_subscribedPath;
    QPointer<QDBusPendingCallWatcher> m_callWatcher;
    QDBusServiceWatcher *m_serviceWatcher = nullptr;
};
