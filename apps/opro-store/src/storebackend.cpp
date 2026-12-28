#include "storebackend.h"

#include <QDateTime>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

#include <algorithm>
#include <utility>

namespace {

QVariantMap makeAlt(const QString &source, const QString &name, const QString &repo) {
    QVariantMap m;
    m.insert("source", source);
    m.insert("name", name);
    m.insert("repo", repo);
    m.insert("installed", false);
    return m;
}

QVariantMap makeCuratedApp(const QString &id, const QString &title, const QString &category, const QString &glyph,
                           const QString &summary, const QString &source, const QString &name, const QString &repo,
                           const QVariantList &alternatives = {}, const QString &iconName = QString(),
                           const QString &iconUrl = QString()) {
    QVariantMap app;
    app.insert("id", id);
    app.insert("title", title);
    app.insert("category", category);
    app.insert("glyph", glyph);
    app.insert("iconName", iconName.isEmpty() ? id : iconName);
    app.insert("iconUrl", iconUrl.isEmpty() ? AppIconResolver::remoteIconUrlFor(source, name, iconName.isEmpty() ? id : iconName) : iconUrl);
    app.insert("summary", summary);
    app.insert("source", source);
    app.insert("name", name);
    app.insert("repo", repo);
    QVariantList alts;
    alts.append(makeAlt(source, name, repo));
    for (const QVariant &v : alternatives)
        alts.append(v);
    app.insert("alternatives", alts);
    app.insert("installed", false);
    app.insert("installedSource", "");
    app.insert("installedName", "");
    return app;
}

int sourceRank(const QString &source) {
    if (source == "arch")
        return 0;
    if (source == "flatpak")
        return 1;
    if (source == "mise")
        return 2;
    if (source == "aur")
        return 3;
    if (source == "snap")
        return 4;
    return 5;
}

int matchQuality(const QString &queryLower, const QVariantMap &item) {
    const QString name = item.value("name").toString().toLower();
    const QString title = item.value("title").toString().toLower();
    if (name == queryLower || title == queryLower)
        return 0;
    if (name.startsWith(queryLower) || title.startsWith(queryLower))
        return 1;
    if (name.contains(queryLower) || title.contains(queryLower))
        return 2;
    return 3;
}

QVariantMap parseColonFieldBlock(const QString &block) {
    QVariantMap fields;
    QString lastKey;
    const QStringList lines = block.split('\n');
    for (const QString &rawLine : lines) {
        if (rawLine.isEmpty())
            continue;
        if (!rawLine.at(0).isSpace()) {
            const int sep = rawLine.indexOf(" : ");
            if (sep > 0) {
                const QString key = rawLine.left(sep).trimmed();
                const QString val = rawLine.mid(sep + 3).trimmed();
                fields.insert(key, val);
                lastKey = key;
                continue;
            }
        }
        if (!lastKey.isEmpty()) {
            const QString cont = rawLine.trimmed();
            if (!cont.isEmpty())
                fields.insert(lastKey, fields.value(lastKey).toString() + " " + cont);
        }
    }
    return fields;
}

QString joinStringArray(const QJsonArray &arr) {
    QStringList items;
    items.reserve(arr.size());
    for (const QJsonValue &v : arr) {
        const QString s = v.toString().trimmed();
        if (!s.isEmpty())
            items.append(s);
    }
    return items.join(", ");
}

} // namespace

StoreBackend::StoreBackend(QObject *parent) : QObject(parent), m_deps(defaultDependencies()) {
    init();
}

StoreBackend::StoreBackend(Dependencies deps, QObject *parent) : QObject(parent), m_deps(std::move(deps)) {
    const Dependencies def = defaultDependencies();
    if (!m_deps.findExecutable)
        m_deps.findExecutable = def.findExecutable;
    if (!m_deps.runAsync)
        m_deps.runAsync = def.runAsync;
    if (!m_deps.runStreaming)
        m_deps.runStreaming = def.runStreaming;
    if (!m_deps.cancelStreaming)
        m_deps.cancelStreaming = def.cancelStreaming;
    if (!m_deps.httpGet)
        m_deps.httpGet = def.httpGet;
    if (!m_deps.notifyPolkit)
        m_deps.notifyPolkit = [](const QStringList &, const QString &) {};
    init();
}

StoreBackend::~StoreBackend() {
    for (QProcess *proc : std::as_const(m_activeOneShots)) {
        if (!proc)
            continue;
        proc->disconnect();
        if (proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(1000);
        }
        proc->deleteLater();
    }
    m_activeOneShots.clear();

    if (m_streamProcess) {
        m_streamProcess->disconnect();
        if (m_streamProcess->state() != QProcess::NotRunning) {
            m_streamProcess->kill();
            m_streamProcess->waitForFinished(1000);
        }
        m_streamProcess->deleteLater();
        m_streamProcess = nullptr;
    }
    m_opLocker.reset();
}

StoreBackend::Dependencies StoreBackend::defaultDependencies() {
    Dependencies d;
    const QString xdgState = qEnvironmentVariable("XDG_STATE_HOME", QDir::homePath() + "/.local/state");
    d.stateDir = xdgState + "/omarchy";
    d.iconConfig = AppIconResolver::defaultConfig();
    d.findExecutable = [](const QString &name) { return QStandardPaths::findExecutable(name); };

    d.runAsync = [this](const QString &program, const QStringList &args, std::function<void(const CommandResult &)> done) {
        auto *proc = new QProcess(this);
        auto *timer = new QTimer(proc);
        timer->setSingleShot(true);
        timer->setInterval(30000);
        m_activeOneShots.append(proc);

        auto finishedOnce = std::make_shared<bool>(false);
        auto finish = [this, proc, timer, done, finishedOnce](const CommandResult &res) {
            if (*finishedOnce)
                return;
            *finishedOnce = true;
            timer->stop();
            m_activeOneShots.removeAll(proc);
            proc->deleteLater();
            done(res);
        };

        connect(timer, &QTimer::timeout, proc, [proc, finish] {
            if (proc->state() != QProcess::NotRunning)
                proc->kill();
            CommandResult res;
            res.exitCode = -1;
            res.errorText = "Command timed out";
            finish(res);
        });

        connect(proc, &QProcess::errorOccurred, proc, [proc, finish](QProcess::ProcessError err) {
            if (err == QProcess::FailedToStart) {
                CommandResult res;
                res.exitCode = -1;
                res.errorText = proc->errorString();
                finish(res);
            }
        });

        connect(proc, &QProcess::finished, proc, [proc, finish](int code, QProcess::ExitStatus status) {
            CommandResult res;
            res.exitCode = status == QProcess::NormalExit ? code : -1;
            res.stdoutText = QString::fromUtf8(proc->readAllStandardOutput());
            res.stderrText = QString::fromUtf8(proc->readAllStandardError());
            finish(res);
        });

        proc->start(program, args);
        timer->start();
    };

    d.runStreaming = [this](const QString &program, const QStringList &args, std::function<void(const QString &)> onLine,
                            std::function<void(int, const QString &)> onDone) {
        if (m_streamProcess) {
            m_streamProcess->disconnect();
            if (m_streamProcess->state() != QProcess::NotRunning)
                m_streamProcess->kill();
            m_streamProcess->deleteLater();
            m_streamProcess = nullptr;
        }
        m_streamBuffer.clear();

        auto *proc = new QProcess(this);
        proc->setProcessChannelMode(QProcess::MergedChannels);
        m_streamProcess = proc;

        auto completed = std::make_shared<bool>(false);
        auto flushBufferedLines = [this, proc, onLine](bool flushTrailing) {
            m_streamBuffer += QString::fromUtf8(proc->readAllStandardOutput());
            m_streamBuffer.replace("\r\n", "\n");
            m_streamBuffer.replace('\r', '\n');
            qsizetype nl = -1;
            while ((nl = m_streamBuffer.indexOf('\n')) >= 0) {
                const QString line = m_streamBuffer.left(nl);
                m_streamBuffer.remove(0, nl + 1);
                onLine(line);
            }
            if (flushTrailing && !m_streamBuffer.isEmpty()) {
                onLine(m_streamBuffer);
                m_streamBuffer.clear();
            }
        };

        connect(proc, &QProcess::readyReadStandardOutput, proc, [flushBufferedLines] { flushBufferedLines(false); });

        connect(proc, &QProcess::errorOccurred, proc, [this, proc, onDone, completed](QProcess::ProcessError err) {
            if (*completed || err != QProcess::FailedToStart)
                return;
            *completed = true;
            if (m_streamProcess == proc)
                m_streamProcess = nullptr;
            const QString msg = proc->errorString();
            proc->deleteLater();
            onDone(-1, msg);
        });

        connect(proc, &QProcess::finished, proc,
                [this, proc, flushBufferedLines, onDone, completed](int code, QProcess::ExitStatus status) {
                    if (*completed)
                        return;
                    *completed = true;
                    flushBufferedLines(true);
                    if (m_streamProcess == proc)
                        m_streamProcess = nullptr;
                    const int finalCode = status == QProcess::NormalExit ? code : -1;
                    proc->deleteLater();
                    onDone(finalCode, QString());
                });

        proc->start(program, args);
    };

    d.cancelStreaming = [this] {
        if (m_streamProcess && m_streamProcess->state() != QProcess::NotRunning)
            m_streamProcess->terminate();
    };

    d.httpGet = [this](const QString &urlString, std::function<void(const HttpResponse &)> done) {
        QNetworkRequest req{QUrl(urlString)};
        req.setTransferTimeout(10000);
        req.setHeader(QNetworkRequest::UserAgentHeader, "opro-store/" OPRO_SUITE_VERSION);
        QNetworkReply *reply = m_nam.get(req);
        connect(reply, &QNetworkReply::finished, this, [reply, done] {
            HttpResponse res;
            res.statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            res.body = reply->readAll();
            if (reply->error() != QNetworkReply::NoError)
                res.errorText = reply->errorString();
            reply->deleteLater();
            done(res);
        });
    };

    d.notifyPolkit = [this](const QStringList &cmdArgs, const QString &reason) {
        if (m_omarchyShellBin.isEmpty() || cmdArgs.isEmpty() || reason.isEmpty())
            return;
        QProcess::startDetached(m_omarchyShellBin, {"-q", "omarchy.polkit", "expect", cmdArgs.join(' '), reason});
    };

    return d;
}

