#include "audiobackend.h"
#include "humanerrors.h"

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
#include <QTimer>

#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>

namespace {
QString formatRunnerError(const AudioBackend::CommandResult &res) {
    return OproErrors::humanizeCommandError(res.exitCode, res.stdErr, res.stdOut, res.startError, res.timedOut);
}

int parsePercentField(const QString &raw) {
    QString s = raw.trimmed();
    s.remove(QLatin1Char('%'));
    bool ok = false;
    const int val = static_cast<int>(qRound(s.toDouble(&ok)));
    return ok ? qBound(0, val, 200) : 0;
}

int extractAverageVolumePercent(const QJsonObject &volumeObj) {
    if (volumeObj.isEmpty())
        return 0;
    int sum = 0;
    int count = 0;
    for (auto it = volumeObj.constBegin(); it != volumeObj.constEnd(); ++it) {
        if (!it.value().isObject())
            continue;
        const QJsonObject ch = it.value().toObject();
        if (ch.contains(QStringLiteral("value_percent"))) {
            sum += parsePercentField(ch.value(QStringLiteral("value_percent")).toString());
            ++count;
        }
    }
    return count > 0 ? static_cast<int>(qRound(static_cast<double>(sum) / count)) : 0;
}

QString extractSampleSpec(const QJsonValue &specVal) {
    if (specVal.isString())
        return specVal.toString().trimmed();
    if (specVal.isObject()) {
        const QJsonObject s = specVal.toObject();
        const QString fmt = s.value(QStringLiteral("format")).toString();
        const int ch = s.value(QStringLiteral("channels")).toInt();
        const int rate = s.value(QStringLiteral("rate")).toInt();
        if (!fmt.isEmpty() || rate > 0)
            return QStringLiteral("%1 %2ch %3Hz").arg(fmt, QString::number(ch), QString::number(rate));
    }
    return {};
}

QString detectCodecBadge(const QString &profileName, const QString &desc) {
    const QString hay = (profileName + QLatin1Char(' ') + desc).toLower();
    if (hay.contains(QLatin1String("ldac")))
        return QStringLiteral("LDAC");
    if (hay.contains(QLatin1String("aptx-hd")) || hay.contains(QLatin1String("aptx hd")))
        return QStringLiteral("aptX HD");
    if (hay.contains(QLatin1String("aptx")))
        return QStringLiteral("aptX");
    if (hay.contains(QLatin1String("aac")))
        return QStringLiteral("AAC");
    if (hay.contains(QLatin1String("sbc-xq")) || hay.contains(QLatin1String("sbc_xq")))
        return QStringLiteral("SBC-XQ");
    if (hay.contains(QLatin1String("sbc")))
        return QStringLiteral("SBC");
    if (hay.contains(QLatin1String("msbc")))
        return QStringLiteral("mSBC");
    if (hay.contains(QLatin1String("cvsd")))
        return QStringLiteral("CVSD");
    if (hay.contains(QLatin1String("hfp")) || hay.contains(QLatin1String("headset")))
        return QStringLiteral("HFP");
    return {};
}

bool availabilityIsAvailable(const QJsonValue &val) {
    if (val.isBool())
        return val.toBool();
    const QString s = val.toString().trimmed().toLower();
    return s != QLatin1String("not available") && s != QLatin1String("no") && s != QLatin1String("false");
}
} // namespace

AudioBackend::Dependencies AudioBackend::defaultDependencies() {
    Dependencies deps;
    const QString envCfg = qEnvironmentVariable("OPRO_CONFIG_DIR");
    const bool hasOmarchy = QFileInfo::exists(QStringLiteral("/usr/share/omarchy"))
        && qEnvironmentVariable("OPRO_FORCE_NO_OMARCHY") != QLatin1String("1");
    deps.configPath = (!envCfg.isEmpty() ? envCfg : (QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + (hasOmarchy ? QStringLiteral("/omarchy") : QStringLiteral("/opro"))))
        + QStringLiteral("/opro-audio.json");
    deps.enableLiveMonitor = true;
    deps.autoLoad = true;

    deps.findExecutable = [](const QString &name) {
        return QStandardPaths::findExecutable(name);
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
        const int timeoutMs = 20000;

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

AudioBackend::AudioBackend(QObject *parent)
    : AudioBackend(defaultDependencies(), parent) {
}

AudioBackend::AudioBackend(const Dependencies &deps, QObject *parent)
    : QObject(parent), m_deps(deps) {
    if (m_deps.configPath.isEmpty()) {
        const QString envCfg = qEnvironmentVariable("OPRO_CONFIG_DIR");
        const bool hasOmarchy = QFileInfo::exists(QStringLiteral("/usr/share/omarchy"))
            && qEnvironmentVariable("OPRO_FORCE_NO_OMARCHY") != QLatin1String("1");
        m_deps.configPath = (!envCfg.isEmpty() ? envCfg : (QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + (hasOmarchy ? QStringLiteral("/omarchy") : QStringLiteral("/opro"))))
            + QStringLiteral("/opro-audio.json");
    }

    m_refreshDebounce = new QTimer(this);
    m_refreshDebounce->setSingleShot(true);
    m_refreshDebounce->setInterval(120);
    connect(m_refreshDebounce, &QTimer::timeout, this, [this]() {
        if (!m_demoMode && m_pactlAvailable) {
            queryServerInfo();
            queryDevices();
            queryStreams();
            queryCards();
        }
    });

    loadSettings();
    if (m_deps.autoLoad)
        refreshAll();
}

AudioBackend::~AudioBackend() {
    stopLiveProcesses();
}

void AudioBackend::setBusy(bool value) {
    const bool was = (m_busyCount > 0);
    m_busyCount = qMax(0, m_busyCount + (value ? 1 : -1));
    const bool now = (m_busyCount > 0);
    if (was != now)
        emit busyChanged();
}

void AudioBackend::setActiveTab(const QString &tab) {
    const QString clean = tab.trimmed().toLower();
    static const QStringList valid{
        QStringLiteral("overview"),
        QStringLiteral("apps"),
        QStringLiteral("devices"),
        QStringLiteral("profiles"),
        QStringLiteral("studio")
    };
    if (!valid.contains(clean) || m_activeTab == clean)
        return;
    m_activeTab = clean;
    emit navigationChanged();
}

void AudioBackend::setLogDrawerOpen(bool open) {
    if (m_logDrawerOpen == open)
        return;
    m_logDrawerOpen = open;
    emit logChanged();
}

void AudioBackend::clearLiveLog() {
    m_liveLogText.clear();
    emit logChanged();
}

void AudioBackend::clearBanner() {
    m_statusBanner.clear();
    m_statusBannerError = false;
    emit bannerChanged();
}

void AudioBackend::showNotice(const QString &message, bool isError) {
    setBanner(message, isError);
}

void AudioBackend::setWindowActive(bool active) {
    if (m_windowActive == active)
        return;
    m_windowActive = active;
    emit windowActiveChanged();
    updateMicMeterProcess();
}

void AudioBackend::setMicMeterEnabled(bool enabled) {
    if (m_micMeterEnabled == enabled)
        return;
    m_micMeterEnabled = enabled;
    emit micMeterChanged();
    updateMicMeterProcess();
}

void AudioBackend::setAllowBoost(bool allow) {
    if (m_allowBoost == allow)
        return;
    m_allowBoost = allow;
    saveSettings();
    emit settingsChanged();
}

void AudioBackend::setShowMonitors(bool show) {
    if (m_showMonitors == show)
        return;
    m_showMonitors = show;
    saveSettings();
    rebuildFilteredSources();
    emit settingsChanged();
}

void AudioBackend::setStreamFilter(const QString &filter) {
    if (m_streamFilter == filter)
        return;
    m_streamFilter = filter;
    rebuildFilteredStreams();
}

QString AudioBackend::estimatedLatencyMs() const {
    const int rate = (m_forceRate > 0) ? m_forceRate : qMax(1, m_clockRate);
    const int quant = (m_forceQuantum > 0) ? m_forceQuantum : qMax(1, m_clockQuantum);
    const double ms = (static_cast<double>(quant) * 1000.0) / static_cast<double>(rate);
    return QString::number(ms, 'f', 1);
}

void AudioBackend::appendLog(const QString &text) {
    if (text.isEmpty())
        return;
    m_liveLogText.append(text);
    if (!m_liveLogText.endsWith(QLatin1Char('\n')))
        m_liveLogText.append(QLatin1Char('\n'));
    if (m_liveLogText.size() > 64000)
        m_liveLogText = m_liveLogText.right(48000);
    emit logChanged();
}

void AudioBackend::setBanner(const QString &text, bool isError) {
    m_statusBanner = text;
    m_statusBannerError = isError;
    emit bannerChanged();
}

void AudioBackend::runCommand(const QString &program,
                              const QStringList &args,
                              const QByteArray &stdinData,
                              bool keepAlive,
                              std::function<void(const QString &)> onOutput,
                              std::function<void(const CommandResult &)> onFinished) {
    if (keepAlive) {
        QString line = QStringLiteral("$ ") + program + QLatin1Char(' ') + args.join(QLatin1Char(' '));
        if (!stdinData.isEmpty())
            line += QStringLiteral("  [%1 bytes PCM]").arg(stdinData.size());
        appendLog(line);
    }
    if (!m_deps.runAsync) {
        CommandResult res;
        res.exitCode = -1;
        res.startError = QStringLiteral("No async runner configured");
        if (onFinished)
            onFinished(res);
        return;
    }
    QPointer<AudioBackend> self(this);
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

void AudioBackend::loadSettings() {
    QFile f(m_deps.configPath);
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject())
        return;
    const QJsonObject obj = doc.object();
    m_allowBoost = obj.value(QStringLiteral("allowBoost")).toBool(false);
    m_showMonitors = obj.value(QStringLiteral("showMonitors")).toBool(false);
}

void AudioBackend::saveSettings() {
    if (m_deps.configPath.isEmpty())
        return;
    QFileInfo info(m_deps.configPath);
    QDir().mkpath(info.absolutePath());
    QSaveFile f(m_deps.configPath);
    f.setDirectWriteFallback(false);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    QJsonObject obj;
    obj.insert(QStringLiteral("allowBoost"), m_allowBoost);
    obj.insert(QStringLiteral("showMonitors"), m_showMonitors);
    f.write(QJsonDocument(obj).toJson(QJsonDocument::Indented));
    f.commit();
}

// =============================================================================
// VALIDATORS
// =============================================================================

bool AudioBackend::isValidNodeName(const QString &name) {
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty() || trimmed.startsWith(QLatin1Char('-')))
        return false;
    static const QRegularExpression re(QStringLiteral("^[A-Za-z0-9._:@+/=-]{1,192}$"));
    return re.match(trimmed).hasMatch();
}

bool AudioBackend::isValidStreamIndex(int id) {
    return id >= 0 && id <= 10000000;
}

bool AudioBackend::isValidVolumePercent(int pct, bool allowBoost) {
    return pct >= 0 && pct <= (allowBoost ? 150 : 100);
}

bool AudioBackend::isValidSampleRate(int rate) {
    return rate == 0 || rate == 44100 || rate == 48000 || rate == 88200 || rate == 96000 || rate == 192000;
}

bool AudioBackend::isValidQuantum(int quantum) {
    return quantum == 0 || quantum == 32 || quantum == 64 || quantum == 128
        || quantum == 256 || quantum == 512 || quantum == 1024 || quantum == 2048;
}

bool AudioBackend::isValidLatencyOffsetMs(int ms) {
    return ms >= -500 && ms <= 1000;
}

// =============================================================================
// PARSERS & AUDIO HELPERS
// =============================================================================

QVariantMap AudioBackend::parsePactlInfoJson(const QByteArray &json) {
    QVariantMap out;
    out.insert(QStringLiteral("connected"), false);
    out.insert(QStringLiteral("serverName"), QString());
    out.insert(QStringLiteral("serverVersion"), QString());
    out.insert(QStringLiteral("defaultSink"), QString());
    out.insert(QStringLiteral("defaultSource"), QString());
    out.insert(QStringLiteral("sampleSpec"), QString());

    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isObject())
        return out;
    const QJsonObject o = doc.object();
    out.insert(QStringLiteral("connected"), true);
    out.insert(QStringLiteral("serverName"), o.value(QStringLiteral("server_name")).toString());
    out.insert(QStringLiteral("serverVersion"), o.value(QStringLiteral("server_version")).toString());
    out.insert(QStringLiteral("defaultSink"), o.value(QStringLiteral("default_sink_name")).toString());
    out.insert(QStringLiteral("defaultSource"), o.value(QStringLiteral("default_source_name")).toString());
    out.insert(QStringLiteral("sampleSpec"), extractSampleSpec(o.value(QStringLiteral("sample_specification"))));
    return out;
}

