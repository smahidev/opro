#include "storebackend.h"
#include "humanerrors.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcessEnvironment>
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

bool isNativeSystemSource(const QString &source) {
    return source == QLatin1String("arch")
           || source == QLatin1String("apt")
           || source == QLatin1String("dnf")
           || source == QLatin1String("zypper");
}

int sourceRank(const QString &source) {
    if (isNativeSystemSource(source))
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

QString formatBytesSize(qint64 bytes) {
    if (bytes <= 0)
        return {};
    if (bytes >= 1024LL * 1024 * 1024)
        return QString::number(bytes / (1024.0 * 1024.0 * 1024.0), 'f', 1) + QStringLiteral(" GiB");
    if (bytes >= 1024LL * 1024)
        return QString::number(bytes / (1024.0 * 1024.0), 'f', 1) + QStringLiteral(" MiB");
    if (bytes >= 1024)
        return QString::number(bytes / 1024.0, 'f', 1) + QStringLiteral(" KiB");
    return QString::number(bytes) + QStringLiteral(" B");
}

QString formatKibSize(qint64 kib) {
    if (kib <= 0)
        return {};
    return formatBytesSize(kib * 1024LL);
}

QString stripRpmArch(const QString &token) {
    static const QRegularExpression archRe(
        QStringLiteral("\\.(x86_64|noarch|aarch64|i686|i386|armv7hl|ppc64le|s390x|riscv64)$"));
    QString out = token.trimmed();
    out.remove(archRe);
    return out;
}

QString cleanRpmValue(const QString &raw) {
    const QString trimmed = raw.trimmed();
    return trimmed == QLatin1String("(none)") ? QString() : trimmed;
}

QVariantList sortNativeCatalog(QVariantList &&parsed) {
    if (parsed.size() <= 1)
        return std::move(parsed);
    struct EntryKey {
        qsizetype idx;
        int tier;
        QString nameLower;
    };
    QVector<EntryKey> keys;
    keys.reserve(parsed.size());
    for (qsizetype i = 0; i < parsed.size(); ++i) {
        const QVariantMap m = parsed.at(i).toMap();
        const QString repo = m.value("repo").toString();
        const QString nl = m.value("name").toString().toLower();
        int tier = 1;
        if (repo == QLatin1String("opro") || nl.startsWith(QLatin1String("opro-"))) {
            tier = 0;
        } else if (nl.startsWith(QLatin1String("lib"))
                   || nl.startsWith(QLatin1String("python-"))
                   || nl.startsWith(QLatin1String("python3-"))
                   || nl.startsWith(QLatin1String("perl-"))
                   || nl.startsWith(QLatin1String("haskell-"))
                   || nl.startsWith(QLatin1String("ruby-"))
                   || nl.startsWith(QLatin1String("mingw-"))
                   || nl.startsWith(QLatin1String("r-"))
                   || nl.startsWith(QLatin1String("texlive-"))
                   || nl.startsWith(QLatin1String("ttf-"))
                   || nl.startsWith(QLatin1String("fonts-"))
                   || nl.startsWith(QLatin1String("noto-fonts-"))
                   || nl.endsWith(QLatin1String("-dev"))
                   || nl.endsWith(QLatin1String("-devel"))
                   || nl.endsWith(QLatin1String("-debug"))
                   || nl.endsWith(QLatin1String("-debuginfo"))
                   || nl.endsWith(QLatin1String("-dbg"))
                   || nl.endsWith(QLatin1String("-doc"))
                   || nl.endsWith(QLatin1String("-docs"))) {
            tier = 2;
        }
        keys.append({i, tier, nl});
    }
    std::sort(keys.begin(), keys.end(), [](const EntryKey &a, const EntryKey &b) {
        if (a.tier != b.tier)
            return a.tier < b.tier;
        return a.nameLower < b.nameLower;
    });
    QVariantList sorted;
    sorted.reserve(parsed.size());
    for (const EntryKey &k : std::as_const(keys))
        sorted.append(parsed.at(k.idx));
    return sorted;
}

QVariantMap parseRfc822Block(const QString &output) {
    QVariantMap fields;
    QString clean = output;
    clean.replace("\r\n", "\n");
    const QStringList lines = clean.split('\n');
    QString lastKey;
    static const QRegularExpression keyRe(QStringLiteral("^([A-Za-z][A-Za-z0-9-]*):\\s*(.*)$"));

    for (const QString &rawLine : lines) {
        if (rawLine.trimmed().isEmpty()) {
            if (!fields.isEmpty())
                break;
            continue;
        }
        if (rawLine.at(0).isSpace()) {
            if (!lastKey.isEmpty()) {
                const QString cont = rawLine.trimmed();
                const QString line = (cont == QLatin1String(".")) ? QString() : cont;
                fields.insert(lastKey, fields.value(lastKey).toString() + QLatin1Char('\n') + line);
            }
            continue;
        }
        const QRegularExpressionMatch m = keyRe.match(rawLine);
        if (m.hasMatch()) {
            lastKey = m.captured(1).trimmed();
            fields.insert(lastKey, m.captured(2).trimmed());
        }
    }
    return fields;
}

bool isOpenSuseTumbleweed() {
    const QString path = qEnvironmentVariable("OPRO_OS_RELEASE", QStringLiteral("/etc/os-release"));
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return false;
    return QString::fromUtf8(file.readAll()).contains(QStringLiteral("tumbleweed"), Qt::CaseInsensitive);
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
    static const QRegularExpression kvRe(QStringLiteral("^([A-Za-z][A-Za-z0-9 _/-]*?)\\s*:\\s*(.*)$"));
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
            const QRegularExpressionMatch m = kvRe.match(rawLine);
            if (m.hasMatch()) {
                const QString key = m.captured(1).trimmed();
                const QString val = m.captured(2).trimmed();
                fields.insert(key, val);
                lastKey = key;
                continue;
            }
        }
        if (!lastKey.isEmpty()) {
            QString cont = rawLine.trimmed();
            // dnf5 prefixes continuation lines with ": ".
            if (cont.startsWith(QLatin1String(": ")))
                cont = cont.mid(2).trimmed();
            else if (cont == QLatin1String(":"))
                cont.clear();
            if (!cont.isEmpty()) {
                const QString prev = fields.value(lastKey).toString();
                fields.insert(lastKey, prev.isEmpty() ? cont : (prev + " " + cont));
            }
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

StoreBackend::StoreBackend(QObject *parent) : StoreBackend(true, parent) {}

StoreBackend::StoreBackend(bool autoLoad, QObject *parent) : QObject(parent), m_deps(defaultDependencies()) {
    m_deps.autoLoadOnStart = autoLoad;
    m_deps.probeSourcesOnStart = autoLoad;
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
    const QString envState = qEnvironmentVariable("OPRO_STATE_DIR");
    const QString xdgState = qEnvironmentVariable("XDG_STATE_HOME", QDir::homePath() + "/.local/state");
    d.stateDir = !envState.isEmpty() ? envState : (xdgState + QStringLiteral("/opro"));
    d.iconConfig = AppIconResolver::defaultConfig();
    d.findExecutable = [](const QString &name) { return QStandardPaths::findExecutable(name); };

    d.runAsync = [this](const QString &program, const QStringList &args, std::function<void(const CommandResult &)> done) {
        auto *proc = new QProcess(this);
        auto *timer = new QTimer(proc);
        timer->setSingleShot(true);
        const bool isQuickSearch = (args.contains(QStringLiteral("search")) || args.contains(QStringLiteral("find")))
                                   && !args.contains(QStringLiteral("install"))
                                   && !args.contains(QStringLiteral("update"))
                                   && !args.contains(QStringLiteral("upgrade"));
        timer->setInterval(isQuickSearch ? 15000 : 45000);
        m_activeOneShots.append(proc);
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        // Force English field headers while preserving UTF-8 descriptions.
        env.insert(QStringLiteral("LC_MESSAGES"), QStringLiteral("C"));
        env.insert(QStringLiteral("LANGUAGE"), QStringLiteral("C"));
        proc->setProcessEnvironment(env);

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
        const QUrl url(urlString);
        QNetworkRequest req{url};
        req.setTransferTimeout(10000);
        req.setHeader(QNetworkRequest::UserAgentHeader, "opro-store/" OPRO_SUITE_VERSION);
        if (url.host().toLower().endsWith(QLatin1String("snapcraft.io")))
            req.setRawHeader("Snap-Device-Series", "16");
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
        if (m_shellIpcBin.isEmpty() || cmdArgs.isEmpty() || reason.isEmpty())
            return;
        QProcess::startDetached(m_shellIpcBin, {"-q", "opro.polkit", "expect", cmdArgs.join(' '), reason});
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

    m_baseCuratedApps = buildCuratedCatalog();
    refreshCuratedState();
    if (m_deps.probeSourcesOnStart)
        refreshSources();
    if (m_deps.autoLoadOnStart) {
        refreshInstalled();
        checkUpdates();
        QTimer::singleShot(0, this, [this]() { refreshCatalog(); });
    }
}

QString StoreBackend::nativeSource() const {
    if (m_archAvailable)
        return QStringLiteral("arch");
    if (m_dnfAvailable)
        return QStringLiteral("dnf");
    if (m_aptAvailable)
        return QStringLiteral("apt");
    if (m_zypperAvailable)
        return QStringLiteral("zypper");
    return {};
}

bool StoreBackend::nativeMaintenanceAvailable() const {
    return m_archAvailable || m_aptAvailable || m_dnfAvailable || m_zypperAvailable;
}

int StoreBackend::enabledSourceCount() const {
    int count = 0;
    if (m_archAvailable)
        ++count;
    if (m_aurAvailable)
        ++count;
    if (m_aptAvailable)
        ++count;
    if (m_dnfAvailable)
        ++count;
    if (m_zypperAvailable)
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
    if (!m_offlineMode)
        ensureCatalogLoaded(m_sourceFilter);
}

void StoreBackend::setSourceFilter(const QString &filter) {
    const QString clean = filter.isEmpty() ? QString("all") : filter;
    if (m_sourceFilter == clean)
        return;
    m_sourceFilter = clean;
    m_catalogVisibleCount = 48;
    emit sourceFilterChanged();
    rebuildCatalogView();
    ensureCatalogLoaded(m_sourceFilter);
}

void StoreBackend::setCatalogFilter(const QString &filter) {
    if (m_catalogFilter == filter)
        return;
    m_catalogFilter = filter;
    m_catalogVisibleCount = 48;
    rebuildCatalogView();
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

bool StoreBackend::isAptMetadataStale(const QString &listsDir, const QString &stampPath,
                                      qint64 nowEpochSecs, qint64 maxAgeSecs) {
    if (listsDir.isEmpty())
        return true;
    const QDir dir(listsDir);
    if (!dir.exists())
        return true;
    const QFileInfoList entries = dir.entryInfoList(QDir::Files | QDir::NoDotAndDotDot);
    qint64 newestEpoch = 0;
    bool foundListFile = false;
    for (const QFileInfo &fi : entries) {
        if (fi.fileName() == QLatin1String("lock"))
            continue;
        foundListFile = true;
        const qint64 mtime = fi.lastModified().toSecsSinceEpoch();
        if (mtime > newestEpoch)
            newestEpoch = mtime;
    }
    if (!foundListFile)
        return true;
    if (!stampPath.isEmpty()) {
        const QFileInfo stampFi(stampPath);
        if (stampFi.exists() && stampFi.isFile()) {
            const qint64 stampEpoch = stampFi.lastModified().toSecsSinceEpoch();
            if (stampEpoch > newestEpoch)
                newestEpoch = stampEpoch;
        }
    }
    if (newestEpoch <= 0)
        return true;
    return (nowEpochSecs - newestEpoch) > maxAgeSecs;
}

bool StoreBackend::aptMetadataStale() const {
    const qint64 now = m_deps.nowEpochSecs ? m_deps.nowEpochSecs() : QDateTime::currentSecsSinceEpoch();
    return isAptMetadataStale(m_deps.aptListsDir, m_deps.aptUpdateStampPath, now, m_deps.aptMetadataMaxAgeSecs);
}

QVariantList StoreBackend::parseAptSearch(const QString &output) {
    QVariantList results;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression rowRe(QStringLiteral("^([A-Za-z0-9][A-Za-z0-9.+_-]*)\\s+-\\s+(.*)$"));
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QRegularExpressionMatch m = rowRe.match(rawLine);
        if (!m.hasMatch())
            continue;
        const QString name = m.captured(1).trimmed();
        QVariantMap item;
        item.insert("source", "apt");
        item.insert("repo", "APT");
        item.insert("name", name);
        item.insert("title", name);
        item.insert("summary", m.captured(2).trimmed());
        item.insert("installed", false);
        results.append(item);
    }
    return results;
}

QVariantList StoreBackend::parseDpkgInstalled(const QString &output) {
    QVariantList items;
    QString clean = output;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QStringList parts = rawLine.split('\t');
        if (parts.size() < 2)
            continue;
        if (!parts.at(0).trimmed().startsWith(QLatin1String("ii")))
            continue;
        const QString name = parts.at(1).trimmed();
        if (name.isEmpty())
            continue;
        const QString section = parts.value(4).trimmed();
        QVariantMap pkg;
        pkg.insert("source", "apt");
        pkg.insert("repo", section.isEmpty() ? QStringLiteral("APT") : section);
        pkg.insert("name", name);
        pkg.insert("title", name);
        pkg.insert("version", parts.value(2).trimmed());
        pkg.insert("size", formatKibSize(parts.value(3).trimmed().toLongLong()));
        pkg.insert("summary", parts.value(5).trimmed());
        pkg.insert("installed", true);
        items.append(pkg);
    }
    std::sort(items.begin(), items.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
    });
    return items;
}

QVariantList StoreBackend::parseAptUpdates(const QString &output) {
    QVariantList updates;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression aptRe(
        QStringLiteral("^([^/\\s]+)/(\\S+)\\s+(\\S+)\\s+\\S+\\s+\\[upgradable from:\\s*([^\\]]+)\\]"));
    static const QRegularExpression simRe(QStringLiteral("^Inst\\s+(\\S+)\\s+\\[([^\\]]+)\\]\\s+\\((\\S+)"));
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        const QRegularExpressionMatch m = aptRe.match(line);
        if (m.hasMatch()) {
            const QString name = m.captured(1).trimmed();
            if (seen.contains(name))
                continue;
            seen.insert(name);
            QVariantMap u;
            u.insert("source", "apt");
            u.insert("repo", m.captured(2).trimmed());
            u.insert("name", name);
            u.insert("title", name);
            u.insert("currentVersion", m.captured(4).trimmed());
            u.insert("version", m.captured(3).trimmed());
            u.insert("installed", true);
            updates.append(u);
            continue;
        }
        const QRegularExpressionMatch sm = simRe.match(line);
        if (sm.hasMatch()) {
            const QString name = sm.captured(1).trimmed();
            if (seen.contains(name))
                continue;
            seen.insert(name);
            QVariantMap u;
            u.insert("source", "apt");
            u.insert("repo", "APT");
            u.insert("name", name);
            u.insert("title", name);
            u.insert("currentVersion", sm.captured(2).trimmed());
            u.insert("version", sm.captured(3).trimmed());
            u.insert("installed", true);
            updates.append(u);
        }
    }
    return updates;
}

