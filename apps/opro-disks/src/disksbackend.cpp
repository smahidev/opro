#include "disksbackend.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QThread>
#include <QTimer>

#include <algorithm>
#include <memory>

namespace {
bool jsonToBool(const QJsonValue &val) {
    if (val.isBool())
        return val.toBool();
    if (val.isDouble())
        return val.toInt() != 0;
    const QString s = val.toString().trimmed().toLower();
    return s == QLatin1String("1") || s == QLatin1String("true") || s == QLatin1String("yes");
}

qint64 jsonToBytes(const QJsonValue &val) {
    if (val.isDouble())
        return static_cast<qint64>(val.toDouble());
    bool ok = false;
    const qint64 n = val.toString().trimmed().toLongLong(&ok);
    return ok ? n : 0;
}

int parsePercentText(const QString &raw) {
    QString clean = raw.trimmed();
    clean.remove(QLatin1Char('%'));
    bool ok = false;
    const double d = clean.toDouble(&ok);
    if (!ok)
        return 0;
    return qBound(0, static_cast<int>(qRound(d)), 100);
}

QString formatRunnerError(const DisksBackend::CommandResult &res) {
    if (!res.startError.isEmpty())
        return res.startError;
    if (res.timedOut)
        return QStringLiteral("command timed out");
    const QString err = res.stdErr.trimmed();
    if (!err.isEmpty())
        return err;
    const QString out = res.stdOut.trimmed();
    if (!out.isEmpty())
        return out;
    return QStringLiteral("exit code %1").arg(res.exitCode);
}

QString firstRealMountpoint(const QStringList &mps) {
    if (mps.contains(QStringLiteral("/")))
        return QStringLiteral("/");
    if (mps.contains(QStringLiteral("/home")))
        return QStringLiteral("/home");
    QString best;
    for (const QString &mp : mps) {
        if (mp.isEmpty() || mp == QLatin1String("[SWAP]"))
            continue;
        if (best.isEmpty() || mp.size() < best.size())
            best = mp;
    }
    return best;
}

bool hasAnyProtectedMount(const QStringList &mps) {
    for (const QString &mp : mps) {
        if (DisksBackend::isProtectedMountpoint(mp))
            return true;
        if (mp.startsWith(QLatin1String("/var/"))
            || mp.startsWith(QLatin1String("/usr/"))
            || mp.startsWith(QLatin1String("/etc/")))
            return true;
    }
    return false;
}

void collectPartitionNodes(const QJsonArray &children,
                           const QString &diskName,
                           QVariantList *partsOut,
                           QStringList *allMountsOut,
                           bool *anyMountedOut) {
    for (const QJsonValue &val : children) {
        if (!val.isObject())
            continue;
        const QJsonObject obj = val.toObject();
        const QString name = obj.value(QStringLiteral("name")).toString();
        QString path = obj.value(QStringLiteral("path")).toString();
        if (path.isEmpty() && !name.isEmpty())
            path = QStringLiteral("/dev/") + name;
        const QString type = obj.value(QStringLiteral("type")).toString();
        const QString fstype = obj.value(QStringLiteral("fstype")).toString();
        const QString fsver = obj.value(QStringLiteral("fsver")).toString();
        const QString label = obj.value(QStringLiteral("label")).toString();
        const QString uuid = obj.value(QStringLiteral("uuid")).toString();
        const QString pkname = obj.value(QStringLiteral("pkname")).toString();
        const qint64 sizeBytes = jsonToBytes(obj.value(QStringLiteral("size")));
        const qint64 usedBytes = jsonToBytes(obj.value(QStringLiteral("fsused")));
        const qint64 availBytes = jsonToBytes(obj.value(QStringLiteral("fsavail")));
        const int usePct = parsePercentText(obj.value(QStringLiteral("fsuse%")).toString());

        QStringList mps;
        const QJsonArray mpArr = obj.value(QStringLiteral("mountpoints")).toArray();
        for (const QJsonValue &mv : mpArr) {
            const QString s = mv.toString();
            if (!s.isEmpty() && !mps.contains(s))
                mps.append(s);
        }
        const QString singleMp = obj.value(QStringLiteral("mountpoint")).toString();
        if (!singleMp.isEmpty() && !mps.contains(singleMp))
            mps.append(singleMp);

        const QString primaryMp = firstRealMountpoint(mps);
        const bool isMounted = !primaryMp.isEmpty();
        const bool isSys = hasAnyProtectedMount(mps);
        if (isMounted)
            *anyMountedOut = true;
        for (const QString &m : mps) {
            if (!allMountsOut->contains(m))
                allMountsOut->append(m);
        }

        const QJsonArray subChildren = obj.value(QStringLiteral("children")).toArray();
        bool hasCryptChild = false;
        QString cryptMapperPath;
        for (const QJsonValue &cv : subChildren) {
            const QJsonObject cObj = cv.toObject();
            if (cObj.value(QStringLiteral("type")).toString() == QLatin1String("crypt")) {
                hasCryptChild = true;
                cryptMapperPath = cObj.value(QStringLiteral("path")).toString();
                if (cryptMapperPath.isEmpty())
                    cryptMapperPath = QStringLiteral("/dev/mapper/") + cObj.value(QStringLiteral("name")).toString();
                break;
            }
        }

        const bool isLuksContainer = (fstype == QLatin1String("crypto_LUKS")) || hasCryptChild;
        const bool isCrypt = (type == QLatin1String("crypt"));

        QVariantMap pm;
        pm.insert(QStringLiteral("name"), name);
        pm.insert(QStringLiteral("path"), path);
        pm.insert(QStringLiteral("diskPath"), QStringLiteral("/dev/") + diskName);
        pm.insert(QStringLiteral("type"), type);
        pm.insert(QStringLiteral("fstype"), fstype);
        pm.insert(QStringLiteral("fsver"), fsver);
        pm.insert(QStringLiteral("label"), label);
        pm.insert(QStringLiteral("uuid"), uuid);
        pm.insert(QStringLiteral("pkname"), pkname);
        pm.insert(QStringLiteral("sizeBytes"), sizeBytes);
        pm.insert(QStringLiteral("sizeText"), DisksBackend::formatBytes(sizeBytes));
        pm.insert(QStringLiteral("usedBytes"), usedBytes);
        pm.insert(QStringLiteral("usedText"), DisksBackend::formatBytes(usedBytes));
        pm.insert(QStringLiteral("availBytes"), availBytes);
        pm.insert(QStringLiteral("availText"), DisksBackend::formatBytes(availBytes));
        pm.insert(QStringLiteral("usagePercent"), usePct);
        pm.insert(QStringLiteral("mountpoint"), primaryMp);
        pm.insert(QStringLiteral("mountpoints"), mps);
        pm.insert(QStringLiteral("mounted"), isMounted);
        pm.insert(QStringLiteral("isSystem"), isSys);
        pm.insert(QStringLiteral("isCrypt"), isCrypt);
        pm.insert(QStringLiteral("isLuks"), isLuksContainer);
        pm.insert(QStringLiteral("luksUnlocked"), isLuksContainer && hasCryptChild);
        pm.insert(QStringLiteral("cryptMapperPath"), cryptMapperPath);
        pm.insert(QStringLiteral("readOnly"), jsonToBool(obj.value(QStringLiteral("ro"))));
        partsOut->append(pm);

        if (!subChildren.isEmpty())
            collectPartitionNodes(subChildren, diskName, partsOut, allMountsOut, anyMountedOut);
    }
}

QString readTrimmedText(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.readAll()).trimmed();
}

qint64 computeDirSizeFallback(const QString &dirPath) {
    qint64 total = 0;
    QDirIterator it(dirPath, QDir::Files | QDir::Hidden | QDir::System, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        const QFileInfo fi = it.fileInfo();
        if (!fi.isSymLink())
            total += fi.size();
    }
    return total;
}
} // namespace

DisksBackend::Dependencies DisksBackend::defaultDependencies() {
    Dependencies deps;
    deps.sysfsRoot = QStringLiteral("/sys");
    deps.homeDir = QDir::homePath();
    deps.useDirectScanProcess = true;
    deps.autoLoad = true;

    deps.findExecutable = [](const QString &name) {
        return QStandardPaths::findExecutable(name);
    };

    deps.trashFile = [](const QString &path, QString *errorOut) {
        QString trashPath;
        if (!QFile::moveToTrash(path, &trashPath)) {
            if (errorOut)
                *errorOut = QStringLiteral("Failed to move item to Trash.");
            return false;
        }
        return true;
    };

    deps.startDetached = [](const QString &program, const QStringList &args) {
        return QProcess::startDetached(program, args);
    };

    deps.runAsync = [](const QString &program,
                       const QStringList &args,
                       const QByteArray &stdinData,
                       std::function<void(const QString &)> onOutput,
                       std::function<void(const CommandResult &)> onFinished) {
        auto *proc = new QProcess();
        auto locker = std::make_shared<QEventLoopLocker>();
        auto stdOutBuf = std::make_shared<QString>();
        auto stdErrBuf = std::make_shared<QString>();
        auto doneFlag = std::make_shared<bool>(false);

        auto *timer = new QTimer(proc);
        timer->setSingleShot(true);
        const int timeoutMs = (program == QLatin1String("pkexec")) ? 300000 : 120000;

        QObject::connect(proc, &QProcess::readyReadStandardOutput, proc, [proc, stdOutBuf, onOutput]() {
            const QString chunk = QString::fromUtf8(proc->readAllStandardOutput());
            stdOutBuf->append(chunk);
            if (onOutput && !chunk.isEmpty())
                onOutput(chunk);
        });
        QObject::connect(proc, &QProcess::readyReadStandardError, proc, [proc, stdErrBuf, onOutput]() {
            const QString chunk = QString::fromUtf8(proc->readAllStandardError());
            stdErrBuf->append(chunk);
            if (onOutput && !chunk.isEmpty())
                onOutput(chunk);
        });

        QObject::connect(timer, &QTimer::timeout, proc, [proc, stdOutBuf, stdErrBuf, doneFlag, locker, onFinished]() {
            if (*doneFlag)
                return;
            *doneFlag = true;
            proc->kill();
            CommandResult res;
            res.exitCode = -1;
            res.stdOut = *stdOutBuf;
            res.stdErr = *stdErrBuf;
            res.timedOut = true;
            if (onFinished)
                onFinished(res);
            proc->deleteLater();
        });

        QObject::connect(proc, &QProcess::errorOccurred, proc, [proc, stdOutBuf, stdErrBuf, doneFlag, timer, locker, onFinished](QProcess::ProcessError err) {
            if (*doneFlag || err != QProcess::FailedToStart)
                return;
            *doneFlag = true;
            timer->stop();
            CommandResult res;
            res.exitCode = -1;
            res.stdOut = *stdOutBuf;
            res.stdErr = *stdErrBuf;
            res.startError = proc->errorString();
            if (onFinished)
                onFinished(res);
            proc->deleteLater();
        });

        QObject::connect(proc, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), proc,
                         [proc, stdOutBuf, stdErrBuf, doneFlag, timer, locker, onFinished](int code, QProcess::ExitStatus status) {
                             if (*doneFlag)
                                 return;
                             *doneFlag = true;
                             timer->stop();
                             stdOutBuf->append(QString::fromUtf8(proc->readAllStandardOutput()));
                             stdErrBuf->append(QString::fromUtf8(proc->readAllStandardError()));
                             CommandResult res;
                             res.exitCode = (status == QProcess::NormalExit) ? code : -1;
                             res.stdOut = *stdOutBuf;
                             res.stdErr = *stdErrBuf;
                             if (onFinished)
                                 onFinished(res);
                             proc->deleteLater();
                         });

        timer->start(timeoutMs);
        proc->start(program, args, stdinData.isEmpty() ? QIODevice::ReadOnly : QIODevice::ReadWrite);
        if (!stdinData.isEmpty()) {
            proc->write(stdinData);
            proc->closeWriteChannel();
        }
    };

    return deps;
}