void StoreBackend::init() {
    m_iconResolver = std::make_shared<AppIconResolver>(m_deps.iconConfig);
    m_iconEmitDebounce.setSingleShot(true);
    m_iconEmitDebounce.setInterval(120);
    connect(&m_iconEmitDebounce, &QTimer::timeout, this, [this]() {
        ++m_iconRevision;
        emit iconsUpdated();
    });

    m_curatedApps = buildCuratedCatalog();
    refreshSources();
    if (m_deps.autoLoadOnStart) {
        refreshInstalled();
        checkUpdates();
    }
}

int StoreBackend::enabledSourceCount() const {
    int count = 0;
    if (m_archAvailable)
        ++count;
    if (m_aurAvailable)
        ++count;
    if (m_flatpakAvailable && m_flathubConfigured)
        ++count;
    if (m_snapAvailable)
        ++count;
    if (m_miseAvailable)
        ++count;
    return count;
}

void StoreBackend::setOfflineMode(bool offline) {
    if (m_offlineMode == offline)
        return;
    m_offlineMode = offline;
    emit offlineModeChanged();
}

void StoreBackend::setSourceFilter(const QString &filter) {
    const QString clean = filter.isEmpty() ? QString("all") : filter;
    if (m_sourceFilter == clean)
        return;
    m_sourceFilter = clean;
    emit sourceFilterChanged();
}

void StoreBackend::setLogDrawerOpen(bool open) {
    if (m_logDrawerOpen == open)
        return;
    m_logDrawerOpen = open;
    emit operationChanged();
}

bool StoreBackend::isValidPackageName(const QString &name) {
    if (name.isEmpty() || name.size() > 128 || name.contains(".."))
        return false;
    static const QRegularExpression validRe("^[A-Za-z0-9][A-Za-z0-9@._+:/-]{0,127}$");
    return validRe.match(name).hasMatch();
}

QVariantList StoreBackend::parsePacmanSearch(const QString &output) {
    QVariantList results;
    QString clean = output;
    clean.replace("\r\n", "\n");
    const QStringList lines = clean.split('\n');
    static const QRegularExpression headerRe("^([A-Za-z0-9._+-]+)/([A-Za-z0-9@._+-]+)\\s+(\\S+)(.*)$");

    for (qsizetype i = 0; i < lines.size(); ++i) {
        const QRegularExpressionMatch m = headerRe.match(lines.at(i));
        if (!m.hasMatch())
            continue;
        QString summary;
        if (i + 1 < lines.size() && lines.at(i + 1).startsWith(' ')) {
            summary = lines.at(i + 1).trimmed();
            ++i;
        }
        const QString tail = m.captured(4);
        QVariantMap item;
        item.insert("source", "arch");
        item.insert("repo", m.captured(1));
        item.insert("name", m.captured(2));
        item.insert("title", m.captured(2));
        item.insert("version", m.captured(3));
        item.insert("installed", tail.contains("[installed"));
        item.insert("summary", summary);
        results.append(item);
    }
    return results;
}

QVariantList StoreBackend::parsePacmanInstalled(const QString &qiOutput, const QSet<QString> &foreignSet) {
    QVariantList items;
    QString clean = qiOutput;
    clean.replace("\r\n", "\n");
    const QStringList blocks = clean.split(QRegularExpression("\\n{2,}"), Qt::SkipEmptyParts);
    for (const QString &block : blocks) {
        const QVariantMap fields = parseColonFieldBlock(block);
        const QString name = fields.value("Name").toString().trimmed();
        if (name.isEmpty())
            continue;
        const bool isAur = foreignSet.contains(name);
        QVariantMap pkg;
        pkg.insert("source", isAur ? "aur" : "arch");
        pkg.insert("repo", isAur ? "AUR" : "Arch");
        pkg.insert("name", name);
        pkg.insert("title", name);
        pkg.insert("version", fields.value("Version").toString());
        pkg.insert("summary", fields.value("Description").toString());
        pkg.insert("url", fields.value("URL").toString());
        pkg.insert("license", fields.value("Licenses").toString());
        pkg.insert("size", fields.value("Installed Size").toString());
        pkg.insert("depends", fields.value("Depends On").toString());
        pkg.insert("maintainer", fields.value("Packager").toString());
        pkg.insert("installed", true);
        items.append(pkg);
    }
    std::sort(items.begin(), items.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
    });
    return items;
}

QVariantList StoreBackend::parsePacmanUpdates(const QString &output, const QString &source) {
    QVariantList updates;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression updRe("^([A-Za-z0-9@._+-]+)\\s+(\\S+)\\s+->\\s+(\\S+)");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        const QRegularExpressionMatch m = updRe.match(line);
        if (!m.hasMatch())
            continue;
        QVariantMap u;
        u.insert("source", source);
        u.insert("repo", source == "aur" ? "AUR" : "Arch");
        u.insert("name", m.captured(1));
        u.insert("title", m.captured(1));
        u.insert("currentVersion", m.captured(2));
        u.insert("version", m.captured(3));
        u.insert("installed", true);
        updates.append(u);
    }
    return updates;
}

QVariantMap StoreBackend::parsePacmanInfo(const QString &output, const QString &source, bool installed) {
    QString clean = output;
    clean.replace("\r\n", "\n");
    const QVariantMap fields = parseColonFieldBlock(clean);
    QVariantMap info;
    const QString name = fields.value("Name").toString().trimmed();
    if (name.isEmpty())
        return info;
    const QString repo = fields.value("Repository").toString().trimmed();
    info.insert("source", source);
    info.insert("repo", repo.isEmpty() ? (source == "aur" ? "AUR" : "Arch") : repo);
    info.insert("name", name);
    info.insert("title", name);
    info.insert("version", fields.value("Version").toString());
    info.insert("summary", fields.value("Description").toString());
    info.insert("url", fields.value("URL").toString());
    info.insert("license", fields.value("Licenses").toString());
    const QString size = fields.value("Installed Size").toString().isEmpty()
                             ? fields.value("Download Size").toString()
                             : fields.value("Installed Size").toString();
    info.insert("size", size);
    info.insert("depends", fields.value("Depends On").toString());
    info.insert("maintainer", fields.value("Packager").toString());
    info.insert("installed", installed);
    return info;
}

QVariantList StoreBackend::parseAurRpcSearch(const QByteArray &json) {
    QVariantList results;
    const QJsonObject root = QJsonDocument::fromJson(json).object();
    const QJsonArray arr = root.value("results").toArray();
    for (const QJsonValue &val : arr) {
        const QJsonObject obj = val.toObject();
        const QString name = obj.value("Name").toString();
        if (name.isEmpty())
            continue;
        QVariantMap item;
        item.insert("source", "aur");
        item.insert("repo", "AUR");
        item.insert("name", name);
        item.insert("title", name);
        item.insert("packageBase", obj.value("PackageBase").toString(name));
        item.insert("version", obj.value("Version").toString());
        item.insert("summary", obj.value("Description").toString());
        item.insert("url", obj.value("URL").toString());
        item.insert("maintainer", obj.value("Maintainer").toString());
        item.insert("votes", obj.value("NumVotes").toInt());
        item.insert("popularity", obj.value("Popularity").toDouble());
        item.insert("outOfDate", obj.value("OutOfDate").toDouble() > 0);
        item.insert("installed", false);
        results.append(item);
    }
    std::sort(results.begin(), results.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap am = a.toMap();
        const QVariantMap bm = b.toMap();
        const int av = am.value("votes").toInt();
        const int bv = bm.value("votes").toInt();
        if (av != bv)
            return av > bv;
        return am.value("popularity").toDouble() > bm.value("popularity").toDouble();
    });
    if (results.size() > 50)
        results.erase(results.begin() + 50, results.end());
    return results;
}

QVariantMap StoreBackend::parseAurRpcInfo(const QByteArray &json) {
    QVariantMap info;
    const QJsonArray arr = QJsonDocument::fromJson(json).object().value("results").toArray();
    if (arr.isEmpty())
        return info;
    const QJsonObject obj = arr.first().toObject();
    const QString name = obj.value("Name").toString();
    if (name.isEmpty())
        return info;
    info.insert("source", "aur");
    info.insert("repo", "AUR");
    info.insert("name", name);
    info.insert("title", name);
    info.insert("packageBase", obj.value("PackageBase").toString(name));
    info.insert("version", obj.value("Version").toString());
    info.insert("summary", obj.value("Description").toString());
    info.insert("url", obj.value("URL").toString());
    info.insert("maintainer", obj.value("Maintainer").toString());
    info.insert("votes", obj.value("NumVotes").toInt());
    info.insert("outOfDate", obj.value("OutOfDate").toDouble() > 0);
    info.insert("license", joinStringArray(obj.value("License").toArray()));
    QString deps = joinStringArray(obj.value("Depends").toArray());
    const QString mdeps = joinStringArray(obj.value("MakeDepends").toArray());
    if (!mdeps.isEmpty())
        deps = deps.isEmpty() ? mdeps : deps + " (make: " + mdeps + ")";
    info.insert("depends", deps);
    return info;
}

QVariantList StoreBackend::parseFlatpakSearch(const QString &output) {
    QVariantList results;
    QString clean = output;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        if (rawLine.startsWith("Name\t"))
            continue;
        const QStringList parts = rawLine.split('\t');
        if (parts.size() < 3)
            continue;
        const QString appId = parts.at(2).trimmed();
        if (appId.isEmpty())
            continue;
        QVariantMap item;
        item.insert("source", "flatpak");
        item.insert("repo", parts.value(4, "flathub").trimmed().isEmpty() ? QString("flathub") : parts.value(4).trimmed());
        item.insert("name", appId);
        item.insert("title", parts.at(0).trimmed().isEmpty() ? appId : parts.at(0).trimmed());
        item.insert("summary", parts.at(1).trimmed());
        item.insert("version", parts.value(3).trimmed());
        item.insert("installed", false);
        results.append(item);
    }
    return results;
}

