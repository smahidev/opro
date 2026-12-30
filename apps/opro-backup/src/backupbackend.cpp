#include "backupbackend.h"
#include "humanerrors.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryDir>

#include <algorithm>
#include <memory>

namespace {
QString expandTilde(const QString &path, const QString &homeDir) {
    const QString trimmed = path.trimmed();
    if (trimmed == QLatin1String("~"))
        return homeDir;
    if (trimmed.startsWith(QLatin1String("~/")))
        return homeDir + trimmed.mid(1);
    return trimmed;
}

void copyDirectoryFilesFiltered(const QString &srcRoot, const QString &dstRoot,
                                const QString &archivePrefix, QStringList &recordedFiles) {
    const QDir srcDir(srcRoot);
    if (!srcDir.exists())
        return;

    const QFileInfoList entries = srcDir.entryInfoList(
        QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks, QDir::Name);
    for (const QFileInfo &info : entries) {
        const QString name = info.fileName();
        if (name == QLatin1String(".git") || name == QLatin1String("cache")
            || name == QLatin1String("__pycache__") || name.contains(QStringLiteral(".bak."))) {
            continue;
        }
        const QString dstPath = dstRoot + QLatin1Char('/') + name;
        const QString relArchive = archivePrefix + QLatin1Char('/') + name;
        if (info.isDir()) {
            copyDirectoryFilesFiltered(info.absoluteFilePath(), dstPath, relArchive, recordedFiles);
        } else if (info.isFile()) {
            QDir().mkpath(QFileInfo(dstPath).absolutePath());
            if (QFile::copy(info.absoluteFilePath(), dstPath))
                recordedFiles.append(relArchive);
        }
    }
}

bool removeDirectoryRecursive(const QString &path) {
    QDir dir(path);
    if (!dir.exists())
        return true;
    return dir.removeRecursively();
}

QString formatRunnerError(const BackupBackend::CommandResult &res, const QString &programHint = {}) {
    return OproErrors::humanizeCommandError(res.exitCode, res.stdErr, res.stdOut, res.errorString, false, programHint);
}

QStringList tarCompressFlag(const QString &archivePath) {
    return archivePath.endsWith(QLatin1String(".tar.zst"))
        ? QStringList{QStringLiteral("--zstd")}
        : QStringList{QStringLiteral("-z")};
}
} // namespace

BackupBackend::Dependencies BackupBackend::defaultDependencies() {
    Dependencies d;
    const QString home = QDir::homePath();
    const QString xdgConfig = qEnvironmentVariable("XDG_CONFIG_HOME", home + QStringLiteral("/.config"));
    const QString xdgData = qEnvironmentVariable("XDG_DATA_HOME", home + QStringLiteral("/.local/share"));
    const QString envCfg = qEnvironmentVariable("OPRO_CONFIG_DIR");
    const bool hasOmarchy = QFileInfo::exists(QStringLiteral("/usr/share/omarchy"))
        && qEnvironmentVariable("OPRO_FORCE_NO_OMARCHY") != QLatin1String("1");
    d.configDir = !envCfg.isEmpty() ? envCfg : (xdgConfig + (hasOmarchy ? QStringLiteral("/omarchy") : QStringLiteral("/opro")));
    d.hyprDir = xdgConfig + QStringLiteral("/hypr");
    d.homeDir = home;
    d.backupDir = xdgData + QStringLiteral("/opro/backups");
    d.snapperConfigsDir = QStringLiteral("/etc/snapper/configs");
    d.bootStoreDir = QStringLiteral("/var/lib/omarchy/boot");
    d.procCmdlinePath = QStringLiteral("/proc/cmdline");
    d.systemdUserDir = xdgConfig + QStringLiteral("/systemd/user");
    const QString localBin = home + QStringLiteral("/.local/bin/opro-backup");
    d.selfBinary = QFileInfo::exists(localBin) ? localBin : QStringLiteral("opro-backup");
    d.autoLoad = true;
    return d;
}

BackupBackend::BackupBackend(QObject *parent)
    : BackupBackend(defaultDependencies(), parent) {
}

BackupBackend::BackupBackend(const Dependencies &deps, QObject *parent)
    : QObject(parent)
    , m_deps(deps) {
    if (m_deps.homeDir.isEmpty())
        m_deps.homeDir = QDir::homePath();
    if (m_deps.configDir.isEmpty())
        m_deps.configDir = m_deps.homeDir + QStringLiteral("/.config/omarchy");
    if (m_deps.hyprDir.isEmpty())
        m_deps.hyprDir = m_deps.homeDir + QStringLiteral("/.config/hypr");
    if (m_deps.backupDir.isEmpty())
        m_deps.backupDir = m_deps.homeDir + QStringLiteral("/.local/share/opro/backups");
    if (m_deps.snapperConfigsDir.isEmpty())
        m_deps.snapperConfigsDir = QStringLiteral("/etc/snapper/configs");
    if (m_deps.bootStoreDir.isEmpty())
        m_deps.bootStoreDir = QStringLiteral("/var/lib/omarchy/boot");
    if (m_deps.procCmdlinePath.isEmpty())
        m_deps.procCmdlinePath = QStringLiteral("/proc/cmdline");
    if (m_deps.systemdUserDir.isEmpty())
        m_deps.systemdUserDir = m_deps.homeDir + QStringLiteral("/.config/systemd/user");
    if (m_deps.selfBinary.isEmpty())
        m_deps.selfBinary = QStringLiteral("opro-backup");

    if (!m_deps.findExecutable)
        m_deps.findExecutable = [](const QString &name) { return QStandardPaths::findExecutable(name); };

    m_rsyncAvailable = !m_deps.findExecutable(QStringLiteral("rsync")).isEmpty();
    m_snapperAvailable = !m_deps.findExecutable(QStringLiteral("snapper")).isEmpty();

    if (m_deps.autoLoad)
        refreshAll();
}

BackupBackend::~BackupBackend() = default;

QString BackupBackend::readTextFile(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.readAll());
}