QVariantMap StoreBackend::parseAptInfo(const QString &output, bool installed) {
    const QVariantMap fields = parseRfc822Block(output);
    QVariantMap info;
    const QString name = fields.value("Package").toString().trimmed();
    if (name.isEmpty())
        return info;
    const QString section = fields.value("Section").toString().trimmed();
    QString desc = fields.value("Description-en").toString().trimmed();
    if (desc.isEmpty())
        desc = fields.value("Description").toString().trimmed();
    const QString summary = desc.section('\n', 0, 0).trimmed();
    QString size;
    bool ok = false;
    const qint64 kib = fields.value("Installed-Size").toString().trimmed().toLongLong(&ok);
    if (ok && kib > 0) {
        size = formatKibSize(kib);
    } else {
        const qint64 bytes = fields.value("Size").toString().trimmed().toLongLong(&ok);
        if (ok && bytes > 0)
            size = formatBytesSize(bytes);
    }
    info.insert("source", "apt");
    info.insert("repo", section.isEmpty() ? QStringLiteral("APT") : section);
    info.insert("name", name);
    info.insert("title", name);
    info.insert("version", fields.value("Version").toString().trimmed());
    info.insert("summary", summary);
    info.insert("url", fields.value("Homepage").toString().trimmed());
    info.insert("size", size);
    info.insert("depends", fields.value("Depends").toString().trimmed());
    info.insert("maintainer", fields.value("Maintainer").toString().trimmed());
    info.insert("installed", installed);
    return info;
}

QStringList StoreBackend::parseAptOrphans(const QString &output) {
    QStringList orphans;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression remvRe(QStringLiteral("^Remv\\s+(\\S+)"));
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QRegularExpressionMatch m = remvRe.match(rawLine.trimmed());
        if (!m.hasMatch())
            continue;
        const QString name = m.captured(1).trimmed();
        if (!name.isEmpty() && !seen.contains(name)) {
            seen.insert(name);
            orphans.append(name);
        }
    }
    return orphans;
}

QVariantList StoreBackend::parseRpmInstalled(const QString &output, const QString &source) {
    QVariantList items;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    const QString defaultRepo = (source == QLatin1String("zypper")) ? QStringLiteral("Zypper") : QStringLiteral("DNF");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QStringList parts = rawLine.split('\t');
        if (parts.size() < 2)
            continue;
        const QString name = parts.at(0).trimmed();
        if (name.isEmpty() || name == QLatin1String("gpg-pubkey") || seen.contains(name))
            continue;
        seen.insert(name);
        QVariantMap pkg;
        pkg.insert("source", source);
        pkg.insert("repo", defaultRepo);
        pkg.insert("name", name);
        pkg.insert("title", name);
        pkg.insert("version", cleanRpmValue(parts.value(1)));
        pkg.insert("size", formatBytesSize(parts.value(2).trimmed().toLongLong()));
        pkg.insert("license", cleanRpmValue(parts.value(3)));
        pkg.insert("url", cleanRpmValue(parts.value(4)));
        pkg.insert("maintainer", cleanRpmValue(parts.value(5)));
        pkg.insert("summary", parts.size() > 6 ? cleanRpmValue(parts.mid(6).join('\t')) : QString());
        pkg.insert("installed", true);
        items.append(pkg);
    }
    std::sort(items.begin(), items.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
    });
    return items;
}

QVariantList StoreBackend::parseDnfRepoquery(const QString &output) {
    QVariantList results;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const qsizetype p1 = rawLine.indexOf('|');
        const qsizetype p2 = p1 >= 0 ? rawLine.indexOf('|', p1 + 1) : -1;
        const qsizetype p3 = p2 >= 0 ? rawLine.indexOf('|', p2 + 1) : -1;
        if (p1 <= 0 || p2 < 0 || p3 < 0)
            continue;
        const QString name = rawLine.left(p1).trimmed();
        if (!isValidPackageName(name) || seen.contains(name))
            continue;
        seen.insert(name);
        const QString evr = cleanRpmValue(rawLine.mid(p1 + 1, p2 - p1 - 1));
        const QString repo = cleanRpmValue(rawLine.mid(p2 + 1, p3 - p2 - 1));
        const QString summary = cleanRpmValue(rawLine.mid(p3 + 1));
        QVariantMap item;
        item.insert("source", "dnf");
        item.insert("repo", repo.isEmpty() ? QStringLiteral("DNF") : repo);
        item.insert("name", name);
        item.insert("title", name);
        item.insert("version", evr);
        item.insert("summary", summary);
        item.insert("installed", false);
        results.append(item);
    }
    return results;
}

QVariantList StoreBackend::parseDnfSearch(const QString &output) {
    QVariantList results;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression dnf5SpaceRe(QStringLiteral("^(\\S+)\\s{2,}(.+)$"));
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty()
            || line.startsWith(QLatin1String("==="))
            || line.startsWith(QLatin1String("Matched fields:"))
            || line.startsWith(QLatin1String("Last metadata"))
            || line.startsWith(QLatin1String("Updating and loading"))
            || line.startsWith(QLatin1String("Repositories loaded"))
            || line.startsWith(QLatin1String("No matches found"))) {
            continue;
        }
        QString rawName;
        QString summary;
        const qsizetype colonSep = line.indexOf(QLatin1String(" : "));
        const qsizetype tabSep = line.indexOf('\t');
        if (colonSep > 0) {
            rawName = line.left(colonSep).trimmed();
            summary = line.mid(colonSep + 3).trimmed();
        } else if (tabSep > 0) {
            rawName = line.left(tabSep).trimmed();
            summary = line.mid(tabSep + 1).trimmed();
        } else {
            const QRegularExpressionMatch m = dnf5SpaceRe.match(line);
            if (!m.hasMatch())
                continue;
            rawName = m.captured(1).trimmed();
            summary = m.captured(2).trimmed();
        }
        const QString name = stripRpmArch(rawName);
        if (!isValidPackageName(name) || seen.contains(name))
            continue;
        seen.insert(name);
        QVariantMap item;
        item.insert("source", "dnf");
        item.insert("repo", "DNF");
        item.insert("name", name);
        item.insert("title", name);
        item.insert("summary", summary);
        item.insert("installed", false);
        results.append(item);
    }
    return results;
}

QVariantList StoreBackend::parseDnfUpdates(const QString &output) {
    QVariantList updates;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression updRe(QStringLiteral("^([A-Za-z0-9._+:~-]+)\\s+([A-Za-z0-9._+:~-]+)\\s+(\\S+)$"));
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (line.startsWith(QLatin1String("obsoleting packages"), Qt::CaseInsensitive)
            || line.startsWith(QLatin1String("Security:"))) {
            break;
        }
        if (line.isEmpty()
            || line.startsWith(QLatin1String("Last metadata"))
            || line.startsWith(QLatin1String("Updating "))
            || line.startsWith(QLatin1String("Repositories "))) {
            continue;
        }
        const QRegularExpressionMatch m = updRe.match(line);
        if (!m.hasMatch())
            continue;
        const QString name = stripRpmArch(m.captured(1));
        if (!isValidPackageName(name) || seen.contains(name))
            continue;
        seen.insert(name);
        QVariantMap u;
        u.insert("source", "dnf");
        u.insert("repo", m.captured(3).trimmed());
        u.insert("name", name);
        u.insert("title", name);
        u.insert("currentVersion", "");
        u.insert("version", m.captured(2).trimmed());
        u.insert("installed", true);
        updates.append(u);
    }
    return updates;
}

QVariantMap StoreBackend::parseDnfInfo(const QString &output, const QString &source, bool installed) {
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression nameHeaderRe(QStringLiteral("^Name\\s*:"));
    QStringList stanzaLines;
    bool sawName = false;
    for (const QString &rawLine : clean.split('\n')) {
        if (rawLine.trimmed().isEmpty()) {
            if (sawName)
                break;
            continue;
        }
        if (nameHeaderRe.match(rawLine).hasMatch()) {
            if (sawName)
                break;
            sawName = true;
        }
        if (sawName)
            stanzaLines.append(rawLine);
    }
    const QVariantMap fields = parseColonFieldBlock(stanzaLines.join('\n'));
    QVariantMap info;
    const QString name = cleanRpmValue(fields.value("Name").toString());
    if (name.isEmpty())
        return info;
    QString version = cleanRpmValue(fields.value("Version").toString());
    const QString release = cleanRpmValue(fields.value("Release").toString());
    if (!version.isEmpty() && !release.isEmpty() && !version.contains('-'))
        version += '-' + release;
    const QString defaultRepo = (source == QLatin1String("zypper")) ? QStringLiteral("Zypper") : QStringLiteral("DNF");
    QString repo = cleanRpmValue(fields.value("From repository").toString());
    if (repo.isEmpty())
        repo = cleanRpmValue(fields.value("From repo").toString());
    if (repo.isEmpty())
        repo = cleanRpmValue(fields.value("Repository").toString());
    QString summary = cleanRpmValue(fields.value("Summary").toString());
    if (summary.isEmpty())
        summary = cleanRpmValue(fields.value("Description").toString());
    QString size = cleanRpmValue(fields.value("Installed size").toString());
    if (size.isEmpty())
        size = cleanRpmValue(fields.value("Download size").toString());
    if (size.isEmpty())
        size = cleanRpmValue(fields.value("Size").toString());
    bool isDigits = false;
    const qint64 rawBytes = size.toLongLong(&isDigits);
    if (isDigits && rawBytes > 0)
        size = formatBytesSize(rawBytes);
    QString maintainer = cleanRpmValue(fields.value("Vendor").toString());
    if (maintainer.isEmpty())
        maintainer = cleanRpmValue(fields.value("Packager").toString());

    info.insert("source", source);
    info.insert("repo", repo.isEmpty() ? defaultRepo : repo);
    info.insert("name", name);
    info.insert("title", name);
    info.insert("version", version);
    info.insert("summary", summary);
    info.insert("url", cleanRpmValue(fields.value("URL").toString()));
    info.insert("license", cleanRpmValue(fields.value("License").toString()));
    info.insert("size", size);
    info.insert("maintainer", maintainer);
    info.insert("installed", installed);
    return info;
}