QVariantList StoreBackend::parseFlatpakInstalled(const QString &output) {
    QVariantList items;
    QString clean = output;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        if (rawLine.startsWith("Name\t"))
            continue;
        const QStringList parts = rawLine.split('\t');
        if (parts.size() < 2)
            continue;
        const QString appId = parts.at(1).trimmed();
        if (appId.isEmpty())
            continue;
        const QString origin = parts.value(3, "flathub").trimmed();
        QVariantMap item;
        item.insert("source", "flatpak");
        item.insert("repo", origin.isEmpty() ? QString("flathub") : origin);
        item.insert("name", appId);
        item.insert("title", parts.at(0).trimmed().isEmpty() ? appId : parts.at(0).trimmed());
        item.insert("version", parts.value(2).trimmed());
        item.insert("size", parts.value(4).trimmed());
        item.insert("summary", appId);
        item.insert("installed", true);
        items.append(item);
    }
    return items;
}

QVariantList StoreBackend::parseFlatpakUpdates(const QString &output) {
    QVariantList updates;
    QString clean = output;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        if (rawLine.startsWith("Name\t"))
            continue;
        const QStringList parts = rawLine.split('\t');
        if (parts.size() < 2)
            continue;
        const QString appId = parts.at(1).trimmed();
        if (appId.isEmpty())
            continue;
        QVariantMap u;
        u.insert("source", "flatpak");
        u.insert("repo", parts.value(3, "flathub").trimmed().isEmpty() ? QString("flathub") : parts.value(3).trimmed());
        u.insert("name", appId);
        u.insert("title", parts.at(0).trimmed().isEmpty() ? appId : parts.at(0).trimmed());
        u.insert("currentVersion", "");
        u.insert("version", parts.value(2).trimmed());
        u.insert("installed", true);
        updates.append(u);
    }
    return updates;
}

QVariantList StoreBackend::parseSnapSearch(const QString &output) {
    QVariantList results;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression snapRe("^([A-Za-z0-9._-]+)\\s+(\\S+)\\s+(\\S+)\\s+(\\S+)\\s+(.*)$");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (line.startsWith("Name ") || line.startsWith("Name\t"))
            continue;
        const QRegularExpressionMatch m = snapRe.match(line);
        if (!m.hasMatch())
            continue;
        QVariantMap item;
        item.insert("source", "snap");
        item.insert("repo", m.captured(3));
        item.insert("name", m.captured(1));
        item.insert("title", m.captured(1));
        item.insert("version", m.captured(2));
        item.insert("summary", m.captured(5).trimmed());
        item.insert("installed", false);
        results.append(item);
    }
    return results;
}

QVariantList StoreBackend::parseSnapInstalled(const QString &output) {
    QVariantList items;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression wsRe("\\s+");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (line.startsWith("Name ") || line.startsWith("Name\t"))
            continue;
        const QStringList parts = line.split(wsRe, Qt::SkipEmptyParts);
        if (parts.size() < 2)
            continue;
        QVariantMap item;
        item.insert("source", "snap");
        item.insert("repo", parts.value(4, "snapcraft"));
        item.insert("name", parts.at(0));
        item.insert("title", parts.at(0));
        item.insert("version", parts.at(1));
        item.insert("summary", parts.value(3, "stable"));
        item.insert("installed", true);
        items.append(item);
    }
    return items;
}

QVariantList StoreBackend::parseSnapUpdates(const QString &output) {
    QVariantList updates;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression wsRe("\\s+");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (line.startsWith("Name ") || line.startsWith("All snaps up to date"))
            continue;
        const QStringList parts = line.split(wsRe, Qt::SkipEmptyParts);
        if (parts.size() < 2)
            continue;
        QVariantMap u;
        u.insert("source", "snap");
        u.insert("repo", parts.value(4, "snapcraft"));
        u.insert("name", parts.at(0));
        u.insert("title", parts.at(0));
        u.insert("currentVersion", "");
        u.insert("version", parts.at(1));
        u.insert("size", parts.value(3));
        u.insert("installed", true);
        updates.append(u);
    }
    return updates;
}

QVariantList StoreBackend::parseMiseSearch(const QString &output) {
    QVariantList results;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression rowRe("^(\\S+)\\s*(.*)$");
    static const QRegularExpression urlRe("(https?://\\S+)\\s*$");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty())
            continue;
        if (line.startsWith(QLatin1String("Tool ")) || line.startsWith(QLatin1String("Tool\t")))
            continue;
        const QRegularExpressionMatch m = rowRe.match(line);
        if (!m.hasMatch())
            continue;
        const QString name = m.captured(1).trimmed();
        if (name.isEmpty() || name == QLatin1String("Tool"))
            continue;
        QString desc = m.captured(2).trimmed();
        QString url;
        const QRegularExpressionMatch um = urlRe.match(desc);
        if (um.hasMatch()) {
            url = um.captured(1).trimmed();
            desc = desc.left(um.capturedStart()).trimmed();
            while (desc.endsWith('.'))
                desc.chop(1);
            desc = desc.trimmed();
        }
        QVariantMap item;
        item.insert("source", "mise");
        item.insert("repo", "mise");
        item.insert("name", name);
        item.insert("title", name);
        item.insert("summary", desc.isEmpty() ? QStringLiteral("mise registry tool") : desc);
        item.insert("url", url);
        item.insert("installed", false);
        results.append(item);
        if (results.size() >= 50)
            break;
    }
    return results;
}

QVariantList StoreBackend::parseMiseInstalled(const QByteArray &json) {
    QVariantList items;
    const QJsonObject root = QJsonDocument::fromJson(json).object();
    for (auto it = root.begin(); it != root.end(); ++it) {
        const QString name = it.key().trimmed();
        const QJsonArray arr = it.value().toArray();
        if (name.isEmpty() || arr.isEmpty())
            continue;
        QStringList activeVersions;
        QStringList otherVersions;
        QString installPath;
        bool hasConfigSource = false;
        for (const QJsonValue &v : arr) {
            const QJsonObject obj = v.toObject();
            if (!obj.value("installed").toBool(true))
                continue;
            const QString ver = obj.value("version").toString().trimmed();
            const bool active = obj.value("active").toBool();
            if (!ver.isEmpty()) {
                if (active)
                    activeVersions.append(ver);
                else
                    otherVersions.append(ver);
            }
            if (installPath.isEmpty())
                installPath = obj.value("install_path").toString().trimmed();
            if (!obj.value("source").toObject().isEmpty()
                || !obj.value("requested_version").toString().isEmpty()) {
                hasConfigSource = true;
            }
        }
        QStringList allVersions = activeVersions + otherVersions;
        if (allVersions.isEmpty())
            continue;
        QVariantMap item;
        item.insert("source", "mise");
        item.insert("repo", "mise");
        item.insert("name", name);
        item.insert("title", name);
        item.insert("version", allVersions.join(", "));
        item.insert("summary", installPath.isEmpty() ? QStringLiteral("mise runtime") : installPath);
        item.insert("hasConfigSource", hasConfigSource);
        item.insert("installed", true);
        items.append(item);
    }
    std::sort(items.begin(), items.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
    });
    return items;
}

QVariantList StoreBackend::parseMiseUpdates(const QByteArray &json) {
    QVariantList updates;
    const QJsonDocument doc = QJsonDocument::fromJson(json);
    auto appendObj = [&updates](const QString &keyName, const QJsonObject &obj) {
        const QString name = obj.value("name").toString(keyName).trimmed();
        const QString current = obj.value("current").toString().trimmed();
        const QString latest = obj.value("latest").toString().trimmed();
        if (name.isEmpty() || latest.isEmpty() || latest == current)
            return;
        QVariantMap u;
        u.insert("source", "mise");
        u.insert("repo", "mise");
        u.insert("name", name);
        u.insert("title", name);
        u.insert("currentVersion", current);
        u.insert("version", latest);
        u.insert("installed", true);
        updates.append(u);
    };

    if (doc.isObject()) {
        const QJsonObject root = doc.object();
        for (auto it = root.begin(); it != root.end(); ++it)
            appendObj(it.key(), it.value().toObject());
    } else if (doc.isArray()) {
        for (const QJsonValue &v : doc.array())
            appendObj(QString(), v.toObject());
    }
    return updates;
}

QVariantMap StoreBackend::parseMiseToolInfo(const QByteArray &json, const QString &fallbackName) {
    QVariantMap info;
    const QJsonObject obj = QJsonDocument::fromJson(json).object();
    if (obj.isEmpty())
        return info;
    const QString backend = obj.value("backend").toString().trimmed();
    const QString desc = obj.value("description").toString().trimmed();
    const QString url = obj.value("url").toString().trimmed();
    QString version = joinStringArray(obj.value("active_versions").toArray());
    if (version.isEmpty())
        version = joinStringArray(obj.value("installed_versions").toArray());
    const QJsonObject cfgSrc = obj.value("config_source").toObject();
    QString sourceDesc;
    if (!cfgSrc.isEmpty()) {
        sourceDesc = cfgSrc.value("path").toString(cfgSrc.value("type").toString()).trimmed();
    } else if (!obj.value("config_source").toString().isEmpty()) {
        sourceDesc = obj.value("config_source").toString().trimmed();
    }

    info.insert("source", "mise");
    info.insert("repo", backend.isEmpty() ? QStringLiteral("mise") : backend);
    info.insert("name", obj.value("name").toString(fallbackName));
    if (!desc.isEmpty())
        info.insert("summary", desc);
    if (!url.isEmpty())
        info.insert("url", url);
    if (!version.isEmpty())
        info.insert("version", version);
    if (!backend.isEmpty())
        info.insert("maintainer", QStringLiteral("mise (%1)").arg(backend));
    info.insert("depends", sourceDesc.isEmpty() ? QStringLiteral("Standalone global install") : sourceDesc);
    return info;
}