bool BackupBackend::writeTextAtomic(const QString &path, const QByteArray &data, QString *errorOut) {
    const QFileInfo info(path);
    if (!QDir().mkpath(info.absolutePath())) {
        if (errorOut)
            *errorOut = QStringLiteral("Could not create directory: %1").arg(info.absolutePath());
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

void BackupBackend::setActiveTab(const QString &tab) {
    if (m_activeTab == tab)
        return;
    static const QStringList valid = {
        QStringLiteral("overview"), QStringLiteral("snapshots"), QStringLiteral("desktop"), QStringLiteral("sync")
    };
    if (!valid.contains(tab))
        return;
    m_activeTab = tab;
    emit navigationChanged();
}

void BackupBackend::setLogDrawerOpen(bool open) {
    if (m_logDrawerOpen == open)
        return;
    m_logDrawerOpen = open;
    emit logChanged();
}

void BackupBackend::appendLog(const QString &chunk) {
    if (chunk.isEmpty())
        return;
    m_liveLogText += chunk;
    if (m_liveLogText.size() > 64000)
        m_liveLogText = m_liveLogText.right(48000);
    emit logChanged();
}

void BackupBackend::clearLiveLog() {
    if (m_liveLogText.isEmpty())
        return;
    m_liveLogText.clear();
    emit logChanged();
}

void BackupBackend::setBusy(bool value) {
    if (m_busy == value)
        return;
    m_busy = value;
    emit busyChanged();
}

void BackupBackend::setBanner(const QString &text, bool isError) {
    m_statusBanner = text;
    m_statusBannerError = isError;
    emit bannerChanged();
}

void BackupBackend::clearBanner() {
    if (m_statusBanner.isEmpty() && !m_statusBannerError)
        return;
    m_statusBanner.clear();
    m_statusBannerError = false;
    emit bannerChanged();
}

void BackupBackend::showNotice(const QString &message, bool isError) {
    if (!message.trimmed().isEmpty())
        setBanner(message, isError);
}

void BackupBackend::setActiveSnapperConfig(const QString &config) {
    if (!isValidSnapperConfig(config) || m_activeSnapperConfig == config)
        return;
    m_activeSnapperConfig = config;
    emit snapshotsChanged();
    if (!m_demoMode)
        refreshSnapshots(false);
}

void BackupBackend::setSnapshotFilter(const QString &filter) {
    if (m_snapshotFilter == filter)
        return;
    m_snapshotFilter = filter;
    emit snapshotFilterChanged();
    rebuildFilteredSnapshots();
}

void BackupBackend::setBackupFilter(const QString &filter) {
    if (m_backupFilter == filter)
        return;
    m_backupFilter = filter;
    emit backupFilterChanged();
    rebuildFilteredBackups();
}

void BackupBackend::runCommand(const QString &program, const QStringList &args, bool holdLock,
                               std::function<void(const QString &)> onOutput,
                               std::function<void(const CommandResult &)> onFinished) {
    if (m_deps.runAsync) {
        m_deps.runAsync(program, args, std::move(onOutput), std::move(onFinished));
        return;
    }

    auto *proc = new QProcess(this);
    auto done = std::make_shared<bool>(false);
    auto locker = holdLock ? std::make_shared<QEventLoopLocker>() : std::shared_ptr<QEventLoopLocker>();
    auto capturedOut = std::make_shared<QString>();
    auto capturedErr = std::make_shared<QString>();

    connect(proc, &QProcess::readyReadStandardOutput, this, [proc, onOutput, capturedOut]() {
        const QString chunk = QString::fromUtf8(proc->readAllStandardOutput());
        capturedOut->append(chunk);
        if (onOutput)
            onOutput(chunk);
    });
    connect(proc, &QProcess::readyReadStandardError, this, [proc, onOutput, capturedErr]() {
        const QString chunk = QString::fromUtf8(proc->readAllStandardError());
        capturedErr->append(chunk);
        if (onOutput)
            onOutput(chunk);
    });
    connect(proc, &QProcess::finished, this,
            [proc, done, locker, capturedOut, capturedErr, onFinished](int code, QProcess::ExitStatus status) {
                if (*done)
                    return;
                *done = true;
                capturedOut->append(QString::fromUtf8(proc->readAllStandardOutput()));
                capturedErr->append(QString::fromUtf8(proc->readAllStandardError()));
                CommandResult res;
                res.exitCode = (status == QProcess::NormalExit) ? code : -1;
                res.stdOut = *capturedOut;
                res.stdErr = *capturedErr;
                proc->deleteLater();
                if (onFinished)
                    onFinished(res);
            });
    connect(proc, &QProcess::errorOccurred, this,
            [proc, done, locker, capturedOut, capturedErr, onFinished](QProcess::ProcessError) {
                if (*done || proc->state() != QProcess::NotRunning)
                    return;
                *done = true;
                CommandResult res;
                res.exitCode = -1;
                res.stdOut = *capturedOut + QString::fromUtf8(proc->readAllStandardOutput());
                res.stdErr = *capturedErr + QString::fromUtf8(proc->readAllStandardError());
                res.errorString = proc->errorString();
                proc->deleteLater();
                if (onFinished)
                    onFinished(res);
            });
    proc->start(program, args);
}

// =============================================================================
// PURE VALIDATORS & PARSERS
// =============================================================================

bool BackupBackend::isValidSnapperConfig(const QString &name) {
    static const QRegularExpression re(QStringLiteral("^[A-Za-z0-9._-]+$"));
    return !name.isEmpty() && re.match(name).hasMatch();
}

bool BackupBackend::isValidSnapshotNumber(int num) {
    return num > 0;
}

QString BackupBackend::sanitizeBackupLabel(const QString &label) {
    QString clean = label.trimmed().toLower();
    clean.replace(QRegularExpression(QStringLiteral("[^a-z0-9._-]+")), QStringLiteral("-"));
    clean.remove(QRegularExpression(QStringLiteral("^-+|-+$")));
    if (clean.isEmpty())
        clean = QStringLiteral("manual");
    return clean.left(48);
}

bool BackupBackend::isSafeArchiveEntry(const QString &entry) {
    QString e = entry.trimmed();
    while (e.startsWith(QLatin1String("./")))
        e = e.mid(2);
    if (e.isEmpty() || e == QLatin1String("."))
        return true;
    if (e.endsWith('/'))
        e.chop(1);
    if (e.isEmpty() || e.startsWith('/') || e.contains('\\'))
        return false;
    const QStringList parts = e.split('/', Qt::SkipEmptyParts);
    if (parts.isEmpty() || parts.contains(QStringLiteral("..")) || parts.contains(QStringLiteral(".")))
        return false;
    const QString top = parts.first();
    return top == QLatin1String("manifest.json")
        || top == QLatin1String("omarchy")
        || top == QLatin1String("hypr")
        || top == QLatin1String("terminals")
        || top == QLatin1String("home");
}

bool BackupBackend::isValidSyncPair(const QString &source, const QString &destination) {
    const QString src = QDir::cleanPath(source.trimmed());
    const QString dst = QDir::cleanPath(destination.trimmed());
    if (src.isEmpty() || dst.isEmpty() || !src.startsWith('/') || !dst.startsWith('/'))
        return false;
    if (src == dst || src == QLatin1String("/") || dst == QLatin1String("/"))
        return false;
    if (dst.startsWith(src + QLatin1Char('/')))
        return false;
    return true;
}

QVariantMap BackupBackend::parseSnapperConfigFile(const QString &text, const QString &name) {
    QVariantMap out;
    out.insert(QStringLiteral("name"), name);
    out.insert(QStringLiteral("subvolume"), QStringLiteral("/"));
    out.insert(QStringLiteral("fstype"), QStringLiteral("btrfs"));
    out.insert(QStringLiteral("numberLimit"), 5);
    out.insert(QStringLiteral("timelineCreate"), false);

    static const QRegularExpression lineRe(QStringLiteral("^([A-Z0-9_]+)=\"?([^\"]*)\"?$"));
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &raw : lines) {
        const QString trimmed = raw.trimmed();
        if (trimmed.isEmpty() || trimmed.startsWith('#'))
            continue;
        const auto m = lineRe.match(trimmed);
        if (!m.hasMatch())
            continue;
        const QString k = m.captured(1);
        const QString v = m.captured(2);
        if (k == QLatin1String("SUBVOLUME"))
            out.insert(QStringLiteral("subvolume"), v);
        else if (k == QLatin1String("FSTYPE"))
            out.insert(QStringLiteral("fstype"), v);
        else if (k == QLatin1String("NUMBER_LIMIT"))
            out.insert(QStringLiteral("numberLimit"), v.toInt());
        else if (k == QLatin1String("TIMELINE_CREATE"))
            out.insert(QStringLiteral("timelineCreate"), v.compare(QLatin1String("yes"), Qt::CaseInsensitive) == 0);
    }
    return out;
}

int BackupBackend::parseBootedSnapshotFromCmdline(const QString &cmdline) {
    static const QRegularExpression re(QStringLiteral("subvol=[^ ,]*/\\.snapshots/(\\d+)/snapshot"));
    const auto m = re.match(cmdline);
    return m.hasMatch() ? m.captured(1).toInt() : 0;
}

QVariantList BackupBackend::parseSnapperListJson(const QByteArray &json, int bootedNum) {
    const QJsonDocument doc = QJsonDocument::fromJson(json);
    QJsonArray arr;
    if (doc.isArray()) {
        arr = doc.array();
    } else if (doc.isObject()) {
        const QJsonObject obj = doc.object();
        for (auto it = obj.begin(); it != obj.end(); ++it) {
            if (it.value().isArray()) {
                arr = it.value().toArray();
                break;
            }
        }
    }

    QVariantList out;
    for (const QJsonValue &val : arr) {
        const QJsonObject o = val.toObject();
        const int num = o.value(QStringLiteral("number")).toInt(-1);
        if (num <= 0)
            continue;
        QVariantMap item;
        item.insert(QStringLiteral("number"), num);
        item.insert(QStringLiteral("type"), o.value(QStringLiteral("type")).toString(QStringLiteral("single")));
        const int preNum = o.contains(QStringLiteral("pre-number"))
            ? o.value(QStringLiteral("pre-number")).toInt(0)
            : o.value(QStringLiteral("preNumber")).toInt(0);
        item.insert(QStringLiteral("preNumber"), preNum);
        item.insert(QStringLiteral("date"), o.value(QStringLiteral("date")).toString());
        item.insert(QStringLiteral("user"), o.value(QStringLiteral("user")).toString(QStringLiteral("root")));
        item.insert(QStringLiteral("cleanup"), o.value(QStringLiteral("cleanup")).toString());
        item.insert(QStringLiteral("description"), o.value(QStringLiteral("description")).toString());
        item.insert(QStringLiteral("isBooted"), bootedNum > 0 && num == bootedNum);
        out.append(item);
    }

    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("number")).toInt()
            > b.toMap().value(QStringLiteral("number")).toInt();
    });
    return out;
}