QVariantList AudioBackend::parsePactlDevicesJson(const QByteArray &json, const QString &defaultName, bool isSource) {
    QVariantList list;
    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isArray())
        return list;

    for (const QJsonValue &val : doc.array()) {
        if (!val.isObject())
            continue;
        const QJsonObject o = val.toObject();
        const int idx = o.value(QStringLiteral("index")).toInt(-1);
        const QString name = o.value(QStringLiteral("name")).toString();
        const QString desc = o.value(QStringLiteral("description")).toString().trimmed();
        const QString state = o.value(QStringLiteral("state")).toString().trimmed();
        const bool mute = o.value(QStringLiteral("mute")).toBool(false);
        const int volPct = extractAverageVolumePercent(o.value(QStringLiteral("volume")).toObject());
        const QString activePort = o.value(QStringLiteral("active_port")).toString();
        const QJsonObject props = o.value(QStringLiteral("properties")).toObject();
        const QString bus = props.value(QStringLiteral("device.bus")).toString();
        const bool isMon = isSource && (name.endsWith(QLatin1String(".monitor"))
                                        || props.value(QStringLiteral("device.class")).toString() == QLatin1String("monitor"));

        QVariantList ports;
        const QJsonArray portsArr = o.value(QStringLiteral("ports")).toArray();
        for (const QJsonValue &pv : portsArr) {
            if (!pv.isObject())
                continue;
            const QJsonObject po = pv.toObject();
            QVariantMap pm;
            pm.insert(QStringLiteral("name"), po.value(QStringLiteral("name")).toString());
            pm.insert(QStringLiteral("description"), po.value(QStringLiteral("description")).toString());
            pm.insert(QStringLiteral("available"), availabilityIsAvailable(po.value(QStringLiteral("availability"))));
            ports.append(pm);
        }

        QVariantMap dm;
        dm.insert(QStringLiteral("index"), idx);
        dm.insert(QStringLiteral("name"), name);
        dm.insert(QStringLiteral("description"), desc.isEmpty() ? name : desc);
        dm.insert(QStringLiteral("state"), state.isEmpty() ? QStringLiteral("IDLE") : state);
        dm.insert(QStringLiteral("mute"), mute);
        dm.insert(QStringLiteral("volumePercent"), volPct);
        dm.insert(QStringLiteral("activePort"), activePort);
        dm.insert(QStringLiteral("ports"), ports);
        dm.insert(QStringLiteral("isDefault"), !defaultName.isEmpty() && name == defaultName);
        dm.insert(QStringLiteral("isMonitor"), isMon);
        dm.insert(QStringLiteral("bus"), bus);
        dm.insert(QStringLiteral("sampleSpec"), extractSampleSpec(o.value(QStringLiteral("sample_spec"))));
        list.append(dm);
    }
    return list;
}

QVariantList AudioBackend::parsePactlStreamsJson(const QByteArray &json, bool isRecording) {
    QVariantList list;
    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isArray())
        return list;

    for (const QJsonValue &val : doc.array()) {
        if (!val.isObject())
            continue;
        const QJsonObject o = val.toObject();
        const int idx = o.value(QStringLiteral("index")).toInt(-1);
        const int devIdx = o.value(isRecording ? QStringLiteral("source") : QStringLiteral("sink")).toInt(-1);
        const bool mute = o.value(QStringLiteral("mute")).toBool(false);
        const bool corked = o.value(QStringLiteral("corked")).toBool(false);
        const int volPct = extractAverageVolumePercent(o.value(QStringLiteral("volume")).toObject());
        const QJsonObject props = o.value(QStringLiteral("properties")).toObject();

        QString appName = props.value(QStringLiteral("application.name")).toString().trimmed();
        const QString mediaName = props.value(QStringLiteral("media.name")).toString().trimmed();
        const QString binary = props.value(QStringLiteral("application.process.binary")).toString().trimmed();
        if (appName.isEmpty())
            appName = binary.isEmpty() ? QStringLiteral("Audio Stream") : binary;

        QVariantMap sm;
        sm.insert(QStringLiteral("index"), idx);
        sm.insert(QStringLiteral("appName"), appName);
        sm.insert(QStringLiteral("mediaTitle"), mediaName);
        sm.insert(QStringLiteral("binary"), binary);
        sm.insert(QStringLiteral("deviceIndex"), devIdx);
        sm.insert(QStringLiteral("deviceName"), QString());
        sm.insert(QStringLiteral("deviceDescription"), QString());
        sm.insert(QStringLiteral("mute"), mute);
        sm.insert(QStringLiteral("corked"), corked);
        sm.insert(QStringLiteral("volumePercent"), volPct);
        sm.insert(QStringLiteral("sampleSpec"), extractSampleSpec(o.value(QStringLiteral("sample_spec"))));
        sm.insert(QStringLiteral("isRecording"), isRecording);
        list.append(sm);
    }
    return list;
}