QVariantList StoreBackend::parseZypperSearch(const QString &output) {
    QVariantList results;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    bool hasRepoColumn = false;
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty()
            || line.startsWith(QLatin1String("Loading"))
            || line.startsWith(QLatin1String("Reading"))
            || line.startsWith(QLatin1String("Repository"))
            || line.startsWith(QLatin1String("No matching"))
            || line.startsWith(QLatin1String("--"))
            || line.startsWith(QLatin1String("-+"))) {
            continue;
        }
        if (!line.contains('|'))
            continue;
        QStringList parts = line.split('|');
        for (QString &p : parts)
            p = p.trimmed();
        if (parts.size() < 3)
            continue;
        if (parts.at(0) == QLatin1String("S") && (parts.contains(QStringLiteral("Name")))) {
            hasRepoColumn = (parts.at(1) == QLatin1String("Repository"));
            continue;
        }
        const QString col0 = parts.at(0);
        if (!col0.isEmpty() && !col0.startsWith('i') && !col0.startsWith('v') && !col0.startsWith('l'))
            continue;
        QString repo = QStringLiteral("Zypper");
        QString name;
        QString version;
        QString summary;
        if (hasRepoColumn && parts.size() >= 4) {
            repo = parts.at(1).isEmpty() ? QStringLiteral("Zypper") : parts.at(1);
            name = parts.at(2);
            version = parts.value(3);
        } else {
            name = parts.at(1);
            summary = parts.at(2);
        }
        if (!isValidPackageName(name) || name == QLatin1String("Name") || seen.contains(name))
            continue;
        seen.insert(name);
        QVariantMap item;
        item.insert("source", "zypper");
        item.insert("repo", repo);
        item.insert("name", name);
        item.insert("title", name);
        if (!version.isEmpty())
            item.insert("version", version);
        item.insert("summary", summary);
        item.insert("installed", col0.startsWith('i'));
        results.append(item);
    }
    return results;
}

QVariantList StoreBackend::parseZypperUpdates(const QString &output) {
    QVariantList updates;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (!line.contains('|'))
            continue;
        QStringList parts = line.split('|');
        for (QString &p : parts)
            p = p.trimmed();
        if (parts.size() < 5 || parts.at(0) != QLatin1String("v"))
            continue;
        const QString name = parts.at(2);
        if (!isValidPackageName(name) || name == QLatin1String("Name") || seen.contains(name))
            continue;
        seen.insert(name);
        QVariantMap u;
        u.insert("source", "zypper");
        u.insert("repo", parts.at(1).isEmpty() ? QStringLiteral("Zypper") : parts.at(1));
        u.insert("name", name);
        u.insert("title", name);
        u.insert("currentVersion", parts.at(3));
        u.insert("version", parts.at(4));
        u.insert("installed", true);
        updates.append(u);
    }
    return updates;
}

QVariantMap StoreBackend::parseZypperInfo(const QString &output, bool installed) {
    QString clean = output;
    clean.replace("\r\n", "\n");
    static const QRegularExpression nameHeaderRe(QStringLiteral("^Name\\s*:"));
    QStringList stanzaLines;
    bool sawName = false;
    for (const QString &rawLine : clean.split('\n')) {
        if (rawLine.trimmed().isEmpty()) {
            if (sawName)
                break;
            continue;
        }
        if (nameHeaderRe.match(rawLine).hasMatch()) {
            if (sawName)
                break;
            sawName = true;
        }
        if (sawName
            || (!rawLine.startsWith(QLatin1String("Information for "))
                && !rawLine.startsWith(QLatin1String("---"))
                && !rawLine.startsWith(QLatin1String("Loading "))
                && !rawLine.startsWith(QLatin1String("Reading "))
                && !rawLine.startsWith(QLatin1String("Warning:"))))
            stanzaLines.append(rawLine);
    }
    const QVariantMap fields = parseColonFieldBlock(stanzaLines.join('\n'));
    QVariantMap info;
    const QString name = fields.value("Name").toString().trimmed();
    if (name.isEmpty())
        return info;
    const QString repo = fields.value("Repository").toString().trimmed();
    QString summary = fields.value("Summary").toString().trimmed();
    if (summary.isEmpty())
        summary = fields.value("Description").toString().trimmed();
    QString url = fields.value("Upstream URL").toString().trimmed();
    if (url.isEmpty())
        url = fields.value("URL").toString().trimmed();
    QString size = fields.value("Installed Size").toString().trimmed();
    if (size.isEmpty())
        size = fields.value("Size").toString().trimmed();
    const bool isInst = installed || fields.value("Installed").toString().trimmed().toLower().startsWith(QLatin1String("yes"));
    info.insert("source", "zypper");
    info.insert("repo", repo.isEmpty() ? QStringLiteral("Zypper") : repo);
    info.insert("name", name);
    info.insert("title", name);
    info.insert("version", fields.value("Version").toString().trimmed());
    info.insert("summary", summary);
    info.insert("url", url);
    info.insert("size", size);
    info.insert("maintainer", fields.value("Vendor").toString().trimmed());
    info.insert("license", fields.value("License").toString().trimmed());
    info.insert("installed", isInst);
    return info;
}

QStringList StoreBackend::parseZypperOrphans(const QString &output) {
    QStringList orphans;
    QSet<QString> seen;
    QString clean = output;
    clean.replace("\r\n", "\n");
    for (const QString &rawLine : clean.split('\n', Qt::SkipEmptyParts)) {
        const QString line = rawLine.trimmed();
        if (!line.contains('|'))
            continue;
        QStringList parts = line.split('|');
        for (QString &p : parts)
            p = p.trimmed();
        if (parts.size() < 3 || !parts.at(0).startsWith('i'))
            continue;
        const QString name = parts.at(2);
        if (!isValidPackageName(name) || name == QLatin1String("Name") || seen.contains(name))
            continue;
        seen.insert(name);
        orphans.append(name);
    }
    return orphans;
}

QVariantList StoreBackend::parseAurRpcSearch(const QByteArray &json, int maxResults) {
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
    if (maxResults > 0 && results.size() > maxResults)
        results.erase(results.begin() + maxResults, results.end());
    return results;
}

QVariantList StoreBackend::parseFlathubCollection(const QByteArray &json, bool *hasMoreOut, int *totalOut) {
    QVariantList results;
    const QJsonDocument doc = QJsonDocument::fromJson(json);
    QJsonArray arr;
    bool hasMore = false;
    int total = 0;

    if (doc.isObject()) {
        const QJsonObject root = doc.object();
        arr = root.value("hits").toArray();
        if (arr.isEmpty())
            arr = root.value("results").toArray();
        total = root.value("totalHits").toInt(0);
        const int page = root.value("page").toInt(1);
        const int totalPages = root.value("totalPages").toInt(0);
        if (totalPages > 0)
            hasMore = (page < totalPages);
        else
            hasMore = (arr.size() >= 48);
    } else if (doc.isArray()) {
        arr = doc.array();
        hasMore = (arr.size() >= 48);
    }

    for (const QJsonValue &val : arr) {
        const QJsonObject obj = val.toObject();
        QString appId = obj.value("app_id").toString().trimmed();
        if (appId.isEmpty())
            appId = obj.value("id").toString().trimmed();
        if (appId.isEmpty())
            continue;
        const QString title = obj.value("name").toString().trimmed();
        QVariantMap item;
        item.insert("source", "flatpak");
        item.insert("repo", "flathub");
        item.insert("name", appId);
        item.insert("title", title.isEmpty() ? appId : title);
        item.insert("summary", obj.value("summary").toString().trimmed());
        item.insert("iconName", appId);
        const QString iconUrl = obj.value("icon").toString().trimmed();
        if (!iconUrl.isEmpty())
            item.insert("iconUrl", iconUrl);
        const QString dev = obj.value("developer_name").toString().trimmed();
        if (!dev.isEmpty())
            item.insert("maintainer", dev);
        item.insert("installed", false);
        results.append(item);
    }
    if (total <= 0)
        total = results.size();
    if (hasMoreOut)
        *hasMoreOut = hasMore && !results.isEmpty();
    if (totalOut)
        *totalOut = total;
    return results;
}