QVariantList StoreBackend::buildCuratedCatalog() {
    return {
        makeCuratedApp("firefox", "Firefox", "browsers", "\u{F0239}", "Fast, private, open-source web browser",
                       "arch", "firefox", "extra",
                       {makeAlt("flatpak", "org.mozilla.firefox", "flathub"), makeAlt("snap", "firefox", "mozilla")}, "firefox"),
        makeCuratedApp("brave", "Brave Browser", "browsers", "\u{F059F}", "Privacy-first browser with built-in blocker",
                       "aur", "brave-bin", "AUR",
                       {makeAlt("flatpak", "com.brave.Browser", "flathub"), makeAlt("snap", "brave", "brave")}, "brave-browser"),
        makeCuratedApp("zen-browser", "Zen Browser", "browsers", "\u{F059F}", "Focused, customizable Firefox-based browser",
                       "aur", "zen-browser-bin", "AUR",
                       {makeAlt("flatpak", "app.zen_browser.zen", "flathub")}, "zen-browser"),
        makeCuratedApp("chromium", "Chromium", "browsers", "\u{F02AF}", "Open-source browser project behind Chrome",
                       "arch", "chromium", "extra",
                       {makeAlt("flatpak", "org.chromium.Chromium", "flathub")}, "chromium"),

        makeCuratedApp("vscode", "Visual Studio Code", "dev", "\u{F0A1E}", "Extensible code editor with built-in Git and debugging",
                       "aur", "visual-studio-code-bin", "AUR",
                       {makeAlt("flatpak", "com.visualstudio.code", "flathub"), makeAlt("snap", "code", "vscode")}, "vscode"),
        makeCuratedApp("zed", "Zed Editor", "dev", "\u{F018D}", "High-performance multiplayer code editor written in Rust",
                       "arch", "zed", "extra",
                       {makeAlt("flatpak", "dev.zed.Zed", "flathub")}, "zed"),
        makeCuratedApp("neovim", "Neovim", "dev", "\u{F0A1E}", "Hyperextensible Vim-based terminal editor",
                       "arch", "neovim", "extra",
                       {makeAlt("mise", "neovim", "mise")}, "nvim"),
        makeCuratedApp("docker", "Docker Engine", "dev", "\u{F0868}", "Build, ship, and run containers effortlessly",
                       "arch", "docker", "extra", {}, "docker"),
        makeCuratedApp("lazygit", "Lazygit", "dev", "\u{F02A2}", "Simple terminal UI for everyday Git workflows",
                       "arch", "lazygit", "extra",
                       {makeAlt("mise", "lazygit", "mise")}, "lazygit"),
        makeCuratedApp("github-cli", "GitHub CLI", "dev", "\u{F02A4}", "Official command-line companion for GitHub",
                       "arch", "github-cli", "extra",
                       {makeAlt("mise", "github-cli", "mise")}, "github"),

        makeCuratedApp("ollama", "Ollama", "ai", "\u{F06A9}", "Run open-weight LLMs locally with GPU acceleration",
                       "arch", "ollama", "extra", {}, "ollama"),
        makeCuratedApp("lm-studio", "LM Studio", "ai", "\u{F06A9}", "Discover, download, and chat with local AI models",
                       "aur", "lmstudio", "AUR", {}, "lm-studio"),
        makeCuratedApp("claude-code", "Claude Code", "ai", "\u{F09D1}", "Agentic terminal coding assistant by Anthropic",
                       "aur", "claude-code", "AUR", {}, "claude"),
        makeCuratedApp("opencode", "OpenCode", "ai", "\u{F09D1}", "Open-source AI coding agent for your terminal",
                       "aur", "opencode-bin", "AUR",
                       {makeAlt("mise", "opencode", "mise")}, "opencode"),

        // Runtimes & Dev Tools (Mise)
        makeCuratedApp("node", "Node.js", "runtimes", "\u{F0399}", "JavaScript & TypeScript runtime environment via Mise",
                       "mise", "node", "mise", {}, "nodejs"),
        makeCuratedApp("python", "Python", "runtimes", "\u{F0320}", "Managed Python toolchain installed cleanly via Mise",
                       "mise", "python", "mise", {}, "python"),
        makeCuratedApp("go", "Go", "runtimes", "\u{F07D3}", "Official Go compiler and SDK managed by Mise",
                       "mise", "go", "mise", {}, "go"),
        makeCuratedApp("rust", "Rust", "runtimes", "\u{F1617}", "Rust toolchain, Cargo, and rustup via Mise",
                       "mise", "rust", "mise", {}, "rust"),
        makeCuratedApp("bun", "Bun", "runtimes", "\u{F0399}", "Ultra-fast all-in-one JavaScript runtime and bundler",
                       "mise", "bun", "mise", {}, "bun"),
        makeCuratedApp("deno", "Deno", "runtimes", "\u{F0399}", "Modern secure runtime for JavaScript and TypeScript",
                       "mise", "deno", "mise", {}, "deno"),
        makeCuratedApp("java", "Java (OpenJDK)", "runtimes", "\u{F0B37}", "Java Development Kit managed without global conflicts",
                       "mise", "java", "mise", {}, "java"),
        makeCuratedApp("flutter", "Flutter SDK", "runtimes", "\u{F023F}", "Cross-platform UI framework and Dart SDK",
                       "mise", "flutter", "mise", {}, "flutter"),
        makeCuratedApp("ruby", "Ruby", "runtimes", "\u{F0D2D}", "Ruby interpreter managed cleanly per-user via Mise",
                       "mise", "ruby", "mise", {}, "ruby"),
        makeCuratedApp("zig", "Zig", "runtimes", "\u{F023F}", "General-purpose systems programming language and C toolchain",
                       "mise", "zig", "mise", {}, "zig"),
        makeCuratedApp("uv", "uv (Python)", "runtimes", "\u{F0320}", "Blazing-fast Python package and project manager",
                       "mise", "uv", "mise", {}, "uv"),
        makeCuratedApp("kubectl", "kubectl", "runtimes", "\u{F10FE}", "Kubernetes cluster control command-line client",
                       "mise", "kubectl", "mise", {}, "kubectl"),
        makeCuratedApp("terraform", "Terraform", "runtimes", "\u{F1062}", "Infrastructure as code provisioning CLI",
                       "mise", "terraform", "mise", {}, "terraform"),
        makeCuratedApp("ripgrep", "ripgrep", "runtimes", "\u{F0349}", "Line-oriented recursive code search tool",
                       "mise", "ripgrep", "mise", {}, "ripgrep"),

        makeCuratedApp("blender", "Blender", "creative", "\u{F00AB}", "Complete open-source 3D modeling, animation, and VFX suite",
                       "arch", "blender", "extra",
                       {makeAlt("flatpak", "org.blender.Blender", "flathub"), makeAlt("snap", "blender", "blenderfoundation")}, "blender"),
        makeCuratedApp("gimp", "GIMP", "creative", "\u{F02E9}", "GNU Image Manipulation Program for retouching and design",
                       "arch", "gimp", "extra",
                       {makeAlt("flatpak", "org.gimp.GIMP", "flathub")}, "gimp"),
        makeCuratedApp("inkscape", "Inkscape", "creative", "\u{F02E9}", "Professional vector graphics illustrator and SVG editor",
                       "arch", "inkscape", "extra",
                       {makeAlt("flatpak", "org.inkscape.Inkscape", "flathub")}, "inkscape"),
        makeCuratedApp("kdenlive", "Kdenlive", "creative", "\u{F0567}", "Non-linear multi-track video editor",
                       "arch", "kdenlive", "extra",
                       {makeAlt("flatpak", "org.kde.kdenlive", "flathub")}, "kdenlive"),
        makeCuratedApp("obs-studio", "OBS Studio", "creative", "\u{F0567}", "Live streaming and lossless screen recording",
                       "arch", "obs-studio", "extra",
                       {makeAlt("flatpak", "com.obsproject.Studio", "flathub")}, "com.obsproject.Studio"),

        makeCuratedApp("steam", "Steam", "gaming", "\u{F04D3}", "PC gaming platform with Proton compatibility layer",
                       "arch", "steam", "multilib",
                       {makeAlt("flatpak", "com.valvesoftware.Steam", "flathub")}, "steam"),
        makeCuratedApp("heroic", "Heroic Games Launcher", "gaming", "\u{F02BA}", "Open launcher for Epic, GOG, and Amazon games",
                       "aur", "heroic-games-launcher-bin", "AUR",
                       {makeAlt("flatpak", "com.heroicgameslauncher.hgl", "flathub")}, "heroic"),
        makeCuratedApp("lutris", "Lutris", "gaming", "\u{F02BA}", "Unified open gaming manager for Wine and emulators",
                       "arch", "lutris", "extra",
                       {makeAlt("flatpak", "net.lutris.Lutris", "flathub")}, "lutris"),
        makeCuratedApp("mangohud", "MangoHud", "gaming", "\u{F04C5}", "Vulkan and OpenGL performance overlay",
                       "arch", "mangohud", "extra", {}, "mangohud"),

        makeCuratedApp("spotify", "Spotify", "media", "\u{F04C7}", "Music streaming client and podcast player",
                       "aur", "spotify", "AUR",
                       {makeAlt("flatpak", "com.spotify.Client", "flathub"), makeAlt("snap", "spotify", "spotify")}, "spotify"),
        makeCuratedApp("vlc", "VLC Media Player", "media", "\u{F057C}", "Universal cross-platform media and stream player",
                       "arch", "vlc", "extra",
                       {makeAlt("flatpak", "org.videolan.VLC", "flathub"), makeAlt("snap", "vlc", "videolan")}, "vlc"),
        makeCuratedApp("mpv", "mpv", "media", "\u{F0387}", "Minimalist GPU-accelerated video player",
                       "arch", "mpv", "extra", {}, "mpv"),

        makeCuratedApp("obsidian", "Obsidian", "productivity", "\u{F03EB}", "Local-first Markdown knowledge base and graph",
                       "arch", "obsidian", "extra",
                       {makeAlt("flatpak", "md.obsidian.Obsidian", "flathub"), makeAlt("snap", "obsidian", "obsidianmd")}, "obsidian"),
        makeCuratedApp("libreoffice", "LibreOffice Fresh", "productivity", "\u{F0219}", "Full open-source office productivity suite",
                       "arch", "libreoffice-fresh", "extra",
                       {makeAlt("flatpak", "org.libreoffice.LibreOffice", "flathub")}, "libreoffice-startcenter"),
        makeCuratedApp("discord", "Discord", "productivity", "\u{F066F}", "Voice, video, and community chat platform",
                       "arch", "discord", "extra",
                       {makeAlt("flatpak", "com.discordapp.Discord", "flathub"), makeAlt("snap", "discord", "snapcrafters")}, "discord"),
        makeCuratedApp("bitwarden", "Bitwarden", "productivity", "\u{F0306}", "Open-source end-to-end encrypted password manager",
                       "arch", "bitwarden", "extra",
                       {makeAlt("flatpak", "com.bitwarden.desktop", "flathub")}, "bitwarden"),
        makeCuratedApp("telegram", "Telegram Desktop", "productivity", "\u{F04E0}", "Fast cloud messaging desktop client",
                       "arch", "telegram-desktop", "extra",
                       {makeAlt("flatpak", "org.telegram.desktop", "flathub")}, "telegram")
    };
}