QVariantList AudioBackend::parsePactlCardsJson(const QByteArray &json) {
    QVariantList list;
    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isArray())
        return list;

    for (const QJsonValue &val : doc.array()) {
        if (!val.isObject())
            continue;
        const QJsonObject o = val.toObject();
        const int idx = o.value(QStringLiteral("index")).toInt(-1);
        const QString name = o.value(QStringLiteral("name")).toString();
        const QString activeProf = o.value(QStringLiteral("active_profile")).toString();
        const QJsonObject props = o.value(QStringLiteral("properties")).toObject();
        const QString bus = props.value(QStringLiteral("device.bus")).toString().trimmed().toLower();
        QString desc = props.value(QStringLiteral("device.description")).toString().trimmed();
        if (desc.isEmpty())
            desc = props.value(QStringLiteral("device.alias")).toString().trimmed();
        if (desc.isEmpty())
            desc = name;
        const bool isBt = (bus == QLatin1String("bluetooth")) || name.startsWith(QLatin1String("bluez_card."));

        QVariantList profiles;
        QString activeProfDesc = activeProf;
        const QJsonValue profilesVal = o.value(QStringLiteral("profiles"));
        if (profilesVal.isObject()) {
            const QJsonObject pMap = profilesVal.toObject();
            for (auto it = pMap.constBegin(); it != pMap.constEnd(); ++it) {
                if (!it.value().isObject())
                    continue;
                const QJsonObject po = it.value().toObject();
                const QString pName = it.key();
                const QString pDesc = po.value(QStringLiteral("description")).toString().trimmed();
                const bool avail = availabilityIsAvailable(po.value(QStringLiteral("available")));
                if (pName == activeProf && !pDesc.isEmpty())
                    activeProfDesc = pDesc;
                QVariantMap pm;
                pm.insert(QStringLiteral("name"), pName);
                pm.insert(QStringLiteral("description"), pDesc.isEmpty() ? pName : pDesc);
                pm.insert(QStringLiteral("available"), avail);
                pm.insert(QStringLiteral("active"), pName == activeProf);
                pm.insert(QStringLiteral("codec"), detectCodecBadge(pName, pDesc));
                profiles.append(pm);
            }
        } else if (profilesVal.isArray()) {
            for (const QJsonValue &pv : profilesVal.toArray()) {
                if (!pv.isObject())
                    continue;
                const QJsonObject po = pv.toObject();
                const QString pName = po.value(QStringLiteral("name")).toString();
                const QString pDesc = po.value(QStringLiteral("description")).toString().trimmed();
                if (pName == activeProf && !pDesc.isEmpty())
                    activeProfDesc = pDesc;
                QVariantMap pm;
                pm.insert(QStringLiteral("name"), pName);
                pm.insert(QStringLiteral("description"), pDesc.isEmpty() ? pName : pDesc);
                pm.insert(QStringLiteral("available"), availabilityIsAvailable(po.value(QStringLiteral("available"))));
                pm.insert(QStringLiteral("active"), pName == activeProf);
                pm.insert(QStringLiteral("codec"), detectCodecBadge(pName, pDesc));
                profiles.append(pm);
            }
        }

        QVariantList ports;
        const QJsonValue portsVal = o.value(QStringLiteral("ports"));
        if (portsVal.isObject()) {
            const QJsonObject ptMap = portsVal.toObject();
            for (auto it = ptMap.constBegin(); it != ptMap.constEnd(); ++it) {
                if (!it.value().isObject())
                    continue;
                const QJsonObject po = it.value().toObject();
                const QString ptName = it.key();
                const QString ptDesc = po.value(QStringLiteral("description")).toString().trimmed();
                const qint64 offsetUsec = static_cast<qint64>(po.value(QStringLiteral("latency_offset")).toDouble(0));
                QVariantMap ptm;
                ptm.insert(QStringLiteral("name"), ptName);
                ptm.insert(QStringLiteral("description"), ptDesc.isEmpty() ? ptName : ptDesc);
                ptm.insert(QStringLiteral("latencyOffsetMs"), static_cast<int>(qRound(offsetUsec / 1000.0)));
                ptm.insert(QStringLiteral("available"), availabilityIsAvailable(po.value(QStringLiteral("availability"))));
                ports.append(ptm);
            }
        }

        QVariantMap cm;
        cm.insert(QStringLiteral("index"), idx);
        cm.insert(QStringLiteral("name"), name);
        cm.insert(QStringLiteral("description"), desc);
        cm.insert(QStringLiteral("bus"), bus.isEmpty() ? QStringLiteral("audio") : bus);
        cm.insert(QStringLiteral("isBluetooth"), isBt);
        cm.insert(QStringLiteral("activeProfile"), activeProf);
        cm.insert(QStringLiteral("activeProfileDesc"), activeProfDesc);
        cm.insert(QStringLiteral("codecBadge"), detectCodecBadge(activeProf, activeProfDesc));
        cm.insert(QStringLiteral("profiles"), profiles);
        cm.insert(QStringLiteral("ports"), ports);
        list.append(cm);
    }
    return list;
}

QVariantMap AudioBackend::parsePwMetadataSettings(const QString &text) {
    QVariantMap out;
    out.insert(QStringLiteral("clockRate"), 48000);
    out.insert(QStringLiteral("clockQuantum"), 1024);
    out.insert(QStringLiteral("forceRate"), 0);
    out.insert(QStringLiteral("forceQuantum"), 0);

    static const QRegularExpression re(QStringLiteral("key:'([^']+)'\\s+value:'([^']*)'"));
    auto it = re.globalMatch(text);
    while (it.hasNext()) {
        const auto m = it.next();
        const QString key = m.captured(1);
        const int val = m.captured(2).trimmed().toInt();
        if (key == QLatin1String("clock.rate") && val > 0)
            out.insert(QStringLiteral("clockRate"), val);
        else if (key == QLatin1String("clock.quantum") && val > 0)
            out.insert(QStringLiteral("clockQuantum"), val);
        else if (key == QLatin1String("clock.force-rate"))
            out.insert(QStringLiteral("forceRate"), val);
        else if (key == QLatin1String("clock.force-quantum"))
            out.insert(QStringLiteral("forceQuantum"), val);
    }
    return out;
}

double AudioBackend::computePcmPeakLevel(const QByteArray &pcm) {
    const int sampleCount = pcm.size() / 2;
    if (sampleCount <= 0)
        return 0.0;
    int maxAbs = 0;
    const char *raw = pcm.constData();
    for (int i = 0; i < sampleCount; ++i) {
        int16_t sample = 0;
        std::memcpy(&sample, raw + i * 2, sizeof(sample));
        const int v = (sample == -32768) ? 32768 : std::abs(static_cast<int>(sample));
        if (v > maxAbs)
            maxAbs = v;
    }
    return qBound(0.0, static_cast<double>(maxAbs) / 32768.0, 1.0);
}