DisksBackend::DisksBackend(QObject *parent)
    : DisksBackend(defaultDependencies(), parent) {
}

DisksBackend::DisksBackend(const Dependencies &deps, QObject *parent)
    : QObject(parent), m_deps(deps) {
    if (m_deps.homeDir.isEmpty())
        m_deps.homeDir = QDir::homePath();
    m_analyzerPath = m_deps.homeDir;
    rebuildBreadcrumbs();
    if (m_deps.autoLoad)
        refreshAll();
}

DisksBackend::~DisksBackend() {
    ++m_hashGeneration;
    ++m_scanGeneration;
    if (m_scanProcess) {
        m_scanProcess->kill();
        m_scanProcess->waitForFinished(500);
        m_scanProcess->deleteLater();
        m_scanProcess = nullptr;
    }
}

void DisksBackend::setBusy(bool value) {
    const bool was = (m_busyCount > 0);
    m_busyCount = qMax(0, m_busyCount + (value ? 1 : -1));
    const bool now = (m_busyCount > 0);
    if (was != now)
        emit busyChanged();
}

void DisksBackend::setActiveTab(const QString &tab) {
    const QString clean = tab.trimmed().toLower();
    static const QStringList valid{
        QStringLiteral("overview"),
        QStringLiteral("drives"),
        QStringLiteral("analyzer"),
        QStringLiteral("health"),
        QStringLiteral("flasher")
    };
    if (!valid.contains(clean) || m_activeTab == clean)
        return;
    m_activeTab = clean;
    emit navigationChanged();
}

void DisksBackend::setLogDrawerOpen(bool open) {
    if (m_logDrawerOpen == open)
        return;
    m_logDrawerOpen = open;
    emit logChanged();
}

void DisksBackend::clearLiveLog() {
    m_liveLogText.clear();
    emit logChanged();
}

void DisksBackend::clearBanner() {
    m_statusBanner.clear();
    m_statusBannerError = false;
    emit bannerChanged();
}

void DisksBackend::showNotice(const QString &message, bool isError) {
    setBanner(message, isError);
}

void DisksBackend::appendLog(const QString &text) {
    if (text.isEmpty())
        return;
    m_liveLogText.append(text);
    if (!m_liveLogText.endsWith(QLatin1Char('\n')))
        m_liveLogText.append(QLatin1Char('\n'));
    if (m_liveLogText.size() > 64000)
        m_liveLogText = m_liveLogText.right(48000);
    emit logChanged();
}

void DisksBackend::setBanner(const QString &text, bool isError) {
    m_statusBanner = text;
    m_statusBannerError = isError;
    emit bannerChanged();
}

void DisksBackend::runCommand(const QString &program,
                              const QStringList &args,
                              const QByteArray &stdinData,
                              bool keepAlive,
                              std::function<void(const QString &)> onOutput,
                              std::function<void(const CommandResult &)> onFinished) {
    if (keepAlive) {
        QString line = QStringLiteral("$ ") + program + QLatin1Char(' ') + args.join(QLatin1Char(' '));
        if (!stdinData.isEmpty())
            line += QStringLiteral("  [stdin redacted]");
        appendLog(line);
    }
    if (!m_deps.runAsync) {
        CommandResult res;
        res.exitCode = -1;
        res.startError = QStringLiteral("No async command runner configured");
        if (onFinished)
            onFinished(res);
        return;
    }
    QPointer<DisksBackend> self(this);
    m_deps.runAsync(
        program, args, stdinData,
        [self, keepAlive, onOutput](const QString &chunk) {
            if (!self)
                return;
            if (keepAlive)
                self->appendLog(chunk);
            if (onOutput)
                onOutput(chunk);
        },
        [self, onFinished](const CommandResult &res) {
            if (!self)
                return;
            if (onFinished)
                onFinished(res);
        });
}

// =============================================================================
// VALIDATORS
// =============================================================================

bool DisksBackend::isValidBlockDevicePath(const QString &path) {
    static const QRegularExpression re(
        QStringLiteral("^/dev/(sd[a-z]+[0-9]*|nvme[0-9]+n[0-9]+(p[0-9]+)?|mmcblk[0-9]+(p[0-9]+)?|vd[a-z]+[0-9]*|mapper/[A-Za-z0-9._-]+)$"));
    return re.match(path.trimmed()).hasMatch();
}

bool DisksBackend::isValidWholeDiskPath(const QString &path) {
    static const QRegularExpression re(
        QStringLiteral("^/dev/(sd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+|vd[a-z]+)$"));
    return re.match(path.trimmed()).hasMatch();
}

bool DisksBackend::isValidUsbWholeDiskPath(const QString &path) {
    static const QRegularExpression re(QStringLiteral("^/dev/(sd[a-z]+|mmcblk[0-9]+)$"));
    return re.match(path.trimmed()).hasMatch();
}

bool DisksBackend::isValidFilesystemType(const QString &fsType) {
    const QString fs = fsType.trimmed().toLower();
    return fs == QLatin1String("ext4")
        || fs == QLatin1String("btrfs")
        || fs == QLatin1String("exfat")
        || fs == QLatin1String("vfat");
}

bool DisksBackend::isValidVolumeLabel(const QString &label, const QString &fsType) {
    const QString trimmed = label.trimmed();
    if (trimmed.isEmpty())
        return true;
    if (trimmed.startsWith(QLatin1Char('-')))
        return false;
    static const QRegularExpression safeRe(QStringLiteral("^[A-Za-z0-9 _.-]+$"));
    if (!safeRe.match(trimmed).hasMatch())
        return false;
    const QString fs = fsType.trimmed().toLower();
    if (fs == QLatin1String("vfat"))
        return trimmed.toUtf8().size() <= 11;
    return trimmed.toUtf8().size() <= 16;
}

bool DisksBackend::isValidImageFile(const QString &path) {
    const QFileInfo fi(path.trimmed());
    if (!fi.exists() || !fi.isFile() || !fi.isReadable() || fi.size() <= 0)
        return false;
    const QString lower = fi.fileName().toLower();
    return lower.endsWith(QLatin1String(".iso")) || lower.endsWith(QLatin1String(".img"));
}

bool DisksBackend::isProtectedMountpoint(const QString &mountpoint) {
    const QString clean = mountpoint.trimmed();
    static const QStringList protectedPaths{
        QStringLiteral("/"),
        QStringLiteral("/boot"),
        QStringLiteral("/boot/efi"),
        QStringLiteral("/efi"),
        QStringLiteral("/home"),
        QStringLiteral("/usr"),
        QStringLiteral("/var"),
        QStringLiteral("/etc"),
        QStringLiteral("[SWAP]")
    };
    return protectedPaths.contains(clean);
}

bool DisksBackend::isSafeTrashTarget(const QString &path, const QString &homeDir) {
    const QString rawHome = homeDir.trimmed();
    const QString rawPath = path.trimmed();
    if (rawHome.isEmpty() || rawPath.isEmpty())
        return false;

    const QFileInfo homeInfo(rawHome);
    const QString canonHome = homeInfo.canonicalFilePath().isEmpty()
        ? QDir::cleanPath(homeInfo.absoluteFilePath())
        : homeInfo.canonicalFilePath();

    const QFileInfo targetInfo(rawPath);
    if (!targetInfo.exists())
        return false;
    const QString canonTarget = targetInfo.canonicalFilePath().isEmpty()
        ? QDir::cleanPath(targetInfo.absoluteFilePath())
        : targetInfo.canonicalFilePath();

    if (canonTarget == canonHome)
        return false;
    if (!canonTarget.startsWith(canonHome + QLatin1Char('/')))
        return false;

    static const QStringList forbiddenRel{
        QStringLiteral("/.config"),
        QStringLiteral("/.local"),
        QStringLiteral("/.ssh"),
        QStringLiteral("/.gnupg")
    };
    for (const QString &rel : forbiddenRel) {
        const QString protectedDir = canonHome + rel;
        if (canonTarget == protectedDir || canonTarget.startsWith(protectedDir + QLatin1Char('/')))
            return false;
    }
    return true;
}

bool DisksBackend::isRemovableFlashTarget(const QVariantMap &driveMap) {
    const QString path = driveMap.value(QStringLiteral("path")).toString();
    if (!isValidUsbWholeDiskPath(path))
        return false;
    const bool rem = driveMap.value(QStringLiteral("removable")).toBool()
        || driveMap.value(QStringLiteral("hotplug")).toBool()
        || driveMap.value(QStringLiteral("transport")).toString().toLower() == QLatin1String("usb");
    if (!rem)
        return false;
    if (driveMap.value(QStringLiteral("sizeBytes")).toLongLong() <= 0)
        return false;
    if (driveMap.value(QStringLiteral("readOnly")).toBool())
        return false;
    if (driveMap.value(QStringLiteral("hasSystemMount")).toBool())
        return false;
    return true;
}

// =============================================================================
// PARSERS & HELPERS
// =============================================================================

QString DisksBackend::formatBytes(qint64 bytes) {
    if (bytes <= 0)
        return QStringLiteral("0 B");
    const double b = static_cast<double>(bytes);
    if (bytes < 1024LL)
        return QStringLiteral("%1 B").arg(bytes);
    if (bytes < 1024LL * 1024LL)
        return QStringLiteral("%1 KiB").arg(QString::number(b / 1024.0, 'f', 1));
    if (bytes < 1024LL * 1024LL * 1024LL)
        return QStringLiteral("%1 MiB").arg(QString::number(b / (1024.0 * 1024.0), 'f', 1));
    if (bytes < 1024LL * 1024LL * 1024LL * 1024LL)
        return QStringLiteral("%1 GiB").arg(QString::number(b / (1024.0 * 1024.0 * 1024.0), 'f', 1));
    return QStringLiteral("%1 TiB").arg(QString::number(b / (1024.0 * 1024.0 * 1024.0 * 1024.0), 'f', 2));
}