QString StoreBackend::installedLookupKey(const QString &source, const QString &name) {
    return source + ":" + name;
}

QVariantMap StoreBackend::installedEntryFor(const QString &source, const QString &name) const {
    return m_installedMap.value(installedLookupKey(source, name));
}

void StoreBackend::refreshAll() {
    refreshSources();
    refreshInstalled();
    checkUpdates();
}

void StoreBackend::refreshSources() {
    m_pacmanBin = m_deps.findExecutable("pacman");
    m_checkupdatesBin = m_deps.findExecutable("checkupdates");
    m_paccacheBin = m_deps.findExecutable("paccache");
    m_pkexecBin = m_deps.findExecutable("pkexec");
    m_omarchyShellBin = m_deps.findExecutable("omarchy-shell");
    m_flatpakBin = m_deps.findExecutable("flatpak");
    m_snapBin = m_deps.findExecutable("snap");
    m_systemctlBin = m_deps.findExecutable("systemctl");
    m_miseBin = m_deps.findExecutable("mise");

    const QString yay = m_deps.findExecutable("yay");
    const QString paru = m_deps.findExecutable("paru");
    m_aurHelper = !yay.isEmpty() ? yay : paru;

    m_archAvailable = !m_pacmanBin.isEmpty();
    m_aurAvailable = !m_aurHelper.isEmpty();
    m_flatpakAvailable = !m_flatpakBin.isEmpty();
    m_snapAvailable = !m_snapBin.isEmpty();
    m_miseAvailable = !m_miseBin.isEmpty();

    if (!m_flatpakAvailable)
        m_flathubConfigured = false;
    if (!m_snapAvailable)
        m_snapServiceActive = false;
    if (!m_miseAvailable)
        m_miseVersion.clear();

    if (m_iconResolver)
        m_iconResolver->rebuildLocalIndex();

    emit sourcesChanged();

    if (m_miseAvailable) {
        m_deps.runAsync(m_miseBin, {"--version"}, [this](const CommandResult &res) {
            if (res.exitCode != 0)
                return;
            const QString line = res.stdoutText.trimmed().section('\n', 0, 0).section(' ', 0, 0).trimmed();
            if (!line.isEmpty() && line != m_miseVersion) {
                m_miseVersion = line;
                emit sourcesChanged();
            }
        });
    }

    if (m_flatpakAvailable) {
        m_deps.runAsync(m_flatpakBin, {"remotes", "--columns=name"}, [this](const CommandResult &res) {
            const bool hasHub = res.exitCode == 0 && res.stdoutText.contains("flathub", Qt::CaseInsensitive);
            if (hasHub != m_flathubConfigured) {
                m_flathubConfigured = hasHub;
                emit sourcesChanged();
            }
        });
    }

    if (m_snapAvailable && !m_systemctlBin.isEmpty()) {
        m_deps.runAsync(m_systemctlBin, {"is-active", "snapd.socket"}, [this](const CommandResult &res) {
            const bool active = res.exitCode == 0 && res.stdoutText.trimmed() == "active";
            if (active != m_snapServiceActive) {
                m_snapServiceActive = active;
                emit sourcesChanged();
            }
        });
    }
}

void StoreBackend::refreshInstalled() {
    const int token = ++m_installedToken;
    m_installedAccumulator.clear();
    m_orphanPackages.clear();
    m_installedPending = 0;

    if (m_archAvailable)
        ++m_installedPending;
    if (m_flatpakAvailable)
        ++m_installedPending;
    if (m_snapAvailable)
        ++m_installedPending;
    if (m_miseAvailable)
        ++m_installedPending;

    m_loadingInstalled = m_installedPending > 0;
    emit installedChanged();

    if (m_installedPending == 0) {
        m_installedPackages.clear();
        m_installedMap.clear();
        refreshCuratedState();
        applySelectedInstalledState();
        return;
    }

    auto finishOne = [this, token](const QVariantList &batch) {
        if (token != m_installedToken)
            return;
        for (const QVariant &v : batch)
            m_installedAccumulator.append(v);
        if (--m_installedPending > 0)
            return;

        m_installedMap.clear();
        for (const QVariant &v : std::as_const(m_installedAccumulator)) {
            const QVariantMap item = v.toMap();
            m_installedMap.insert(installedLookupKey(item.value("source").toString(), item.value("name").toString()), item);
        }
        std::sort(m_installedAccumulator.begin(), m_installedAccumulator.end(), [](const QVariant &a, const QVariant &b) {
            return a.toMap().value("title").toString().compare(b.toMap().value("title").toString(), Qt::CaseInsensitive) < 0;
        });
        m_installedPackages = m_installedAccumulator;
        m_loadingInstalled = false;
        emit installedChanged();
        refreshCuratedState();
        if (!m_searchResults.isEmpty()) {
            annotateListWithInstalled(m_searchResults);
            emit searchChanged();
        }
        applySelectedInstalledState();
    };

    if (m_archAvailable) {
        m_deps.runAsync(m_pacmanBin, {"-Qm"}, [this, token, finishOne](const CommandResult &qmRes) {
            if (token != m_installedToken)
                return;
            QSet<QString> foreign;
            if (qmRes.exitCode == 0) {
                for (const QString &line : qmRes.stdoutText.split('\n', Qt::SkipEmptyParts)) {
                    const QString pkg = line.section(' ', 0, 0).trimmed();
                    if (!pkg.isEmpty())
                        foreign.insert(pkg);
                }
            }
            m_deps.runAsync(m_pacmanBin, {"-Qi"}, [this, token, foreign, finishOne](const CommandResult &qiRes) {
                if (token != m_installedToken)
                    return;
                const QVariantList parsed = qiRes.exitCode == 0 ? parsePacmanInstalled(qiRes.stdoutText, foreign) : QVariantList();
                finishOne(parsed);
            });
        });

        m_deps.runAsync(m_pacmanBin, {"-Qdtq"}, [this, token](const CommandResult &dtqRes) {
            if (token != m_installedToken)
                return;
            QStringList orphans;
            if (dtqRes.exitCode == 0) {
                for (const QString &line : dtqRes.stdoutText.split('\n', Qt::SkipEmptyParts)) {
                    const QString pkg = line.trimmed();
                    if (!pkg.isEmpty())
                        orphans.append(pkg);
                }
            }
            m_orphanPackages = orphans;
            emit installedChanged();
        });
    }

    if (m_flatpakAvailable) {
        m_deps.runAsync(m_flatpakBin, {"list", "--app", "--columns=name,application,version,origin,size"},
                        [finishOne](const CommandResult &res) {
                            finishOne(res.exitCode == 0 ? parseFlatpakInstalled(res.stdoutText) : QVariantList());
                        });
    }

    if (m_snapAvailable) {
        m_deps.runAsync(m_snapBin, {"list"}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseSnapInstalled(res.stdoutText) : QVariantList());
        });
    }

    if (m_miseAvailable) {
        m_deps.runAsync(m_miseBin, {"ls", "--installed", "--json"}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseMiseInstalled(res.stdoutText.toUtf8()) : QVariantList());
        });
    }
}

void StoreBackend::checkUpdates() {
    const int token = ++m_updatesToken;
    m_updatesAccumulator.clear();
    m_updatesPending = 0;

    if (m_archAvailable)
        ++m_updatesPending;
    if (m_aurAvailable)
        ++m_updatesPending;
    if (m_flatpakAvailable)
        ++m_updatesPending;
    if (m_snapAvailable)
        ++m_updatesPending;
    if (m_miseAvailable)
        ++m_updatesPending;

    m_checkingUpdates = m_updatesPending > 0;
    emit updatesChanged();

    auto writeUpdatesCache = [this]() {
        if (m_deps.stateDir.isEmpty())
            return;
        QDir().mkpath(m_deps.stateDir);
        QJsonObject obj;
        obj.insert(QStringLiteral("updatesCount"), m_updates.size());
        obj.insert(QStringLiteral("checkedAt"), QDateTime::currentMSecsSinceEpoch());
        QSaveFile file(m_deps.stateDir + QStringLiteral("/opro-store-status.json"));
        file.setDirectWriteFallback(false);
        if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            const QByteArray data = QJsonDocument(obj).toJson(QJsonDocument::Compact);
            if (file.write(data) == data.size())
                file.commit();
        }
    };

    if (m_updatesPending == 0) {
        m_updates.clear();
        writeUpdatesCache();
        return;
    }

    auto finishOne = [this, token, writeUpdatesCache](const QVariantList &batch) {
        if (token != m_updatesToken)
            return;
        for (const QVariant &v : batch)
            m_updatesAccumulator.append(v);
        if (--m_updatesPending > 0)
            return;

        QSet<QString> seen;
        QVariantList deduped;
        for (const QVariant &v : std::as_const(m_updatesAccumulator)) {
            const QVariantMap u = v.toMap();
            const QString key = installedLookupKey(u.value("source").toString(), u.value("name").toString());
            if (!seen.contains(key)) {
                seen.insert(key);
                deduped.append(u);
            }
        }
        m_updates = deduped;
        m_checkingUpdates = false;
        writeUpdatesCache();
        emit updatesChanged();
    };

    if (m_archAvailable) {
        const QString prog = !m_checkupdatesBin.isEmpty() ? m_checkupdatesBin : m_pacmanBin;
        const QStringList args = !m_checkupdatesBin.isEmpty() ? QStringList{} : QStringList{"-Qu"};
        m_deps.runAsync(prog, args, [finishOne](const CommandResult &res) {
            const bool ok = res.exitCode == 0 || res.exitCode == 2;
            finishOne(ok ? parsePacmanUpdates(res.stdoutText, "arch") : QVariantList());
        });
    }

    if (m_aurAvailable) {
        m_deps.runAsync(m_aurHelper, {"-Qua"}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parsePacmanUpdates(res.stdoutText, "aur") : QVariantList());
        });
    }

    if (m_flatpakAvailable) {
        m_deps.runAsync(m_flatpakBin, {"remote-ls", "--updates", "--app", "--columns=name,application,version,origin"},
                        [finishOne](const CommandResult &res) {
                            finishOne(res.exitCode == 0 ? parseFlatpakUpdates(res.stdoutText) : QVariantList());
                        });
    }

    if (m_snapAvailable) {
        m_deps.runAsync(m_snapBin, {"refresh", "--list"}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseSnapUpdates(res.stdoutText) : QVariantList());
        });
    }

    if (m_miseAvailable) {
        m_deps.runAsync(m_miseBin, {"outdated", "--json"}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseMiseUpdates(res.stdoutText.toUtf8()) : QVariantList());
        });
    }
}