QVariantList StoreBackend::parseSnapcraftFind(const QByteArray &json) {
    QVariantList results;
    const QJsonObject root = QJsonDocument::fromJson(json).object();
    const QJsonArray arr = root.value("results").toArray();
    for (const QJsonValue &val : arr) {
        const QJsonObject entry = val.toObject();
        const QJsonObject snap = (entry.contains("snap") && entry.value("snap").isObject())
                                     ? entry.value("snap").toObject()
                                     : entry;
        QString name = snap.value("name").toString().trimmed();
        if (name.isEmpty())
            name = entry.value("name").toString().trimmed();
        if (name.isEmpty())
            continue;
        const QString title = snap.value("title").toString().trimmed();
        QString summary = snap.value("summary").toString().trimmed();
        if (summary.isEmpty())
            summary = snap.value("description").toString().trimmed().section('\n', 0, 0);

        QString version = entry.value("revision").toObject().value("version").toString().trimmed();
        if (version.isEmpty())
            version = snap.value("version").toString().trimmed();
        if (version.isEmpty()) {
            const QJsonArray channels = snap.value("channels").toArray();
            if (!channels.isEmpty())
                version = channels.first().toObject().value("version").toString().trimmed();
        }

        const QJsonObject pub = snap.value("publisher").toObject();
        QString repo = pub.value("display-name").toString().trimmed();
        if (repo.isEmpty())
            repo = pub.value("username").toString().trimmed();
        if (repo.isEmpty())
            repo = QStringLiteral("snapcraft");

        QString iconUrl;
        const QJsonArray media = snap.value("media").toArray();
        for (const QJsonValue &mv : media) {
            const QJsonObject mo = mv.toObject();
            if (mo.value("type").toString() == QLatin1String("icon")) {
                iconUrl = mo.value("url").toString().trimmed();
                if (!iconUrl.isEmpty())
                    break;
            }
        }

        QVariantMap item;
        item.insert("source", "snap");
        item.insert("repo", repo);
        item.insert("name", name);
        item.insert("title", title.isEmpty() ? name : title);
        item.insert("version", version);
        item.insert("summary", summary);
        item.insert("iconName", name);
        if (!iconUrl.isEmpty())
            item.insert("iconUrl", iconUrl);
        item.insert("installed", false);
        results.append(item);
    }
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

QVariantList StoreBackend::parseMiseSearch(const QString &output, int maxResults) {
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
        if (maxResults > 0 && results.size() >= maxResults)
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
                       {makeAlt("apt", "firefox", "APT"), makeAlt("dnf", "firefox", "fedora"),
                        makeAlt("zypper", "MozillaFirefox", "Zypper"),
                        makeAlt("flatpak", "org.mozilla.firefox", "flathub"), makeAlt("snap", "firefox", "mozilla")}, "firefox"),
        makeCuratedApp("brave", "Brave Browser", "browsers", "\u{F059F}", "Privacy-first browser with built-in blocker",
                       "aur", "brave-bin", "AUR",
                       {makeAlt("flatpak", "com.brave.Browser", "flathub"), makeAlt("snap", "brave", "brave")}, "brave-browser"),
        makeCuratedApp("zen-browser", "Zen Browser", "browsers", "\u{F059F}", "Focused, customizable Firefox-based browser",
                       "aur", "zen-browser-bin", "AUR",
                       {makeAlt("flatpak", "app.zen_browser.zen", "flathub")}, "zen-browser"),
        makeCuratedApp("chromium", "Chromium", "browsers", "\u{F02AF}", "Open-source browser project behind Chrome",
                       "arch", "chromium", "extra",
                       {makeAlt("apt", "chromium-browser", "APT"), makeAlt("dnf", "chromium", "fedora"),
                        makeAlt("zypper", "chromium", "Zypper"),
                        makeAlt("flatpak", "org.chromium.Chromium", "flathub")}, "chromium"),

        makeCuratedApp("vscode", "Visual Studio Code", "dev", "\u{F0A1E}", "Extensible code editor with built-in Git and debugging",
                       "aur", "visual-studio-code-bin", "AUR",
                       {makeAlt("flatpak", "com.visualstudio.code", "flathub"), makeAlt("snap", "code", "vscode")}, "vscode"),
        makeCuratedApp("zed", "Zed Editor", "dev", "\u{F018D}", "High-performance multiplayer code editor written in Rust",
                       "arch", "zed", "extra",
                       {makeAlt("flatpak", "dev.zed.Zed", "flathub")}, "zed"),
        makeCuratedApp("neovim", "Neovim", "dev", "\u{F0A1E}", "Hyperextensible Vim-based terminal editor",
                       "arch", "neovim", "extra",
                       {makeAlt("apt", "neovim", "APT"), makeAlt("dnf", "neovim", "fedora"),
                        makeAlt("zypper", "neovim", "Zypper"),
                        makeAlt("mise", "neovim", "mise")}, "nvim"),
        makeCuratedApp("docker", "Docker Engine", "dev", "\u{F0868}", "Build, ship, and run containers effortlessly",
                       "arch", "docker", "extra",
                       {makeAlt("apt", "docker.io", "APT"), makeAlt("dnf", "moby-engine", "fedora"),
                        makeAlt("zypper", "docker", "Zypper")}, "docker"),
        makeCuratedApp("lazygit", "Lazygit", "dev", "\u{F02A2}", "Simple terminal UI for everyday Git workflows",
                       "arch", "lazygit", "extra",
                       {makeAlt("mise", "lazygit", "mise")}, "lazygit"),
        makeCuratedApp("github-cli", "GitHub CLI", "dev", "\u{F02A4}", "Official command-line companion for GitHub",
                       "arch", "github-cli", "extra",
                       {makeAlt("apt", "gh", "APT"), makeAlt("dnf", "gh", "fedora"),
                        makeAlt("zypper", "gh", "Zypper"),
                        makeAlt("mise", "github-cli", "mise")}, "github"),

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
                       {makeAlt("apt", "blender", "APT"), makeAlt("dnf", "blender", "fedora"),
                        makeAlt("zypper", "blender", "Zypper"),
                        makeAlt("flatpak", "org.blender.Blender", "flathub"), makeAlt("snap", "blender", "blenderfoundation")}, "blender"),
        makeCuratedApp("gimp", "GIMP", "creative", "\u{F02E9}", "GNU Image Manipulation Program for retouching and design",
                       "arch", "gimp", "extra",
                       {makeAlt("apt", "gimp", "APT"), makeAlt("dnf", "gimp", "fedora"),
                        makeAlt("zypper", "gimp", "Zypper"),
                        makeAlt("flatpak", "org.gimp.GIMP", "flathub")}, "gimp"),
        makeCuratedApp("inkscape", "Inkscape", "creative", "\u{F02E9}", "Professional vector graphics illustrator and SVG editor",
                       "arch", "inkscape", "extra",
                       {makeAlt("apt", "inkscape", "APT"), makeAlt("dnf", "inkscape", "fedora"),
                        makeAlt("zypper", "inkscape", "Zypper"),
                        makeAlt("flatpak", "org.inkscape.Inkscape", "flathub")}, "inkscape"),
        makeCuratedApp("kdenlive", "Kdenlive", "creative", "\u{F0567}", "Non-linear multi-track video editor",
                       "arch", "kdenlive", "extra",
                       {makeAlt("apt", "kdenlive", "APT"), makeAlt("dnf", "kdenlive", "fedora"),
                        makeAlt("zypper", "kdenlive", "Zypper"),
                        makeAlt("flatpak", "org.kde.kdenlive", "flathub")}, "kdenlive"),
        makeCuratedApp("obs-studio", "OBS Studio", "creative", "\u{F0567}", "Live streaming and lossless screen recording",
                       "arch", "obs-studio", "extra",
                       {makeAlt("apt", "obs-studio", "APT"), makeAlt("dnf", "obs-studio", "fedora"),
                        makeAlt("zypper", "obs-studio", "Zypper"),
                        makeAlt("flatpak", "com.obsproject.Studio", "flathub")}, "com.obsproject.Studio"),

        makeCuratedApp("steam", "Steam", "gaming", "\u{F04D3}", "PC gaming platform with Proton compatibility layer",
                       "arch", "steam", "multilib",
                       {makeAlt("apt", "steam-installer", "APT"), makeAlt("zypper", "steam", "Zypper"),
                        makeAlt("flatpak", "com.valvesoftware.Steam", "flathub")}, "steam"),
        makeCuratedApp("heroic", "Heroic Games Launcher", "gaming", "\u{F02BA}", "Open launcher for Epic, GOG, and Amazon games",
                       "aur", "heroic-games-launcher-bin", "AUR",
                       {makeAlt("flatpak", "com.heroicgameslauncher.hgl", "flathub")}, "heroic"),
        makeCuratedApp("lutris", "Lutris", "gaming", "\u{F02BA}", "Unified open gaming manager for Wine and emulators",
                       "arch", "lutris", "extra",
                       {makeAlt("apt", "lutris", "APT"), makeAlt("dnf", "lutris", "fedora"),
                        makeAlt("zypper", "lutris", "Zypper"),
                        makeAlt("flatpak", "net.lutris.Lutris", "flathub")}, "lutris"),
        makeCuratedApp("mangohud", "MangoHud", "gaming", "\u{F04C5}", "Vulkan and OpenGL performance overlay",
                       "arch", "mangohud", "extra",
                       {makeAlt("apt", "mangohud", "APT"), makeAlt("dnf", "mangohud", "fedora"),
                        makeAlt("zypper", "mangohud", "Zypper")}, "mangohud"),

        makeCuratedApp("spotify", "Spotify", "media", "\u{F04C7}", "Music streaming client and podcast player",
                       "aur", "spotify", "AUR",
                       {makeAlt("flatpak", "com.spotify.Client", "flathub"), makeAlt("snap", "spotify", "spotify")}, "spotify"),
        makeCuratedApp("vlc", "VLC Media Player", "media", "\u{F057C}", "Universal cross-platform media and stream player",
                       "arch", "vlc", "extra",
                       {makeAlt("apt", "vlc", "APT"), makeAlt("dnf", "vlc", "fedora"),
                        makeAlt("zypper", "vlc", "Zypper"),
                        makeAlt("flatpak", "org.videolan.VLC", "flathub"), makeAlt("snap", "vlc", "videolan")}, "vlc"),
        makeCuratedApp("mpv", "mpv", "media", "\u{F0387}", "Minimalist GPU-accelerated video player",
                       "arch", "mpv", "extra",
                       {makeAlt("apt", "mpv", "APT"), makeAlt("dnf", "mpv", "fedora"),
                        makeAlt("zypper", "mpv", "Zypper")}, "mpv"),

        makeCuratedApp("obsidian", "Obsidian", "productivity", "\u{F03EB}", "Local-first Markdown knowledge base and graph",
                       "arch", "obsidian", "extra",
                       {makeAlt("flatpak", "md.obsidian.Obsidian", "flathub"), makeAlt("snap", "obsidian", "obsidianmd")}, "obsidian"),
        makeCuratedApp("libreoffice", "LibreOffice Fresh", "productivity", "\u{F0219}", "Full open-source office productivity suite",
                       "arch", "libreoffice-fresh", "extra",
                       {makeAlt("apt", "libreoffice", "APT"), makeAlt("dnf", "libreoffice", "fedora"),
                        makeAlt("zypper", "libreoffice", "Zypper"),
                        makeAlt("flatpak", "org.libreoffice.LibreOffice", "flathub")}, "libreoffice-startcenter"),
        makeCuratedApp("discord", "Discord", "productivity", "\u{F066F}", "Voice, video, and community chat platform",
                       "arch", "discord", "extra",
                       {makeAlt("flatpak", "com.discordapp.Discord", "flathub"), makeAlt("snap", "discord", "snapcrafters")}, "discord"),
        makeCuratedApp("bitwarden", "Bitwarden", "productivity", "\u{F0306}", "Open-source end-to-end encrypted password manager",
                       "arch", "bitwarden", "extra",
                       {makeAlt("flatpak", "com.bitwarden.desktop", "flathub")}, "bitwarden"),
        makeCuratedApp("telegram", "Telegram Desktop", "productivity", "\u{F04E0}", "Fast cloud messaging desktop client",
                       "arch", "telegram-desktop", "extra",
                       {makeAlt("apt", "telegram-desktop", "APT"), makeAlt("dnf", "telegram-desktop", "fedora"),
                        makeAlt("zypper", "telegram-desktop", "Zypper"),
                        makeAlt("flatpak", "org.telegram.desktop", "flathub")}, "telegram")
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
    refreshCatalog();
}

void StoreBackend::refreshSources() {
    m_pacmanBin = m_deps.findExecutable("pacman");
    m_checkupdatesBin = m_deps.findExecutable("checkupdates");
    m_paccacheBin = m_deps.findExecutable("paccache");
    m_aptBin = m_deps.findExecutable("apt");
    m_aptGetBin = m_deps.findExecutable("apt-get");
    m_aptCacheBin = m_deps.findExecutable("apt-cache");
    m_dpkgQueryBin = m_deps.findExecutable("dpkg-query");
    m_dnfBin = m_deps.findExecutable("dnf");
    if (m_dnfBin.isEmpty())
        m_dnfBin = m_deps.findExecutable("dnf5");
    m_zypperBin = m_deps.findExecutable("zypper");
    m_rpmBin = m_deps.findExecutable("rpm");
    m_pkexecBin = m_deps.findExecutable("pkexec");
    m_shellIpcBin = m_deps.findExecutable("opro-shell-ipc");
    if (m_shellIpcBin.isEmpty()) {
        const QString localIpc = QDir::homePath() + QStringLiteral("/.local/bin/opro-shell-ipc");
        if (QFileInfo::exists(localIpc))
            m_shellIpcBin = localIpc;
    }
    m_flatpakBin = m_deps.findExecutable("flatpak");
    m_snapBin = m_deps.findExecutable("snap");
    m_systemctlBin = m_deps.findExecutable("systemctl");
    m_miseBin = m_deps.findExecutable("mise");

    const QString yay = m_deps.findExecutable("yay");
    const QString paru = m_deps.findExecutable("paru");
    m_aurHelper = !yay.isEmpty() ? yay : paru;

    m_archAvailable = !m_pacmanBin.isEmpty();
    m_aurAvailable = !m_aurHelper.isEmpty();
    m_aptAvailable = !m_aptGetBin.isEmpty() && !m_aptCacheBin.isEmpty() && !m_dpkgQueryBin.isEmpty();
    m_dnfAvailable = !m_dnfBin.isEmpty() && !m_rpmBin.isEmpty();
    m_zypperAvailable = !m_zypperBin.isEmpty() && !m_rpmBin.isEmpty();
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

    refreshCuratedState();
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
                if (hasHub && !m_flatpakUsingLocal) {
                    m_flatpakCatalog.clear();
                    m_flatpakCatalogLoaded = false;
                    m_flatpakCatalogLoading = false;
                    m_flatpakApiPage = 0;
                    m_flatpakApiHasMore = false;
                    m_flatpakApiTotal = 0;
                    if (m_sourceFilter == QLatin1String("all") || m_sourceFilter == QLatin1String("flatpak"))
                        ensureCatalogLoaded(QStringLiteral("flatpak"));
                }
            }
        });
    }

    if (m_snapAvailable && !m_systemctlBin.isEmpty()) {
        m_deps.runAsync(m_systemctlBin, {"is-active", "snapd.socket"}, [this](const CommandResult &res) {
            const bool active = res.exitCode == 0 && res.stdoutText.trimmed() == "active";
            if (active != m_snapServiceActive) {
                m_snapServiceActive = active;
                emit sourcesChanged();
                if (active) {
                    m_snapCatalog.clear();
                    m_snapCatalogSection = 0;
                    m_snapCatalogHasMore = false;
                    if (m_sourceFilter == QLatin1String("all") || m_sourceFilter == QLatin1String("snap"))
                        ensureCatalogLoaded(QStringLiteral("snap"));
                }
            }
        });
    }
}

void StoreBackend::refreshCatalog() {
    ++m_catalogToken;
    m_archCatalog.clear();
    m_aptCatalog.clear();
    m_dnfCatalog.clear();
    m_zypperCatalog.clear();
    m_aurCatalog.clear();
    m_flatpakCatalog.clear();
    m_snapCatalog.clear();
    m_miseCatalog.clear();
    m_catalogVisibleCount = 48;

    m_archCatalogLoaded = false;
    m_archCatalogLoading = false;
    m_aptCatalogLoaded = false;
    m_aptCatalogLoading = false;
    m_dnfCatalogLoaded = false;
    m_dnfCatalogLoading = false;
    m_zypperCatalogLoaded = false;
    m_zypperCatalogLoading = false;
    m_miseCatalogLoaded = false;
    m_miseCatalogLoading = false;
    m_flatpakCatalogLoaded = false;
    m_flatpakCatalogLoading = false;
    m_flatpakUsingLocal = false;
    m_flatpakApiPage = 0;
    m_flatpakApiHasMore = false;
    m_flatpakApiTotal = 0;
    m_aurCatalogBatch = 0;
    m_aurCatalogLoading = false;
    m_aurCatalogHasMore = false;
    m_snapCatalogSection = 0;
    m_snapCatalogLoading = false;
    m_snapCatalogHasMore = false;

    rebuildCatalogView();
    ensureCatalogLoaded(m_sourceFilter);
}