QByteArray AudioBackend::synthesizeTestTonePcm(const QString &channel) {
    const int rate = 44100;
    const int frames = static_cast<int>(rate * 0.35);
    QByteArray pcm;
    pcm.resize(frames * 4); // stereo s16le

    const QString ch = channel.trimmed().toLower();
    const bool playLeft = (ch != QLatin1String("right"));
    const bool playRight = (ch != QLatin1String("left"));
    const double freq = (ch == QLatin1String("right")) ? 659.25 : 523.25;
    const double twoPi = 6.283185307179586;

    char *dst = pcm.data();
    for (int i = 0; i < frames; ++i) {
        const double t = static_cast<double>(i) / rate;
        double env = 1.0;
        const int attack = frames / 10;
        const int release = frames / 4;
        if (i < attack)
            env = static_cast<double>(i) / attack;
        else if (i > frames - release)
            env = static_cast<double>(frames - i) / release;
        const int16_t val = static_cast<int16_t>(qRound(std::sin(twoPi * freq * t) * 9000.0 * env));
        const int16_t l = playLeft ? val : 0;
        const int16_t r = playRight ? val : 0;
        std::memcpy(dst + i * 4, &l, 2);
        std::memcpy(dst + i * 4 + 2, &r, 2);
    }
    return pcm;
}

// =============================================================================
// REFRESH & EVENT WATCHERS
// =============================================================================

void AudioBackend::refreshAll() {
    m_demoMode = false;
    m_pactlAvailable = !m_deps.findExecutable(QStringLiteral("pactl")).isEmpty();
    m_wpctlAvailable = !m_deps.findExecutable(QStringLiteral("wpctl")).isEmpty();
    m_pwMetadataAvailable = !m_deps.findExecutable(QStringLiteral("pw-metadata")).isEmpty();
    m_parecAvailable = !m_deps.findExecutable(QStringLiteral("parec")).isEmpty();
    m_easyeffectsAvailable = !m_deps.findExecutable(QStringLiteral("easyeffects")).isEmpty();
    emit stateChanged();

    if (m_pactlAvailable) {
        queryServerInfo();
        queryDevices();
        queryStreams();
        queryCards();
        ensureEventWatcher();
    } else {
        m_serverConnected = false;
        setBanner(tr("pactl is not installed. PipeWire Pulse compatibility tools are required."), true);
        emit stateChanged();
    }

    if (m_pwMetadataAvailable)
        queryPwMetadata();

    updateMicMeterProcess();
}

void AudioBackend::queryServerInfo() {
    runCommand(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("info")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode)
                       return;
                   if (res.exitCode != 0) {
                       m_serverConnected = false;
                       emit stateChanged();
                       return;
                   }
                   const QVariantMap info = parsePactlInfoJson(res.stdOut.toUtf8());
                   m_serverConnected = info.value(QStringLiteral("connected")).toBool();
                   m_serverName = info.value(QStringLiteral("serverName")).toString();
                   m_serverVersion = info.value(QStringLiteral("serverVersion")).toString();
                   m_sampleSpec = info.value(QStringLiteral("sampleSpec")).toString();
                   const QString nextSink = info.value(QStringLiteral("defaultSink")).toString();
                   const QString nextSource = info.value(QStringLiteral("defaultSource")).toString();
                   m_defaultSinkName = nextSink;
                   m_defaultSourceName = nextSource;
                   syncDeviceSummaries();
                   emit stateChanged();
                   emit devicesChanged();
                   updateMicMeterProcess();
               });
}

void AudioBackend::queryDevices() {
    runCommand(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("sinks")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   m_sinks = parsePactlDevicesJson(res.stdOut.toUtf8(), m_defaultSinkName, false);
                   syncDeviceSummaries();
                   emit devicesChanged();
               });

    runCommand(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("sources")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   m_allSources = parsePactlDevicesJson(res.stdOut.toUtf8(), m_defaultSourceName, true);
                   rebuildFilteredSources();
                   syncDeviceSummaries();
                   emit devicesChanged();
                   updateMicMeterProcess();
               });
}

void AudioBackend::queryStreams() {
    runCommand(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("sink-inputs")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   m_allPlaybackStreams = parsePactlStreamsJson(res.stdOut.toUtf8(), false);
                   syncDeviceSummaries();
                   rebuildFilteredStreams();
               });

    runCommand(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("source-outputs")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   m_allRecordingStreams = parsePactlStreamsJson(res.stdOut.toUtf8(), true);
                   syncDeviceSummaries();
                   rebuildFilteredStreams();
               });
}

void AudioBackend::queryCards() {
    runCommand(QStringLiteral("pactl"), {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("cards")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   m_cards = parsePactlCardsJson(res.stdOut.toUtf8());
                   emit cardsChanged();
               });
}

void AudioBackend::queryPwMetadata() {
    runCommand(QStringLiteral("pw-metadata"), {QStringLiteral("-n"), QStringLiteral("settings")},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (m_demoMode || res.exitCode != 0)
                       return;
                   const QVariantMap m = parsePwMetadataSettings(res.stdOut);
                   m_clockRate = m.value(QStringLiteral("clockRate"), 48000).toInt();
                   m_clockQuantum = m.value(QStringLiteral("clockQuantum"), 1024).toInt();
                   m_forceRate = m.value(QStringLiteral("forceRate"), 0).toInt();
                   m_forceQuantum = m.value(QStringLiteral("forceQuantum"), 0).toInt();
                   emit studioChanged();
               });
}

void AudioBackend::syncDeviceSummaries() {
    QVariantMap sinkByIdx;
    for (int i = 0; i < m_sinks.size(); ++i) {
        QVariantMap s = m_sinks.at(i).toMap();
        const bool isDef = (!m_defaultSinkName.isEmpty() && s.value(QStringLiteral("name")).toString() == m_defaultSinkName);
        s.insert(QStringLiteral("isDefault"), isDef);
        m_sinks[i] = s;
        sinkByIdx.insert(QString::number(s.value(QStringLiteral("index")).toInt()), s);
        if (isDef || (m_defaultSinkName.isEmpty() && i == 0)) {
            m_defaultSinkVolume = s.value(QStringLiteral("volumePercent")).toInt();
            m_defaultSinkMuted = s.value(QStringLiteral("mute")).toBool();
            m_defaultSinkDescription = s.value(QStringLiteral("description")).toString();
        }
    }

    QVariantMap srcByIdx;
    QVariantMap defaultSrcFallback;
    for (int i = 0; i < m_allSources.size(); ++i) {
        QVariantMap s = m_allSources.at(i).toMap();
        const bool isDef = (!m_defaultSourceName.isEmpty() && s.value(QStringLiteral("name")).toString() == m_defaultSourceName);
        s.insert(QStringLiteral("isDefault"), isDef);
        m_allSources[i] = s;
        srcByIdx.insert(QString::number(s.value(QStringLiteral("index")).toInt()), s);
        if (!s.value(QStringLiteral("isMonitor")).toBool() && defaultSrcFallback.isEmpty())
            defaultSrcFallback = s;
        if (isDef) {
            m_defaultSourceVolume = s.value(QStringLiteral("volumePercent")).toInt();
            m_defaultSourceMuted = s.value(QStringLiteral("mute")).toBool();
            m_defaultSourceDescription = s.value(QStringLiteral("description")).toString();
        }
    }
    if (m_defaultSourceName.isEmpty() && !defaultSrcFallback.isEmpty()) {
        m_defaultSourceVolume = defaultSrcFallback.value(QStringLiteral("volumePercent")).toInt();
        m_defaultSourceMuted = defaultSrcFallback.value(QStringLiteral("mute")).toBool();
        m_defaultSourceDescription = defaultSrcFallback.value(QStringLiteral("description")).toString();
    }

    for (int i = 0; i < m_allPlaybackStreams.size(); ++i) {
        QVariantMap st = m_allPlaybackStreams.at(i).toMap();
        const QVariantMap target = sinkByIdx.value(QString::number(st.value(QStringLiteral("deviceIndex")).toInt())).toMap();
        st.insert(QStringLiteral("deviceName"), target.value(QStringLiteral("name")).toString());
        st.insert(QStringLiteral("deviceDescription"), target.value(QStringLiteral("description")).toString());
        m_allPlaybackStreams[i] = st;
    }

    for (int i = 0; i < m_allRecordingStreams.size(); ++i) {
        QVariantMap st = m_allRecordingStreams.at(i).toMap();
        const QVariantMap target = srcByIdx.value(QString::number(st.value(QStringLiteral("deviceIndex")).toInt())).toMap();
        st.insert(QStringLiteral("deviceName"), target.value(QStringLiteral("name")).toString());
        st.insert(QStringLiteral("deviceDescription"), target.value(QStringLiteral("description")).toString());
        m_allRecordingStreams[i] = st;
    }

    rebuildFilteredSources();
}