void StoreBackend::clearSearch() {
    ++m_searchToken;
    m_searchPending = 0;
    m_searching = false;
    m_searchQuery.clear();
    m_lastSearchFilter.clear();
    m_searchResults.clear();
    emit searchChanged();
}

void StoreBackend::search(const QString &query, const QString &sourceFilter) {
    const QString cleanFilter = sourceFilter.trimmed();
    if (!cleanFilter.isEmpty() && m_sourceFilter != cleanFilter) {
        m_sourceFilter = cleanFilter;
        emit sourceFilterChanged();
    }
    const QString clean = query.trimmed();
    m_searchQuery = clean;

    const int token = ++m_searchToken;
    m_searchAccumulator.clear();

    if (clean.isEmpty()) {
        m_searchPending = 0;
        m_searching = false;
        m_lastSearchFilter.clear();
        m_searchResults.clear();
        emit searchChanged();
        return;
    }

    const QString filter = m_sourceFilter.isEmpty() ? QString("all") : m_sourceFilter;
    m_lastSearchFilter = filter;
    const bool wantArch = m_archAvailable && (filter == "all" || filter == "arch");
    const bool wantAur = m_aurAvailable && !m_offlineMode && (filter == "all" || filter == "aur");
    const bool wantFlatpak = m_flatpakAvailable && (filter == "all" || filter == "flatpak");
    const bool wantSnap = m_snapAvailable && (filter == "all" || filter == "snap");
    const bool wantMise = m_miseAvailable && (filter == "all" || filter == "mise");

    m_searchPending = (wantArch ? 1 : 0) + (wantAur ? 1 : 0) + (wantFlatpak ? 1 : 0) + (wantSnap ? 1 : 0) + (wantMise ? 1 : 0);
    m_searching = m_searchPending > 0;
    m_searchResults.clear();
    emit searchChanged();

    if (m_searchPending == 0)
        return;

    const QString queryLower = clean.toLower();
    auto finishOne = [this, token, queryLower](const QVariantList &batch) {
        if (token != m_searchToken)
            return;
        for (const QVariant &v : batch)
            m_searchAccumulator.append(v);
        if (--m_searchPending > 0)
            return;

        annotateListWithInstalled(m_searchAccumulator);
        std::sort(m_searchAccumulator.begin(), m_searchAccumulator.end(),
                  [&queryLower](const QVariant &a, const QVariant &b) {
                      const QVariantMap am = a.toMap();
                      const QVariantMap bm = b.toMap();
                      const int aq = matchQuality(queryLower, am);
                      const int bq = matchQuality(queryLower, bm);
                      if (aq != bq)
                          return aq < bq;
                      const int ar = sourceRank(am.value("source").toString());
                      const int br = sourceRank(bm.value("source").toString());
                      if (ar != br)
                          return ar < br;
                      const int av = am.value("votes").toInt();
                      const int bv = bm.value("votes").toInt();
                      if (av != bv)
                          return av > bv;
                      return am.value("title").toString().compare(bm.value("title").toString(), Qt::CaseInsensitive) < 0;
                  });
        if (m_searchAccumulator.size() > 120)
            m_searchAccumulator.erase(m_searchAccumulator.begin() + 120, m_searchAccumulator.end());
        m_searchResults = m_searchAccumulator;
        m_searching = false;
        emit searchChanged();
    };

    if (wantArch) {
        m_deps.runAsync(m_pacmanBin, {"-Ss", clean}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parsePacmanSearch(res.stdoutText) : QVariantList());
        });
    }

    if (wantAur) {
        const QString url = "https://aur.archlinux.org/rpc/v5/search/" + QString::fromUtf8(QUrl::toPercentEncoding(clean));
        m_deps.httpGet(url, [finishOne](const HttpResponse &res) {
            finishOne(res.errorText.isEmpty() && res.statusCode == 200 ? parseAurRpcSearch(res.body) : QVariantList());
        });
    }

    if (wantFlatpak) {
        m_deps.runAsync(m_flatpakBin, {"search", "--columns=name,description,application,version,remotes", clean},
                        [finishOne](const CommandResult &res) {
                            finishOne(res.exitCode == 0 ? parseFlatpakSearch(res.stdoutText) : QVariantList());
                        });
    }

    if (wantSnap) {
        m_deps.runAsync(m_snapBin, {"find", clean}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseSnapSearch(res.stdoutText) : QVariantList());
        });
    }

    if (wantMise) {
        m_deps.runAsync(m_miseBin, {"search", "--no-header", clean}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseMiseSearch(res.stdoutText) : QVariantList());
        });
    }
}

void StoreBackend::loadPackageDetails(const QVariantMap &pkgMap) {
    QVariantMap base = pkgMap;
    QString source = base.value("source").toString();
    QString name = base.value("name").toString();
    if (source.isEmpty() || name.isEmpty())
        return;

    const QVariantMap localMatch = installedEntryFor(source, name);
    if (!localMatch.isEmpty()) {
        for (auto it = localMatch.begin(); it != localMatch.end(); ++it)
            if (!it.value().toString().isEmpty() || it.key() == "installed")
                if (!base.contains(it.key()) || base.value(it.key()).toString().isEmpty() || it.key() == "installed")
                    base.insert(it.key(), it.value());
    }

    const int token = ++m_detailsToken;
    m_selectedPackage = base;
    m_loadingDetails = true;
    emit detailsChanged();

    auto mergeDetails = [this, token](const QVariantMap &extra) {
        if (token != m_detailsToken)
            return;
        for (auto it = extra.begin(); it != extra.end(); ++it) {
            if (!it.value().toString().isEmpty() || it.key() == "votes" || it.key() == "outOfDate")
                m_selectedPackage.insert(it.key(), it.value());
        }
        applySelectedInstalledState();
        m_loadingDetails = false;
        emit detailsChanged();
    };

    if (source == "arch" && m_archAvailable) {
        const QVariantMap inst = installedEntryFor("arch", name);
        const bool isInst = !inst.isEmpty();
        m_deps.runAsync(m_pacmanBin, {isInst ? "-Qi" : "-Si", name}, [mergeDetails, isInst](const CommandResult &res) {
            mergeDetails(res.exitCode == 0 ? parsePacmanInfo(res.stdoutText, "arch", isInst) : QVariantMap());
        });
        return;
    }

    if (source == "aur") {
        if (m_offlineMode) {
            m_loadingDetails = false;
            emit detailsChanged();
            return;
        }
        const QString url = "https://aur.archlinux.org/rpc/v5/info?arg[]=" + QString::fromUtf8(QUrl::toPercentEncoding(name));
        m_deps.httpGet(url, [mergeDetails](const HttpResponse &res) {
            mergeDetails(res.errorText.isEmpty() && res.statusCode == 200 ? parseAurRpcInfo(res.body) : QVariantMap());
        });
        return;
    }

    if (source == "flatpak" && m_flatpakAvailable) {
        const QString repo = base.value("repo").toString().isEmpty() ? QString("flathub") : base.value("repo").toString();
        const bool isInst = !installedEntryFor("flatpak", name).isEmpty();
        const QStringList args = isInst ? QStringList{"info", name} : QStringList{"remote-info", repo, name};
        m_deps.runAsync(m_flatpakBin, args, [mergeDetails](const CommandResult &res) {
            QVariantMap extra;
            if (res.exitCode == 0) {
                QString clean = res.stdoutText;
                clean.replace("\r\n", "\n");
                for (const QString &line : clean.split('\n', Qt::SkipEmptyParts)) {
                    const int colon = line.indexOf(':');
                    if (colon <= 0)
                        continue;
                    const QString k = line.left(colon).trimmed().toLower();
                    const QString v = line.mid(colon + 1).trimmed();
                    if (k == "version")
                        extra.insert("version", v);
                    else if (k == "license")
                        extra.insert("license", v);
                    else if (k == "installed" || k == "download")
                        extra.insert("size", v);
                    else if (k == "origin")
                        extra.insert("repo", v);
                }
            }
            mergeDetails(extra);
        });
        return;
    }

    if (source == "snap" && m_snapAvailable) {
        m_deps.runAsync(m_snapBin, {"info", name}, [mergeDetails](const CommandResult &res) {
            QVariantMap extra;
            if (res.exitCode == 0) {
                QString clean = res.stdoutText;
                clean.replace("\r\n", "\n");
                for (const QString &line : clean.split('\n', Qt::SkipEmptyParts)) {
                    const int colon = line.indexOf(':');
                    if (colon <= 0)
                        continue;
                    const QString k = line.left(colon).trimmed().toLower();
                    const QString v = line.mid(colon + 1).trimmed();
                    if (k == "summary" && !v.isEmpty())
                        extra.insert("summary", v);
                    else if (k == "publisher" && !v.isEmpty())
                        extra.insert("maintainer", v);
                    else if (k == "license" && !v.isEmpty())
                        extra.insert("license", v);
                    else if (k == "contact" && v.startsWith("http"))
                        extra.insert("url", v);
                }
            }
            mergeDetails(extra);
        });
        return;
    }

    if (source == "mise" && m_miseAvailable) {
        m_deps.runAsync(m_miseBin, {"tool", name, "--json"}, [mergeDetails, name](const CommandResult &res) {
            mergeDetails(res.exitCode == 0 ? parseMiseToolInfo(res.stdoutText.toUtf8(), name) : QVariantMap());
        });
        return;
    }

    m_loadingDetails = false;
    emit detailsChanged();
}