void StoreBackend::loadMoreCatalog() {
    m_catalogVisibleCount += 48;
    const QString src = m_sourceFilter.isEmpty() ? QStringLiteral("all") : m_sourceFilter;
    if (!m_offlineMode) {
        if ((src == QLatin1String("flatpak") || src == QLatin1String("all"))
            && !m_flatpakUsingLocal && m_flatpakApiHasMore && !m_flatpakCatalogLoading
            && (src == QLatin1String("all") || m_catalogVisibleCount > m_flatpakCatalog.size())) {
            fetchNextFlatpakApiPage();
        }
        if ((src == QLatin1String("aur") || src == QLatin1String("all"))
            && m_aurCatalogHasMore && !m_aurCatalogLoading
            && (src == QLatin1String("all") || m_catalogVisibleCount > m_aurCatalog.size())) {
            fetchNextAurCatalogBatch();
        }
        if ((src == QLatin1String("snap") || src == QLatin1String("all"))
            && m_snapCatalogHasMore && !m_snapCatalogLoading
            && (src == QLatin1String("all") || m_catalogVisibleCount > m_snapCatalog.size())) {
            fetchNextSnapCatalogSection();
        }
    } else if (src == QLatin1String("snap") || src == QLatin1String("all")) {
        if (m_snapAvailable && m_snapServiceActive && m_snapCatalogHasMore && !m_snapCatalogLoading
            && (src == QLatin1String("all") || m_catalogVisibleCount > m_snapCatalog.size())) {
            fetchNextSnapCatalogSection();
        }
    }
    rebuildCatalogView();
}

void StoreBackend::ensureCatalogLoaded(const QString &source) {
    const QString src = source.isEmpty() ? QStringLiteral("all") : source;
    const int token = m_catalogToken;

    if ((src == QLatin1String("all") || src == QLatin1String("arch"))
        && m_archAvailable && !m_archCatalogLoaded && !m_archCatalogLoading) {
        m_archCatalogLoading = true;
        emit catalogChanged();
        m_deps.runAsync(m_pacmanBin, {"-Ss", ""}, [this, token](const CommandResult &res) {
            if (token != m_catalogToken)
                return;
            m_archCatalogLoading = false;
            m_archCatalogLoaded = true;
            if (res.exitCode == 0)
                m_archCatalog = sortNativeCatalog(parsePacmanSearch(res.stdoutText));
            rebuildCatalogView();
        });
    }

    if ((src == QLatin1String("all") || src == QLatin1String("apt"))
        && m_aptAvailable && !m_aptCatalogLoaded && !m_aptCatalogLoading) {
        m_aptCatalogLoading = true;
        emit catalogChanged();
        m_deps.runAsync(m_aptCacheBin, {"search", "."}, [this, token](const CommandResult &res) {
            if (token != m_catalogToken)
                return;
            m_aptCatalogLoading = false;
            m_aptCatalogLoaded = true;
            if (res.exitCode == 0)
                m_aptCatalog = sortNativeCatalog(parseAptSearch(res.stdoutText));
            rebuildCatalogView();
        });
    }

    if ((src == QLatin1String("all") || src == QLatin1String("dnf"))
        && m_dnfAvailable && !m_dnfCatalogLoaded && !m_dnfCatalogLoading) {
        m_dnfCatalogLoading = true;
        emit catalogChanged();
        QStringList args;
        if (m_offlineMode)
            args << QStringLiteral("-C");
        args << QStringLiteral("repoquery") << QStringLiteral("-q") << QStringLiteral("--available") << QStringLiteral("--latest-limit=1")
             << QStringLiteral("--qf") << QStringLiteral("%{name}|%{evr}|%{reponame}|%{summary}\n");
        m_deps.runAsync(m_dnfBin, args, [this, token](const CommandResult &res) {
            if (token != m_catalogToken)
                return;
            m_dnfCatalogLoading = false;
            m_dnfCatalogLoaded = true;
            if (res.exitCode == 0)
                m_dnfCatalog = sortNativeCatalog(parseDnfRepoquery(res.stdoutText));
            rebuildCatalogView();
        });
    }

    if ((src == QLatin1String("all") || src == QLatin1String("zypper"))
        && m_zypperAvailable && !m_zypperCatalogLoaded && !m_zypperCatalogLoading) {
        m_zypperCatalogLoading = true;
        emit catalogChanged();
        m_deps.runAsync(m_zypperBin, {"--non-interactive", "--no-refresh", "search", "-t", "package"},
                        [this, token](const CommandResult &res) {
                            if (token != m_catalogToken)
                                return;
                            m_zypperCatalogLoading = false;
                            m_zypperCatalogLoaded = true;
                            if (res.exitCode == 0 || res.exitCode == 106)
                                m_zypperCatalog = sortNativeCatalog(parseZypperSearch(res.stdoutText));
                            rebuildCatalogView();
                        });
    }

    if ((src == QLatin1String("all") || src == QLatin1String("mise"))
        && m_miseAvailable && !m_miseCatalogLoaded && !m_miseCatalogLoading) {
        m_miseCatalogLoading = true;
        emit catalogChanged();
        m_deps.runAsync(m_miseBin, {"search", "--no-header", ""}, [this, token](const CommandResult &res) {
            if (token != m_catalogToken)
                return;
            m_miseCatalogLoading = false;
            m_miseCatalogLoaded = true;
            if (res.exitCode == 0)
                m_miseCatalog = parseMiseSearch(res.stdoutText, 0);
            rebuildCatalogView();
        });
    }

    if ((src == QLatin1String("all") || src == QLatin1String("flatpak"))
        && !m_flatpakCatalogLoaded && !m_flatpakCatalogLoading) {
        if (m_flatpakAvailable && m_flathubConfigured) {
            m_flatpakUsingLocal = true;
            m_flatpakCatalogLoading = true;
            emit catalogChanged();
            QStringList flatArgs = {QStringLiteral("remote-ls"), QStringLiteral("--app")};
            if (m_offlineMode)
                flatArgs << QStringLiteral("--cached");
            flatArgs << QStringLiteral("--columns=name,description,application,version,origin");
            m_deps.runAsync(m_flatpakBin, flatArgs, [this, token](const CommandResult &res) {
                if (token != m_catalogToken || !m_flatpakUsingLocal)
                    return;
                m_flatpakCatalogLoading = false;
                QVariantList parsed;
                if (res.exitCode == 0)
                    parsed = parseFlatpakSearch(res.stdoutText);
                if (!parsed.isEmpty()) {
                    m_flatpakCatalogLoaded = true;
                    std::sort(parsed.begin(), parsed.end(), [](const QVariant &a, const QVariant &b) {
                        return a.toMap().value("title").toString().compare(
                                   b.toMap().value("title").toString(), Qt::CaseInsensitive) < 0;
                    });
                    m_flatpakCatalog = std::move(parsed);
                    rebuildCatalogView();
                    return;
                }
                if (!m_offlineMode && m_flatpakApiPage == 0) {
                    m_flatpakUsingLocal = false;
                    fetchNextFlatpakApiPage();
                    return;
                }
                m_flatpakCatalogLoaded = true;
                rebuildCatalogView();
            });
        } else if (!m_offlineMode && m_flatpakApiPage == 0) {
            fetchNextFlatpakApiPage();
        }
    }

    if ((src == QLatin1String("aur") || (src == QLatin1String("all") && (m_archAvailable || m_aurAvailable)))
        && !m_offlineMode && m_aurCatalogBatch == 0 && !m_aurCatalogLoading) {
        fetchNextAurCatalogBatch();
    }

    if ((src == QLatin1String("all") || src == QLatin1String("snap"))
        && m_snapCatalogSection == 0 && !m_snapCatalogLoading
        && ((m_snapAvailable && m_snapServiceActive) || !m_offlineMode)) {
        fetchNextSnapCatalogSection();
    }
}

void StoreBackend::fetchNextFlatpakApiPage() {
    if (m_offlineMode || m_flatpakUsingLocal || m_flatpakCatalogLoading)
        return;
    const int token = m_catalogToken;
    const int page = ++m_flatpakApiPage;
    m_flatpakCatalogLoading = true;
    emit catalogChanged();

    const QString url = QStringLiteral("https://flathub.org/api/v2/collection/popular?page=%1&per_page=48").arg(page);
    m_deps.httpGet(url, [this, token](const HttpResponse &res) {
        if (token != m_catalogToken || m_flatpakUsingLocal)
            return;
        m_flatpakCatalogLoading = false;
        if (res.errorText.isEmpty() && res.statusCode == 200) {
            bool hasMore = false;
            int total = 0;
            const QVariantList items = parseFlathubCollection(res.body, &hasMore, &total);
            QSet<QString> seen;
            for (const QVariant &existing : std::as_const(m_flatpakCatalog))
                seen.insert(existing.toMap().value("name").toString());
            for (const QVariant &v : items) {
                const QString name = v.toMap().value("name").toString();
                if (!name.isEmpty() && !seen.contains(name)) {
                    seen.insert(name);
                    m_flatpakCatalog.append(v);
                }
            }
            if (total > m_flatpakApiTotal)
                m_flatpakApiTotal = total;
            m_flatpakApiHasMore = hasMore;
            if (!hasMore)
                m_flatpakCatalogLoaded = true;
        } else {
            m_flatpakApiHasMore = false;
        }
        rebuildCatalogView();
    });
}

void StoreBackend::fetchNextAurCatalogBatch() {
    if (m_offlineMode || m_aurCatalogLoading)
        return;
    static const QList<QStringList> batches = {
        {QStringLiteral("browser"), QStringLiteral("editor"), QStringLiteral("terminal"), QStringLiteral("desktop")},
        {QStringLiteral("wayland"), QStringLiteral("hyprland"), QStringLiteral("media"), QStringLiteral("game")},
        {QStringLiteral("gui"), QStringLiteral("cli"), QStringLiteral("utility"), QStringLiteral("network")},
        {QStringLiteral("graphics"), QStringLiteral("audio"), QStringLiteral("video"), QStringLiteral("security")},
        {QStringLiteral("development"), QStringLiteral("theme"), QStringLiteral("font"), QStringLiteral("office")},
    };
    if (m_aurCatalogBatch >= batches.size()) {
        m_aurCatalogHasMore = false;
        rebuildCatalogView();
        return;
    }

    const int token = m_catalogToken;
    const QStringList keywords = batches.at(m_aurCatalogBatch++);
    m_aurCatalogLoading = true;
    m_aurCatalogHasMore = (m_aurCatalogBatch < batches.size());
    emit catalogChanged();

    auto pending = std::make_shared<int>(keywords.size());
    auto seenNames = std::make_shared<QSet<QString>>();
    for (const QVariant &existing : std::as_const(m_aurCatalog))
        seenNames->insert(existing.toMap().value("name").toString());

    for (const QString &kw : keywords) {
        const QString url = QStringLiteral("https://aur.archlinux.org/rpc/v5/search/")
                            + QString::fromUtf8(QUrl::toPercentEncoding(kw))
                            + QStringLiteral("?by=keywords");
        m_deps.httpGet(url, [this, token, pending, seenNames](const HttpResponse &res) {
            if (token != m_catalogToken)
                return;
            if (res.errorText.isEmpty() && res.statusCode == 200) {
                const QVariantList items = parseAurRpcSearch(res.body, 80);
                for (const QVariant &v : items) {
                    const QString name = v.toMap().value("name").toString();
                    if (!name.isEmpty() && !seenNames->contains(name)) {
                        seenNames->insert(name);
                        m_aurCatalog.append(v);
                    }
                }
            }
            if (--(*pending) > 0)
                return;

            m_aurCatalogLoading = false;
            std::sort(m_aurCatalog.begin(), m_aurCatalog.end(), [](const QVariant &a, const QVariant &b) {
                const QVariantMap am = a.toMap();
                const QVariantMap bm = b.toMap();
                const int av = am.value("votes").toInt();
                const int bv = bm.value("votes").toInt();
                if (av != bv)
                    return av > bv;
                return am.value("popularity").toDouble() > bm.value("popularity").toDouble();
            });
            rebuildCatalogView();
        });
    }
}

