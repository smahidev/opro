// Follows Omacut's portal lifecycle pattern so mid-dialog portal restarts or missing portals fail cleanly.
#include "portalfilepicker.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDir>
#include <QFileInfo>
#include <QRegularExpression>
#include <QUrl>
#include <QUuid>

namespace {
constexpr auto kPortalService = "org.freedesktop.portal.Desktop";
constexpr auto kPortalObjectPath = "/org/freedesktop/portal/desktop";
constexpr auto kFileChooserIface = "org.freedesktop.portal.FileChooser";
constexpr auto kRequestIface = "org.freedesktop.portal.Request";
} // namespace

PortalFilePicker::PortalFilePicker(QObject *parent)
    : FilePicker(parent) {
}

PortalFilePicker::~PortalFilePicker() {
    disconnectSubscription();
    m_callback = nullptr;
    m_active = false;
}

QString PortalFilePicker::decodeFileUri(const QString &uri) {
    const QString trimmed = uri.trimmed();
    if (trimmed.isEmpty())
        return {};
    const QUrl url(trimmed);
    if (url.isValid() && url.isLocalFile())
        return url.toLocalFile();
    if (trimmed.startsWith(QLatin1Char('/')))
        return trimmed;
    return {};
}

QByteArray PortalFilePicker::encodePortalPath(const QString &dir) {
    QString cleaned = dir.trimmed();
    if (cleaned.isEmpty())
        return {};
    if (cleaned.startsWith(QStringLiteral("~/")))
        cleaned = QDir::homePath() + cleaned.mid(1);
    else if (cleaned == QLatin1String("~"))
        cleaned = QDir::homePath();
    if (!QFileInfo(cleaned).isAbsolute())
        return {};
    QByteArray utf8 = cleaned.toUtf8();
    utf8.append('\0');
    return utf8;
}

QString PortalFilePicker::sanitizeRequestToken(const QString &raw) {
    QString clean = raw;
    clean.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9_]")), QStringLiteral("_"));
    if (clean.isEmpty())
        clean = QStringLiteral("opro_pick");
    return clean;
}

void PortalFilePicker::openFile(const QString &title, const QString &startDir, Callback cb) {
    startRequest(QStringLiteral("OpenFile"), title, startDir, {}, false, std::move(cb));
}

void PortalFilePicker::openDirectory(const QString &title, const QString &startDir, Callback cb) {
    startRequest(QStringLiteral("OpenFile"), title, startDir, {}, true, std::move(cb));
}

void PortalFilePicker::saveFile(const QString &title,
                                const QString &startDir,
                                const QString &suggestedName,
                                Callback cb) {
    startRequest(QStringLiteral("SaveFile"), title, startDir, suggestedName, false, std::move(cb));
}