QString BackupBackend::parseSnapperStatusOutput(const QString &text) {
    int added = 0;
    int removed = 0;
    int modified = 0;
    const QStringList lines = text.split('\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        if (line.startsWith('+'))
            ++added;
        else if (line.startsWith('-'))
            ++removed;
        else if (line.startsWith('c'))
            ++modified;
    }
    if (lines.isEmpty())
        return QStringLiteral("No filesystem changes between snapshot and live root.");
    const QString summary = QStringLiteral("Summary: %1 modified, %2 added, %3 deleted\n\n")
                                .arg(modified)
                                .arg(added)
                                .arg(removed);
    return summary + lines.mid(0, 400).join('\n');
}

QStringList BackupBackend::buildRsyncArgs(const QVariantMap &job, bool dryRun) {
    QString src = job.value(QStringLiteral("source")).toString().trimmed();
    const QString dst = job.value(QStringLiteral("destination")).toString().trimmed();
    if (!src.endsWith('/'))
        src += QLatin1Char('/');

    QStringList args{QStringLiteral("-avh"), QStringLiteral("--stats")};
    if (dryRun)
        args << QStringLiteral("--dry-run");
    if (job.value(QStringLiteral("mirrorDelete")).toBool())
        args << QStringLiteral("--delete");
    if (job.value(QStringLiteral("excludeCaches"), true).toBool()) {
        args << QStringLiteral("--exclude=.cache/")
             << QStringLiteral("--exclude=build/")
             << QStringLiteral("--exclude=CMakeFiles/")
             << QStringLiteral("--exclude=node_modules/")
             << QStringLiteral("--exclude=__pycache__/");
    }
    args << src << dst;
    return args;
}

// =============================================================================
// STATE LOADING & SNAPPER
// =============================================================================

void BackupBackend::scanSnapperConfigs() {
    QVariantList list;
    const QDir dir(m_deps.snapperConfigsDir);
    if (dir.exists()) {
        const QStringList files = dir.entryList(QDir::Files | QDir::Readable, QDir::Name);
        for (const QString &name : files) {
            if (!isValidSnapperConfig(name))
                continue;
            list.append(parseSnapperConfigFile(readTextFile(dir.filePath(name)), name));
        }
    }
    m_snapperConfigs = list;
    if (!list.isEmpty()) {
        bool hasCur = false;
        for (const QVariant &v : list) {
            if (v.toMap().value(QStringLiteral("name")).toString() == m_activeSnapperConfig) {
                hasCur = true;
                break;
            }
        }
        if (!hasCur)
            m_activeSnapperConfig = list.first().toMap().value(QStringLiteral("name")).toString();
    }
}

void BackupBackend::detectBootBackend() {
    m_bootedSnapshot = parseBootedSnapshotFromCmdline(readTextFile(m_deps.procCmdlinePath));
    if (QFileInfo::exists(QStringLiteral("/usr/lib/snapper/plugins/20-omarchy-boot"))
        && QDir(m_deps.bootStoreDir).exists()) {
        m_bootBackend = QStringLiteral("systemd-boot");
    } else {
        m_bootBackend = QStringLiteral("limine");
    }
}

void BackupBackend::refreshAll() {
    m_demoMode = false;
    scanSnapperConfigs();
    detectBootBackend();
    loadScheduleState();
    loadSyncJobs();
    refreshConfigBackups();
    if (m_snapperAvailable && !m_snapperConfigs.isEmpty())
        refreshSnapshots(false);
    else
        emit snapshotsChanged();
}

void BackupBackend::refreshSnapshots(bool elevated) {
    if (!isValidSnapperConfig(m_activeSnapperConfig))
        return;

    setBusy(true);
    m_snapshotNotice.clear();
    const QString prog = elevated ? QStringLiteral("pkexec") : QStringLiteral("snapper");
    const QStringList args = elevated
        ? QStringList{QStringLiteral("snapper"), QStringLiteral("-c"), m_activeSnapperConfig, QStringLiteral("--jsonout"), QStringLiteral("list")}
        : QStringList{QStringLiteral("-c"), m_activeSnapperConfig, QStringLiteral("--jsonout"), QStringLiteral("list")};

    runCommand(prog, args, elevated, nullptr, [this, elevated](const CommandResult &res) {
        if (m_demoMode)
            return;
        setBusy(false);
        if (res.exitCode == 0 && !res.stdOut.trimmed().isEmpty()) {
            m_allSnapshots = parseSnapperListJson(res.stdOut.toUtf8(), m_bootedSnapshot);
            m_snapshotsLocked = false;
            m_snapshotNotice.clear();
        } else {
            m_snapshotsLocked = !elevated;
            m_snapshotNotice = elevated
                ? formatRunnerError(res)
                : tr("Snapshot listing requires administrator unlock or a running snapper DBus service.");
        }
        rebuildFilteredSnapshots();
    });
}

void BackupBackend::rebuildFilteredSnapshots() {
    const QString q = m_snapshotFilter.trimmed().toLower();
    QVariantList filtered;
    for (const QVariant &v : m_allSnapshots) {
        const QVariantMap m = v.toMap();
        if (!q.isEmpty()) {
            const QString hay = QStringLiteral("%1 %2 %3 %4")
                                    .arg(QString::number(m.value(QStringLiteral("number")).toInt()),
                                         m.value(QStringLiteral("description")).toString(),
                                         m.value(QStringLiteral("date")).toString(),
                                         m.value(QStringLiteral("cleanup")).toString())
                                    .toLower();
            if (!hay.contains(q))
                continue;
        }
        filtered.append(m);
    }
    m_filteredSnapshots = filtered;
    emit snapshotsChanged();
}

void BackupBackend::createSystemSnapshot(const QString &description) {
    if (!isValidSnapperConfig(m_activeSnapperConfig)) {
        setBanner(tr("Invalid snapper configuration: %1").arg(m_activeSnapperConfig), true);
        return;
    }
    QString cleanDesc = description.trimmed();
    cleanDesc.remove('\n').remove('\r');
    if (cleanDesc.isEmpty())
        cleanDesc = QStringLiteral("Opro manual snapshot");

    setBusy(true);
    m_logDrawerOpen = true;
    emit logChanged();
    appendLog(QStringLiteral("$ pkexec snapper -c %1 create -d \"%2\"\n").arg(m_activeSnapperConfig, cleanDesc));

    runCommand(QStringLiteral("pkexec"),
               {QStringLiteral("snapper"), QStringLiteral("-c"), m_activeSnapperConfig,
                QStringLiteral("create"), QStringLiteral("--cleanup-algorithm"), QStringLiteral("number"),
                QStringLiteral("--description"), cleanDesc, QStringLiteral("--print-number")},
               true,
               [this](const QString &chunk) { appendLog(chunk); },
               [this, cleanDesc](const CommandResult &res) {
                   if (res.exitCode != 0) {
                       setBusy(false);
                       setBanner(tr("Failed to create system snapshot: %1").arg(formatRunnerError(res)), true);
                       return;
                   }
                   const QString num = res.stdOut.trimmed();
                   if (m_bootBackend == QLatin1String("systemd-boot")
                       && !QStandardPaths::findExecutable(QStringLiteral("omarchy-boot-sync")).isEmpty()) {
                       appendLog(QStringLiteral("$ pkexec omarchy-boot-sync sync\n"));
                       runCommand(QStringLiteral("pkexec"),
                                  {QStringLiteral("omarchy-boot-sync"), QStringLiteral("sync")},
                                  true,
                                  [this](const QString &chunk) { appendLog(chunk); },
                                  [this, num](const CommandResult &syncRes) {
                                      setBusy(false);
                                      if (syncRes.exitCode == 0)
                                          setBanner(tr("Created snapshot #%1 and synced boot entries").arg(num), false);
                                      else
                                          setBanner(tr("Created snapshot #%1 (boot entry sync warning: %2)").arg(num, formatRunnerError(syncRes)), true);
                                      refreshSnapshots(true);
                                  });
                       return;
                   }
                   setBusy(false);
                   setBanner(tr("Created system snapshot #%1 (%2)").arg(num, cleanDesc), false);
                   refreshSnapshots(true);
               });
}