void AudioBackend::rebuildFilteredSources() {
    m_filteredSources.clear();
    for (const QVariant &v : std::as_const(m_allSources)) {
        const QVariantMap m = v.toMap();
        if (!m_showMonitors && m.value(QStringLiteral("isMonitor")).toBool())
            continue;
        m_filteredSources.append(m);
    }
    emit devicesChanged();
}

void AudioBackend::rebuildFilteredStreams() {
    const QString needle = m_streamFilter.trimmed().toLower();
    auto filterList = [&](const QVariantList &src) {
        if (needle.isEmpty())
            return src;
        QVariantList out;
        for (const QVariant &v : src) {
            const QVariantMap m = v.toMap();
            if (m.value(QStringLiteral("appName")).toString().toLower().contains(needle)
                || m.value(QStringLiteral("mediaTitle")).toString().toLower().contains(needle)
                || m.value(QStringLiteral("deviceDescription")).toString().toLower().contains(needle)) {
                out.append(m);
            }
        }
        return out;
    };
    m_filteredPlaybackStreams = filterList(m_allPlaybackStreams);
    m_filteredRecordingStreams = filterList(m_allRecordingStreams);
    emit streamsChanged();
}

void AudioBackend::ensureEventWatcher() {
    if (!m_deps.enableLiveMonitor || m_demoMode || !m_pactlAvailable || m_subscribeProcess)
        return;

    auto *proc = new QProcess(this);
    m_subscribeProcess = proc;
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc]() {
        const QString chunk = QString::fromUtf8(proc->readAllStandardOutput());
        if (chunk.contains(QLatin1String("sink"))
            || chunk.contains(QLatin1String("source"))
            || chunk.contains(QLatin1String("card"))
            || chunk.contains(QLatin1String("server"))) {
            if (!m_refreshDebounce->isActive())
                m_refreshDebounce->start();
        }
    });
    connect(proc, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this, [this, proc](int, QProcess::ExitStatus) {
        if (m_subscribeProcess == proc)
            m_subscribeProcess = nullptr;
        proc->deleteLater();
    });
    proc->start(QStringLiteral("pactl"), {QStringLiteral("subscribe")}, QIODevice::ReadOnly);
}

void AudioBackend::updateMicMeterProcess() {
    const bool want = m_deps.enableLiveMonitor
        && !m_demoMode
        && m_parecAvailable
        && m_serverConnected
        && m_windowActive
        && m_micMeterEnabled
        && !m_defaultSourceMuted;

    if (!want) {
        if (m_micMeterProcess) {
            m_micMeterProcess->kill();
            m_micMeterProcess->deleteLater();
            m_micMeterProcess = nullptr;
        }
        if (m_micPeakLevel != 0.0) {
            m_micPeakLevel = 0.0;
            emit micPeakChanged();
        }
        return;
    }

    if (m_micMeterProcess)
        return;

    auto *proc = new QProcess(this);
    m_micMeterProcess = proc;
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc]() {
        const QByteArray pcm = proc->readAllStandardOutput();
        if (pcm.isEmpty())
            return;
        const double peak = computePcmPeakLevel(pcm);
        if (qAbs(peak - m_micPeakLevel) > 0.01 || (peak == 0.0 && m_micPeakLevel > 0.0)) {
            m_micPeakLevel = peak;
            emit micPeakChanged();
        }
    });
    connect(proc, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this, [this, proc](int, QProcess::ExitStatus) {
        if (m_micMeterProcess == proc)
            m_micMeterProcess = nullptr;
        proc->deleteLater();
    });
    proc->start(QStringLiteral("parec"),
                {QStringLiteral("--raw"), QStringLiteral("--format=s16le"),
                 QStringLiteral("--channels=1"), QStringLiteral("--rate=16000"),
                 QStringLiteral("--latency-msec=40")},
                QIODevice::ReadOnly);
}

void AudioBackend::stopLiveProcesses() {
    if (m_subscribeProcess) {
        QProcess *proc = m_subscribeProcess;
        m_subscribeProcess = nullptr;
        proc->disconnect();
        if (proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(1000);
        }
        delete proc;
    }
    if (m_micMeterProcess) {
        QProcess *proc = m_micMeterProcess;
        m_micMeterProcess = nullptr;
        proc->disconnect();
        if (proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(1000);
        }
        delete proc;
    }
}

// =============================================================================
// DEVICE & STREAM CONTROLS
// =============================================================================