void StoreBackend::switchSelectedSource(const QString &source, const QString &name) {
    if (m_selectedPackage.isEmpty() || !isValidPackageName(name))
        return;
    QVariantMap next = m_selectedPackage;
    next.insert("source", source);
    next.insert("name", name);
    next.insert("repo", source == "aur"
                            ? "AUR"
                            : (source == "flatpak"
                                   ? "flathub"
                                   : (source == "snap" ? "snapcraft" : (source == "mise" ? "mise" : "Arch"))));
    next.remove("version");
    next.remove("license");
    next.remove("size");
    next.remove("depends");
    next.remove("maintainer");
    loadPackageDetails(next);
}

void StoreBackend::fetchPkgbuild(const QString &pkgNameOrBase) {
    const QString target = pkgNameOrBase.trimmed();
    if (!isValidPackageName(target)) {
        m_pkgbuildPackage = target;
        m_pkgbuildContent.clear();
        m_pkgbuildError = "invalidPkg";
        m_pkgbuildLoading = false;
        emit pkgbuildChanged();
        return;
    }

    m_pkgbuildPackage = target;
    m_pkgbuildContent.clear();
    m_pkgbuildError.clear();

    if (m_offlineMode) {
        m_pkgbuildLoading = false;
        m_pkgbuildError = "offlinePkgbuild";
        emit pkgbuildChanged();
        return;
    }

    m_pkgbuildLoading = true;
    emit pkgbuildChanged();

    const QString url = "https://aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h="
                        + QString::fromUtf8(QUrl::toPercentEncoding(target));
    m_deps.httpGet(url, [this, target](const HttpResponse &res) {
        if (m_pkgbuildPackage != target)
            return;
        m_pkgbuildLoading = false;
        if (res.errorText.isEmpty() && res.statusCode == 200 && !res.body.isEmpty()) {
            m_pkgbuildContent = QString::fromUtf8(res.body);
            m_pkgbuildError.clear();
        } else {
            m_pkgbuildContent.clear();
            m_pkgbuildError = "pkgbuildFetchFailed";
        }
        emit pkgbuildChanged();
    });
}

void StoreBackend::installPackage(const QString &source, const QString &name) {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (!isValidPackageName(name)) {
        setStatus("error", "invalidPkg", name);
        return;
    }

    QList<CommandStep> steps;
    if (source == "arch") {
        if (!m_archAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "pacman/pkexec");
            return;
        }
        steps.append({m_pkexecBin,
                      {m_pacmanBin, "-S", "--noconfirm", "--needed", "--", name},
                      "Opro Store: Install " + name});
    } else if (source == "aur") {
        if (!m_aurAvailable) {
            setStatus("error", "backendMissing", "yay/paru");
            return;
        }
        const bool isParu = m_aurHelper.endsWith("/paru") || m_aurHelper == "paru";
        QStringList args;
        if (isParu)
            args = {"-S", "--noconfirm", "--needed", "--skipreview", "--sudo", "pkexec", "--", name};
        else
            args = {"-S", "--noconfirm", "--needed", "--answerdiff", "None", "--answerclean", "None", "--answeredit",
                    "None", "--sudo", "pkexec", "--sudoflags", "", "--", name};
        steps.append({m_aurHelper, args, {}});
    } else if (source == "flatpak") {
        if (!m_flatpakAvailable) {
            setStatus("error", "backendMissing", "flatpak");
            return;
        }
        steps.append({m_flatpakBin, {"install", "-y", "--noninteractive", "flathub", name}, {}});
    } else if (source == "snap") {
        if (!m_snapAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "snap/pkexec");
            return;
        }
        steps.append({m_pkexecBin, {m_snapBin, "install", name}, "Opro Store: Install snap " + name});
    } else if (source == "mise") {
        if (!m_miseAvailable) {
            setStatus("error", "backendMissing", "mise");
            return;
        }
        const QString targetSpec = name.contains('@') ? name : (name + QStringLiteral("@latest"));
        steps.append({m_miseBin, {"use", "--global", "-y", targetSpec}, {}});
    } else {
        setStatus("error", "backendMissing", source);
        return;
    }

    startStepQueue("install", name, steps, "installOk", name);
}

void StoreBackend::removePackage(const QString &source, const QString &name) {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (!isValidPackageName(name)) {
        setStatus("error", "invalidPkg", name);
        return;
    }

    QList<CommandStep> steps;
    if (source == "arch" || source == "aur") {
        if (!m_archAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "pacman/pkexec");
            return;
        }
        steps.append({m_pkexecBin, {m_pacmanBin, "-Rns", "--noconfirm", "--", name}, "Opro Store: Remove " + name});
    } else if (source == "flatpak") {
        if (!m_flatpakAvailable) {
            setStatus("error", "backendMissing", "flatpak");
            return;
        }
        steps.append({m_flatpakBin, {"uninstall", "-y", "--noninteractive", name}, {}});
    } else if (source == "snap") {
        if (!m_snapAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "snap/pkexec");
            return;
        }
        steps.append({m_pkexecBin, {m_snapBin, "remove", name}, "Opro Store: Remove snap " + name});
    } else if (source == "mise") {
        if (!m_miseAvailable) {
            setStatus("error", "backendMissing", "mise");
            return;
        }
        const bool hasCfg = installedEntryFor("mise", name).value("hasConfigSource").toBool();
        if (hasCfg)
            steps.append({m_miseBin, {"unuse", "--global", name}, {}});
        else
            steps.append({m_miseBin, {"uninstall", "--all", "-y", name}, {}});
    } else {
        setStatus("error", "backendMissing", source);
        return;
    }

    startStepQueue("remove", name, steps, "removeOk", name);
}

void StoreBackend::updatePackage(const QString &source, const QString &name) {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (!isValidPackageName(name)) {
        setStatus("error", "invalidPkg", name);
        return;
    }

    QList<CommandStep> steps;
    if (source == "arch") {
        if (!m_archAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "pacman/pkexec");
            return;
        }
        steps.append({m_pkexecBin, {m_pacmanBin, "-S", "--noconfirm", "--", name}, "Opro Store: Update " + name});
    } else if (source == "aur") {
        if (!m_aurAvailable) {
            setStatus("error", "backendMissing", "yay/paru");
            return;
        }
        const bool isParu = m_aurHelper.endsWith("/paru") || m_aurHelper == "paru";
        QStringList args = isParu
                               ? QStringList{"-S", "--noconfirm", "--skipreview", "--sudo", "pkexec", "--", name}
                               : QStringList{"-S", "--noconfirm", "--answerdiff", "None", "--answerclean", "None",
                                             "--answeredit", "None", "--sudo", "pkexec", "--sudoflags", "", "--", name};
        steps.append({m_aurHelper, args, {}});
    } else if (source == "flatpak") {
        if (!m_flatpakAvailable) {
            setStatus("error", "backendMissing", "flatpak");
            return;
        }
        steps.append({m_flatpakBin, {"update", "-y", "--noninteractive", name}, {}});
    } else if (source == "snap") {
        if (!m_snapAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "snap/pkexec");
            return;
        }
        steps.append({m_pkexecBin, {m_snapBin, "refresh", name}, "Opro Store: Update snap " + name});
    } else if (source == "mise") {
        if (!m_miseAvailable) {
            setStatus("error", "backendMissing", "mise");
            return;
        }
        steps.append({m_miseBin, {"upgrade", "--yes", "--bump", name}, {}});
    } else {
        setStatus("error", "backendMissing", source);
        return;
    }

    startStepQueue("update", name, steps, "updateOk", name);
}

void StoreBackend::updateAll() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }

    QList<CommandStep> steps;
    if (m_aurAvailable) {
        const bool isParu = m_aurHelper.endsWith("/paru") || m_aurHelper == "paru";
        const QStringList args = isParu
                                     ? QStringList{"-Syu", "--noconfirm", "--skipreview", "--sudo", "pkexec"}
                                     : QStringList{"-Syu", "--noconfirm", "--answerdiff", "None", "--answerclean",
                                                   "None", "--answeredit", "None", "--sudo", "pkexec", "--sudoflags", ""};
        steps.append({m_aurHelper, args, {}});
    } else if (m_archAvailable && !m_pkexecBin.isEmpty()) {
        steps.append({m_pkexecBin, {m_pacmanBin, "-Syu", "--noconfirm"}, "Opro Store: Update system packages"});
    }

    if (m_flatpakAvailable)
        steps.append({m_flatpakBin, {"update", "-y", "--noninteractive"}, {}});

    if (m_snapAvailable && !m_pkexecBin.isEmpty())
        steps.append({m_pkexecBin, {m_snapBin, "refresh"}, "Opro Store: Refresh snaps"});

    if (m_miseAvailable)
        steps.append({m_miseBin, {"upgrade", "--yes"}, {}});

    if (steps.isEmpty()) {
        setStatus("error", "backendMissing", "pacman/flatpak/snap/mise");
        return;
    }

    startStepQueue("updateAll", "", steps, "updateAllOk", {});
}

void StoreBackend::enableFlatpak() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (m_pkexecBin.isEmpty() || !m_archAvailable) {
        setStatus("error", "backendMissing", "pacman/pkexec");
        return;
    }

    QList<CommandStep> steps;
    if (!m_flatpakAvailable) {
        const QString script = "pacman -S --noconfirm --needed flatpak && flatpak remote-add --if-not-exists flathub "
                               "https://dl.flathub.org/repo/flathub.flatpakrepo";
        steps.append({m_pkexecBin, {"sh", "-c", script}, "Opro Store: Enable Flatpak & Flathub"});
    } else {
        steps.append({m_pkexecBin,
                      {m_flatpakBin, "remote-add", "--if-not-exists", "flathub",
                       "https://dl.flathub.org/repo/flathub.flatpakrepo"},
                      "Opro Store: Add Flathub repository"});
    }
    startStepQueue("enableFlatpak", "Flatpak", steps, "enableFlatpakOk", {});
}