void BackupBackend::deleteSystemSnapshot(int number) {
    if (!isValidSnapshotNumber(number)) {
        setBanner(tr("Refused to delete baseline snapshot #%1").arg(number), true);
        return;
    }
    if (m_bootedSnapshot > 0 && number == m_bootedSnapshot) {
        setBanner(tr("Cannot delete currently booted snapshot #%1").arg(number), true);
        return;
    }

    setBusy(true);
    appendLog(QStringLiteral("$ pkexec snapper -c %1 delete %2\n").arg(m_activeSnapperConfig).arg(number));
    runCommand(QStringLiteral("pkexec"),
               {QStringLiteral("snapper"), QStringLiteral("-c"), m_activeSnapperConfig,
                QStringLiteral("delete"), QString::number(number)},
               true,
               [this](const QString &chunk) { appendLog(chunk); },
               [this, number](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Deleted system snapshot #%1").arg(number), false);
                       refreshSnapshots(true);
                   } else {
                       setBanner(tr("Failed to delete snapshot #%1: %2").arg(number).arg(formatRunnerError(res)), true);
                   }
               });
}

void BackupBackend::inspectSnapshotDiff(int number) {
    if (!isValidSnapshotNumber(number))
        return;
    m_diffSnapshotNumber = number;
    m_diffBusy = true;
    m_snapshotDiffText.clear();
    emit diffChanged();

    runCommand(QStringLiteral("pkexec"),
               {QStringLiteral("snapper"), QStringLiteral("-c"), m_activeSnapperConfig,
                QStringLiteral("status"), QStringLiteral("%1..0").arg(number)},
               false,
               nullptr,
               [this, number](const CommandResult &res) {
                   m_diffBusy = false;
                   if (res.exitCode == 0)
                       m_snapshotDiffText = parseSnapperStatusOutput(res.stdOut);
                   else
                       m_snapshotDiffText = tr("Unable to inspect diff for #%1: %2").arg(number).arg(formatRunnerError(res));
                   emit diffChanged();
               });
}

void BackupBackend::stageSystemRestore(int number) {
    if (!isValidSnapshotNumber(number)) {
        setBanner(tr("Invalid snapshot number: %1").arg(number), true);
        return;
    }
    if (m_bootBackend == QLatin1String("systemd-boot")
        && !QStandardPaths::findExecutable(QStringLiteral("omarchy-boot-sync")).isEmpty()) {
        setBusy(true);
        appendLog(QStringLiteral("$ pkexec omarchy-boot-sync restore-stage %1\n").arg(number));
        runCommand(QStringLiteral("pkexec"),
                   {QStringLiteral("omarchy-boot-sync"), QStringLiteral("restore-stage"), QString::number(number)},
                   true,
                   [this](const QString &chunk) { appendLog(chunk); },
                   [this, number](const CommandResult &res) {
                       setBusy(false);
                       if (res.exitCode == 0)
                           setBanner(tr("Staged snapshot #%1 restore for next reboot").arg(number), false);
                       else
                           setBanner(tr("Failed to stage restore for #%1: %2").arg(number).arg(formatRunnerError(res)), true);
                   });
    } else {
        setBusy(true);
        const QString script = QStringLiteral(
            "snapper -c root rollback \"$1\" && (command -v limine-snapper-sync >/dev/null 2>&1 && limine-snapper-sync || true)");
        appendLog(QStringLiteral("$ pkexec sh -c '%1' _ %2\n").arg(script).arg(number));
        runCommand(QStringLiteral("pkexec"),
                   {QStringLiteral("sh"), QStringLiteral("-c"), script, QStringLiteral("_"), QString::number(number)},
                   true,
                   [this](const QString &chunk) { appendLog(chunk); },
                   [this, number](const CommandResult &res) {
                       setBusy(false);
                       if (res.exitCode == 0)
                           setBanner(tr("Restored snapshot #%1. Reboot to apply changes.").arg(number), false);
                       else
                           setBanner(tr("Failed to restore snapshot #%1: %2").arg(number).arg(formatRunnerError(res)), true);
                   });
    }
}

// =============================================================================
// DESKTOP & CONFIG BACKUPS
// =============================================================================

bool BackupBackend::stageBackupContents(const QString &label, bool includeOpro, bool includeHypr,
                                        bool includeTerminals, BackupStage &outStage, QString *errorOut) const {
    if (!includeOpro && !includeHypr && !includeTerminals) {
        if (errorOut)
            *errorOut = tr("Select at least one backup scope.");
        return false;
    }

    const QString slug = sanitizeBackupLabel(label);
    const QString displayLabel = label.trimmed().isEmpty() ? QStringLiteral("Manual Backup") : label.trimmed();
    const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz"));
    const bool useZstd = !QStandardPaths::findExecutable(QStringLiteral("zstd")).isEmpty();
    const QString ext = useZstd ? QStringLiteral(".tar.zst") : QStringLiteral(".tar.gz");

    if (!QDir().mkpath(m_deps.backupDir)) {
        if (errorOut)
            *errorOut = tr("Failed to create backup directory: %1").arg(m_deps.backupDir);
        return false;
    }

    QTemporaryDir tmp;
    tmp.setAutoRemove(false);
    if (!tmp.isValid()) {
        if (errorOut)
            *errorOut = tr("Could not create staging temp directory.");
        return false;
    }

    QStringList scopes;
    QStringList files;
    if (includeOpro) {
        scopes << QStringLiteral("omarchy");
        copyDirectoryFilesFiltered(m_deps.configDir, tmp.filePath(QStringLiteral("omarchy")),
                                   QStringLiteral("omarchy"), files);
    }
    if (includeHypr) {
        scopes << QStringLiteral("hypr");
        copyDirectoryFilesFiltered(m_deps.hyprDir, tmp.filePath(QStringLiteral("hypr")),
                                   QStringLiteral("hypr"), files);
    }
    if (includeTerminals) {
        scopes << QStringLiteral("terminals");
        const QString xdgBase = QFileInfo(m_deps.configDir).absolutePath();
        const QStringList terms = {QStringLiteral("foot"), QStringLiteral("alacritty"),
                                   QStringLiteral("kitty"), QStringLiteral("ghostty")};
        for (const QString &t : terms) {
            copyDirectoryFilesFiltered(xdgBase + QLatin1Char('/') + t,
                                       tmp.filePath(QStringLiteral("terminals/") + t),
                                       QStringLiteral("terminals/") + t, files);
        }
        const QStringList rcFiles = {QStringLiteral(".bashrc"), QStringLiteral(".zshrc")};
        for (const QString &rc : rcFiles) {
            const QString srcRc = m_deps.homeDir + QLatin1Char('/') + rc;
            if (QFileInfo::exists(srcRc) && !QFileInfo(srcRc).isSymLink()) {
                const QString dstRc = tmp.filePath(QStringLiteral("home/") + rc);
                QDir().mkpath(QFileInfo(dstRc).absolutePath());
                if (QFile::copy(srcRc, dstRc))
                    files.append(QStringLiteral("home/") + rc);
            }
        }
    }

    if (files.isEmpty()) {
        removeDirectoryRecursive(tmp.path());
        if (errorOut)
            *errorOut = tr("No configuration files found in the selected scopes.");
        return false;
    }

    const QString createdAt = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
    QJsonObject manifest;
    manifest.insert(QStringLiteral("version"), 1);
    manifest.insert(QStringLiteral("label"), displayLabel);
    manifest.insert(QStringLiteral("createdAt"), createdAt);
    manifest.insert(QStringLiteral("scopes"), QJsonArray::fromStringList(scopes));
    manifest.insert(QStringLiteral("fileCount"), files.size());
    manifest.insert(QStringLiteral("files"), QJsonArray::fromStringList(files));

    if (!writeTextAtomic(tmp.filePath(QStringLiteral("manifest.json")),
                         QJsonDocument(manifest).toJson(QJsonDocument::Indented), errorOut)) {
        removeDirectoryRecursive(tmp.path());
        return false;
    }

    outStage.valid = true;
    outStage.stageDirPath = tmp.path();
    outStage.labelSlug = slug;
    outStage.displayLabel = displayLabel;
    outStage.archivePath = QDir(m_deps.backupDir).filePath(QStringLiteral("opro-backup-%1-%2%3").arg(stamp, slug, ext));
    outStage.createdAt = createdAt;
    outStage.scopes = scopes;
    outStage.files = files;
    outStage.useZstd = useZstd;
    return true;
}