void AudioBackend::setDefaultSink(const QString &sinkName) {
    if (!isValidNodeName(sinkName)) {
        setBanner(tr("Invalid audio output device name."), true);
        return;
    }
    if (m_demoMode) {
        m_defaultSinkName = sinkName;
        syncDeviceSummaries();
        emit devicesChanged();
        setBanner(tr("Default output set to %1").arg(m_defaultSinkDescription), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("pactl"), {QStringLiteral("set-default-sink"), sinkName},
               {}, true, nullptr, [this, sinkName](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       m_defaultSinkName = sinkName;
                       syncDeviceSummaries();
                       emit devicesChanged();
                       setBanner(tr("Default output set to %1").arg(m_defaultSinkDescription), false);
                       queryDevices();
                   } else {
                       setBanner(tr("Failed to switch default output: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void AudioBackend::setSinkVolume(const QString &sinkName, int pct) {
    if (!isValidNodeName(sinkName)) {
        setBanner(tr("Invalid audio output device name."), true);
        return;
    }
    const int maxPct = m_allowBoost ? 150 : 100;
    const int clamped = qBound(0, pct, maxPct);
    for (int i = 0; i < m_sinks.size(); ++i) {
        QVariantMap s = m_sinks.at(i).toMap();
        if (s.value(QStringLiteral("name")).toString() == sinkName) {
            s.insert(QStringLiteral("volumePercent"), clamped);
            m_sinks[i] = s;
        }
    }
    syncDeviceSummaries();
    emit devicesChanged();

    if (m_demoMode)
        return;
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-sink-volume"), sinkName, QStringLiteral("%1%").arg(clamped)},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode != 0)
                       setBanner(tr("Failed to set output volume: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::setSinkMute(const QString &sinkName, bool muted) {
    if (!isValidNodeName(sinkName)) {
        setBanner(tr("Invalid audio output device name."), true);
        return;
    }
    for (int i = 0; i < m_sinks.size(); ++i) {
        QVariantMap s = m_sinks.at(i).toMap();
        if (s.value(QStringLiteral("name")).toString() == sinkName) {
            s.insert(QStringLiteral("mute"), muted);
            m_sinks[i] = s;
        }
    }
    syncDeviceSummaries();
    emit devicesChanged();

    if (m_demoMode)
        return;
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-sink-mute"), sinkName, muted ? QStringLiteral("1") : QStringLiteral("0")},
               {}, true, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode != 0)
                       setBanner(tr("Failed to toggle output mute: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::toggleDefaultSinkMute() {
    if (m_defaultSinkName.isEmpty())
        return;
    setSinkMute(m_defaultSinkName, !m_defaultSinkMuted);
}

void AudioBackend::setSinkPort(const QString &sinkName, const QString &portName) {
    if (!isValidNodeName(sinkName) || !isValidNodeName(portName)) {
        setBanner(tr("Invalid output port selection."), true);
        return;
    }
    if (m_demoMode) {
        for (int i = 0; i < m_sinks.size(); ++i) {
            QVariantMap s = m_sinks.at(i).toMap();
            if (s.value(QStringLiteral("name")).toString() == sinkName) {
                s.insert(QStringLiteral("activePort"), portName);
                m_sinks[i] = s;
            }
        }
        emit devicesChanged();
        return;
    }
    runCommand(QStringLiteral("pactl"), {QStringLiteral("set-sink-port"), sinkName, portName},
               {}, true, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode == 0)
                       queryDevices();
                   else
                       setBanner(tr("Failed to change output port: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::setDefaultSource(const QString &sourceName) {
    if (!isValidNodeName(sourceName)) {
        setBanner(tr("Invalid microphone device name."), true);
        return;
    }
    if (m_demoMode) {
        m_defaultSourceName = sourceName;
        syncDeviceSummaries();
        emit devicesChanged();
        setBanner(tr("Default input set to %1").arg(m_defaultSourceDescription), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("pactl"), {QStringLiteral("set-default-source"), sourceName},
               {}, true, nullptr, [this, sourceName](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       m_defaultSourceName = sourceName;
                       syncDeviceSummaries();
                       emit devicesChanged();
                       setBanner(tr("Default input set to %1").arg(m_defaultSourceDescription), false);
                       queryDevices();
                   } else {
                       setBanner(tr("Failed to switch default input: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void AudioBackend::setSourceVolume(const QString &sourceName, int pct) {
    if (!isValidNodeName(sourceName)) {
        setBanner(tr("Invalid microphone device name."), true);
        return;
    }
    const int maxPct = m_allowBoost ? 150 : 100;
    const int clamped = qBound(0, pct, maxPct);
    for (int i = 0; i < m_allSources.size(); ++i) {
        QVariantMap s = m_allSources.at(i).toMap();
        if (s.value(QStringLiteral("name")).toString() == sourceName) {
            s.insert(QStringLiteral("volumePercent"), clamped);
            m_allSources[i] = s;
        }
    }
    syncDeviceSummaries();
    emit devicesChanged();

    if (m_demoMode)
        return;
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-source-volume"), sourceName, QStringLiteral("%1%").arg(clamped)},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode != 0)
                       setBanner(tr("Failed to set input volume: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::setSourceMute(const QString &sourceName, bool muted) {
    if (!isValidNodeName(sourceName)) {
        setBanner(tr("Invalid microphone device name."), true);
        return;
    }
    for (int i = 0; i < m_allSources.size(); ++i) {
        QVariantMap s = m_allSources.at(i).toMap();
        if (s.value(QStringLiteral("name")).toString() == sourceName) {
            s.insert(QStringLiteral("mute"), muted);
            m_allSources[i] = s;
        }
    }
    syncDeviceSummaries();
    emit devicesChanged();
    updateMicMeterProcess();

    if (m_demoMode)
        return;
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-source-mute"), sourceName, muted ? QStringLiteral("1") : QStringLiteral("0")},
               {}, true, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode != 0)
                       setBanner(tr("Failed to toggle input mute: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::setSourcePort(const QString &sourceName, const QString &portName) {
    if (!isValidNodeName(sourceName) || !isValidNodeName(portName)) {
        setBanner(tr("Invalid input port selection."), true);
        return;
    }
    if (m_demoMode) {
        for (int i = 0; i < m_allSources.size(); ++i) {
            QVariantMap s = m_allSources.at(i).toMap();
            if (s.value(QStringLiteral("name")).toString() == sourceName) {
                s.insert(QStringLiteral("activePort"), portName);
                m_allSources[i] = s;
            }
        }
        syncDeviceSummaries();
        return;
    }
    runCommand(QStringLiteral("pactl"), {QStringLiteral("set-source-port"), sourceName, portName},
               {}, true, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode == 0)
                       queryDevices();
                   else
                       setBanner(tr("Failed to change input port: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::playTestTone(const QString &sinkName, const QString &channel) {
    if (!isValidNodeName(sinkName)) {
        setBanner(tr("Select a valid output device first."), true);
        return;
    }
    const QString ch = channel.trimmed().toLower();
    if (m_demoMode) {
        setBanner(tr("Played %1 test tone on %2").arg(ch, sinkName), false);
        return;
    }
    const QByteArray pcm = synthesizeTestTonePcm(ch);
    runCommand(QStringLiteral("paplay"),
               {QStringLiteral("--raw"), QStringLiteral("--rate=44100"),
                QStringLiteral("--channels=2"), QStringLiteral("--format=s16le"),
                QStringLiteral("--device=") + sinkName},
               pcm, true, nullptr, [this, sinkName, ch](const CommandResult &res) {
                   if (res.exitCode == 0)
                       setBanner(tr("Played %1 test tone on %2").arg(ch, sinkName), false);
                   else
                       setBanner(tr("Test tone playback failed: %1").arg(formatRunnerError(res)), true);
               });
}

// =============================================================================
// PER-APP STREAM CONTROLS
// =============================================================================

void AudioBackend::setPlaybackVolume(int index, int pct) {
    if (!isValidStreamIndex(index))
        return;
    const int clamped = qBound(0, pct, m_allowBoost ? 150 : 100);
    for (int i = 0; i < m_allPlaybackStreams.size(); ++i) {
        QVariantMap s = m_allPlaybackStreams.at(i).toMap();
        if (s.value(QStringLiteral("index")).toInt() == index) {
            s.insert(QStringLiteral("volumePercent"), clamped);
            m_allPlaybackStreams[i] = s;
        }
    }
    rebuildFilteredStreams();

    if (m_demoMode)
        return;
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-sink-input-volume"), QString::number(index), QStringLiteral("%1%").arg(clamped)},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode != 0)
                       setBanner(tr("Failed to adjust app volume: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::setPlaybackMute(int index, bool muted) {
    if (!isValidStreamIndex(index))
        return;
    for (int i = 0; i < m_allPlaybackStreams.size(); ++i) {
        QVariantMap s = m_allPlaybackStreams.at(i).toMap();
        if (s.value(QStringLiteral("index")).toInt() == index) {
            s.insert(QStringLiteral("mute"), muted);
            m_allPlaybackStreams[i] = s;
        }
    }
    rebuildFilteredStreams();

    if (m_demoMode)
        return;
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-sink-input-mute"), QString::number(index), muted ? QStringLiteral("1") : QStringLiteral("0")},
               {}, true, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode != 0)
                       setBanner(tr("Failed to mute app stream: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::movePlaybackStream(int index, const QString &sinkName) {
    if (!isValidStreamIndex(index) || !isValidNodeName(sinkName)) {
        setBanner(tr("Invalid stream or destination output."), true);
        return;
    }
    if (m_demoMode) {
        QVariantMap dest;
        for (const QVariant &v : std::as_const(m_sinks)) {
            if (v.toMap().value(QStringLiteral("name")).toString() == sinkName) {
                dest = v.toMap();
                break;
            }
        }
        for (int i = 0; i < m_allPlaybackStreams.size(); ++i) {
            QVariantMap s = m_allPlaybackStreams.at(i).toMap();
            if (s.value(QStringLiteral("index")).toInt() == index) {
                s.insert(QStringLiteral("deviceIndex"), dest.value(QStringLiteral("index")).toInt());
                s.insert(QStringLiteral("deviceName"), dest.value(QStringLiteral("name")).toString());
                s.insert(QStringLiteral("deviceDescription"), dest.value(QStringLiteral("description")).toString());
                m_allPlaybackStreams[i] = s;
            }
        }
        rebuildFilteredStreams();
        setBanner(tr("Routed stream #%1 to %2").arg(index).arg(dest.value(QStringLiteral("description")).toString()), false);
        return;
    }
    runCommand(QStringLiteral("pactl"), {QStringLiteral("move-sink-input"), QString::number(index), sinkName},
               {}, true, nullptr, [this, index, sinkName](const CommandResult &res) {
                   if (res.exitCode == 0) {
                       setBanner(tr("Routed stream #%1 to %2").arg(index).arg(sinkName), false);
                       queryStreams();
                   } else {
                       setBanner(tr("Failed to move audio stream: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void AudioBackend::setRecordingVolume(int index, int pct) {
    if (!isValidStreamIndex(index))
        return;
    const int clamped = qBound(0, pct, m_allowBoost ? 150 : 100);
    for (int i = 0; i < m_allRecordingStreams.size(); ++i) {
        QVariantMap s = m_allRecordingStreams.at(i).toMap();
        if (s.value(QStringLiteral("index")).toInt() == index) {
            s.insert(QStringLiteral("volumePercent"), clamped);
            m_allRecordingStreams[i] = s;
        }
    }
    rebuildFilteredStreams();

    if (m_demoMode)
        return;
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-source-output-volume"), QString::number(index), QStringLiteral("%1%").arg(clamped)},
               {}, false, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode != 0)
                       setBanner(tr("Failed to adjust capture volume: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::setRecordingMute(int index, bool muted) {
    if (!isValidStreamIndex(index))
        return;
    for (int i = 0; i < m_allRecordingStreams.size(); ++i) {
        QVariantMap s = m_allRecordingStreams.at(i).toMap();
        if (s.value(QStringLiteral("index")).toInt() == index) {
            s.insert(QStringLiteral("mute"), muted);
            m_allRecordingStreams[i] = s;
        }
    }
    rebuildFilteredStreams();

    if (m_demoMode)
        return;
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-source-output-mute"), QString::number(index), muted ? QStringLiteral("1") : QStringLiteral("0")},
               {}, true, nullptr, [this](const CommandResult &res) {
                   if (res.exitCode != 0)
                       setBanner(tr("Failed to mute recording stream: %1").arg(formatRunnerError(res)), true);
               });
}

void AudioBackend::moveRecordingStream(int index, const QString &sourceName) {
    if (!isValidStreamIndex(index) || !isValidNodeName(sourceName)) {
        setBanner(tr("Invalid recording stream or microphone source."), true);
        return;
    }
    if (m_demoMode) {
        QVariantMap dest;
        for (const QVariant &v : std::as_const(m_allSources)) {
            if (v.toMap().value(QStringLiteral("name")).toString() == sourceName) {
                dest = v.toMap();
                break;
            }
        }
        for (int i = 0; i < m_allRecordingStreams.size(); ++i) {
            QVariantMap s = m_allRecordingStreams.at(i).toMap();
            if (s.value(QStringLiteral("index")).toInt() == index) {
                s.insert(QStringLiteral("deviceIndex"), dest.value(QStringLiteral("index")).toInt());
                s.insert(QStringLiteral("deviceName"), dest.value(QStringLiteral("name")).toString());
                s.insert(QStringLiteral("deviceDescription"), dest.value(QStringLiteral("description")).toString());
                m_allRecordingStreams[i] = s;
            }
        }
        rebuildFilteredStreams();
        setBanner(tr("Routed recording #%1 to %2").arg(index).arg(dest.value(QStringLiteral("description")).toString()), false);
        return;
    }
    runCommand(QStringLiteral("pactl"), {QStringLiteral("move-source-output"), QString::number(index), sourceName},
               {}, true, nullptr, [this, index, sourceName](const CommandResult &res) {
                   if (res.exitCode == 0) {
                       setBanner(tr("Routed recording #%1 to %2").arg(index).arg(sourceName), false);
                       queryStreams();
                   } else {
                       setBanner(tr("Failed to move recording stream: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

// =============================================================================
// CARDS, PROFILES & STUDIO ENGINE
// =============================================================================

void AudioBackend::setCardProfile(const QString &cardName, const QString &profileName) {
    if (!isValidNodeName(cardName) || !isValidNodeName(profileName)) {
        setBanner(tr("Invalid audio card or profile name."), true);
        return;
    }
    if (m_demoMode) {
        for (int i = 0; i < m_cards.size(); ++i) {
            QVariantMap c = m_cards.at(i).toMap();
            if (c.value(QStringLiteral("name")).toString() == cardName) {
                c.insert(QStringLiteral("activeProfile"), profileName);
                QVariantList profs = c.value(QStringLiteral("profiles")).toList();
                for (int j = 0; j < profs.size(); ++j) {
                    QVariantMap p = profs.at(j).toMap();
                    const bool match = (p.value(QStringLiteral("name")).toString() == profileName);
                    p.insert(QStringLiteral("active"), match);
                    if (match) {
                        c.insert(QStringLiteral("activeProfileDesc"), p.value(QStringLiteral("description")));
                        c.insert(QStringLiteral("codecBadge"), p.value(QStringLiteral("codec")));
                    }
                    profs[j] = p;
                }
                c.insert(QStringLiteral("profiles"), profs);
                m_cards[i] = c;
            }
        }
        emit cardsChanged();
        setBanner(tr("Applied card profile %1").arg(profileName), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("pactl"), {QStringLiteral("set-card-profile"), cardName, profileName},
               {}, true, nullptr, [this, profileName](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Applied card profile %1").arg(profileName), false);
                       queryCards();
                       queryDevices();
                   } else {
                       setBanner(tr("Failed to apply profile: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void AudioBackend::setCardPortLatencyOffset(const QString &cardName, const QString &portName, int offsetMs) {
    if (!isValidNodeName(cardName) || !isValidNodeName(portName) || !isValidLatencyOffsetMs(offsetMs)) {
        setBanner(tr("Latency offset must be between -500 ms and +1000 ms."), true);
        return;
    }
    const qint64 usec = static_cast<qint64>(offsetMs) * 1000LL;
    if (m_demoMode) {
        for (int i = 0; i < m_cards.size(); ++i) {
            QVariantMap c = m_cards.at(i).toMap();
            if (c.value(QStringLiteral("name")).toString() == cardName) {
                QVariantList pts = c.value(QStringLiteral("ports")).toList();
                for (int j = 0; j < pts.size(); ++j) {
                    QVariantMap p = pts.at(j).toMap();
                    if (p.value(QStringLiteral("name")).toString() == portName)
                        p.insert(QStringLiteral("latencyOffsetMs"), offsetMs);
                    pts[j] = p;
                }
                c.insert(QStringLiteral("ports"), pts);
                m_cards[i] = c;
            }
        }
        emit cardsChanged();
        setBanner(tr("Updated %1 latency offset to %2 ms").arg(portName).arg(offsetMs), false);
        return;
    }
    runCommand(QStringLiteral("pactl"),
               {QStringLiteral("set-port-latency-offset"), cardName, portName, QString::number(usec)},
               {}, true, nullptr, [this, portName, offsetMs](const CommandResult &res) {
                   if (res.exitCode == 0) {
                       setBanner(tr("Updated %1 latency offset to %2 ms").arg(portName).arg(offsetMs), false);
                       queryCards();
                   } else {
                       setBanner(tr("Failed to update latency offset: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void AudioBackend::setClockForceRate(int rate) {
    if (!isValidSampleRate(rate)) {
        setBanner(tr("Unsupported sample rate."), true);
        return;
    }
    if (m_demoMode) {
        m_forceRate = rate;
        emit studioChanged();
        setBanner(rate == 0 ? tr("Restored automatic sample rate") : tr("Forced sample rate to %1 Hz").arg(rate), false);
        return;
    }
    runCommand(QStringLiteral("pw-metadata"),
               {QStringLiteral("-n"), QStringLiteral("settings"), QStringLiteral("0"),
                QStringLiteral("clock.force-rate"), QString::number(rate)},
               {}, true, nullptr, [this, rate](const CommandResult &res) {
                   if (res.exitCode == 0) {
                       m_forceRate = rate;
                       emit studioChanged();
                       setBanner(rate == 0 ? tr("Restored automatic sample rate") : tr("Forced sample rate to %1 Hz").arg(rate), false);
                   } else {
                       setBanner(tr("Failed to update PipeWire sample rate: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void AudioBackend::setClockForceQuantum(int quantum) {
    if (!isValidQuantum(quantum)) {
        setBanner(tr("Unsupported buffer quantum."), true);
        return;
    }
    if (m_demoMode) {
        m_forceQuantum = quantum;
        emit studioChanged();
        setBanner(quantum == 0 ? tr("Restored adaptive buffer quantum") : tr("Forced PipeWire quantum to %1 samples").arg(quantum), false);
        return;
    }
    runCommand(QStringLiteral("pw-metadata"),
               {QStringLiteral("-n"), QStringLiteral("settings"), QStringLiteral("0"),
                QStringLiteral("clock.force-quantum"), QString::number(quantum)},
               {}, true, nullptr, [this, quantum](const CommandResult &res) {
                   if (res.exitCode == 0) {
                       m_forceQuantum = quantum;
                       emit studioChanged();
                       setBanner(quantum == 0 ? tr("Restored adaptive buffer quantum") : tr("Forced PipeWire quantum to %1 samples").arg(quantum), false);
                   } else {
                       setBanner(tr("Failed to update PipeWire quantum: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

void AudioBackend::launchOrInstallEasyEffects() {
    if (!m_deps.startDetached)
        return;
    if (m_easyeffectsAvailable) {
        if (m_deps.startDetached(QStringLiteral("easyeffects"), {}))
            setBanner(tr("Launched EasyEffects DSP studio."), false);
        else
            setBanner(tr("Could not launch EasyEffects."), true);
    } else {
        if (m_deps.startDetached(QStringLiteral("opro-store"), {QStringLiteral("--search"), QStringLiteral("easyeffects")}))
            setBanner(tr("Opened Opro Store to install EasyEffects."), false);
        else
            setBanner(tr("Could not launch Opro Store."), true);
    }
}

void AudioBackend::restartAudioStack() {
    if (m_demoMode) {
        setBanner(tr("Restarted PipeWire & WirePlumber audio services"), false);
        return;
    }
    setBusy(true);
    runCommand(QStringLiteral("systemctl"),
               {QStringLiteral("--user"), QStringLiteral("restart"),
                QStringLiteral("pipewire"), QStringLiteral("pipewire-pulse"), QStringLiteral("wireplumber")},
               {}, true, nullptr, [this](const CommandResult &res) {
                   setBusy(false);
                   if (res.exitCode == 0) {
                       setBanner(tr("Restarted PipeWire & WirePlumber audio services"), false);
                       refreshAll();
                   } else {
                       setBanner(tr("Failed to restart audio services: %1").arg(formatRunnerError(res)), true);
                   }
               });
}

// =============================================================================
// DEMO DATA
// =============================================================================

void AudioBackend::loadDemoData() {
    m_demoMode = true;
    m_pactlAvailable = true;
    m_wpctlAvailable = true;
    m_pwMetadataAvailable = true;
    m_parecAvailable = true;
    m_easyeffectsAvailable = false;

    m_serverConnected = true;
    m_serverName = QStringLiteral("PulseAudio (on PipeWire 1.4.2)");
    m_serverVersion = QStringLiteral("15.0.0");
    m_sampleSpec = QStringLiteral("float32le 2ch 48000Hz");
    m_defaultSinkName = QStringLiteral("alsa_output.pci-0000_00_1f.3.analog-stereo");
    m_defaultSourceName = QStringLiteral("alsa_input.usb-Blue_Microphones_Yeti-00.mono-fallback");
    m_micPeakLevel = 0.34;
    m_clockRate = 48000;
    m_clockQuantum = 1024;
    m_forceRate = 0;
    m_forceQuantum = 0;

    m_sinks = {
        QVariantMap{
            {"index", 42}, {"name", "alsa_output.pci-0000_00_1f.3.analog-stereo"},
            {"description", "Built-in Speakers & Headphones"}, {"state", "RUNNING"},
            {"mute", false}, {"volumePercent", 68}, {"activePort", "analog-output-speaker"},
            {"ports", QVariantList{
                QVariantMap{{"name", "analog-output-speaker"}, {"description", "Internal Speakers"}, {"available", true}},
                QVariantMap{{"name", "analog-output-headphones"}, {"description", "Headphones (3.5mm)"}, {"available", true}}
            }},
            {"isDefault", true}, {"isMonitor", false}, {"bus", "pci"}, {"sampleSpec", "s32le 2ch 48000Hz"}
        },
        QVariantMap{
            {"index", 65}, {"name", "bluez_output.AA_BB_CC_11_22_33.1"},
            {"description", "Sony WH-1000XM5"}, {"state", "IDLE"},
            {"mute", false}, {"volumePercent", 80}, {"activePort", "headset-output"},
            {"ports", QVariantList{
                QVariantMap{{"name", "headset-output"}, {"description", "Headset"}, {"available", true}}
            }},
            {"isDefault", false}, {"isMonitor", false}, {"bus", "bluetooth"}, {"sampleSpec", "s24le 2ch 96000Hz"}
        }
    };

    m_allSources = {
        QVariantMap{
            {"index", 51}, {"name", "alsa_input.usb-Blue_Microphones_Yeti-00.mono-fallback"},
            {"description", "Blue Yeti USB Microphone"}, {"state", "RUNNING"},
            {"mute", false}, {"volumePercent", 74}, {"activePort", "analog-input-mic"},
            {"ports", QVariantList{
                QVariantMap{{"name", "analog-input-mic"}, {"description", "USB Condenser Mic"}, {"available", true}}
            }},
            {"isDefault", true}, {"isMonitor", false}, {"bus", "usb"}, {"sampleSpec", "s16le 2ch 48000Hz"}
        },
        QVariantMap{
            {"index", 43}, {"name", "alsa_output.pci-0000_00_1f.3.analog-stereo.monitor"},
            {"description", "Monitor of Built-in Speakers"}, {"state", "IDLE"},
            {"mute", false}, {"volumePercent", 100}, {"activePort", ""},
            {"ports", QVariantList{}}, {"isDefault", false}, {"isMonitor", true}, {"bus", "pci"}, {"sampleSpec", "float32le 2ch 48000Hz"}
        }
    };

    m_allPlaybackStreams = {
        QVariantMap{
            {"index", 101}, {"appName", "Chromium"}, {"mediaTitle", "Lo-fi Synthwave Radio — YouTube"},
            {"binary", "chromium"}, {"deviceIndex", 42}, {"deviceName", "alsa_output.pci-0000_00_1f.3.analog-stereo"},
            {"deviceDescription", "Built-in Speakers & Headphones"}, {"mute", false}, {"corked", false},
            {"volumePercent", 72}, {"sampleSpec", "float32le 2ch 48000Hz"}, {"isRecording", false}
        },
        QVariantMap{
            {"index", 108}, {"appName", "Discord"}, {"mediaTitle", "Voice Channel — Engineering"},
            {"binary", "Discord"}, {"deviceIndex", 65}, {"deviceName", "bluez_output.AA_BB_CC_11_22_33.1"},
            {"deviceDescription", "Sony WH-1000XM5"}, {"mute", false}, {"corked", false},
            {"volumePercent", 92}, {"sampleSpec", "float32le 2ch 48000Hz"}, {"isRecording", false}
        }
    };

    m_allRecordingStreams = {
        QVariantMap{
            {"index", 204}, {"appName", "OBS Studio"}, {"mediaTitle", "Desktop Mic Capture"},
            {"binary", "obs"}, {"deviceIndex", 51}, {"deviceName", "alsa_input.usb-Blue_Microphones_Yeti-00.mono-fallback"},
            {"deviceDescription", "Blue Yeti USB Microphone"}, {"mute", false}, {"corked", false},
            {"volumePercent", 85}, {"sampleSpec", "float32le 1ch 48000Hz"}, {"isRecording", true}
        }
    };

    m_cards = {
        QVariantMap{
            {"index", 3}, {"name", "bluez_card.AA_BB_CC_11_22_33"}, {"description", "Sony WH-1000XM5"},
            {"bus", "bluetooth"}, {"isBluetooth", true}, {"activeProfile", "a2dp-sink"},
            {"activeProfileDesc", "High Fidelity Playback (A2DP Sink, codec LDAC)"}, {"codecBadge", "LDAC"},
            {"profiles", QVariantList{
                QVariantMap{{"name", "a2dp-sink"}, {"description", "High Fidelity Playback (A2DP Sink, codec LDAC)"}, {"available", true}, {"active", true}, {"codec", "LDAC"}},
                QVariantMap{{"name", "a2dp-sink-aac"}, {"description", "High Fidelity Playback (A2DP Sink, codec AAC)"}, {"available", true}, {"active", false}, {"codec", "AAC"}},
                QVariantMap{{"name", "headset-head-unit"}, {"description", "Handsfree Head Unit (HFP, codec mSBC)"}, {"available", true}, {"active", false}, {"codec", "mSBC"}}
            }},
            {"ports", QVariantList{
                QVariantMap{{"name", "headphone-output"}, {"description", "Bluetooth Headset Output"}, {"latencyOffsetMs", 40}, {"available", true}}
            }}
        },
        QVariantMap{
            {"index", 1}, {"name", "alsa_card.pci-0000_00_1f.3"}, {"description", "Intel Cannon Point-LP Audio"},
            {"bus", "pci"}, {"isBluetooth", false}, {"activeProfile", "output:analog-stereo+input:analog-stereo"},
            {"activeProfileDesc", "Analog Stereo Duplex"}, {"codecBadge", ""},
            {"profiles", QVariantList{
                QVariantMap{{"name", "output:analog-stereo+input:analog-stereo"}, {"description", "Analog Stereo Duplex"}, {"available", true}, {"active", true}, {"codec", ""}},
                QVariantMap{{"name", "output:hdmi-stereo"}, {"description", "Digital Stereo (HDMI) Output"}, {"available", true}, {"active", false}, {"codec", ""}}
            }},
            {"ports", QVariantList{
                QVariantMap{{"name", "analog-output-speaker"}, {"description", "Internal Speakers"}, {"latencyOffsetMs", 0}, {"available", true}}
            }}
        }
    };

    syncDeviceSummaries();
    rebuildFilteredStreams();
    emit stateChanged();
    emit devicesChanged();
    emit micPeakChanged();
    emit studioChanged();
    emit cardsChanged();
}