void StoreBackend::enableSnap() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (!m_snapAvailable && !m_aurAvailable) {
        setStatus("error", "aurRequiredForSnap");
        return;
    }
    if (m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pkexec");
        return;
    }

    const bool isParu = m_aurHelper.endsWith("/paru") || m_aurHelper == "paru";
    const QStringList aurArgs = isParu
                                    ? QStringList{"-S", "--noconfirm", "--needed", "--skipreview", "--sudo", "pkexec", "--",
                                                  "snapd"}
                                    : QStringList{"-S", "--noconfirm", "--needed", "--answerdiff", "None", "--answerclean",
                                                  "None", "--answeredit", "None", "--sudo", "pkexec", "--sudoflags", "",
                                                  "--", "snapd"};

    QList<CommandStep> steps;
    if (!m_snapAvailable)
        steps.append({m_aurHelper, aurArgs, {}});
    steps.append({m_pkexecBin,
                  {"sh", "-c",
                   "systemctl enable --now snapd.socket && (systemctl enable --now snapd.apparmor.service 2>/dev/null || true) && ln -sfn /var/lib/snapd/snap /snap"},
                  "Opro Store: Enable snapd socket"});

    startStepQueue("enableSnap", "Snap", steps, "enableSnapOk", {});
}

void StoreBackend::enableMise() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (!m_archAvailable || m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pacman/pkexec");
        return;
    }
    QList<CommandStep> steps{{m_pkexecBin,
                              {m_pacmanBin, "-S", "--noconfirm", "--needed", "mise"},
                              "Opro Store: Install Mise runtime manager"}};
    startStepQueue("enableMise", "Mise", steps, "enableMiseOk", {});
}

QString StoreBackend::iconUrlFor(const QString &source, const QString &name, const QString &iconHint,
                                 const QString &explicitUrl) {
    if (m_iconResolver) {
        const QString local = m_iconResolver->resolveLocalIcon(source, name, iconHint);
        if (local.isEmpty() && !m_offlineMode && m_deps.httpGet) {
            const QString cacheKey = AppIconResolver::safeCacheKey(source, name, iconHint);
            if (!m_iconAttemptedKeys.contains(cacheKey) && !m_iconInFlightKeys.contains(cacheKey)) {
                const QString remoteUrl = AppIconResolver::remoteIconUrlFor(source, name, iconHint, explicitUrl);
                if (!remoteUrl.isEmpty()) {
                    m_iconAttemptedKeys.insert(cacheKey);
                    m_iconQueue.append({cacheKey, remoteUrl});
                    pumpIconFetchQueue();
                }
            }
        }
    }

    return QStringLiteral("image://appicon/")
           + QString::fromUtf8(QUrl::toPercentEncoding(source))
           + QStringLiteral("/")
           + QString::fromUtf8(QUrl::toPercentEncoding(name))
           + QStringLiteral("?icon=")
           + QString::fromUtf8(QUrl::toPercentEncoding(iconHint))
           + QStringLiteral("&v=")
           + QString::number(m_iconRevision);
}

void StoreBackend::pumpIconFetchQueue() {
    if (!m_deps.httpGet || !m_iconResolver)
        return;
    while (m_iconInFlightKeys.size() < 4 && !m_iconQueue.isEmpty()) {
        const IconFetchJob job = m_iconQueue.takeFirst();
        if (m_iconInFlightKeys.contains(job.cacheKey))
            continue;
        m_iconInFlightKeys.insert(job.cacheKey);
        m_deps.httpGet(job.url, [this, job](const HttpResponse &res) {
            m_iconInFlightKeys.remove(job.cacheKey);
            if (res.errorText.isEmpty() && res.statusCode == 200 && !res.body.isEmpty()) {
                if (m_iconResolver && m_iconResolver->saveCachedIcon(job.cacheKey, res.body, job.url))
                    m_iconEmitDebounce.start();
            }
            pumpIconFetchQueue();
        });
    }
}

void StoreBackend::cleanOrphans() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (m_orphanPackages.isEmpty()) {
        setStatus("info", "noOrphans");
        return;
    }
    if (!m_archAvailable || m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pacman/pkexec");
        return;
    }

    QStringList args{m_pacmanBin, "-Rns", "--noconfirm", "--"};
    for (const QString &pkg : std::as_const(m_orphanPackages)) {
        if (!isValidPackageName(pkg)) {
            setStatus("error", "invalidPkg", pkg);
            return;
        }
        args.append(pkg);
    }

    QList<CommandStep> steps{{m_pkexecBin, args, "Opro Store: Remove orphan packages"}};
    startStepQueue("cleanOrphans", QString::number(m_orphanPackages.size()), steps, "cleanOrphansOk",
                   QString::number(m_orphanPackages.size()));
}

void StoreBackend::cleanCache() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (!m_archAvailable || m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pacman/pkexec");
        return;
    }

    QList<CommandStep> steps;
    if (!m_paccacheBin.isEmpty())
        steps.append({m_pkexecBin, {m_paccacheBin, "-rk2"}, "Opro Store: Clean package cache"});
    else
        steps.append({m_pkexecBin, {m_pacmanBin, "-Sc", "--noconfirm"}, "Opro Store: Clean package cache"});

    startStepQueue("cleanCache", {}, steps, "cleanCacheOk", {});
}

void StoreBackend::cancelOperation() {
    if (!m_operationRunning)
        return;
    m_operationCancelled = true;
    m_pendingSteps.clear();
    if (m_deps.cancelStreaming)
        m_deps.cancelStreaming();
    appendLogLine("[cancelled]");
}

void StoreBackend::clearLog() {
    m_operationLog.clear();
    emit operationChanged();
}

void StoreBackend::dismissStatus() {
    if (m_statusKind.isEmpty() && m_statusCode.isEmpty() && m_statusArg.isEmpty())
        return;
    m_statusKind.clear();
    m_statusCode.clear();
    m_statusArg.clear();
    emit statusChanged();
}

void StoreBackend::startStepQueue(const QString &opKey, const QString &target, const QList<CommandStep> &steps,
                                  const QString &successCode, const QString &successArg) {
    m_pendingSteps = steps;
    m_pendingSuccessCode = successCode;
    m_pendingSuccessArg = successArg;
    m_operationRunning = true;
    m_operationCancelled = false;
    m_operationKey = opKey;
    m_operationTarget = target;
    m_operationExitCode = 0;
    m_operationLog.clear();
    m_logDrawerOpen = true;
    if (m_deps.keepAliveDuringOps)
        m_opLocker = std::make_unique<QEventLoopLocker>();
    emit operationChanged();
    runNextStep();
}

void StoreBackend::runNextStep() {
    if (m_operationCancelled || m_pendingSteps.isEmpty()) {
        const bool cancelled = m_operationCancelled;
        m_operationRunning = false;
        m_pendingSteps.clear();
        m_opLocker.reset();
        emit operationChanged();
        if (cancelled)
            setStatus("info", "opCancelled");
        else
            setStatus("ok", m_pendingSuccessCode, m_pendingSuccessArg);
        refreshAll();
        return;
    }

    const CommandStep step = m_pendingSteps.takeFirst();
    appendLogLine("$ " + step.program + " " + step.args.join(' '));
    if (!step.polkitReason.isEmpty() && step.program == m_pkexecBin && m_deps.notifyPolkit)
        m_deps.notifyPolkit(step.args, step.polkitReason);

    m_deps.runStreaming(
        step.program, step.args, [this](const QString &line) { appendLogLine(line); },
        [this](int code, const QString &err) {
            if (!err.isEmpty())
                appendLogLine(err);
            m_operationExitCode = code;
            if (code == 0 && !m_operationCancelled) {
                runNextStep();
                return;
            }
            m_operationRunning = false;
            m_pendingSteps.clear();
            m_opLocker.reset();
            emit operationChanged();
            if (m_operationCancelled)
                setStatus("info", "opCancelled");
            else
                setStatus("error", "opFailed", QString::number(code));
            refreshAll();
        });
}

void StoreBackend::appendLogLine(const QString &line) {
    if (!m_operationLog.isEmpty())
        m_operationLog += '\n';
    m_operationLog += line;
    if (m_operationLog.size() > 160000)
        m_operationLog = m_operationLog.right(120000);
    emit operationChanged();
}

void StoreBackend::setStatus(const QString &kind, const QString &code, const QString &arg) {
    m_statusKind = kind;
    m_statusCode = code;
    m_statusArg = arg;
    emit statusChanged();
}

void StoreBackend::annotateListWithInstalled(QVariantList &list) const {
    for (QVariant &entryVar : list) {
        QVariantMap item = entryVar.toMap();
        const QString source = item.value("source").toString();
        const QString name = item.value("name").toString();
        item.insert("installed", !installedEntryFor(source, name).isEmpty());
        entryVar = item;
    }
}

void StoreBackend::refreshCuratedState() {
    for (QVariant &entryVar : m_curatedApps) {
        QVariantMap app = entryVar.toMap();
        bool found = false;
        QString instSource;
        QString instName;

        const QVariantList alts = app.value("alternatives").toList();
        QVariantList updatedAlts;
        updatedAlts.reserve(alts.size());
        for (const QVariant &altVar : alts) {
            QVariantMap alt = altVar.toMap();
            const QString s = alt.value("source").toString();
            const QString n = alt.value("name").toString();
            const bool altInstalled = !installedEntryFor(s, n).isEmpty();
            alt.insert("installed", altInstalled);
            updatedAlts.append(alt);
            if (!found && altInstalled) {
                found = true;
                instSource = s;
                instName = n;
            }
        }
        app.insert("alternatives", updatedAlts);
        app.insert("installed", found);
        app.insert("installedSource", instSource);
        app.insert("installedName", instName);
        entryVar = app;
    }
    emit curatedChanged();
}

void StoreBackend::applySelectedInstalledState() {
    if (m_selectedPackage.isEmpty())
        return;
    const QString source = m_selectedPackage.value("source").toString();
    const QString name = m_selectedPackage.value("name").toString();
    const QVariantMap inst = installedEntryFor(source, name);
    const bool nowInstalled = !inst.isEmpty();
    bool changedFlag = m_selectedPackage.value("installed").toBool() != nowInstalled;
    m_selectedPackage.insert("installed", nowInstalled);
    if (nowInstalled && !inst.value("version").toString().isEmpty()
        && m_selectedPackage.value("version").toString().isEmpty()) {
        m_selectedPackage.insert("version", inst.value("version"));
        changedFlag = true;
    }
    if (changedFlag)
        emit detailsChanged();
}