bool BackupBackend::finalizeArchiveRecord(const BackupStage &stage, int keepCount, QString *errorOut) {
    QFile arch(stage.archivePath);
    if (!arch.open(QIODevice::ReadOnly)) {
        if (errorOut)
            *errorOut = tr("Backup archive missing after creation.");
        return false;
    }
    QCryptographicHash hash(QCryptographicHash::Sha256);
    hash.addData(&arch);
    const QString sha = QString::fromLatin1(hash.result().toHex());
    const qint64 sizeBytes = arch.size();
    arch.close();

    QJsonObject sidecar;
    sidecar.insert(QStringLiteral("version"), 1);
    sidecar.insert(QStringLiteral("id"), QFileInfo(stage.archivePath).fileName());
    sidecar.insert(QStringLiteral("fileName"), QFileInfo(stage.archivePath).fileName());
    sidecar.insert(QStringLiteral("filePath"), stage.archivePath);
    sidecar.insert(QStringLiteral("label"), stage.displayLabel);
    sidecar.insert(QStringLiteral("createdAt"), stage.createdAt);
    sidecar.insert(QStringLiteral("sizeBytes"), sizeBytes);
    sidecar.insert(QStringLiteral("sha256"), sha);
    sidecar.insert(QStringLiteral("scopes"), QJsonArray::fromStringList(stage.scopes));
    sidecar.insert(QStringLiteral("fileCount"), stage.files.size());
    sidecar.insert(QStringLiteral("files"), QJsonArray::fromStringList(stage.files));

    if (!writeTextAtomic(stage.archivePath + QStringLiteral(".manifest.json"),
                         QJsonDocument(sidecar).toJson(QJsonDocument::Indented), errorOut)) {
        return false;
    }

    if (keepCount > 0)
        pruneOldBackups(keepCount);
    return true;
}

void BackupBackend::pruneOldBackups(int keepCount) {
    if (keepCount <= 0)
        return;
    const QDir dir(m_deps.backupDir);
    if (!dir.exists())
        return;
    const QFileInfoList entries = dir.entryInfoList(
        {QStringLiteral("opro-backup-*.tar.zst"), QStringLiteral("opro-backup-*.tar.gz")},
        QDir::Files, QDir::Time);
    for (int i = keepCount; i < entries.size(); ++i) {
        const QString p = entries[i].absoluteFilePath();
        QFile::remove(p);
        QFile::remove(p + QStringLiteral(".manifest.json"));
    }
}

void BackupBackend::createConfigBackup(const QString &label, bool includeOpro, bool includeHypr,
                                         bool includeTerminals, int keepCount) {
    auto stage = std::make_shared<BackupStage>();
    QString err;
    if (!stageBackupContents(label, includeOpro, includeHypr, includeTerminals, *stage, &err)) {
        setBanner(err, true);
        return;
    }

    setBusy(true);
    QStringList tarArgs = tarCompressFlag(stage->archivePath);
    tarArgs << QStringLiteral("-cf") << stage->archivePath << QStringLiteral("-C") << stage->stageDirPath << QStringLiteral(".");
    appendLog(QStringLiteral("$ tar %1\n").arg(tarArgs.join(' ')));

    runCommand(QStringLiteral("tar"), tarArgs, true,
               [this](const QString &chunk) { appendLog(chunk); },
               [this, stage, keepCount](const CommandResult &res) {
                   removeDirectoryRecursive(stage->stageDirPath);
                   setBusy(false);
                   if (res.exitCode != 0) {
                       QFile::remove(stage->archivePath);
                       setBanner(tr("Archive creation failed: %1").arg(formatRunnerError(res)), true);
                       return;
                   }
                   QString ferr;
                   if (!finalizeArchiveRecord(*stage, keepCount, &ferr)) {
                       setBanner(ferr, true);
                       return;
                   }
                   refreshConfigBackups();
                   setBanner(tr("Created backup %1 (%2 files)").arg(QFileInfo(stage->archivePath).fileName()).arg(stage->files.size()), false);
               });
}

QString BackupBackend::createConfigBackupSync(const QString &label, bool includeOpro, bool includeHypr,
                                              bool includeTerminals, int keepCount, QString *errorOut) {
    BackupStage stage;
    if (!stageBackupContents(label, includeOpro, includeHypr, includeTerminals, stage, errorOut))
        return {};

    QStringList tarArgs = tarCompressFlag(stage.archivePath);
    tarArgs << QStringLiteral("-cf") << stage.archivePath << QStringLiteral("-C") << stage.stageDirPath << QStringLiteral(".");

    QProcess proc;
    proc.start(QStringLiteral("tar"), tarArgs);
    proc.waitForFinished(60000);
    removeDirectoryRecursive(stage.stageDirPath);

    if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
        QFile::remove(stage.archivePath);
        if (errorOut)
            *errorOut = QString::fromUtf8(proc.readAllStandardError()).trimmed();
        return {};
    }

    if (!finalizeArchiveRecord(stage, keepCount, errorOut))
        return {};

    refreshConfigBackups();
    return stage.archivePath;
}

void BackupBackend::refreshConfigBackups() {
    QVariantList list;
    qint64 total = 0;
    const QDir dir(m_deps.backupDir);
    if (dir.exists()) {
        const QFileInfoList entries = dir.entryInfoList(
            {QStringLiteral("*.tar.zst"), QStringLiteral("*.tar.gz")},
            QDir::Files, QDir::Time);
        for (const QFileInfo &fi : entries) {
            QVariantMap row;
            const QString archPath = fi.absoluteFilePath();
            const QString sidecarPath = archPath + QStringLiteral(".manifest.json");
            const QString rawSidecar = readTextFile(sidecarPath);
            if (!rawSidecar.isEmpty()) {
                const QJsonObject obj = QJsonDocument::fromJson(rawSidecar.toUtf8()).object();
                row.insert(QStringLiteral("id"), fi.fileName());
                row.insert(QStringLiteral("fileName"), fi.fileName());
                row.insert(QStringLiteral("filePath"), archPath);
                row.insert(QStringLiteral("label"), obj.value(QStringLiteral("label")).toString(fi.baseName()));
                row.insert(QStringLiteral("createdAt"), obj.value(QStringLiteral("createdAt")).toString(fi.lastModified().toUTC().toString(Qt::ISODate)));
                row.insert(QStringLiteral("sizeBytes"), fi.size());
                row.insert(QStringLiteral("sha256"), obj.value(QStringLiteral("sha256")).toString());
                row.insert(QStringLiteral("scopes"), obj.value(QStringLiteral("scopes")).toArray().toVariantList());
                row.insert(QStringLiteral("fileCount"), obj.value(QStringLiteral("fileCount")).toInt(0));
            } else {
                row.insert(QStringLiteral("id"), fi.fileName());
                row.insert(QStringLiteral("fileName"), fi.fileName());
                row.insert(QStringLiteral("filePath"), archPath);
                row.insert(QStringLiteral("label"), fi.completeBaseName());
                row.insert(QStringLiteral("createdAt"), fi.lastModified().toUTC().toString(Qt::ISODate));
                row.insert(QStringLiteral("sizeBytes"), fi.size());
                row.insert(QStringLiteral("sha256"), QString());
                row.insert(QStringLiteral("scopes"), QVariantList());
                row.insert(QStringLiteral("fileCount"), 0);
            }
            total += fi.size();
            list.append(row);
        }
    }

    std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("createdAt")).toString()
            > b.toMap().value(QStringLiteral("createdAt")).toString();
    });

    m_allBackups = list;
    m_totalBackupBytes = total;
    rebuildFilteredBackups();
}