void StoreBackend::fetchNextSnapCatalogSection() {
    if (m_snapCatalogLoading)
        return;
    static const QStringList sections = {
        QStringLiteral("featured"),
        QStringLiteral("development"),
        QStringLiteral("productivity"),
        QStringLiteral("utilities"),
        QStringLiteral("games"),
        QStringLiteral("photo-and-video"),
    };
    if (m_snapCatalogSection >= sections.size()) {
        m_snapCatalogHasMore = false;
        rebuildCatalogView();
        return;
    }

    const bool useLocal = m_snapAvailable && m_snapServiceActive;
    if (!useLocal && m_offlineMode)
        return;

    const int token = m_catalogToken;
    const QString sec = sections.at(m_snapCatalogSection++);
    m_snapCatalogLoading = true;
    m_snapCatalogHasMore = (m_snapCatalogSection < sections.size());
    emit catalogChanged();

    auto mergeSnapBatch = [this, token](const QVariantList &batch) {
        if (token != m_catalogToken)
            return;
        m_snapCatalogLoading = false;
        QSet<QString> seen;
        for (const QVariant &existing : std::as_const(m_snapCatalog))
            seen.insert(existing.toMap().value("name").toString());
        for (const QVariant &v : batch) {
            const QString name = v.toMap().value("name").toString();
            if (!name.isEmpty() && !seen.contains(name)) {
                seen.insert(name);
                m_snapCatalog.append(v);
            }
        }
        rebuildCatalogView();
    };

    if (useLocal) {
        m_deps.runAsync(m_snapBin, {"find", "--section=" + sec}, [mergeSnapBatch](const CommandResult &res) {
            mergeSnapBatch(res.exitCode == 0 ? parseSnapSearch(res.stdoutText) : QVariantList());
        });
    } else {
        const QString url = QStringLiteral("https://api.snapcraft.io/v2/snaps/find?section=")
                            + QString::fromUtf8(QUrl::toPercentEncoding(sec))
                            + QStringLiteral("&fields=title,summary,version,publisher,media");
        m_deps.httpGet(url, [mergeSnapBatch](const HttpResponse &res) {
            mergeSnapBatch(res.errorText.isEmpty() && res.statusCode == 200
                               ? parseSnapcraftFind(res.body)
                               : QVariantList());
        });
    }
}

void StoreBackend::rebuildCatalogView() {
    const QString src = m_sourceFilter.isEmpty() ? QStringLiteral("all") : m_sourceFilter;
    const QString needle = m_catalogFilter.trimmed().toLower();
    auto matchesFilter = [&needle](const QVariantMap &m) {
        if (needle.isEmpty())
            return true;
        return m.value("name").toString().toLower().contains(needle)
               || m.value("title").toString().toLower().contains(needle)
               || m.value("summary").toString().toLower().contains(needle)
               || m.value("repo").toString().toLower().contains(needle);
    };

    auto filterPool = [&matchesFilter](const QVariantList &pool) {
        QVariantList out;
        if (pool.isEmpty())
            return out;
        out.reserve(pool.size());
        for (const QVariant &v : pool) {
            if (matchesFilter(v.toMap()))
                out.append(v);
        }
        return out;
    };

    QVariantList visible;
    int loadedTotal = 0;
    bool moreRemote = false;

    if (src == QLatin1String("all")) {
        const QVariantList pools[8] = {
            filterPool(m_archCatalog),
            filterPool(m_aptCatalog),
            filterPool(m_dnfCatalog),
            filterPool(m_zypperCatalog),
            filterPool(m_flatpakCatalog),
            filterPool(m_aurCatalog),
            filterPool(m_miseCatalog),
            filterPool(m_snapCatalog),
        };
        for (int p = 0; p < 8; ++p)
            loadedTotal += pools[p].size();

        qsizetype cursors[8] = {0, 0, 0, 0, 0, 0, 0, 0};
        while (visible.size() < m_catalogVisibleCount) {
            bool pushed = false;
            for (int p = 0; p < 8 && visible.size() < m_catalogVisibleCount; ++p) {
                int chunk = 0;
                while (cursors[p] < pools[p].size() && chunk < 12 && visible.size() < m_catalogVisibleCount) {
                    visible.append(pools[p].at(cursors[p]++));
                    ++chunk;
                    pushed = true;
                }
            }
            if (!pushed)
                break;
        }
        if (needle.isEmpty()) {
            int remoteExtra = 0;
            if (!m_flatpakUsingLocal && m_flatpakApiTotal > m_flatpakCatalog.size())
                remoteExtra += (m_flatpakApiTotal - m_flatpakCatalog.size());
            m_catalogTotalCount = loadedTotal + remoteExtra;
            if (!m_offlineMode)
                moreRemote = m_flatpakApiHasMore || m_aurCatalogHasMore || m_snapCatalogHasMore;
            else if (m_snapAvailable && m_snapServiceActive)
                moreRemote = m_snapCatalogHasMore;
        } else {
            m_catalogTotalCount = loadedTotal;
        }
    } else {
        const QVariantList *sourcePool = nullptr;
        if (src == QLatin1String("arch"))
            sourcePool = &m_archCatalog;
        else if (src == QLatin1String("apt"))
            sourcePool = &m_aptCatalog;
        else if (src == QLatin1String("dnf"))
            sourcePool = &m_dnfCatalog;
        else if (src == QLatin1String("zypper"))
            sourcePool = &m_zypperCatalog;
        else if (src == QLatin1String("flatpak"))
            sourcePool = &m_flatpakCatalog;
        else if (src == QLatin1String("aur"))
            sourcePool = &m_aurCatalog;
        else if (src == QLatin1String("mise"))
            sourcePool = &m_miseCatalog;
        else if (src == QLatin1String("snap"))
            sourcePool = &m_snapCatalog;

        const QVariantList matched = sourcePool ? filterPool(*sourcePool) : QVariantList();
        loadedTotal = matched.size();
        const qsizetype take = qMin<qsizetype>(m_catalogVisibleCount, matched.size());
        visible = matched.mid(0, take);

        if (needle.isEmpty()) {
            if (src == QLatin1String("flatpak") && !m_flatpakUsingLocal) {
                m_catalogTotalCount = qMax(loadedTotal, m_flatpakApiTotal);
                if (!m_offlineMode)
                    moreRemote = m_flatpakApiHasMore;
            } else {
                m_catalogTotalCount = loadedTotal;
                if (src == QLatin1String("aur") && !m_offlineMode)
                    moreRemote = m_aurCatalogHasMore;
                else if (src == QLatin1String("snap")
                         && (!m_offlineMode || (m_snapAvailable && m_snapServiceActive)))
                    moreRemote = m_snapCatalogHasMore;
            }
        } else {
            m_catalogTotalCount = loadedTotal;
        }
    }

    m_catalogHasMore = (visible.size() < loadedTotal) || moreRemote;
    annotateListWithInstalled(visible);
    m_catalogItems = visible;
    emit catalogChanged();
}

void StoreBackend::rebuildSearchView() {
    const qsizetype take = qMin<qsizetype>(m_searchVisibleCount, m_allSearchResults.size());
    QVariantList slice = m_allSearchResults.mid(0, take);
    annotateListWithInstalled(slice);
    m_searchResults = slice;
    emit searchChanged();
}