void PortalFilePicker::startRequest(const QString &method,
                                    const QString &title,
                                    const QString &startDir,
                                    const QString &suggestedName,
                                    bool directoryMode,
                                    Callback cb) {
    if (m_active) {
        if (cb)
            cb({}, QStringLiteral("Another file picker dialog is already open."));
        return;
    }

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        if (cb)
            cb({}, QStringLiteral("Session D-Bus is unavailable for native file dialogs."));
        return;
    }

    const QString senderBase = bus.baseService();
    QString cleanSender = senderBase;
    if (cleanSender.startsWith(QLatin1Char(':')))
        cleanSender.remove(0, 1);
    cleanSender.replace(QLatin1Char('.'), QLatin1Char('_'));

    const QString rawToken = QStringLiteral("opro_%1").arg(QUuid::createUuid().toString(QUuid::Id128));
    const QString token = sanitizeRequestToken(rawToken);
    const QString predictedPath = QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2")
                                      .arg(cleanSender, token);

    m_active = true;
    m_callback = std::move(cb);

    if (!m_serviceWatcher) {
        m_serviceWatcher = new QDBusServiceWatcher(QString::fromLatin1(kPortalService),
                                                   bus,
                                                   QDBusServiceWatcher::WatchForOwnerChange,
                                                   this);
        connect(m_serviceWatcher, &QDBusServiceWatcher::serviceOwnerChanged, this,
                [this](const QString &, const QString &, const QString &) {
                    if (m_active)
                        finishRequest({}, QStringLiteral("Desktop portal service disconnected."));
                });
    }

    subscribeToPath(predictedPath);

    QVariantMap options;
    options.insert(QStringLiteral("handle_token"), token);
    options.insert(QStringLiteral("modal"), true);
    if (method == QLatin1String("OpenFile"))
        options.insert(QStringLiteral("directory"), directoryMode);
    if (!startDir.isEmpty()) {
        const QByteArray encoded = encodePortalPath(startDir);
        if (!encoded.isEmpty())
            options.insert(QStringLiteral("current_folder"), encoded);
    }
    if (method == QLatin1String("SaveFile") && !suggestedName.isEmpty())
        options.insert(QStringLiteral("current_name"), QFileInfo(suggestedName).fileName());

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kPortalService),
        QString::fromLatin1(kPortalObjectPath),
        QString::fromLatin1(kFileChooserIface),
        method);
    msg << QString() << title << options;

    QDBusPendingCall pending = bus.asyncCall(msg);
    m_callWatcher = new QDBusPendingCallWatcher(pending, this);
    connect(m_callWatcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        watcher->deleteLater();
        if (m_callWatcher == watcher)
            m_callWatcher = nullptr;
        if (!m_active)
            return;

        QDBusPendingReply<QDBusObjectPath> reply(*watcher);
        if (reply.isError()) {
            finishRequest({}, QStringLiteral("Desktop portal unavailable: %1").arg(reply.error().message()));
            return;
        }
        const QString actualPath = reply.value().path();
        if (!actualPath.isEmpty() && actualPath != m_subscribedPath)
            subscribeToPath(actualPath);
    });
}

bool PortalFilePicker::subscribeToPath(const QString &objectPath) {
    disconnectSubscription();
    if (objectPath.isEmpty())
        return false;

    QDBusConnection bus = QDBusConnection::sessionBus();
    const bool ok = bus.connect(
        QString::fromLatin1(kPortalService),
        objectPath,
        QString::fromLatin1(kRequestIface),
        QStringLiteral("Response"),
        this,
        SLOT(onPortalResponse(uint,QVariantMap)));
    if (ok)
        m_subscribedPath = objectPath;
    return ok;
}

void PortalFilePicker::disconnectSubscription() {
    if (m_subscribedPath.isEmpty())
        return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.disconnect(
        QString::fromLatin1(kPortalService),
        m_subscribedPath,
        QString::fromLatin1(kRequestIface),
        QStringLiteral("Response"),
        this,
        SLOT(onPortalResponse(uint,QVariantMap)));
    m_subscribedPath.clear();
}

void PortalFilePicker::onPortalResponse(uint response, const QVariantMap &results) {
    if (!m_active)
        return;

    if (response == 1) {
        // User dismissed/cancelled the dialog cleanly.
        finishRequest({}, {});
        return;
    }
    if (response != 0) {
        finishRequest({}, QStringLiteral("File chooser failed (code %1).").arg(response));
        return;
    }

    const QStringList uris = results.value(QStringLiteral("uris")).toStringList();
    if (uris.isEmpty()) {
        finishRequest({}, {});
        return;
    }
    const QString decoded = decodeFileUri(uris.constFirst());
    if (decoded.isEmpty())
        finishRequest({}, QStringLiteral("Selected item is not a local file path."));
    else
        finishRequest(decoded, {});
}

void PortalFilePicker::finishRequest(const QString &path, const QString &error) {
    if (!m_active)
        return;
    m_active = false;
    disconnectSubscription();
    if (m_callWatcher) {
        m_callWatcher->deleteLater();
        m_callWatcher = nullptr;
    }
    Callback cb = std::move(m_callback);
    m_callback = nullptr;
    if (cb)
        cb(path, error);
}