void BackupBackend::rebuildFilteredBackups() {
    const QString q = m_backupFilter.trimmed().toLower();
    QVariantList filtered;
    for (const QVariant &v : m_allBackups) {
        const QVariantMap m = v.toMap();
        if (!q.isEmpty()) {
            const QString hay = QStringLiteral("%1 %2 %3")
                                    .arg(m.value(QStringLiteral("label")).toString(),
                                         m.value(QStringLiteral("fileName")).toString(),
                                         m.value(QStringLiteral("createdAt")).toString())
                                    .toLower();
            if (!hay.contains(q))
                continue;
        }
        filtered.append(m);
    }
    m_filteredBackups = filtered;
    emit backupsChanged();
}

bool BackupBackend::isPathInsideBackupDir(const QString &filePath) const {
    const QString canonBase = QFileInfo(m_deps.backupDir).canonicalFilePath();
    const QString canonTarget = QFileInfo(filePath).canonicalFilePath();
    if (canonBase.isEmpty() || canonTarget.isEmpty())
        return false;
    return canonTarget.startsWith(canonBase + QLatin1Char('/'));
}

void BackupBackend::inspectConfigBackup(const QString &filePath) {
    if (!QFileInfo::exists(filePath)) {
        setBanner(tr("Backup archive not found: %1").arg(filePath), true);
        return;
    }

    const QString rawSidecar = readTextFile(filePath + QStringLiteral(".manifest.json"));
    if (!rawSidecar.isEmpty()) {
        const QJsonObject obj = QJsonDocument::fromJson(rawSidecar.toUtf8()).object();
        m_selectedBackupManifest = obj.toVariantMap();
        QStringList files;
        const QJsonArray arr = obj.value(QStringLiteral("files")).toArray();
        for (const QJsonValue &v : arr)
            files << v.toString();
        m_selectedBackupFiles = files;
        emit inspectChanged();
        return;
    }

    QVariantMap fallback;
    fallback.insert(QStringLiteral("fileName"), QFileInfo(filePath).fileName());
    fallback.insert(QStringLiteral("filePath"), filePath);
    m_selectedBackupManifest = fallback;
    m_selectedBackupFiles.clear();
    emit inspectChanged();

    QStringList tfArgs = tarCompressFlag(filePath);
    tfArgs << QStringLiteral("-tf") << filePath;
    runCommand(QStringLiteral("tar"), tfArgs, false, nullptr, [this](const CommandResult &res) {
        if (res.exitCode == 0) {
            m_selectedBackupFiles = res.stdOut.split('\n', Qt::SkipEmptyParts);
            emit inspectChanged();
        }
    });
}

bool BackupBackend::applyExtractedRestore(const QString &extractDir, QString *errorOut) {
    const QString xdgBase = QFileInfo(m_deps.configDir).absolutePath();
    const auto restoreTree = [&](const QString &subDirName, const QString &targetBase, const QString &prefixCheck) -> bool {
        const QString srcRoot = extractDir + QLatin1Char('/') + subDirName;
        const QDir rootDir(srcRoot);
        if (!rootDir.exists())
            return true;

        std::function<bool(const QString &, const QString &, const QString &)> walk =
            [&](const QString &curSrc, const QString &curDst, const QString &relPrefix) -> bool {
                const QDir d(curSrc);
                const QFileInfoList list = d.entryInfoList(
                    QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks, QDir::Name);
                for (const QFileInfo &fi : list) {
                    const QString rel = relPrefix + QLatin1Char('/') + fi.fileName();
                    if (!isSafeArchiveEntry(rel)) {
                        if (errorOut)
                            *errorOut = tr("Blocked unsafe archive entry: %1").arg(rel);
                        return false;
                    }
                    const QString dst = curDst + QLatin1Char('/') + fi.fileName();
                    if (fi.isDir()) {
                        if (!walk(fi.absoluteFilePath(), dst, rel))
                            return false;
                    } else if (fi.isFile()) {
                        QFile in(fi.absoluteFilePath());
                        if (!in.open(QIODevice::ReadOnly)) {
                            if (errorOut)
                                *errorOut = in.errorString();
                            return false;
                        }
                        if (!writeTextAtomic(dst, in.readAll(), errorOut))
                            return false;
                    }
                }
                return true;
            };
        return walk(srcRoot, targetBase, prefixCheck);
    };

    if (!restoreTree(QStringLiteral("omarchy"), m_deps.configDir, QStringLiteral("omarchy")))
        return false;
    if (!restoreTree(QStringLiteral("hypr"), m_deps.hyprDir, QStringLiteral("hypr")))
        return false;
    if (!restoreTree(QStringLiteral("terminals"), xdgBase, QStringLiteral("terminals")))
        return false;
    if (!restoreTree(QStringLiteral("home"), m_deps.homeDir, QStringLiteral("home")))
        return false;
    return true;
}

void BackupBackend::restoreConfigBackup(const QString &filePath) {
    if (!isPathInsideBackupDir(filePath)) {
        setBanner(tr("Refused archive outside backup store: %1").arg(filePath), true);
        return;
    }

    setBusy(true);
    appendLog(QStringLiteral("$ restore %1\n").arg(QFileInfo(filePath).fileName()));

    QStringList tfArgs = tarCompressFlag(filePath);
    tfArgs << QStringLiteral("-tf") << filePath;
    runCommand(QStringLiteral("tar"), tfArgs, true, nullptr, [this, filePath](const CommandResult &listRes) {
        if (listRes.exitCode != 0) {
            setBusy(false);
            setBanner(tr("Failed to inspect archive before restore: %1").arg(formatRunnerError(listRes)), true);
            return;
        }
        const QStringList entries = listRes.stdOut.split('\n', Qt::SkipEmptyParts);
        for (const QString &entry : entries) {
            if (!isSafeArchiveEntry(entry)) {
                setBusy(false);
                setBanner(tr("Blocked unsafe archive entry: %1").arg(entry), true);
                return;
            }
        }

        // Create a safety backup first if config files currently exist.
        BackupStage preStage;
        QString ignoredErr;
        auto extractNow = [this, filePath]() {
            auto extractTmp = std::make_shared<QTemporaryDir>();
            if (!extractTmp->isValid()) {
                setBusy(false);
                setBanner(tr("Could not create restore staging directory."), true);
                return;
            }
            QStringList xfArgs = tarCompressFlag(filePath);
            xfArgs << QStringLiteral("-xf") << filePath << QStringLiteral("-C") << extractTmp->path();
            runCommand(QStringLiteral("tar"), xfArgs, true, nullptr, [this, filePath, extractTmp](const CommandResult &xfRes) {
                if (xfRes.exitCode != 0) {
                    setBusy(false);
                    setBanner(tr("Restore extraction failed: %1").arg(formatRunnerError(xfRes)), true);
                    return;
                }
                QString rerr;
                const bool ok = applyExtractedRestore(extractTmp->path(), &rerr);
                setBusy(false);
                refreshConfigBackups();
                if (ok)
                    setBanner(tr("Restored desktop backup %1 (safety backup saved first)").arg(QFileInfo(filePath).fileName()), false);
                else
                    setBanner(rerr, true);
            });
        };

        if (stageBackupContents(QStringLiteral("pre-restore"), true, true, true, preStage, &ignoredErr)) {
            auto prePtr = std::make_shared<BackupStage>(preStage);
            QStringList preArgs = tarCompressFlag(prePtr->archivePath);
            preArgs << QStringLiteral("-cf") << prePtr->archivePath << QStringLiteral("-C") << prePtr->stageDirPath << QStringLiteral(".");
            runCommand(QStringLiteral("tar"), preArgs, true, nullptr, [this, prePtr, extractNow](const CommandResult &preRes) {
                removeDirectoryRecursive(prePtr->stageDirPath);
                if (preRes.exitCode == 0) {
                    QString ferr;
                    finalizeArchiveRecord(*prePtr, 0, &ferr);
                } else {
                    QFile::remove(prePtr->archivePath);
                }
                extractNow();
            });
        } else {
            extractNow();
        }
    });
}