QVariantMap DisksBackend::parseLsblkJson(const QByteArray &json) {
    QVariantMap result;
    QVariantList drives;
    QVariantList removableDrives;
    int mountedCount = 0;

    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isObject()) {
        result.insert(QStringLiteral("drives"), drives);
        result.insert(QStringLiteral("removableDrives"), removableDrives);
        result.insert(QStringLiteral("mountedCount"), 0);
        return result;
    }

    const QJsonArray devs = doc.object().value(QStringLiteral("blockdevices")).toArray();
    for (const QJsonValue &val : devs) {
        if (!val.isObject())
            continue;
        const QJsonObject obj = val.toObject();
        const QString name = obj.value(QStringLiteral("name")).toString();
        const QString type = obj.value(QStringLiteral("type")).toString();
        if (type != QLatin1String("disk")
            || name.startsWith(QLatin1String("loop"))
            || name.startsWith(QLatin1String("zram"))) {
            continue;
        }

        QString path = obj.value(QStringLiteral("path")).toString();
        if (path.isEmpty() && !name.isEmpty())
            path = QStringLiteral("/dev/") + name;
        const qint64 sizeBytes = jsonToBytes(obj.value(QStringLiteral("size")));
        const QString model = obj.value(QStringLiteral("model")).toString().trimmed();
        const QString vendor = obj.value(QStringLiteral("vendor")).toString().trimmed();
        const QString serial = obj.value(QStringLiteral("serial")).toString().trimmed();
        const QString tran = obj.value(QStringLiteral("tran")).toString().trimmed().toLower();
        const bool rm = jsonToBool(obj.value(QStringLiteral("rm")));
        const bool ro = jsonToBool(obj.value(QStringLiteral("ro")));
        const bool hotplug = jsonToBool(obj.value(QStringLiteral("hotplug")));
        const bool rota = jsonToBool(obj.value(QStringLiteral("rota")));

        QVariantList partitions;
        QStringList allMounts;
        bool anyMounted = false;
        collectPartitionNodes(obj.value(QStringLiteral("children")).toArray(), name,
                              &partitions, &allMounts, &anyMounted);

        // Also handle unpartitioned whole-disk filesystems (e.g. FAT32 USB flash or ISO)
        const QJsonArray diskMps = obj.value(QStringLiteral("mountpoints")).toArray();
        for (const QJsonValue &mv : diskMps) {
            const QString s = mv.toString();
            if (!s.isEmpty() && !allMounts.contains(s))
                allMounts.append(s);
        }
        const QString singleDiskMp = obj.value(QStringLiteral("mountpoint")).toString();
        if (!singleDiskMp.isEmpty() && !allMounts.contains(singleDiskMp))
            allMounts.append(singleDiskMp);
        if (!allMounts.isEmpty())
            anyMounted = true;

        const bool hasSys = hasAnyProtectedMount(allMounts);
        for (const QVariant &pv : partitions) {
            if (pv.toMap().value(QStringLiteral("mounted")).toBool())
                ++mountedCount;
        }
        if (partitions.isEmpty() && !singleDiskMp.isEmpty())
            ++mountedCount;

        QString displayModel = model;
        if (!vendor.isEmpty() && !displayModel.startsWith(vendor, Qt::CaseInsensitive))
            displayModel = vendor + QLatin1Char(' ') + displayModel;
        if (displayModel.trimmed().isEmpty())
            displayModel = path;

        QVariantMap dm;
        dm.insert(QStringLiteral("name"), name);
        dm.insert(QStringLiteral("path"), path);
        dm.insert(QStringLiteral("model"), displayModel.trimmed());
        dm.insert(QStringLiteral("serial"), serial);
        dm.insert(QStringLiteral("transport"), tran.isEmpty() ? QStringLiteral("block") : tran);
        dm.insert(QStringLiteral("removable"), rm);
        dm.insert(QStringLiteral("readOnly"), ro);
        dm.insert(QStringLiteral("hotplug"), hotplug);
        dm.insert(QStringLiteral("rotational"), rota);
        dm.insert(QStringLiteral("mediaKind"), tran == QLatin1String("nvme") ? QStringLiteral("NVMe SSD")
                                            : (rota ? QStringLiteral("HDD") : QStringLiteral("SSD / Flash")));
        dm.insert(QStringLiteral("sizeBytes"), sizeBytes);
        dm.insert(QStringLiteral("sizeText"), formatBytes(sizeBytes));
        dm.insert(QStringLiteral("noMedia"), sizeBytes <= 0);
        dm.insert(QStringLiteral("mounted"), anyMounted);
        dm.insert(QStringLiteral("hasSystemMount"), hasSys);
        dm.insert(QStringLiteral("partitions"), partitions);
        dm.insert(QStringLiteral("partitionCount"), partitions.size());
        dm.insert(QStringLiteral("usbFlashEligible"), isRemovableFlashTarget(dm));
        dm.insert(QStringLiteral("firmware"), QString());
        dm.insert(QStringLiteral("controllerState"), QString());
        dm.insert(QStringLiteral("scheduler"), QString());
        dm.insert(QStringLiteral("trimSupported"), !rota && sizeBytes > 0);
        dm.insert(QStringLiteral("tempC"), -1);

        drives.append(dm);
        if (dm.value(QStringLiteral("usbFlashEligible")).toBool())
            removableDrives.append(dm);
    }

    result.insert(QStringLiteral("drives"), drives);
    result.insert(QStringLiteral("removableDrives"), removableDrives);
    result.insert(QStringLiteral("mountedCount"), mountedCount);
    return result;
}

QVariantMap DisksBackend::parseDfOutput(const QString &text) {
    QVariantMap out;
    out.insert(QStringLiteral("totalBytes"), 0LL);
    out.insert(QStringLiteral("usedBytes"), 0LL);
    out.insert(QStringLiteral("availBytes"), 0LL);
    out.insert(QStringLiteral("usedPercent"), 0);
    out.insert(QStringLiteral("mountpoint"), QString());
    out.insert(QStringLiteral("fstype"), QString());

    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    static const QRegularExpression wsRe(QStringLiteral("\\s+"));

    QVariantMap bestFallback;
    bool foundRoot = false;
    bool foundHome = false;

    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1String("Filesystem")))
            continue;
        const QStringList cols = line.split(wsRe, Qt::SkipEmptyParts);
        if (cols.size() < 7)
            continue;
        const QString fs = cols.at(1).toLower();
        if (fs == QLatin1String("tmpfs")
            || fs == QLatin1String("devtmpfs")
            || fs == QLatin1String("squashfs")
            || fs == QLatin1String("overlay")
            || fs == QLatin1String("efivarfs"))
            continue;

        bool ok1 = false, ok2 = false, ok3 = false;
        const qint64 tot = cols.at(2).toLongLong(&ok1);
        const qint64 used = cols.at(3).toLongLong(&ok2);
        const qint64 avail = cols.at(4).toLongLong(&ok3);
        const int pct = parsePercentText(cols.at(5));
        const QString mp = cols.mid(6).join(QLatin1Char(' '));
        if (!ok1 || !ok2 || !ok3 || tot <= 0)
            continue;

        QVariantMap cand;
        cand.insert(QStringLiteral("totalBytes"), tot);
        cand.insert(QStringLiteral("usedBytes"), used);
        cand.insert(QStringLiteral("availBytes"), avail);
        cand.insert(QStringLiteral("usedPercent"), pct);
        cand.insert(QStringLiteral("mountpoint"), mp);
        cand.insert(QStringLiteral("fstype"), fs);

        if (mp == QLatin1String("/")) {
            out = cand;
            foundRoot = true;
            break;
        }
        if (mp == QLatin1String("/home") && !foundRoot) {
            out = cand;
            foundHome = true;
        } else if (!foundRoot && !foundHome
                   && tot > bestFallback.value(QStringLiteral("totalBytes")).toLongLong()) {
            bestFallback = cand;
        }
    }

    if (!foundRoot && !foundHome && !bestFallback.isEmpty())
        out = bestFallback;
    return out;
}

QVariantList DisksBackend::parseDuOutput(const QString &text, const QString &baseDir, qint64 *totalOut) {
    QVariantList entries;
    const QString cleanBase = QDir::cleanPath(baseDir);
    qint64 summaryTotal = 0;
    qint64 childrenSum = 0;

    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &raw : lines) {
        const qsizetype tab = raw.indexOf(QLatin1Char('\t'));
        if (tab <= 0)
            continue;
        bool ok = false;
        const qint64 bytes = raw.left(tab).trimmed().toLongLong(&ok);
        if (!ok || bytes < 0)
            continue;
        const QString path = QDir::cleanPath(raw.mid(tab + 1).trimmed());
        if (path.isEmpty())
            continue;
        if (path == cleanBase) {
            summaryTotal = bytes;
            continue;
        }

        const QFileInfo fi(path);
        const QString name = fi.fileName().isEmpty() ? path : fi.fileName();
        const bool isDir = fi.exists() ? fi.isDir() : true;

        QVariantMap em;
        em.insert(QStringLiteral("name"), name);
        em.insert(QStringLiteral("path"), path);
        em.insert(QStringLiteral("sizeBytes"), bytes);
        em.insert(QStringLiteral("sizeText"), formatBytes(bytes));
        em.insert(QStringLiteral("isDir"), isDir);
        em.insert(QStringLiteral("percent"), 0);
        entries.append(em);
        childrenSum += bytes;
    }

    std::sort(entries.begin(), entries.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("sizeBytes")).toLongLong()
            > b.toMap().value(QStringLiteral("sizeBytes")).toLongLong();
    });

    const qint64 effectiveTotal = summaryTotal > 0 ? summaryTotal : childrenSum;
    if (totalOut)
        *totalOut = effectiveTotal;

    for (int i = 0; i < entries.size(); ++i) {
        QVariantMap m = entries.at(i).toMap();
        const qint64 sz = m.value(QStringLiteral("sizeBytes")).toLongLong();
        const int pct = effectiveTotal > 0 ? qBound(1, static_cast<int>(qRound((sz * 100.0) / effectiveTotal)), 100) : 0;
        m.insert(QStringLiteral("percent"), sz > 0 ? pct : 0);
        entries[i] = m;
    }

    return entries;
}