void StoreBackend::refreshInstalled() {
    const int token = ++m_installedToken;
    m_installedAccumulator.clear();
    m_orphanPackages.clear();
    m_installedPending = 0;

    if (m_archAvailable)
        ++m_installedPending;
    if (m_aptAvailable)
        ++m_installedPending;
    if (m_dnfAvailable)
        ++m_installedPending;
    if (m_zypperAvailable)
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
        rebuildCatalogView();
        if (!m_allSearchResults.isEmpty())
            rebuildSearchView();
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

    if (m_aptAvailable) {
        m_deps.runAsync(m_dpkgQueryBin,
                        {"-W", "-f=${db:Status-Abbrev}\t${Package}\t${Version}\t${Installed-Size}\t${Section}\t${binary:Summary}\n"},
                        [finishOne](const CommandResult &res) {
                            finishOne(res.exitCode == 0 ? parseDpkgInstalled(res.stdoutText) : QVariantList());
                        });
        if (!m_archAvailable && nativeSource() == QLatin1String("apt")) {
            m_deps.runAsync(m_aptGetBin, {"-s", "-o", "Debug::NoLocking=true", "autoremove"},
                            [this, token](const CommandResult &res) {
                                if (token != m_installedToken)
                                    return;
                                m_orphanPackages = res.exitCode == 0 ? parseAptOrphans(res.stdoutText) : QStringList();
                                emit installedChanged();
                            });
        }
    }

    if (m_dnfAvailable) {
        m_deps.runAsync(m_rpmBin,
                        {"-qa", "--qf", "%{NAME}\t%{EVR}\t%{SIZE}\t%{LICENSE}\t%{URL}\t%{VENDOR}\t%{SUMMARY}\n"},
                        [finishOne](const CommandResult &res) {
                            finishOne(res.exitCode == 0 ? parseRpmInstalled(res.stdoutText, QStringLiteral("dnf"))
                                                        : QVariantList());
                        });
        if (!m_archAvailable && nativeSource() == QLatin1String("dnf")) {
            QStringList args;
            if (m_offlineMode)
                args << QStringLiteral("-C");
            args << QStringLiteral("repoquery") << QStringLiteral("-q") << QStringLiteral("--unneeded")
                 << QStringLiteral("--qf") << QStringLiteral("%{name}\n");
            m_deps.runAsync(m_dnfBin, args,
                            [this, token](const CommandResult &res) {
                                if (token != m_installedToken)
                                    return;
                                QStringList orphans;
                                if (res.exitCode == 0) {
                                    for (const QString &line : res.stdoutText.split('\n', Qt::SkipEmptyParts)) {
                                        const QString pkg = line.trimmed();
                                        if (isValidPackageName(pkg) && !orphans.contains(pkg))
                                            orphans.append(pkg);
                                    }
                                }
                                m_orphanPackages = orphans;
                                emit installedChanged();
                            });
        }
    }

    if (m_zypperAvailable) {
        m_deps.runAsync(m_rpmBin,
                        {"-qa", "--qf", "%{NAME}\t%{EVR}\t%{SIZE}\t%{LICENSE}\t%{URL}\t%{VENDOR}\t%{SUMMARY}\n"},
                        [finishOne](const CommandResult &res) {
                            finishOne(res.exitCode == 0 ? parseRpmInstalled(res.stdoutText, QStringLiteral("zypper"))
                                                        : QVariantList());
                        });
        if (!m_archAvailable && nativeSource() == QLatin1String("zypper")) {
            m_deps.runAsync(m_zypperBin, {"--non-interactive", "--no-refresh", "packages", "--unneeded"},
                            [this, token](const CommandResult &res) {
                                if (token != m_installedToken)
                                    return;
                                m_orphanPackages = (res.exitCode == 0 || res.exitCode == 106)
                                                       ? parseZypperOrphans(res.stdoutText)
                                                       : QStringList();
                                emit installedChanged();
                            });
        }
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
    if (m_aptAvailable)
        ++m_updatesPending;
    if (m_dnfAvailable)
        ++m_updatesPending;
    if (m_zypperAvailable)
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

    if (m_aptAvailable) {
        const QString prog = !m_aptBin.isEmpty() ? m_aptBin : m_aptGetBin;
        const QStringList args = !m_aptBin.isEmpty()
                                     ? QStringList{"list", "--upgradable"}
                                     : QStringList{"-s", "-o", "Debug::NoLocking=true", "upgrade"};
        m_deps.runAsync(prog, args, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseAptUpdates(res.stdoutText) : QVariantList());
        });
    }

    if (m_dnfAvailable) {
        QStringList args;
        if (m_offlineMode)
            args << QStringLiteral("-C");
        args << QStringLiteral("check-update") << QStringLiteral("-q");
        m_deps.runAsync(m_dnfBin, args, [this, finishOne](const CommandResult &res) {
            const bool ok = res.exitCode == 0 || res.exitCode == 100;
            QVariantList parsed = ok ? parseDnfUpdates(res.stdoutText) : QVariantList();
            for (QVariant &entry : parsed) {
                QVariantMap m = entry.toMap();
                if (m.value("currentVersion").toString().isEmpty()) {
                    const QVariantMap inst = installedEntryFor(QStringLiteral("dnf"), m.value("name").toString());
                    if (!inst.isEmpty() && !inst.value("version").toString().isEmpty()) {
                        m.insert("currentVersion", inst.value("version"));
                        entry = m;
                    }
                }
            }
            finishOne(parsed);
        });
    }

    if (m_zypperAvailable) {
        m_deps.runAsync(m_zypperBin, {"--non-interactive", "--no-refresh", "list-updates"},
                        [finishOne](const CommandResult &res) {
                            finishOne((res.exitCode == 0 || res.exitCode == 106)
                                          ? parseZypperUpdates(res.stdoutText)
                                          : QVariantList());
                        });
    }

    if (m_flatpakAvailable) {
        QStringList flatArgs{QStringLiteral("remote-ls"), QStringLiteral("--updates"), QStringLiteral("--app")};
        if (m_offlineMode)
            flatArgs << QStringLiteral("--cached");
        flatArgs << QStringLiteral("--columns=name,application,version,origin");
        m_deps.runAsync(m_flatpakBin, flatArgs,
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
    m_allSearchResults.clear();
    m_searchResults.clear();
    m_searchVisibleCount = 60;
    emit searchChanged();
}

void StoreBackend::loadMoreSearch() {
    if (m_searchResults.size() >= m_allSearchResults.size())
        return;
    m_searchVisibleCount += 60;
    rebuildSearchView();
}

void StoreBackend::search(const QString &query, const QString &sourceFilter) {
    const QString cleanFilter = sourceFilter.trimmed();
    if (!cleanFilter.isEmpty() && m_sourceFilter != cleanFilter) {
        m_sourceFilter = cleanFilter;
        m_catalogVisibleCount = 48;
        emit sourceFilterChanged();
        rebuildCatalogView();
        ensureCatalogLoaded(m_sourceFilter);
    }
    const QString clean = query.trimmed();
    m_searchQuery = clean;

    const int token = ++m_searchToken;
    m_searchAccumulator.clear();

    if (clean.isEmpty()) {
        m_searchPending = 0;
        m_searching = false;
        m_lastSearchFilter.clear();
        m_allSearchResults.clear();
        m_searchResults.clear();
        m_searchVisibleCount = 60;
        emit searchChanged();
        return;
    }

    const QString filter = m_sourceFilter.isEmpty() ? QString("all") : m_sourceFilter;
    m_lastSearchFilter = filter;
    const bool wantArch = m_archAvailable && (filter == "all" || filter == "arch");
    const bool wantAur = m_aurAvailable && !m_offlineMode && (filter == "all" || filter == "aur");
    const bool wantApt = m_aptAvailable && (filter == "all" || filter == "apt");
    const bool wantDnf = m_dnfAvailable && (filter == "all" || filter == "dnf");
    const bool wantZypper = m_zypperAvailable && (filter == "all" || filter == "zypper");
    const bool wantFlatpak = m_flatpakAvailable && (filter == "all" || filter == "flatpak");
    const bool wantSnapCli = m_snapAvailable && (filter == "all" || filter == "snap");
    const bool wantSnapApi = !m_snapAvailable && !m_offlineMode && (filter == "all" || filter == "snap");
    const bool wantMise = m_miseAvailable && (filter == "all" || filter == "mise");

    m_searchPending = (wantArch ? 1 : 0) + (wantAur ? 1 : 0) + (wantApt ? 1 : 0) + (wantDnf ? 1 : 0)
                      + (wantZypper ? 1 : 0) + (wantFlatpak ? 1 : 0)
                      + ((wantSnapCli || wantSnapApi) ? 1 : 0) + (wantMise ? 1 : 0);
    m_searching = m_searchPending > 0;
    m_allSearchResults.clear();
    m_searchResults.clear();
    m_searchVisibleCount = 60;
    emit searchChanged();

    if (m_searchPending == 0)
        return;

    const QString queryLower = clean.toLower();
    auto finishOne = [this, token, queryLower](const QVariantList &batch) {
        if (token != m_searchToken)
            return;
        for (const QVariant &v : batch)
            m_searchAccumulator.append(v);
        --m_searchPending;
        if (m_searchPending < 0)
            m_searchPending = 0;

        QVariantList snapshot = m_searchAccumulator;
        annotateListWithInstalled(snapshot);
        std::sort(snapshot.begin(), snapshot.end(),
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
        if (snapshot.size() > 1000)
            snapshot.erase(snapshot.begin() + 1000, snapshot.end());
        m_allSearchResults = snapshot;
        if (m_searchVisibleCount < 60)
            m_searchVisibleCount = 60;
        m_searching = (m_searchPending > 0);
        rebuildSearchView();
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

    if (wantApt) {
        m_deps.runAsync(m_aptCacheBin, {"search", "--", clean}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseAptSearch(res.stdoutText) : QVariantList());
        });
    }

    if (wantDnf) {
        QStringList args;
        if (m_offlineMode)
            args << QStringLiteral("-C");
        args << QStringLiteral("search") << QStringLiteral("-q") << QStringLiteral("--") << clean;
        m_deps.runAsync(m_dnfBin, args, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseDnfSearch(res.stdoutText) : QVariantList());
        });
    }

    if (wantZypper) {
        m_deps.runAsync(m_zypperBin, {"--non-interactive", "--no-refresh", "search", "-t", "package", "--", clean},
                        [finishOne](const CommandResult &res) {
                            finishOne((res.exitCode == 0 || res.exitCode == 106)
                                          ? parseZypperSearch(res.stdoutText)
                                          : QVariantList());
                        });
    }

    if (wantFlatpak) {
        m_deps.runAsync(m_flatpakBin, {"search", "--columns=name,description,application,version,remotes", clean},
                        [finishOne](const CommandResult &res) {
                            finishOne(res.exitCode == 0 ? parseFlatpakSearch(res.stdoutText) : QVariantList());
                        });
    }

    if (wantSnapCli) {
        m_deps.runAsync(m_snapBin, {"find", clean}, [finishOne](const CommandResult &res) {
            finishOne(res.exitCode == 0 ? parseSnapSearch(res.stdoutText) : QVariantList());
        });
    } else if (wantSnapApi) {
        const QString url = QStringLiteral("https://api.snapcraft.io/v2/snaps/find?q=")
                            + QString::fromUtf8(QUrl::toPercentEncoding(clean))
                            + QStringLiteral("&fields=title,summary,version,publisher,media");
        m_deps.httpGet(url, [finishOne](const HttpResponse &res) {
            finishOne(res.errorText.isEmpty() && res.statusCode == 200 ? parseSnapcraftFind(res.body) : QVariantList());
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

    if (source == "apt" && m_aptAvailable) {
        const bool isInst = !installedEntryFor("apt", name).isEmpty();
        m_deps.runAsync(m_aptCacheBin, {"show", "--", name},
                        [this, token, mergeDetails, name, isInst](const CommandResult &res) {
                            if (token != m_detailsToken)
                                return;
                            const QVariantMap parsed = res.exitCode == 0 ? parseAptInfo(res.stdoutText, isInst) : QVariantMap();
                            if (!parsed.isEmpty() || !isInst) {
                                mergeDetails(parsed);
                                return;
                            }
                            m_deps.runAsync(m_dpkgQueryBin, {"-s", "--", name},
                                            [mergeDetails](const CommandResult &dpkgRes) {
                                                mergeDetails(dpkgRes.exitCode == 0 ? parseAptInfo(dpkgRes.stdoutText, true)
                                                                                   : QVariantMap());
                                            });
                        });
        return;
    }

    if (source == "dnf" && m_dnfAvailable) {
        const bool isInst = !installedEntryFor("dnf", name).isEmpty();
        if (isInst) {
            m_deps.runAsync(m_rpmBin, {"-qi", "--", name}, [mergeDetails](const CommandResult &res) {
                mergeDetails(res.exitCode == 0 ? parseDnfInfo(res.stdoutText, QStringLiteral("dnf"), true)
                                               : QVariantMap());
            });
        } else {
            QStringList args;
            if (m_offlineMode)
                args << QStringLiteral("-C");
            args << QStringLiteral("info") << QStringLiteral("-q") << QStringLiteral("--") << name;
            m_deps.runAsync(m_dnfBin, args, [mergeDetails](const CommandResult &res) {
                mergeDetails(res.exitCode == 0 ? parseDnfInfo(res.stdoutText, QStringLiteral("dnf"), false)
                                               : QVariantMap());
            });
        }
        return;
    }

    if (source == "zypper" && m_zypperAvailable) {
        const bool isInst = !installedEntryFor("zypper", name).isEmpty();
        if (isInst) {
            m_deps.runAsync(m_rpmBin, {"-qi", "--", name}, [mergeDetails](const CommandResult &res) {
                mergeDetails(res.exitCode == 0 ? parseDnfInfo(res.stdoutText, QStringLiteral("zypper"), true)
                                               : QVariantMap());
            });
        } else {
            m_deps.runAsync(m_zypperBin, {"--non-interactive", "--no-refresh", "info", "--", name},
                            [mergeDetails](const CommandResult &res) {
                                mergeDetails((res.exitCode == 0 || res.exitCode == 106)
                                                 ? parseZypperInfo(res.stdoutText, false)
                                                 : QVariantMap());
                            });
        }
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
                            : (source == "apt"
                                   ? "APT"
                                   : (source == "dnf"
                                          ? "DNF"
                                          : (source == "zypper"
                                                 ? "Zypper"
                                                 : (source == "flatpak"
                                                        ? "flathub"
                                                        : (source == "snap"
                                                               ? "snapcraft"
                                                               : (source == "mise" ? "mise" : "Arch")))))));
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
    } else if (source == "apt") {
        if (!m_aptAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "apt/pkexec");
            return;
        }
        if (aptMetadataStale()) {
            steps.append({m_pkexecBin,
                          {"/bin/sh", "-c",
                           "DEBIAN_FRONTEND=noninteractive \"$1\" update && DEBIAN_FRONTEND=noninteractive \"$1\" install -y -- \"$2\"",
                           "_", m_aptGetBin, name},
                          "Opro Store: Install " + name});
        } else {
            steps.append({m_pkexecBin,
                          {"env", "DEBIAN_FRONTEND=noninteractive", m_aptGetBin, "install", "-y", "--", name},
                          "Opro Store: Install " + name});
        }
    } else if (source == "dnf") {
        if (!m_dnfAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "dnf/pkexec");
            return;
        }
        steps.append({m_pkexecBin, {m_dnfBin, "install", "-y", "--", name}, "Opro Store: Install " + name});
    } else if (source == "zypper") {
        if (!m_zypperAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "zypper/pkexec");
            return;
        }
        steps.append({m_pkexecBin,
                      {m_zypperBin, "--non-interactive", "install", "--", name},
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
    } else if (source == "apt") {
        if (!m_aptAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "apt/pkexec");
            return;
        }
        steps.append({m_pkexecBin,
                      {"env", "DEBIAN_FRONTEND=noninteractive", m_aptGetBin, "remove", "-y", "--", name},
                      "Opro Store: Remove " + name});
    } else if (source == "dnf") {
        if (!m_dnfAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "dnf/pkexec");
            return;
        }
        steps.append({m_pkexecBin, {m_dnfBin, "remove", "-y", "--", name}, "Opro Store: Remove " + name});
    } else if (source == "zypper") {
        if (!m_zypperAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "zypper/pkexec");
            return;
        }
        steps.append({m_pkexecBin,
                      {m_zypperBin, "--non-interactive", "remove", "--", name},
                      "Opro Store: Remove " + name});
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
    } else if (source == "apt") {
        if (!m_aptAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "apt/pkexec");
            return;
        }
        if (aptMetadataStale()) {
            steps.append({m_pkexecBin,
                          {"/bin/sh", "-c",
                           "DEBIAN_FRONTEND=noninteractive \"$1\" update && DEBIAN_FRONTEND=noninteractive \"$1\" install --only-upgrade -y -- \"$2\"",
                           "_", m_aptGetBin, name},
                          "Opro Store: Update " + name});
        } else {
            steps.append({m_pkexecBin,
                          {"env", "DEBIAN_FRONTEND=noninteractive", m_aptGetBin, "install", "--only-upgrade", "-y", "--", name},
                          "Opro Store: Update " + name});
        }
    } else if (source == "dnf") {
        if (!m_dnfAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "dnf/pkexec");
            return;
        }
        steps.append({m_pkexecBin, {m_dnfBin, "upgrade", "-y", "--", name}, "Opro Store: Update " + name});
    } else if (source == "zypper") {
        if (!m_zypperAvailable || m_pkexecBin.isEmpty()) {
            setStatus("error", "backendMissing", "zypper/pkexec");
            return;
        }
        steps.append({m_pkexecBin,
                      {m_zypperBin, "--non-interactive", "update", "--", name},
                      "Opro Store: Update " + name});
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
    } else if (m_aptAvailable && !m_pkexecBin.isEmpty()) {
        steps.append({m_pkexecBin,
                      {"sh", "-c",
                       "DEBIAN_FRONTEND=noninteractive apt-get update && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y "
                       "-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"},
                      "Opro Store: Update system packages"});
    } else if (m_dnfAvailable && !m_pkexecBin.isEmpty()) {
        steps.append({m_pkexecBin, {m_dnfBin, "upgrade", "--refresh", "-y"}, "Opro Store: Update system packages"});
    } else if (m_zypperAvailable && !m_pkexecBin.isEmpty()) {
        const QString cmd = isOpenSuseTumbleweed() ? QStringLiteral("dup") : QStringLiteral("up");
        steps.append({m_pkexecBin,
                      {m_zypperBin, "--non-interactive", cmd},
                      "Opro Store: Update system packages"});
    }

    if (m_flatpakAvailable)
        steps.append({m_flatpakBin, {"update", "-y", "--noninteractive"}, {}});

    if (m_snapAvailable && !m_pkexecBin.isEmpty())
        steps.append({m_pkexecBin, {m_snapBin, "refresh"}, "Opro Store: Refresh snaps"});

    if (m_miseAvailable)
        steps.append({m_miseBin, {"upgrade", "--yes"}, {}});

    if (steps.isEmpty()) {
        setStatus("error", "backendMissing", "pacman/apt/dnf/zypper/flatpak/snap/mise");
        return;
    }

    startStepQueue("updateAll", "", steps, "updateAllOk", {});
}