void BackupBackend::deleteConfigBackup(const QString &filePath) {
    if (!isPathInsideBackupDir(filePath)) {
        setBanner(tr("Refused delete outside backup directory"), true);
        return;
    }
    const QString name = QFileInfo(filePath).fileName();
    QFile::remove(filePath);
    QFile::remove(filePath + QStringLiteral(".manifest.json"));
    refreshConfigBackups();
    setBanner(tr("Deleted backup %1").arg(name), false);
}

// =============================================================================
// AUTO-BACKUP SYSTEMD SCHEDULE
// =============================================================================

void BackupBackend::loadScheduleState() {
    m_scheduleFrequency = QStringLiteral("off");
    m_scheduleKeepCount = 10;

    const QString raw = readTextFile(m_deps.configDir + QStringLiteral("/opro-backup-schedule.json"));
    if (raw.isEmpty())
        return;
    const QJsonObject obj = QJsonDocument::fromJson(raw.toUtf8()).object();
    const QString freq = obj.value(QStringLiteral("frequency")).toString(QStringLiteral("off"));
    if (freq == QLatin1String("daily") || freq == QLatin1String("weekly") || freq == QLatin1String("off"))
        m_scheduleFrequency = freq;
    m_scheduleKeepCount = qBound(1, obj.value(QStringLiteral("keepCount")).toInt(10), 100);
}

void BackupBackend::setAutoBackupSchedule(const QString &frequency, int keepCount) {
    const QString cleanFreq = (frequency == QLatin1String("daily") || frequency == QLatin1String("weekly"))
        ? frequency
        : QStringLiteral("off");
    const int cleanKeep = qBound(1, keepCount, 100);

    m_scheduleFrequency = cleanFreq;
    m_scheduleKeepCount = cleanKeep;

    QJsonObject obj;
    obj.insert(QStringLiteral("version"), 1);
    obj.insert(QStringLiteral("frequency"), m_scheduleFrequency);
    obj.insert(QStringLiteral("keepCount"), m_scheduleKeepCount);
    QString err;
    if (!writeTextAtomic(m_deps.configDir + QStringLiteral("/opro-backup-schedule.json"),
                         QJsonDocument(obj).toJson(QJsonDocument::Indented), &err)) {
        setBanner(err, true);
        return;
    }

    const QString servicePath = m_deps.systemdUserDir + QStringLiteral("/opro-backup-auto.service");
    const QString timerPath = m_deps.systemdUserDir + QStringLiteral("/opro-backup-auto.timer");

    if (cleanFreq == QLatin1String("off")) {
        QFile::remove(servicePath);
        QFile::remove(timerPath);
        emit scheduleChanged();
        runCommand(QStringLiteral("systemctl"),
                   {QStringLiteral("--user"), QStringLiteral("disable"), QStringLiteral("--now"), QStringLiteral("opro-backup-auto.timer")},
                   false,
                   nullptr,
                   [this](const CommandResult &) {
                       setBanner(tr("Disabled scheduled desktop auto-backups"), false);
                   });
        return;
    }

    const QByteArray svcUnit = QStringLiteral(
        "[Unit]\n"
        "Description=Opro Automatic Desktop & Config Backup\n\n"
        "[Service]\n"
        "Type=oneshot\n"
        "ExecStart=%1 --create-config-backup --label auto --keep %2 --notify\n")
                                   .arg(m_deps.selfBinary)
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
        setBanner(err, true);
        return;
    }

    emit scheduleChanged();
    runCommand(QStringLiteral("systemctl"), {QStringLiteral("--user"), QStringLiteral("daemon-reload")},
               true, nullptr, [this, cleanFreq, cleanKeep](const CommandResult &) {
                   runCommand(QStringLiteral("systemctl"),
                              {QStringLiteral("--user"), QStringLiteral("enable"), QStringLiteral("--now"), QStringLiteral("opro-backup-auto.timer")},
                              true, nullptr, [this, cleanFreq, cleanKeep](const CommandResult &enRes) {
                                  if (enRes.exitCode == 0)
                                      setBanner(tr("Enabled %1 auto-backup (keep %2)").arg(cleanFreq).arg(cleanKeep), false);
                                  else
                                      setBanner(tr("Saved %1 schedule (systemd timer enable reported: %2)").arg(cleanFreq, formatRunnerError(enRes)), false);
                              });
               });
}

// =============================================================================
// FOLDER SYNC (RSYNC)
// =============================================================================

void BackupBackend::loadSyncJobs() {
    m_syncJobs.clear();
    const QString raw = readTextFile(m_deps.configDir + QStringLiteral("/opro-backup-jobs.json"));
    if (raw.isEmpty())
        return;
    const QJsonObject root = QJsonDocument::fromJson(raw.toUtf8()).object();
    const QJsonArray arr = root.value(QStringLiteral("jobs")).toArray();
    for (const QJsonValue &v : arr) {
        const QJsonObject o = v.toObject();
        const QString id = o.value(QStringLiteral("id")).toString();
        if (id.isEmpty())
            continue;
        QVariantMap job;
        job.insert(QStringLiteral("id"), id);
        job.insert(QStringLiteral("name"), o.value(QStringLiteral("name")).toString());
        job.insert(QStringLiteral("source"), o.value(QStringLiteral("source")).toString());
        job.insert(QStringLiteral("destination"), o.value(QStringLiteral("destination")).toString());
        job.insert(QStringLiteral("excludeCaches"), o.value(QStringLiteral("excludeCaches")).toBool(true));
        job.insert(QStringLiteral("mirrorDelete"), o.value(QStringLiteral("mirrorDelete")).toBool(false));
        job.insert(QStringLiteral("lastRun"), o.value(QStringLiteral("lastRun")).toString());
        job.insert(QStringLiteral("lastStatus"), o.value(QStringLiteral("lastStatus")).toString());
        m_syncJobs.append(job);
    }
    emit syncJobsChanged();
}

bool BackupBackend::saveSyncJobsFile(QString *errorOut) {
    QJsonArray arr;
    for (const QVariant &v : m_syncJobs) {
        const QVariantMap m = v.toMap();
        QJsonObject o;
        o.insert(QStringLiteral("id"), m.value(QStringLiteral("id")).toString());
        o.insert(QStringLiteral("name"), m.value(QStringLiteral("name")).toString());
        o.insert(QStringLiteral("source"), m.value(QStringLiteral("source")).toString());
        o.insert(QStringLiteral("destination"), m.value(QStringLiteral("destination")).toString());
        o.insert(QStringLiteral("excludeCaches"), m.value(QStringLiteral("excludeCaches")).toBool());
        o.insert(QStringLiteral("mirrorDelete"), m.value(QStringLiteral("mirrorDelete")).toBool());
        o.insert(QStringLiteral("lastRun"), m.value(QStringLiteral("lastRun")).toString());
        o.insert(QStringLiteral("lastStatus"), m.value(QStringLiteral("lastStatus")).toString());
        arr.append(o);
    }
    QJsonObject root;
    root.insert(QStringLiteral("version"), 1);
    root.insert(QStringLiteral("jobs"), arr);
    return writeTextAtomic(m_deps.configDir + QStringLiteral("/opro-backup-jobs.json"),
                           QJsonDocument(root).toJson(QJsonDocument::Indented), errorOut);
}