QVariantMap DisksBackend::parseSmartctlJson(const QByteArray &json) {
    QVariantMap out;
    out.insert(QStringLiteral("valid"), false);

    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isObject())
        return out;
    const QJsonObject root = doc.object();
    const QJsonObject smartStatus = root.value(QStringLiteral("smart_status")).toObject();
    const QJsonObject nvmeHealth = root.value(QStringLiteral("nvme_smart_health_information_log")).toObject();
    const QJsonObject tempObj = root.value(QStringLiteral("temperature")).toObject();
    const QJsonObject pohObj = root.value(QStringLiteral("power_on_time")).toObject();
    const QJsonObject devObj = root.value(QStringLiteral("device")).toObject();

    const bool passed = smartStatus.contains(QStringLiteral("passed"))
        ? smartStatus.value(QStringLiteral("passed")).toBool()
        : true;
    int tempC = -1;
    if (tempObj.contains(QStringLiteral("current")))
        tempC = tempObj.value(QStringLiteral("current")).toInt(-1);
    else if (nvmeHealth.contains(QStringLiteral("temperature")))
        tempC = nvmeHealth.value(QStringLiteral("temperature")).toInt(-1);

    int poh = pohObj.value(QStringLiteral("hours")).toInt(-1);
    if (poh < 0 && nvmeHealth.contains(QStringLiteral("power_on_hours")))
        poh = nvmeHealth.value(QStringLiteral("power_on_hours")).toInt(-1);

    int wearPercent = -1;
    QString dataWrittenText;
    int mediaErrors = -1;

    if (!nvmeHealth.isEmpty()) {
        wearPercent = nvmeHealth.value(QStringLiteral("percentage_used")).toInt(-1);
        mediaErrors = nvmeHealth.value(QStringLiteral("media_errors")).toInt(0);
        const qint64 dataUnits = static_cast<qint64>(nvmeHealth.value(QStringLiteral("data_units_written")).toDouble(0));
        if (dataUnits > 0)
            dataWrittenText = formatBytes(dataUnits * 512000LL);
    }

    QString protocol = devObj.value(QStringLiteral("protocol")).toString();
    if (protocol.isEmpty())
        protocol = !nvmeHealth.isEmpty() ? QStringLiteral("NVMe") : QStringLiteral("ATA");

    out.insert(QStringLiteral("valid"), true);
    out.insert(QStringLiteral("passed"), passed);
    out.insert(QStringLiteral("temperatureC"), tempC);
    out.insert(QStringLiteral("powerOnHours"), poh);
    out.insert(QStringLiteral("wearPercent"), wearPercent);
    out.insert(QStringLiteral("dataWrittenText"), dataWrittenText);
    out.insert(QStringLiteral("mediaErrors"), mediaErrors);
    out.insert(QStringLiteral("model"), root.value(QStringLiteral("model_name")).toString().trimmed());
    out.insert(QStringLiteral("firmware"), root.value(QStringLiteral("firmware_version")).toString().trimmed());
    out.insert(QStringLiteral("protocol"), protocol);
    return out;
}

QVariantMap DisksBackend::parseDdProgressLine(const QString &line, qint64 totalBytes) {
    QVariantMap out;
    out.insert(QStringLiteral("matched"), false);
    out.insert(QStringLiteral("bytesCopied"), 0LL);
    out.insert(QStringLiteral("percent"), 0);
    out.insert(QStringLiteral("speedText"), QString());

    static const QRegularExpression bytesRe(QStringLiteral("^\\s*(\\d+)\\s+bytes\\b"));
    const auto bm = bytesRe.match(line);
    if (!bm.hasMatch())
        return out;

    bool ok = false;
    const qint64 copied = bm.captured(1).toLongLong(&ok);
    if (!ok)
        return out;

    QString speed;
    static const QRegularExpression speedRe(QStringLiteral("([0-9.,]+\\s*(?:[kMGT]i?)?B/s)"));
    const auto sm = speedRe.match(line);
    if (sm.hasMatch())
        speed = sm.captured(1).trimmed();

    int pct = 0;
    if (totalBytes > 0)
        pct = qBound(0, static_cast<int>(qRound((copied * 100.0) / totalBytes)), 100);

    out.insert(QStringLiteral("matched"), true);
    out.insert(QStringLiteral("bytesCopied"), copied);
    out.insert(QStringLiteral("percent"), pct);
    out.insert(QStringLiteral("speedText"), speed);
    return out;
}