void StoreBackend::enableFlatpak() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pkexec");
        return;
    }

    QList<CommandStep> steps;
    if (!m_flatpakAvailable) {
        QString script;
        if (m_archAvailable) {
            script = "pacman -S --noconfirm --needed flatpak && flatpak remote-add --if-not-exists flathub "
                     "https://dl.flathub.org/repo/flathub.flatpakrepo";
        } else if (m_aptAvailable) {
            script = "DEBIAN_FRONTEND=noninteractive apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y flatpak && "
                     "flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo";
        } else if (m_dnfAvailable) {
            steps.append({m_pkexecBin,
                          {"/bin/sh", "-c",
                           "\"$1\" install -y flatpak && flatpak remote-add --if-not-exists flathub "
                           "https://dl.flathub.org/repo/flathub.flatpakrepo",
                           "_", m_dnfBin},
                          "Opro Store: Enable Flatpak & Flathub"});
            startStepQueue("enableFlatpak", "Flatpak", steps, "enableFlatpakOk", {});
            return;
        } else if (m_zypperAvailable) {
            script = "zypper --non-interactive install flatpak && flatpak remote-add --if-not-exists flathub "
                     "https://dl.flathub.org/repo/flathub.flatpakrepo";
        } else {
            setStatus("error", "backendMissing", "flatpak");
            return;
        }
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
    if (m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pkexec");
        return;
    }

    QList<CommandStep> steps;
    if (!m_snapAvailable) {
        if (m_aurAvailable) {
            const bool isParu = m_aurHelper.endsWith("/paru") || m_aurHelper == "paru";
            const QStringList aurArgs = isParu
                                            ? QStringList{"-S", "--noconfirm", "--needed", "--skipreview", "--sudo", "pkexec", "--",
                                                          "snapd"}
                                            : QStringList{"-S", "--noconfirm", "--needed", "--answerdiff", "None", "--answerclean",
                                                          "None", "--answeredit", "None", "--sudo", "pkexec", "--sudoflags", "",
                                                          "--", "snapd"};
            steps.append({m_aurHelper, aurArgs, {}});
            steps.append({m_pkexecBin,
                          {"sh", "-c",
                           "systemctl enable --now snapd.socket && (systemctl enable --now snapd.apparmor.service 2>/dev/null || true) && ln -sfn /var/lib/snapd/snap /snap"},
                          "Opro Store: Enable snapd socket"});
        } else if (m_archAvailable) {
            setStatus("error", "aurRequiredForSnap");
            return;
        } else if (m_aptAvailable) {
            steps.append({m_pkexecBin,
                          {"sh", "-c",
                           "DEBIAN_FRONTEND=noninteractive apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y snapd && "
                           "systemctl enable --now snapd.socket && (systemctl enable --now snapd.apparmor.service 2>/dev/null || true) && "
                           "ln -sfn /var/lib/snapd/snap /snap"},
                          "Opro Store: Install & enable Snap (snapd)"});
        } else if (m_dnfAvailable) {
            steps.append({m_pkexecBin,
                          {"/bin/sh", "-c",
                           "\"$1\" install -y snapd && systemctl enable --now snapd.socket && ln -sfn /var/lib/snapd/snap /snap",
                           "_", m_dnfBin},
                          "Opro Store: Install & enable Snap (snapd)"});
        } else {
            setStatus("error", "backendMissing", "snapd");
            return;
        }
    } else {
        steps.append({m_pkexecBin,
                      {"sh", "-c",
                       "systemctl enable --now snapd.socket && (systemctl enable --now snapd.apparmor.service 2>/dev/null || true) && ln -sfn /var/lib/snapd/snap /snap"},
                      "Opro Store: Enable snapd socket"});
    }

    startStepQueue("enableSnap", "Snap", steps, "enableSnapOk", {});
}

void StoreBackend::enableMise() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pkexec");
        return;
    }
    QList<CommandStep> steps;
    if (m_archAvailable) {
        steps.append({m_pkexecBin,
                      {m_pacmanBin, "-S", "--noconfirm", "--needed", "mise"},
                      "Opro Store: Install Mise runtime manager"});
    } else if (m_zypperAvailable) {
        steps.append({m_pkexecBin,
                      {m_zypperBin, "--non-interactive", "install", "mise"},
                      "Opro Store: Install Mise runtime manager"});
    } else {
        setStatus("error", "backendMissing", "mise");
        return;
    }
    startStepQueue("enableMise", "Mise", steps, "enableMiseOk", {});
}

bool StoreBackend::canLaunchPackage(const QString &source, const QString &name, const QString &iconHint) const {
    if (!isValidPackageName(name))
        return false;
    if (source == QLatin1String("flatpak"))
        return m_flatpakAvailable;
    if (source == QLatin1String("snap"))
        return m_snapAvailable;
    if (isNativeSystemSource(source) || source == QLatin1String("aur"))
        return m_iconResolver && !m_iconResolver->resolveDesktopId(source, name, iconHint).isEmpty();
    return false;
}

bool StoreBackend::launchPackage(const QString &source, const QString &name, const QString &iconHint) {
    if (!canLaunchPackage(source, name, iconHint))
        return false;
    if (source == QLatin1String("flatpak"))
        return QProcess::startDetached(m_flatpakBin, {QStringLiteral("run"), name});
    if (source == QLatin1String("snap"))
        return QProcess::startDetached(m_snapBin, {QStringLiteral("run"), name});
    const QString desktopId = m_iconResolver->resolveDesktopId(source, name, iconHint);
    if (desktopId.isEmpty() || desktopId.contains(QLatin1String("..")) || desktopId.contains('/'))
        return false;
    const QString desktopFile = desktopId.endsWith(QLatin1String(".desktop"), Qt::CaseInsensitive)
                                    ? desktopId
                                    : (desktopId + QStringLiteral(".desktop"));
    const QString uwsm = m_deps.findExecutable(QStringLiteral("uwsm-app"));
    const QString gtkLaunch = m_deps.findExecutable(QStringLiteral("gtk-launch"));
    if (!uwsm.isEmpty() && !gtkLaunch.isEmpty())
        return QProcess::startDetached(uwsm, {QStringLiteral("--"), gtkLaunch, QStringLiteral("--"), desktopFile});
    if (!gtkLaunch.isEmpty())
        return QProcess::startDetached(gtkLaunch, {desktopFile});
    return false;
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
    if (m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pkexec");
        return;
    }

    QList<CommandStep> steps;
    if (m_archAvailable) {
        QStringList args{m_pacmanBin, "-Rns", "--noconfirm", "--"};
        for (const QString &pkg : std::as_const(m_orphanPackages)) {
            if (!isValidPackageName(pkg)) {
                setStatus("error", "invalidPkg", pkg);
                return;
            }
            args.append(pkg);
        }
        steps.append({m_pkexecBin, args, "Opro Store: Remove orphan packages"});
    } else if (m_aptAvailable) {
        steps.append({m_pkexecBin,
                      {"env", "DEBIAN_FRONTEND=noninteractive", m_aptGetBin, "autoremove", "-y"},
                      "Opro Store: Remove orphan packages"});
    } else if (m_dnfAvailable) {
        steps.append({m_pkexecBin, {m_dnfBin, "autoremove", "-y"}, "Opro Store: Remove orphan packages"});
    } else if (m_zypperAvailable) {
        QStringList args{m_zypperBin, "--non-interactive", "remove", "--clean-deps", "--"};
        for (const QString &pkg : std::as_const(m_orphanPackages)) {
            if (!isValidPackageName(pkg)) {
                setStatus("error", "invalidPkg", pkg);
                return;
            }
            args.append(pkg);
        }
        steps.append({m_pkexecBin, args, "Opro Store: Remove orphan packages"});
    } else {
        setStatus("error", "backendMissing", "pacman/apt/dnf/zypper");
        return;
    }

    startStepQueue("cleanOrphans", QString::number(m_orphanPackages.size()), steps, "cleanOrphansOk",
                   QString::number(m_orphanPackages.size()));
}

void StoreBackend::cleanCache() {
    if (m_operationRunning) {
        setStatus("info", "busy");
        return;
    }
    if (m_pkexecBin.isEmpty()) {
        setStatus("error", "backendMissing", "pkexec");
        return;
    }

    QList<CommandStep> steps;
    if (m_archAvailable) {
        if (!m_paccacheBin.isEmpty())
            steps.append({m_pkexecBin, {m_paccacheBin, "-rk2"}, "Opro Store: Clean package cache"});
        else
            steps.append({m_pkexecBin, {m_pacmanBin, "-Sc", "--noconfirm"}, "Opro Store: Clean package cache"});
    } else if (m_aptAvailable) {
        steps.append({m_pkexecBin, {m_aptGetBin, "autoclean"}, "Opro Store: Clean package cache"});
    } else if (m_dnfAvailable) {
        steps.append({m_pkexecBin, {m_dnfBin, "clean", "packages"}, "Opro Store: Clean package cache"});
    } else if (m_zypperAvailable) {
        steps.append({m_pkexecBin,
                      {m_zypperBin, "--non-interactive", "clean", "--packages"},
                      "Opro Store: Clean package cache"});
    } else {
        setStatus("error", "backendMissing", "pacman/apt/dnf/zypper");
        return;
    }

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

    const QString stepProgram = step.program;
    m_deps.runStreaming(
        step.program, step.args, [this](const QString &line) { appendLogLine(line); },
        [this, stepProgram](int code, const QString &err) {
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
            const QString tail = m_operationLog.right(400);
            const bool isPolkitCancel = (stepProgram == m_pkexecBin && (code == 126 || code == 127))
                || tail.contains(QLatin1String("Not authorized"), Qt::CaseInsensitive)
                || tail.contains(QLatin1String("Request dismissed"), Qt::CaseInsensitive);
            if (m_operationCancelled || isPolkitCancel)
                setStatus("info", "opCancelled");
            else
                setStatus("error", "opFailed", OproErrors::humanizeCommandError(code, err, tail, QString(), false, stepProgram));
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
    const bool showArch = m_archAvailable || m_aurAvailable
                          || (!m_aptAvailable && !m_dnfAvailable && !m_zypperAvailable);
    const QString preferredNative = nativeSource();
    QStringList promoOrder;
    if (!preferredNative.isEmpty())
        promoOrder.append(preferredNative);
    promoOrder << QStringLiteral("flatpak") << QStringLiteral("mise") << QStringLiteral("snap");

    QVariantList projected;
    projected.reserve(m_baseCuratedApps.size());
    for (const QVariant &entryVar : std::as_const(m_baseCuratedApps)) {
        QVariantMap app = entryVar.toMap();
        const QString baseSource = app.value("source").toString();
        const QString baseName = app.value("name").toString();
        const QString baseRepo = app.value("repo").toString();
        const QVariantList baseAlts = app.value("alternatives").toList();

        QVariantList filteredAlts;
        for (const QVariant &altVar : baseAlts) {
            const QVariantMap alt = altVar.toMap();
            const QString s = alt.value("source").toString();
            if ((s == QLatin1String("arch") || s == QLatin1String("aur")) && !showArch)
                continue;
            if (s == QLatin1String("apt") && !m_aptAvailable)
                continue;
            if (s == QLatin1String("dnf") && !m_dnfAvailable)
                continue;
            if (s == QLatin1String("zypper") && !m_zypperAvailable)
                continue;
            filteredAlts.append(alt);
        }

        if (!m_archAvailable && (baseSource == QLatin1String("arch") || baseSource == QLatin1String("aur"))) {
            bool promoted = false;
            for (const QString &pref : std::as_const(promoOrder)) {
                for (const QVariant &altVar : std::as_const(filteredAlts)) {
                    const QVariantMap alt = altVar.toMap();
                    if (alt.value("source").toString() == pref) {
                        app.insert("source", alt.value("source"));
                        app.insert("name", alt.value("name"));
                        app.insert("repo", alt.value("repo"));
                        promoted = true;
                        break;
                    }
                }
                if (promoted)
                    break;
            }
            if (!promoted) {
                app.insert("source", baseSource);
                app.insert("name", baseName);
                app.insert("repo", baseRepo);
            }
        }

        if (filteredAlts.isEmpty())
            filteredAlts.append(makeAlt(baseSource, baseName, baseRepo));

        bool found = false;
        QString instSource;
        QString instName;
        QVariantList updatedAlts;
        updatedAlts.reserve(filteredAlts.size());
        for (const QVariant &altVar : std::as_const(filteredAlts)) {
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
        projected.append(app);
    }
    m_curatedApps = std::move(projected);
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