void BackupBackend::addSyncJob(const QString &name, const QString &source, const QString &destination,
                               bool excludeCaches, bool mirrorDelete) {
    const QString cleanName = name.trimmed().isEmpty() ? QStringLiteral("Folder Sync") : name.trimmed();
    const QString cleanSrc = QDir::cleanPath(expandTilde(source, m_deps.homeDir));
    const QString cleanDst = QDir::cleanPath(expandTilde(destination, m_deps.homeDir));

    if (!isValidSyncPair(cleanSrc, cleanDst)) {
        setBanner(tr("Invalid source/destination pair (destination cannot equal or sit inside source)."), true);
        return;
    }

    QVariantMap job;
    job.insert(QStringLiteral("id"), QStringLiteral("job-%1").arg(QDateTime::currentMSecsSinceEpoch()));
    job.insert(QStringLiteral("name"), cleanName);
    job.insert(QStringLiteral("source"), cleanSrc);
    job.insert(QStringLiteral("destination"), cleanDst);
    job.insert(QStringLiteral("excludeCaches"), excludeCaches);
    job.insert(QStringLiteral("mirrorDelete"), mirrorDelete);
    job.insert(QStringLiteral("lastRun"), QString());
    job.insert(QStringLiteral("lastStatus"), QStringLiteral("ready"));
    m_syncJobs.append(job);

    QString err;
    if (!saveSyncJobsFile(&err)) {
        setBanner(err, true);
        return;
    }
    emit syncJobsChanged();
    setBanner(tr("Added folder sync job '%1'").arg(cleanName), false);
}

void BackupBackend::deleteSyncJob(const QString &jobId) {
    for (int i = 0; i < m_syncJobs.size(); ++i) {
        if (m_syncJobs[i].toMap().value(QStringLiteral("id")).toString() == jobId) {
            const QString nm = m_syncJobs[i].toMap().value(QStringLiteral("name")).toString();
            m_syncJobs.removeAt(i);
            QString err;
            saveSyncJobsFile(&err);
            emit syncJobsChanged();
            setBanner(tr("Deleted sync job '%1'").arg(nm), false);
            return;
        }
    }
}

void BackupBackend::runSyncJob(const QString &jobId, bool dryRun) {
    int foundIdx = -1;
    for (int i = 0; i < m_syncJobs.size(); ++i) {
        if (m_syncJobs[i].toMap().value(QStringLiteral("id")).toString() == jobId) {
            foundIdx = i;
            break;
        }
    }
    if (foundIdx < 0)
        return;

    const QVariantMap job = m_syncJobs[foundIdx].toMap();
    const QString dst = job.value(QStringLiteral("destination")).toString();
    QDir().mkpath(dst);

    const QStringList args = buildRsyncArgs(job, dryRun);
    m_logDrawerOpen = true;
    emit logChanged();
    appendLog(QStringLiteral("$ rsync %1\n").arg(args.join(' ')));
    setBusy(true);

    runCommand(QStringLiteral("rsync"), args, !dryRun,
               [this](const QString &chunk) { appendLog(chunk); },
               [this, jobId, dryRun](const CommandResult &res) {
                   setBusy(false);
                   const bool ok = res.exitCode == 0;
                   const QString statusLabel = ok
                       ? (dryRun ? QStringLiteral("Dry Run OK") : QStringLiteral("Synced OK"))
                       : QStringLiteral("Failed");
                   const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm"));

                   for (int i = 0; i < m_syncJobs.size(); ++i) {
                       QVariantMap m = m_syncJobs[i].toMap();
                       if (m.value(QStringLiteral("id")).toString() == jobId) {
                           m.insert(QStringLiteral("lastRun"), stamp);
                           m.insert(QStringLiteral("lastStatus"), statusLabel);
                           m_syncJobs[i] = m;
                           break;
                       }
                   }
                   QString err;
                   saveSyncJobsFile(&err);
                   emit syncJobsChanged();

                   if (ok)
                       setBanner(dryRun ? tr("Dry-run sync completed cleanly") : tr("Folder sync completed cleanly"), false);
                   else
                       setBanner(tr("Folder sync failed: %1").arg(formatRunnerError(res)), true);
               });
}

void BackupBackend::loadDemoData() {
    m_demoMode = true;
    m_snapperAvailable = true;
    m_snapshotsLocked = false;
    m_snapshotNotice.clear();
    m_bootBackend = QStringLiteral("systemd-boot");
    m_bootedSnapshot = 0;
    m_snapperConfigs = {
        QVariantMap{{"name", "root"}, {"subvolume", "/"}, {"fstype", "btrfs"}, {"numberLimit", 5}, {"timelineCreate", false}}
    };
    m_activeSnapperConfig = QStringLiteral("root");
    m_allSnapshots = {
        QVariantMap{{"number", 42}, {"type", "single"}, {"preNumber", 0}, {"date", "2026-12-27 12:15:04"}, {"user", "root"}, {"cleanup", "number"}, {"description", "Before kernel 6.18.2 update"}, {"isBooted", false}},
        QVariantMap{{"number", 41}, {"type", "single"}, {"preNumber", 0}, {"date", "2026-12-26 20:40:11"}, {"user", "root"}, {"cleanup", "number"}, {"description", "Omarchy 4.6.3"}, {"isBooted", false}},
        QVariantMap{{"number", 40}, {"type", "single"}, {"preNumber", 0}, {"date", "2026-12-24 09:10:55"}, {"user", "root"}, {"cleanup", "number"}, {"description", "Clean workstation baseline"}, {"isBooted", false}}
    };
    rebuildFilteredSnapshots();

    m_allBackups = {
        QVariantMap{{"id", "opro-backup-20261227-120000-auto.tar.zst"}, {"fileName", "opro-backup-20261227-120000-auto.tar.zst"}, {"filePath", "/home/demo/.local/share/opro/backups/opro-backup-20261227-120000-auto.tar.zst"}, {"label", "auto"}, {"createdAt", "2026-12-27T12:00:00Z"}, {"sizeBytes", 1482910}, {"scopes", QVariantList{"omarchy", "hypr", "terminals"}}, {"fileCount", 84}},
        QVariantMap{{"id", "opro-backup-20261225-183000-pre-upgrade.tar.zst"}, {"fileName", "opro-backup-20261225-183000-pre-upgrade.tar.zst"}, {"filePath", "/home/demo/.local/share/opro/backups/opro-backup-20261225-183000-pre-upgrade.tar.zst"}, {"label", "pre-upgrade"}, {"createdAt", "2026-12-25T18:30:00Z"}, {"sizeBytes", 1420180}, {"scopes", QVariantList{"omarchy", "hypr"}}, {"fileCount", 79}}
    };
    m_totalBackupBytes = 1482910 + 1420180;
    rebuildFilteredBackups();

    m_scheduleFrequency = QStringLiteral("daily");
    m_scheduleKeepCount = 10;
    emit scheduleChanged();

    m_rsyncAvailable = true;
    m_syncJobs = {
        QVariantMap{{"id", "demo-work"}, {"name", "Work Projects -> External SSD"}, {"source", "/home/demo/Work"}, {"destination", "/run/media/demo/BackupSSD/Work"}, {"excludeCaches", true}, {"mirrorDelete", false}, {"lastRun", "2026-12-27 11:30"}, {"lastStatus", "Synced OK"}},
        QVariantMap{{"id", "demo-docs"}, {"name", "Documents -> NAS"}, {"source", "/home/demo/Documents"}, {"destination", "/mnt/nas/Documents"}, {"excludeCaches", true}, {"mirrorDelete", true}, {"lastRun", "2026-12-26 22:00"}, {"lastStatus", "Dry Run OK"}}
    };
    emit syncJobsChanged();
}