QVariantMap DisksBackend::readSysfsDriveInfo(const QString &sysfsRoot, const QString &devName) {
    QVariantMap info;
    info.insert(QStringLiteral("scheduler"), QString());
    info.insert(QStringLiteral("trimSupported"), false);
    info.insert(QStringLiteral("firmware"), QString());
    info.insert(QStringLiteral("controllerState"), QString());
    info.insert(QStringLiteral("tempC"), -1);

    if (devName.isEmpty() || devName.contains(QLatin1Char('/')) || devName.contains(QLatin1String("..")))
        return info;

    const QString root = QDir::cleanPath(sysfsRoot);
    const QString schedRaw = readTrimmedText(root + QStringLiteral("/block/") + devName + QStringLiteral("/queue/scheduler"));
    if (!schedRaw.isEmpty()) {
        static const QRegularExpression bracketRe(QStringLiteral("\\[([^\\]]+)\\]"));
        const auto m = bracketRe.match(schedRaw);
        info.insert(QStringLiteral("scheduler"), m.hasMatch() ? m.captured(1).trimmed() : schedRaw.section(QLatin1Char(' '), 0, 0));
    }

    const qint64 discardMax = readTrimmedText(root + QStringLiteral("/block/") + devName + QStringLiteral("/queue/discard_max_bytes")).toLongLong();
    info.insert(QStringLiteral("trimSupported"), discardMax > 0);

    static const QRegularExpression nvmeCtrlRe(QStringLiteral("^(nvme[0-9]+)n[0-9]+$"));
    const auto nm = nvmeCtrlRe.match(devName);
    if (nm.hasMatch()) {
        const QString ctrl = nm.captured(1);
        const QString ctrlDir = root + QStringLiteral("/class/nvme/") + ctrl;
        const QString fw = readTrimmedText(ctrlDir + QStringLiteral("/firmware_rev"));
        const QString st = readTrimmedText(ctrlDir + QStringLiteral("/state"));
        if (!fw.isEmpty())
            info.insert(QStringLiteral("firmware"), fw);
        if (!st.isEmpty())
            info.insert(QStringLiteral("controllerState"), st);

        const QDir cd(ctrlDir);
        const QStringList hwmons = cd.entryList({QStringLiteral("hwmon*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString &hw : hwmons) {
            bool ok = false;
            const qint64 milliC = readTrimmedText(ctrlDir + QLatin1Char('/') + hw + QStringLiteral("/temp1_input")).toLongLong(&ok);
            if (ok && milliC > 0) {
                info.insert(QStringLiteral("tempC"), static_cast<int>(qRound(milliC / 1000.0)));
                break;
            }
        }
    }

    return info;
}

// =============================================================================
// REFRESH & DATA QUERIES
// =============================================================================

void DisksBackend::refreshAll() {
    m_demoMode = false;
    m_lsblkAvailable = !m_deps.findExecutable(QStringLiteral("lsblk")).isEmpty();
    m_udisksAvailable = !m_deps.findExecutable(QStringLiteral("udisksctl")).isEmpty();
    m_smartctlAvailable = !m_deps.findExecutable(QStringLiteral("smartctl")).isEmpty();
    m_btrfsAvailable = !m_deps.findExecutable(QStringLiteral("btrfs")).isEmpty();
    m_cryptsetupAvailable = !m_deps.findExecutable(QStringLiteral("cryptsetup")).isEmpty();
    m_ddAvailable = !m_deps.findExecutable(QStringLiteral("dd")).isEmpty();
    emit stateChanged();

    if (m_lsblkAvailable)
        queryLsblk();
    queryDf();
    queryCacheInsights();
    scanDirectory(m_analyzerPath);
}

void DisksBackend::queryLsblk() {
    runCommand(QStringLiteral("lsblk"),
               {QStringLiteral("-J"), QStringLiteral("-b"),
                QStringLiteral("-o"),
                QStringLiteral("NAME,KNAME,PATH,TYPE,SIZE,FSTYPE,FSVER,LABEL,UUID,MOUNTPOINT,MOUNTPOINTS,MODEL,SERIAL,TRAN,RM,RO,HOTPLUG,ROTA,VENDOR,PKNAME,FSUSED,FSAVAIL,FSUSE%")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode)
                       return;
                   if (res.exitCode != 0) {
                       setBanner(tr("Failed to inspect block devices: %1").arg(formatRunnerError(res)), true);
                       return;
                   }
                   const QVariantMap parsed = parseLsblkJson(res.stdOut.toUtf8());
                   m_drives = parsed.value(QStringLiteral("drives")).toList();
                   m_removableDrives = parsed.value(QStringLiteral("removableDrives")).toList();
                   m_mountedVolumeCount = parsed.value(QStringLiteral("mountedCount")).toInt();
                   enrichDrivesWithSysfs();
                   ensureValidSelection();
                   emit drivesChanged();
                   emit selectionChanged();
               });
}

void DisksBackend::enrichDrivesWithSysfs() {
    int hottest = -1;
    for (int i = 0; i < m_drives.size(); ++i) {
        QVariantMap dm = m_drives.at(i).toMap();
        const QString devName = dm.value(QStringLiteral("name")).toString();
        const QVariantMap sys = readSysfsDriveInfo(m_deps.sysfsRoot, devName);
        if (!sys.value(QStringLiteral("scheduler")).toString().isEmpty())
            dm.insert(QStringLiteral("scheduler"), sys.value(QStringLiteral("scheduler")));
        if (!sys.value(QStringLiteral("firmware")).toString().isEmpty())
            dm.insert(QStringLiteral("firmware"), sys.value(QStringLiteral("firmware")));
        if (!sys.value(QStringLiteral("controllerState")).toString().isEmpty())
            dm.insert(QStringLiteral("controllerState"), sys.value(QStringLiteral("controllerState")));
        if (sys.value(QStringLiteral("trimSupported")).toBool())
            dm.insert(QStringLiteral("trimSupported"), true);
        const int temp = sys.value(QStringLiteral("tempC"), -1).toInt();
        if (temp > 0) {
            dm.insert(QStringLiteral("tempC"), temp);
            if (temp > hottest)
                hottest = temp;
        }
        m_drives[i] = dm;
    }
    m_hottestDriveTempC = hottest;
}

void DisksBackend::queryDf() {
    runCommand(QStringLiteral("df"),
               {QStringLiteral("-B1"), QStringLiteral("-T"),
                QStringLiteral("-x"), QStringLiteral("tmpfs"),
                QStringLiteral("-x"), QStringLiteral("devtmpfs"),
                QStringLiteral("-x"), QStringLiteral("squashfs"),
                QStringLiteral("-x"), QStringLiteral("overlay")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   const QVariantMap df = parseDfOutput(res.stdOut);
                   m_rootTotalBytes = df.value(QStringLiteral("totalBytes")).toLongLong();
                   m_rootUsedBytes = df.value(QStringLiteral("usedBytes")).toLongLong();
                   m_rootAvailBytes = df.value(QStringLiteral("availBytes")).toLongLong();
                   m_rootUsedPercent = df.value(QStringLiteral("usedPercent")).toInt();
                   if (m_rootTotalBytes > 0) {
                       m_rootSummaryText = tr("%1 used of %2 (%3 free)")
                                               .arg(formatBytes(m_rootUsedBytes),
                                                    formatBytes(m_rootTotalBytes),
                                                    formatBytes(m_rootAvailBytes));
                   } else {
                       m_rootSummaryText = tr("Unavailable");
                   }
                   emit stateChanged();
               });
}

void DisksBackend::queryCacheInsights() {
    struct Target {
        QString label;
        QString path;
        QString kind;
    };
    const QList<Target> targets{
        {tr("User Cache"), m_deps.homeDir + QStringLiteral("/.cache"), QStringLiteral("open")},
        {tr("Trash"), m_deps.homeDir + QStringLiteral("/.local/share/Trash"), QStringLiteral("open")},
        {tr("Flatpak Data"), m_deps.homeDir + QStringLiteral("/.local/share/flatpak"), QStringLiteral("open")},
        {tr("Pacman Package Cache"), QStringLiteral("/var/cache/pacman/pkg"), QStringLiteral("store")}
    };

    m_cacheInsights.clear();
    for (const Target &t : targets) {
        const QFileInfo fi(t.path);
        if (!fi.exists() || !fi.isDir())
            continue;
        QVariantMap item;
        item.insert(QStringLiteral("label"), t.label);
        item.insert(QStringLiteral("path"), t.path);
        item.insert(QStringLiteral("kind"), t.kind);
        item.insert(QStringLiteral("sizeBytes"), 0LL);
        item.insert(QStringLiteral("sizeText"), tr("Scanning..."));
        m_cacheInsights.append(item);
    }
    emit cacheInsightsChanged();

    for (int i = 0; i < m_cacheInsights.size(); ++i) {
        const QString targetPath = m_cacheInsights.at(i).toMap().value(QStringLiteral("path")).toString();
        runCommand(QStringLiteral("du"), {QStringLiteral("-s"), QStringLiteral("-B1"), QStringLiteral("--"), targetPath},
                   {}, false, nullptr, [this, targetPath](const CommandResult &res) {
                       if (m_demoMode)
                           return;
                       qint64 bytes = -1;
                       if (res.exitCode == 0) {
                           const QString line = res.stdOut.section(QLatin1Char('\n'), 0, 0).trimmed();
                           const qsizetype tab = line.indexOf(QLatin1Char('\t'));
                           if (tab > 0)
                               bytes = line.left(tab).trimmed().toLongLong();
                       }
                       if (bytes < 0 && res.stdOut.isEmpty() && QFileInfo::exists(targetPath))
                           bytes = computeDirSizeFallback(targetPath);

                       for (int j = 0; j < m_cacheInsights.size(); ++j) {
                           QVariantMap item = m_cacheInsights.at(j).toMap();
                           if (item.value(QStringLiteral("path")).toString() == targetPath) {
                               item.insert(QStringLiteral("sizeBytes"), qMax(0LL, bytes));
                               item.insert(QStringLiteral("sizeText"), bytes >= 0 ? formatBytes(bytes) : tr("Restricted"));
                               m_cacheInsights[j] = item;
                               break;
                           }
                       }
                       emit cacheInsightsChanged();
                   });
    }
}

// =============================================================================
// SELECTION HELPERS
// =============================================================================

QVariantMap DisksBackend::findDriveByPath(const QString &path) const {
    for (const QVariant &v : m_drives) {
        const QVariantMap dm = v.toMap();
        if (dm.value(QStringLiteral("path")).toString() == path)
            return dm;
    }
    return {};
}

QVariantMap DisksBackend::findPartitionByPath(const QString &path, QVariantMap *parentDriveOut) const {
    for (const QVariant &v : m_drives) {
        const QVariantMap dm = v.toMap();
        const QVariantList parts = dm.value(QStringLiteral("partitions")).toList();
        for (const QVariant &pv : parts) {
            const QVariantMap pm = pv.toMap();
            if (pm.value(QStringLiteral("path")).toString() == path) {
                if (parentDriveOut)
                    *parentDriveOut = dm;
                return pm;
            }
        }
    }
    return {};
}

QVariantMap DisksBackend::selectedDrive() const {
    return findDriveByPath(m_selectedDrivePath);
}

QVariantMap DisksBackend::selectedPartition() const {
    return findPartitionByPath(m_selectedPartitionPath);
}

void DisksBackend::ensureValidSelection() {
    if (findDriveByPath(m_selectedDrivePath).isEmpty() && !m_drives.isEmpty()) {
        QString best;
        for (const QVariant &dv : std::as_const(m_drives)) {
            const QVariantMap dm = dv.toMap();
            if (dm.value(QStringLiteral("hasSystemMount")).toBool()) {
                best = dm.value(QStringLiteral("path")).toString();
                break;
            }
        }
        if (best.isEmpty()) {
            for (const QVariant &dv : std::as_const(m_drives)) {
                const QVariantMap dm = dv.toMap();
                if (dm.value(QStringLiteral("sizeBytes")).toLongLong() > 0) {
                    best = dm.value(QStringLiteral("path")).toString();
                    break;
                }
            }
        }
        if (best.isEmpty())
            best = m_drives.constFirst().toMap().value(QStringLiteral("path")).toString();
        m_selectedDrivePath = best;
    }

    const QVariantMap curDrive = findDriveByPath(m_selectedDrivePath);
    const QVariantList parts = curDrive.value(QStringLiteral("partitions")).toList();
    bool partInDrive = false;
    for (const QVariant &pv : parts) {
        if (pv.toMap().value(QStringLiteral("path")).toString() == m_selectedPartitionPath) {
            partInDrive = true;
            break;
        }
    }
    if (!partInDrive) {
        m_selectedPartitionPath = parts.isEmpty()
            ? QString()
            : parts.constFirst().toMap().value(QStringLiteral("path")).toString();
    }

    bool flashStillPresent = false;
    for (const QVariant &rv : m_removableDrives) {
        if (rv.toMap().value(QStringLiteral("path")).toString() == m_flashTargetDevice) {
            flashStillPresent = true;
            break;
        }
    }
    if (!flashStillPresent) {
        m_flashTargetDevice = m_removableDrives.isEmpty()
            ? QString()
            : m_removableDrives.constFirst().toMap().value(QStringLiteral("path")).toString();
        emit flasherChanged();
    }
}

void DisksBackend::selectDrive(const QString &devicePath) {
    if (findDriveByPath(devicePath).isEmpty() || m_selectedDrivePath == devicePath)
        return;
    m_selectedDrivePath = devicePath;
    ensureValidSelection();
    emit selectionChanged();
}

void DisksBackend::selectPartition(const QString &devicePath) {
    QVariantMap parentDrive;
    const QVariantMap part = findPartitionByPath(devicePath, &parentDrive);
    if (part.isEmpty())
        return;
    m_selectedDrivePath = parentDrive.value(QStringLiteral("path")).toString();
    m_selectedPartitionPath = devicePath;
    emit selectionChanged();
}

// =============================================================================
// DRIVE & PARTITION ACTIONS
// =============================================================================

void DisksBackend::mountPartition(const QString &devicePath) {
    if (!isValidBlockDevicePath(devicePath)) {
        setBanner(tr("Invalid block device path."), true);
        return;
    }
    if (m_demoMode) {
        setBanner(tr("Mounted %1").arg(devicePath), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("udisksctl"),
               {QStringLiteral("mount"), QStringLiteral("-b"), devicePath, QStringLiteral("--no-user-interaction")},
               {}, true, nullptr, [this, devicePath](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Mounted %1").arg(devicePath), false);
                       queryLsblk();
                   } else {
                       setBanner(tr("Failed to mount %1: %2").arg(devicePath, formatRunnerError(res)), true);
                   }
               });
}

void DisksBackend::unmountPartition(const QString &devicePath) {
    if (!isValidBlockDevicePath(devicePath)) {
        setBanner(tr("Invalid block device path."), true);
        return;
    }
    const QVariantMap pm = findPartitionByPath(devicePath);
    if (pm.value(QStringLiteral("isSystem")).toBool()
        || isProtectedMountpoint(pm.value(QStringLiteral("mountpoint")).toString())) {
        setBanner(tr("Cannot unmount active system partition %1.").arg(devicePath), true);
        return;
    }
    if (m_demoMode) {
        setBanner(tr("Unmounted %1").arg(devicePath), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("udisksctl"),
               {QStringLiteral("unmount"), QStringLiteral("-b"), devicePath, QStringLiteral("--no-user-interaction")},
               {}, true, nullptr, [this, devicePath](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Unmounted %1").arg(devicePath), false);
                       queryLsblk();
                   } else {
                       setBanner(tr("Failed to unmount %1: %2").arg(devicePath, formatRunnerError(res)), true);
                   }
               });
}

void DisksBackend::unlockLuks(const QString &devicePath, const QString &passphrase) {
    if (!isValidBlockDevicePath(devicePath)) {
        setBanner(tr("Invalid encrypted device path."), true);
        return;
    }
    if (passphrase.isEmpty()) {
        setBanner(tr("Enter the LUKS passphrase to unlock."), true);
        return;
    }
    if (m_demoMode) {
        setBanner(tr("Unlocked encrypted volume %1").arg(devicePath), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("udisksctl"),
               {QStringLiteral("unlock"), QStringLiteral("-b"), devicePath,
                QStringLiteral("--key-file"), QStringLiteral("/dev/stdin"),
                QStringLiteral("--no-user-interaction")},
               passphrase.toUtf8(), true, nullptr, [this, devicePath](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Unlocked encrypted volume %1").arg(devicePath), false);
                       queryLsblk();
                   } else {
                       setBanner(tr("Failed to unlock %1: %2").arg(devicePath, formatRunnerError(res)), true);
                   }
               });
}

void DisksBackend::lockLuks(const QString &devicePath) {
    if (!isValidBlockDevicePath(devicePath)) {
        setBanner(tr("Invalid encrypted device path."), true);
        return;
    }
    const QVariantMap pm = findPartitionByPath(devicePath);
    if (pm.value(QStringLiteral("isSystem")).toBool()) {
        setBanner(tr("Cannot lock active system container %1.").arg(devicePath), true);
        return;
    }
    if (m_demoMode) {
        setBanner(tr("Locked encrypted volume %1").arg(devicePath), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("udisksctl"),
               {QStringLiteral("lock"), QStringLiteral("-b"), devicePath, QStringLiteral("--no-user-interaction")},
               {}, true, nullptr, [this, devicePath](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Locked encrypted volume %1").arg(devicePath), false);
                       queryLsblk();
                   } else {
                       setBanner(tr("Failed to lock %1: %2").arg(devicePath, formatRunnerError(res)), true);
                   }
               });
}

void DisksBackend::ejectDrive(const QString &devicePath) {
    if (!isValidWholeDiskPath(devicePath)) {
        setBanner(tr("Select a whole removable drive to eject."), true);
        return;
    }
    const QVariantMap dm = findDriveByPath(devicePath);
    if (dm.isEmpty()) {
        setBanner(tr("Drive %1 was not found.").arg(devicePath), true);
        return;
    }
    if (dm.value(QStringLiteral("hasSystemMount")).toBool()
        || (!dm.value(QStringLiteral("removable")).toBool()
            && !dm.value(QStringLiteral("hotplug")).toBool()
            && dm.value(QStringLiteral("transport")).toString() != QLatin1String("usb"))) {
        setBanner(tr("Only external/removable drives without system mounts can be powered off."), true);
        return;
    }
    if (m_demoMode) {
        setBanner(tr("Safely powered off %1").arg(devicePath), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("udisksctl"),
               {QStringLiteral("power-off"), QStringLiteral("-b"), devicePath, QStringLiteral("--no-user-interaction")},
               {}, true, nullptr, [this, devicePath](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Safely powered off %1").arg(devicePath), false);
                       queryLsblk();
                   } else {
                       setBanner(tr("Failed to eject %1: %2").arg(devicePath, formatRunnerError(res)), true);
                   }
               });
}

void DisksBackend::openMountpoint(const QString &mountpoint) {
    const QString clean = mountpoint.trimmed();
    if (clean.isEmpty() || clean == QLatin1String("[SWAP]")) {
        setBanner(tr("Partition is not mounted to a browseable folder."), true);
        return;
    }
    if (m_deps.startDetached && m_deps.startDetached(QStringLiteral("xdg-open"), {clean}))
        setBanner(tr("Opened %1").arg(clean), false);
    else
        setBanner(tr("Could not launch file manager for %1.").arg(clean), true);
}

void DisksBackend::formatPartition(const QString &devicePath,
                                   const QString &fsType,
                                   const QString &label,
                                   const QString &confirmDeviceName) {
    if (!isValidBlockDevicePath(devicePath) || isValidWholeDiskPath(devicePath)) {
        setBanner(tr("Only individual partitions can be formatted here."), true);
        return;
    }
    const QString cleanFs = fsType.trimmed().toLower();
    if (!isValidFilesystemType(cleanFs)) {
        setBanner(tr("Choose a supported filesystem (ext4, btrfs, exfat, vfat)."), true);
        return;
    }
    const QString cleanLabel = label.trimmed();
    if (!isValidVolumeLabel(cleanLabel, cleanFs)) {
        setBanner(tr("Volume label uses invalid characters or exceeds filesystem limits."), true);
        return;
    }

    const QVariantMap pm = findPartitionByPath(devicePath);
    if (pm.isEmpty()) {
        setBanner(tr("Selected partition was not found."), true);
        return;
    }
    if (pm.value(QStringLiteral("mounted")).toBool()
        || pm.value(QStringLiteral("isSystem")).toBool()
        || pm.value(QStringLiteral("luksUnlocked")).toBool()) {
        setBanner(tr("Unmount and lock the partition before formatting."), true);
        return;
    }

    const QString expectedName = QFileInfo(devicePath).fileName();
    if (confirmDeviceName.trimmed() != expectedName) {
        setBanner(tr("Type '%1' exactly to confirm formatting.").arg(expectedName), true);
        return;
    }

    QStringList args;
    if (cleanFs == QLatin1String("ext4")) {
        args << QStringLiteral("mkfs.ext4") << QStringLiteral("-F");
        if (!cleanLabel.isEmpty())
            args << QStringLiteral("-L") << cleanLabel;
    } else if (cleanFs == QLatin1String("btrfs")) {
        args << QStringLiteral("mkfs.btrfs") << QStringLiteral("-f");
        if (!cleanLabel.isEmpty())
            args << QStringLiteral("-L") << cleanLabel;
    } else if (cleanFs == QLatin1String("exfat")) {
        args << QStringLiteral("mkfs.exfat");
        if (!cleanLabel.isEmpty())
            args << QStringLiteral("-L") << cleanLabel;
    } else {
        args << QStringLiteral("mkfs.vfat") << QStringLiteral("-F") << QStringLiteral("32");
        if (!cleanLabel.isEmpty())
            args << QStringLiteral("-n") << cleanLabel;
    }
    args << devicePath;

    if (m_demoMode) {
        setBanner(tr("Formatted %1 as %2").arg(devicePath, cleanFs), false);
        return;
    }

    setBusy(true);
    runCommand(QStringLiteral("pkexec"), args, {}, true, nullptr, [this, devicePath, cleanFs](const CommandResult &res) {
        setBusy(false);
        if (res.exitCode == 0) {
            setBanner(tr("Formatted %1 as %2").arg(devicePath, cleanFs), false);
            queryLsblk();
        } else {
            setBanner(tr("Format failed for %1: %2").arg(devicePath, formatRunnerError(res)), true);
        }
    });
}

// =============================================================================
// STORAGE ANALYZER
// =============================================================================

void DisksBackend::setAnalyzerFilter(const QString &filter) {
    if (m_analyzerFilter == filter)
        return;
    m_analyzerFilter = filter;
    rebuildFilteredAnalyzer();
}

void DisksBackend::rebuildFilteredAnalyzer() {
    const QString needle = m_analyzerFilter.trimmed().toLower();
    if (needle.isEmpty()) {
        m_filteredAnalyzerEntries = m_allAnalyzerEntries;
    } else {
        m_filteredAnalyzerEntries.clear();
        for (const QVariant &v : std::as_const(m_allAnalyzerEntries)) {
            const QVariantMap m = v.toMap();
            if (m.value(QStringLiteral("name")).toString().toLower().contains(needle)
                || m.value(QStringLiteral("path")).toString().toLower().contains(needle)) {
                m_filteredAnalyzerEntries.append(m);
            }
        }
    }
    emit analyzerFilterChanged();
}

void DisksBackend::rebuildBreadcrumbs() {
    m_analyzerBreadcrumbs.clear();
    const QString clean = QDir::cleanPath(m_analyzerPath);
    QVariantMap rootCrumb;
    rootCrumb.insert(QStringLiteral("label"), QStringLiteral("/"));
    rootCrumb.insert(QStringLiteral("path"), QStringLiteral("/"));
    m_analyzerBreadcrumbs.append(rootCrumb);

    if (clean != QLatin1String("/")) {
        const QStringList parts = clean.split(QLatin1Char('/'), Qt::SkipEmptyParts);
        QString acc;
        for (const QString &part : parts) {
            acc += QLatin1Char('/') + part;
            QVariantMap cm;
            cm.insert(QStringLiteral("label"), part);
            cm.insert(QStringLiteral("path"), acc);
            m_analyzerBreadcrumbs.append(cm);
        }
    }
}

void DisksBackend::scanDirectory(const QString &dirPath) {
    const QString clean = QDir::cleanPath(dirPath.trimmed());
    if (clean.isEmpty())
        return;
    if (m_demoMode) {
        m_analyzerPath = clean;
        rebuildBreadcrumbs();
        emit analyzerChanged();
        return;
    }

    const QFileInfo fi(clean);
    if (!fi.exists() || !fi.isDir()) {
        setBanner(tr("Folder does not exist: %1").arg(clean), true);
        return;
    }

    if (m_scanProcess) {
        m_scanProcess->kill();
        m_scanProcess->deleteLater();
        m_scanProcess = nullptr;
    }

    const quint64 gen = ++m_scanGeneration;
    m_analyzerPath = clean;
    m_analyzerScanning = true;
    rebuildBreadcrumbs();
    emit analyzerChanged();

    const QStringList args{QStringLiteral("-x"), QStringLiteral("-B1"), QStringLiteral("-d"), QStringLiteral("1"), QStringLiteral("--"), clean};

    if (m_deps.useDirectScanProcess) {
        auto *proc = new QProcess(this);
        m_scanProcess = proc;
        auto locker = std::make_shared<QEventLoopLocker>();
        auto stdOutBuf = std::make_shared<QString>();
        auto stdErrBuf = std::make_shared<QString>();

        connect(proc, &QProcess::readyReadStandardOutput, proc, [proc, stdOutBuf]() {
            stdOutBuf->append(QString::fromUtf8(proc->readAllStandardOutput()));
        });
        connect(proc, &QProcess::readyReadStandardError, proc, [proc, stdErrBuf]() {
            stdErrBuf->append(QString::fromUtf8(proc->readAllStandardError()));
        });
        connect(proc, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this,
                [this, proc, gen, clean, stdOutBuf, stdErrBuf, locker](int code, QProcess::ExitStatus) {
                    stdOutBuf->append(QString::fromUtf8(proc->readAllStandardOutput()));
                    stdErrBuf->append(QString::fromUtf8(proc->readAllStandardError()));
                    if (m_scanProcess == proc)
                        m_scanProcess = nullptr;
                    proc->deleteLater();
                    if (m_demoMode || gen != m_scanGeneration)
                        return;
                    m_analyzerScanning = false;
                    qint64 total = 0;
                    m_allAnalyzerEntries = parseDuOutput(*stdOutBuf, clean, &total);
                    m_analyzerTotalBytes = total;
                    m_analyzerTotalText = formatBytes(total);
                    if (code != 0 && m_allAnalyzerEntries.isEmpty() && !stdErrBuf->trimmed().isEmpty())
                        setBanner(tr("Partial folder scan: %1").arg(stdErrBuf->trimmed().section(QLatin1Char('\n'), 0, 0)), true);
                    rebuildFilteredAnalyzer();
                    emit analyzerChanged();
                });

        proc->start(QStringLiteral("du"), args, QIODevice::ReadOnly);
        return;
    }

    runCommand(QStringLiteral("du"), args, {}, false, nullptr, [this, gen, clean](const CommandResult &res) {
        if (m_demoMode || gen != m_scanGeneration)
            return;
        m_analyzerScanning = false;
        qint64 total = 0;
        m_allAnalyzerEntries = parseDuOutput(res.stdOut, clean, &total);
        m_analyzerTotalBytes = total;
        m_analyzerTotalText = formatBytes(total);
        if (res.exitCode != 0 && m_allAnalyzerEntries.isEmpty())
            setBanner(tr("Scan finished with warnings: %1").arg(formatRunnerError(res)), true);
        rebuildFilteredAnalyzer();
        emit analyzerChanged();
    });
}

void DisksBackend::navigateUp() {
    const QString clean = QDir::cleanPath(m_analyzerPath);
    if (clean == QLatin1String("/"))
        return;
    QDir d(clean);
    if (d.cdUp())
        scanDirectory(d.absolutePath());
}

void DisksBackend::cancelScan() {
    ++m_scanGeneration;
    if (m_scanProcess) {
        m_scanProcess->kill();
        m_scanProcess->deleteLater();
        m_scanProcess = nullptr;
    }
    if (m_analyzerScanning) {
        m_analyzerScanning = false;
        setBanner(tr("Storage scan cancelled."), false);
        emit analyzerChanged();
    }
}

void DisksBackend::openPath(const QString &path) {
    const QString clean = QDir::cleanPath(path.trimmed());
    if (clean.isEmpty())
        return;
    if (m_deps.startDetached && m_deps.startDetached(QStringLiteral("xdg-open"), {clean}))
        setBanner(tr("Opened %1").arg(clean), false);
    else
        setBanner(tr("Could not launch file manager for %1.").arg(clean), true);
}

void DisksBackend::moveToTrash(const QString &path) {
    if (!isSafeTrashTarget(path, m_deps.homeDir)) {
        setBanner(tr("Refused to trash protected system or config path."), true);
        return;
    }
    if (m_demoMode) {
        setBanner(tr("Moved item to Trash: %1").arg(QFileInfo(path).fileName()), false);
        return;
    }
    QString err;
    if (!m_deps.trashFile || !m_deps.trashFile(path, &err)) {
        setBanner(err.isEmpty() ? tr("Failed to move item to Trash.") : err, true);
        return;
    }
    setBanner(tr("Moved item to Trash: %1").arg(QFileInfo(path).fileName()), false);
    queryCacheInsights();
    scanDirectory(m_analyzerPath);
}

void DisksBackend::openStoreForCleanup() {
    if (m_deps.startDetached && m_deps.startDetached(QStringLiteral("opro-store"), {QStringLiteral("--updates")}))
        setBanner(tr("Opened Opro Store cache & updates manager."), false);
    else
        setBanner(tr("Could not launch Opro Store."), true);
}

// =============================================================================
// HEALTH & MAINTENANCE
// =============================================================================

void DisksBackend::inspectSmart(const QString &devicePath) {
    if (!isValidWholeDiskPath(devicePath)) {
        setBanner(tr("Select a physical whole disk to inspect SMART health."), true);
        return;
    }
    if (m_demoMode) {
        setBanner(tr("Refreshed SMART telemetry for %1").arg(devicePath), false);
        return;
    }
    if (!m_smartctlAvailable) {
        setBanner(tr("smartctl is not installed. Install smartmontools to read SMART telemetry."), true);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("pkexec"),
               {QStringLiteral("smartctl"), QStringLiteral("-j"), QStringLiteral("-a"), devicePath},
               {}, true, nullptr, [this, devicePath](const CommandResult &res) {
                   setBusy(false);
                   const QVariantMap parsed = parseSmartctlJson(res.stdOut.toUtf8());
                   if (!parsed.value(QStringLiteral("valid")).toBool()) {
                       setBanner(tr("Failed to read SMART report for %1: %2").arg(devicePath, formatRunnerError(res)), true);
                       return;
                   }
                   m_smartReports.insert(devicePath, parsed);
                   const int temp = parsed.value(QStringLiteral("temperatureC"), -1).toInt();
                   if (temp > 0) {
                       for (int i = 0; i < m_drives.size(); ++i) {
                           QVariantMap dm = m_drives.at(i).toMap();
                           if (dm.value(QStringLiteral("path")).toString() == devicePath) {
                               dm.insert(QStringLiteral("tempC"), temp);
                               m_drives[i] = dm;
                               break;
                           }
                       }
                       if (temp > m_hottestDriveTempC)
                           m_hottestDriveTempC = temp;
                       emit drivesChanged();
                   }
                   emit smartChanged();
                   setBanner(tr("Loaded SMART health telemetry for %1").arg(devicePath), false);
               });
}

void DisksBackend::installSmartmontools() {
    if (m_deps.startDetached && m_deps.startDetached(QStringLiteral("opro-store"), {QStringLiteral("--search"), QStringLiteral("smartmontools")}))
        setBanner(tr("Opened Opro Store to install smartmontools."), false);
    else
        setBanner(tr("Could not launch Opro Store."), true);
}

void DisksBackend::runTrim() {
    if (m_demoMode) {
        setBanner(tr("Completed SSD TRIM pass across mounted filesystems."), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("pkexec"), {QStringLiteral("fstrim"), QStringLiteral("-av")},
               {}, true, nullptr, [this](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0)
                       setBanner(tr("Completed SSD TRIM pass across mounted filesystems."), false);
                   else
                       setBanner(tr("SSD TRIM failed: %1").arg(formatRunnerError(res)), true);
               });
}

void DisksBackend::queryBtrfsUsage(const QString &mountpoint) {
    const QString mp = mountpoint.trimmed().isEmpty() ? QStringLiteral("/") : mountpoint.trimmed();
    if (m_demoMode) {
        setBanner(tr("Updated Btrfs allocation breakdown for %1").arg(mp), false);
        return;
    }
    if (!m_btrfsAvailable) {
        setBanner(tr("btrfs tools are not available on this system."), true);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("btrfs"), {QStringLiteral("filesystem"), QStringLiteral("usage"), mp},
               {}, true, nullptr, [this, mp](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0 && !res.stdOut.trimmed().isEmpty()) {
                       m_btrfsUsageText = res.stdOut.trimmed();
                       emit smartChanged();
                       setBanner(tr("Updated Btrfs allocation breakdown for %1").arg(mp), false);
                   } else {
                       setBanner(tr("Could not query Btrfs usage: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

// =============================================================================
// USB FLASHER
// =============================================================================

void DisksBackend::setFlashImage(const QString &path) {
    const QString clean = path.trimmed();
    if (!isValidImageFile(clean)) {
        setBanner(tr("Select a readable, non-empty .iso or .img image file."), true);
        return;
    }
    const QFileInfo fi(clean);
    m_flashImagePath = fi.absoluteFilePath();
    m_flashImageName = fi.fileName();
    m_flashImageSizeBytes = fi.size();
    m_flashImageSizeText = formatBytes(m_flashImageSizeBytes);
    m_flashImageSha256.clear();
    m_flashHashing = true;
    m_flashProgressPercent = 0;
    m_flashBytesWritten = 0;
    m_flashSpeedText.clear();
    emit flasherChanged();

    const quint64 gen = ++m_hashGeneration;
    const QString targetPath = m_flashImagePath;
    QPointer<DisksBackend> self(this);
    QThread *worker = QThread::create([self, gen, targetPath]() {
        QFile f(targetPath);
        QString digest;
        if (f.open(QIODevice::ReadOnly)) {
            QCryptographicHash hasher(QCryptographicHash::Sha256);
            QByteArray buf;
            buf.resize(1024 * 1024);
            while (!f.atEnd()) {
                if (self && self->m_hashGeneration != gen)
                    return;
                const qint64 n = f.read(buf.data(), buf.size());
                if (n <= 0)
                    break;
                hasher.addData(QByteArrayView(buf.constData(), n));
            }
            digest = QString::fromLatin1(hasher.result().toHex());
        }
        if (self) {
            QMetaObject::invokeMethod(self, [self, gen, digest]() {
                if (!self || self->m_hashGeneration != gen)
                    return;
                self->m_flashHashing = false;
                self->m_flashImageSha256 = digest;
                emit self->flasherChanged();
            }, Qt::QueuedConnection);
        }
    });
    connect(worker, &QThread::finished, worker, &QObject::deleteLater);
    worker->start();
}

void DisksBackend::setFlashTargetDevice(const QString &devicePath) {
    const QVariantMap dm = findDriveByPath(devicePath);
    if (dm.isEmpty() || !isRemovableFlashTarget(dm)) {
        setBanner(tr("Selected target must be a connected, writable removable USB drive without system mounts."), true);
        return;
    }
    m_flashTargetDevice = devicePath;
    emit flasherChanged();
}

void DisksBackend::flashIsoToUsb(const QString &confirmDeviceName) {
    if (m_flashInProgress) {
        setBanner(tr("A USB image write is already in progress."), true);
        return;
    }
    if (!isValidImageFile(m_flashImagePath)) {
        setBanner(tr("Select a valid .iso or .img image file first."), true);
        return;
    }
    const QVariantMap dm = findDriveByPath(m_flashTargetDevice);
    if (dm.isEmpty() || !isRemovableFlashTarget(dm)) {
        setBanner(tr("Target device must be a removable USB drive with valid media and no system mounts."), true);
        return;
    }
    const QString expectedName = QFileInfo(m_flashTargetDevice).fileName();
    if (confirmDeviceName.trimmed() != expectedName) {
        setBanner(tr("Type '%1' exactly to confirm writing to the USB drive.").arg(expectedName), true);
        return;
    }

    if (m_demoMode) {
        m_flashProgressPercent = 100;
        m_flashBytesWritten = m_flashImageSizeBytes;
        m_flashSpeedText = QStringLiteral("42.0 MB/s");
        emit flasherChanged();
        setBanner(tr("Finished writing %1 to %2").arg(m_flashImageName, m_flashTargetDevice), false);
        return;
    }

    QStringList mountedParts;
    const QVariantList parts = dm.value(QStringLiteral("partitions")).toList();
    for (const QVariant &pv : parts) {
        const QVariantMap pm = pv.toMap();
        if (pm.value(QStringLiteral("mounted")).toBool())
            mountedParts.append(pm.value(QStringLiteral("path")).toString());
    }

    m_flashInProgress = true;
    m_flashProgressPercent = 0;
    m_flashBytesWritten = 0;
    m_flashSpeedText.clear();
    emit flasherChanged();
    setBusy(true);

    runDdFlashStep(m_flashTargetDevice, mountedParts, 0);
}

void DisksBackend::runDdFlashStep(const QString &targetDev, const QStringList &mountedParts, int idx) {
    if (idx < mountedParts.size()) {
        const QString partPath = mountedParts.at(idx);
        runCommand(QStringLiteral("udisksctl"),
                   {QStringLiteral("unmount"), QStringLiteral("-b"), partPath, QStringLiteral("--no-user-interaction")},
                   {}, true, nullptr, [this, targetDev, mountedParts, idx](const CommandResult &res) {
                       if (res.exitCode != 0) {
                           m_flashInProgress = false;
                           setBusy(false);
                           emit flasherChanged();
                           setBanner(tr("Could not unmount %1 before flashing: %2").arg(mountedParts.at(idx), formatRunnerError(res)), true);
                           return;
                       }
                       runDdFlashStep(targetDev, mountedParts, idx + 1);
                   });
        return;
    }

    const qint64 imgSize = m_flashImageSizeBytes;
    const QStringList ddArgs{
        QStringLiteral("dd"),
        QStringLiteral("if=") + m_flashImagePath,
        QStringLiteral("of=") + targetDev,
        QStringLiteral("bs=4M"),
        QStringLiteral("status=progress"),
        QStringLiteral("conv=fsync"),
        QStringLiteral("oflag=direct")
    };

    runCommand(QStringLiteral("pkexec"), ddArgs, {}, true,
               [this, imgSize](const QString &chunk) {
                   const QStringList lines = chunk.split(QRegularExpression(QStringLiteral("[\\r\\n]+")), Qt::SkipEmptyParts);
                   for (const QString &l : lines) {
                       const QVariantMap prog = parseDdProgressLine(l, imgSize);
                       if (prog.value(QStringLiteral("matched")).toBool()) {
                           m_flashBytesWritten = prog.value(QStringLiteral("bytesCopied")).toLongLong();
                           m_flashProgressPercent = prog.value(QStringLiteral("percent")).toInt();
                           m_flashSpeedText = prog.value(QStringLiteral("speedText")).toString();
                           emit flasherChanged();
                       }
                   }
               },
               [this, targetDev](const CommandResult &res) {
                   m_flashInProgress = false;
                   setBusy(false);
                   if (res.exitCode == 0) {
                       m_flashProgressPercent = 100;
                       m_flashBytesWritten = m_flashImageSizeBytes;
                       emit flasherChanged();
                       setBanner(tr("Finished writing %1 to %2").arg(m_flashImageName, targetDev), false);
                       queryLsblk();
                   } else {
                       emit flasherChanged();
                       setBanner(tr("USB image write failed: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

// =============================================================================
// DEMO DATA
// =============================================================================

void DisksBackend::loadDemoData() {
    m_demoMode = true;
    m_lsblkAvailable = true;
    m_udisksAvailable = true;
    m_smartctlAvailable = true;
    m_btrfsAvailable = true;
    m_cryptsetupAvailable = true;
    m_ddAvailable = true;

    m_rootTotalBytes = 256000000000LL;
    m_rootUsedBytes = 148000000000LL;
    m_rootAvailBytes = 102000000000LL;
    m_rootUsedPercent = 58;
    m_rootSummaryText = tr("%1 used of %2 (%3 free)")
                            .arg(formatBytes(m_rootUsedBytes), formatBytes(m_rootTotalBytes), formatBytes(m_rootAvailBytes));

    m_drives = {
        QVariantMap{
            {"name", "nvme0n1"}, {"path", "/dev/nvme0n1"},
            {"model", "WDC PC SN720 NVMe SSD"}, {"serial", "184978805655"},
            {"transport", "nvme"}, {"mediaKind", "NVMe SSD"},
            {"removable", false}, {"readOnly", false}, {"hotplug", false}, {"rotational", false},
            {"sizeBytes", 512110190592LL}, {"sizeText", formatBytes(512110190592LL)},
            {"noMedia", false}, {"mounted", true}, {"hasSystemMount", true},
            {"usbFlashEligible", false}, {"firmware", "10190101"}, {"controllerState", "live"},
            {"scheduler", "none"}, {"trimSupported", true}, {"tempC", 43},
            {"partitionCount", 4},
            {"partitions", QVariantList{
                QVariantMap{
                    {"name", "nvme0n1p1"}, {"path", "/dev/nvme0n1p1"}, {"diskPath", "/dev/nvme0n1"},
                    {"type", "part"}, {"fstype", "vfat"}, {"label", "EFI"}, {"uuid", "A1B2-C3D4"},
                    {"sizeBytes", 536870912LL}, {"sizeText", formatBytes(536870912LL)},
                    {"usedBytes", 125829120LL}, {"usedText", formatBytes(125829120LL)},
                    {"availBytes", 411041792LL}, {"availText", formatBytes(411041792LL)},
                    {"usagePercent", 23}, {"mountpoint", "/boot"}, {"mounted", true},
                    {"isSystem", true}, {"isCrypt", false}, {"isLuks", false}, {"luksUnlocked", false}
                },
                QVariantMap{
                    {"name", "nvme0n1p2"}, {"path", "/dev/nvme0n1p2"}, {"diskPath", "/dev/nvme0n1"},
                    {"type", "part"}, {"fstype", "crypto_LUKS"}, {"label", "OMARCHY_LUKS"}, {"uuid", "1111-2222"},
                    {"sizeBytes", 256000000000LL}, {"sizeText", formatBytes(256000000000LL)},
                    {"usedBytes", 0LL}, {"usedText", "0 B"}, {"availBytes", 0LL}, {"availText", "0 B"},
                    {"usagePercent", 0}, {"mountpoint", ""}, {"mounted", false},
                    {"isSystem", true}, {"isCrypt", false}, {"isLuks", true}, {"luksUnlocked", true},
                    {"cryptMapperPath", "/dev/mapper/omarchy_root"}
                },
                QVariantMap{
                    {"name", "omarchy_root"}, {"path", "/dev/mapper/omarchy_root"}, {"diskPath", "/dev/nvme0n1"},
                    {"type", "crypt"}, {"fstype", "btrfs"}, {"label", "omarchy_root"}, {"uuid", "3333-4444"},
                    {"sizeBytes", 256000000000LL}, {"sizeText", formatBytes(256000000000LL)},
                    {"usedBytes", 148000000000LL}, {"usedText", formatBytes(148000000000LL)},
                    {"availBytes", 102000000000LL}, {"availText", formatBytes(102000000000LL)},
                    {"usagePercent", 58}, {"mountpoint", "/"}, {"mounted", true},
                    {"isSystem", true}, {"isCrypt", true}, {"isLuks", false}, {"luksUnlocked", false}
                },
                QVariantMap{
                    {"name", "nvme0n1p3"}, {"path", "/dev/nvme0n1p3"}, {"diskPath", "/dev/nvme0n1"},
                    {"type", "part"}, {"fstype", "ext4"}, {"label", "PROJECTS"}, {"uuid", "5555-6666"},
                    {"sizeBytes", 255573319680LL}, {"sizeText", formatBytes(255573319680LL)},
                    {"usedBytes", 68719476736LL}, {"usedText", formatBytes(68719476736LL)},
                    {"availBytes", 174000000000LL}, {"availText", formatBytes(174000000000LL)},
                    {"usagePercent", 27}, {"mountpoint", "/mnt/projects"}, {"mounted", true},
                    {"isSystem", false}, {"isCrypt", false}, {"isLuks", false}, {"luksUnlocked", false}
                }
            }}
        },
        QVariantMap{
            {"name", "sdb"}, {"path", "/dev/sdb"},
            {"model", "SanDisk Extreme Pro USB"}, {"serial", "SD99812004"},
            {"transport", "usb"}, {"mediaKind", "SSD / Flash"},
            {"removable", true}, {"readOnly", false}, {"hotplug", true}, {"rotational", false},
            {"sizeBytes", 64019759104LL}, {"sizeText", formatBytes(64019759104LL)},
            {"noMedia", false}, {"mounted", true}, {"hasSystemMount", false},
            {"usbFlashEligible", true}, {"firmware", ""}, {"controllerState", ""},
            {"scheduler", "mq-deadline"}, {"trimSupported", false}, {"tempC", 36},
            {"partitionCount", 2},
            {"partitions", QVariantList{
                QVariantMap{
                    {"name", "sdb1"}, {"path", "/dev/sdb1"}, {"diskPath", "/dev/sdb"},
                    {"type", "part"}, {"fstype", "exfat"}, {"label", "BACKUP_USB"}, {"uuid", "7777-8888"},
                    {"sizeBytes", 48000000000LL}, {"sizeText", formatBytes(48000000000LL)},
                    {"usedBytes", 18253611008LL}, {"usedText", formatBytes(18253611008LL)},
                    {"availBytes", 29746388992LL}, {"availText", formatBytes(29746388992LL)},
                    {"usagePercent", 38}, {"mountpoint", "/run/media/user/BACKUP_USB"}, {"mounted", true},
                    {"isSystem", false}, {"isCrypt", false}, {"isLuks", false}, {"luksUnlocked", false}
                },
                QVariantMap{
                    {"name", "sdb2"}, {"path", "/dev/sdb2"}, {"diskPath", "/dev/sdb"},
                    {"type", "part"}, {"fstype", "crypto_LUKS"}, {"label", "VAULT"}, {"uuid", "9999-0000"},
                    {"sizeBytes", 16019759104LL}, {"sizeText", formatBytes(16019759104LL)},
                    {"usedBytes", 0LL}, {"usedText", "0 B"}, {"availBytes", 0LL}, {"availText", "0 B"},
                    {"usagePercent", 0}, {"mountpoint", ""}, {"mounted", false},
                    {"isSystem", false}, {"isCrypt", false}, {"isLuks", true}, {"luksUnlocked", false}
                }
            }}
        }
    };

    m_removableDrives = {m_drives.at(1)};
    m_mountedVolumeCount = 4;
    m_hottestDriveTempC = 43;
    m_selectedDrivePath = QStringLiteral("/dev/nvme0n1");
    m_selectedPartitionPath = QStringLiteral("/dev/mapper/omarchy_root");

    m_analyzerPath = QStringLiteral("/home/demo");
    rebuildBreadcrumbs();
    m_analyzerTotalBytes = 148000000000LL;
    m_analyzerTotalText = formatBytes(m_analyzerTotalBytes);
    m_allAnalyzerEntries = {
        QVariantMap{{"name", "Work"}, {"path", "/home/demo/Work"}, {"sizeBytes", 68719476736LL}, {"sizeText", formatBytes(68719476736LL)}, {"isDir", true}, {"percent", 46}},
        QVariantMap{{"name", "Downloads"}, {"path", "/home/demo/Downloads"}, {"sizeBytes", 34359738368LL}, {"sizeText", formatBytes(34359738368LL)}, {"isDir", true}, {"percent", 23}},
        QVariantMap{{"name", ".cache"}, {"path", "/home/demo/.cache"}, {"sizeBytes", 16106127360LL}, {"sizeText", formatBytes(16106127360LL)}, {"isDir", true}, {"percent", 11}},
        QVariantMap{{"name", "VMs"}, {"path", "/home/demo/VMs"}, {"sizeBytes", 15032385536LL}, {"sizeText", formatBytes(15032385536LL)}, {"isDir", true}, {"percent", 10}}
    };
    rebuildFilteredAnalyzer();

    m_cacheInsights = {
        QVariantMap{{"label", tr("User Cache")}, {"path", "/home/demo/.cache"}, {"kind", "open"}, {"sizeBytes", 16106127360LL}, {"sizeText", formatBytes(16106127360LL)}},
        QVariantMap{{"label", tr("Pacman Package Cache")}, {"path", "/var/cache/pacman/pkg"}, {"kind", "store"}, {"sizeBytes", 6442450944LL}, {"sizeText", formatBytes(6442450944LL)}},
        QVariantMap{{"label", tr("Flatpak Data")}, {"path", "/home/demo/.local/share/flatpak"}, {"kind", "open"}, {"sizeBytes", 4294967296LL}, {"sizeText", formatBytes(4294967296LL)}},
        QVariantMap{{"label", tr("Trash")}, {"path", "/home/demo/.local/share/Trash"}, {"kind", "open"}, {"sizeBytes", 1288490188LL}, {"sizeText", formatBytes(1288490188LL)}}
    };

    m_smartReports = {
        {"/dev/nvme0n1", QVariantMap{
            {"valid", true}, {"passed", true}, {"temperatureC", 43},
            {"powerOnHours", 1840}, {"wearPercent", 4},
            {"dataWrittenText", "18.4 TiB"}, {"mediaErrors", 0},
            {"model", "WDC PC SN720 NVMe SSD"}, {"firmware", "10190101"}, {"protocol", "NVMe"}
        }}
    };
    m_btrfsUsageText = QStringLiteral(
        "Overall:\n"
        "  Device size:   238.42GiB\n"
        "  Device allocated: 146.02GiB\n"
        "  Used:          137.84GiB\n"
        "  Free (est.):    95.01GiB\n"
        "Data,single: Size:140.01GiB, Used:134.12GiB (95.79%)\n"
        "Metadata,DUP: Size:6.00GiB, Used:3.72GiB (62.00%)");

    m_flashImagePath = QStringLiteral("/home/demo/Downloads/omarchy-4.6.3-x86_64.iso");
    m_flashImageName = QStringLiteral("omarchy-4.6.3-x86_64.iso");
    m_flashImageSizeBytes = 3221225472LL;
    m_flashImageSizeText = formatBytes(m_flashImageSizeBytes);
    m_flashImageSha256 = QStringLiteral("8f4e2a91c0d4e55f9100a3c47b89c12e8842aa9007d1123a6f45e12c9a0b4410");
    m_flashTargetDevice = QStringLiteral("/dev/sdb");

    emit stateChanged();
    emit drivesChanged();
    emit selectionChanged();
    emit analyzerChanged();
    emit cacheInsightsChanged();
    emit smartChanged();
    emit flasherChanged();
}
