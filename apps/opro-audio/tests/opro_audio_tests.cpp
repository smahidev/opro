#include <algorithm>
#include <QAccessible>
#include <QAccessibleInterface>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeySequence>
#include <QLocalServer>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlError>
#include <QQuickStyle>
#include <QRegularExpression>
#include <QSet>
#include <QTemporaryDir>
#include <QTest>

#include "audiobackend.h"
#include "theme.h"
#include "translator.h"

namespace {
bool writeTextFile(const QString &path, const QString &content, QFileDevice::Permissions perms = {}) {
    QFileInfo info(path);
    QDir().mkpath(info.absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    if (f.write(content.toUtf8()) < 0)
        return false;
    f.close();
    if (perms != QFileDevice::Permissions())
        f.setPermissions(perms);
    return true;
}

QJsonObject loadJsonObject(const QString &resPath) {
    QFile f(resPath);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

QStringList placeholdersIn(const QString &text) {
    static const QRegularExpression re(QStringLiteral("%[0-9]+"));
    QStringList out;
    auto it = re.globalMatch(text);
    while (it.hasNext())
        out << it.next().captured(0);
    out.sort();
    return out;
}

bool triggerShortcut(QObject *root, const QString &seq) {
    const QKeySequence target(seq);
    for (QObject *child : root->findChildren<QObject *>()) {
        if (qstrcmp(child->metaObject()->className(), "QQuickShortcut") != 0)
            continue;
        if (!child->property("enabled").toBool())
            continue;
        const QString s = child->property("sequence").toString();
        if (!s.isEmpty() && QKeySequence(s) == target)
            return QMetaObject::invokeMethod(child, "activated");
        const QVariantList seqs = child->property("sequences").toList();
        for (const QVariant &v : seqs) {
            if (QKeySequence(v.toString()) == target)
                return QMetaObject::invokeMethod(child, "activated");
        }
    }
    return false;
}
} // namespace

class OproAudioTests : public QObject {
    Q_OBJECT

private slots:
    void validatorsAndParsers();
    void mixerRoutingProfilesAndStudioActions();
    void themeAndTranslatorSmoke();
    void englishCatalogListsEveryString();
    void catalogsMatchTheEnglishOne();
    void windowLoadsNavigatesAllTabsDialogsWithoutWarnings();
};

void OproAudioTests::validatorsAndParsers() {
    QVERIFY(AudioBackend::isValidNodeName(QStringLiteral("alsa_output.pci-0000_00_1f.3.analog-stereo")));
    QVERIFY(AudioBackend::isValidNodeName(QStringLiteral("bluez_card.AA_BB_CC_11_22_33")));
    QVERIFY(!AudioBackend::isValidNodeName(QStringLiteral("-evil-flag")));
    QVERIFY(!AudioBackend::isValidNodeName(QStringLiteral("sink; rm -rf /")));
    QVERIFY(!AudioBackend::isValidNodeName(QString()));

    QVERIFY(AudioBackend::isValidStreamIndex(0));
    QVERIFY(AudioBackend::isValidStreamIndex(420));
    QVERIFY(!AudioBackend::isValidStreamIndex(-1));

    QVERIFY(AudioBackend::isValidVolumePercent(85, false));
    QVERIFY(!AudioBackend::isValidVolumePercent(120, false));
    QVERIFY(AudioBackend::isValidVolumePercent(120, true));
    QVERIFY(!AudioBackend::isValidVolumePercent(180, true));

    QVERIFY(AudioBackend::isValidSampleRate(0));
    QVERIFY(AudioBackend::isValidSampleRate(96000));
    QVERIFY(!AudioBackend::isValidSampleRate(22050));

    QVERIFY(AudioBackend::isValidQuantum(0));
    QVERIFY(AudioBackend::isValidQuantum(128));
    QVERIFY(!AudioBackend::isValidQuantum(100));

    QVERIFY(AudioBackend::isValidLatencyOffsetMs(-200));
    QVERIFY(AudioBackend::isValidLatencyOffsetMs(450));
    QVERIFY(!AudioBackend::isValidLatencyOffsetMs(2000));

    const QByteArray infoJson = QByteArrayLiteral(
        "{\"server_name\":\"PulseAudio (on PipeWire 1.4.2)\",\"server_version\":\"15.0.0\","
        "\"default_sink_name\":\"alsa_output.pci.stereo\",\"default_source_name\":\"alsa_input.usb.mic\","
        "\"sample_specification\":\"float32le 2ch 48000Hz\"}");
    const QVariantMap info = AudioBackend::parsePactlInfoJson(infoJson);
    QVERIFY(info.value(QStringLiteral("connected")).toBool());
    QCOMPARE(info.value(QStringLiteral("defaultSink")).toString(), QStringLiteral("alsa_output.pci.stereo"));

    const QByteArray sinksJson = QByteArrayLiteral(
        "[{\"index\":42,\"name\":\"alsa_output.pci.stereo\",\"description\":\"Speakers\",\"state\":\"RUNNING\",\"mute\":false,"
        "\"volume\":{\"front-left\":{\"value_percent\":\"60%\"},\"front-right\":{\"value_percent\":\"70%\"}},"
        "\"active_port\":\"analog-output-speaker\",\"ports\":[{\"name\":\"analog-output-speaker\",\"description\":\"Speakers\",\"availability\":\"available\"}],"
        "\"properties\":{\"device.bus\":\"pci\"}}]");
    const QVariantList sinks = AudioBackend::parsePactlDevicesJson(sinksJson, QStringLiteral("alsa_output.pci.stereo"), false);
    QCOMPARE(sinks.size(), 1);
    QCOMPARE(sinks.first().toMap().value(QStringLiteral("volumePercent")).toInt(), 65);
    QVERIFY(sinks.first().toMap().value(QStringLiteral("isDefault")).toBool());

    const QByteArray sourcesJson = QByteArrayLiteral(
        "[{\"index\":50,\"name\":\"alsa_input.usb.mic\",\"description\":\"USB Mic\",\"state\":\"RUNNING\",\"mute\":false,"
        "\"volume\":{\"mono\":{\"value_percent\":\"80%\"}},\"properties\":{\"device.bus\":\"usb\"}},"
        "{\"index\":51,\"name\":\"alsa_output.pci.stereo.monitor\",\"description\":\"Monitor of Speakers\",\"state\":\"IDLE\",\"mute\":false,"
        "\"volume\":{\"front-left\":{\"value_percent\":\"100%\"}}}]");
    const QVariantList sources = AudioBackend::parsePactlDevicesJson(sourcesJson, QStringLiteral("alsa_input.usb.mic"), true);
    QCOMPARE(sources.size(), 2);
    QVERIFY(!sources.at(0).toMap().value(QStringLiteral("isMonitor")).toBool());
    QVERIFY(sources.at(1).toMap().value(QStringLiteral("isMonitor")).toBool());

    const QByteArray streamsJson = QByteArrayLiteral(
        "[{\"index\":101,\"sink\":42,\"mute\":false,\"corked\":false,"
        "\"volume\":{\"front-left\":{\"value_percent\":\"75%\"}},"
        "\"properties\":{\"application.name\":\"Chromium\",\"media.name\":\"Music\",\"application.process.binary\":\"chromium\"}}]");
    const QVariantList streams = AudioBackend::parsePactlStreamsJson(streamsJson, false);
    QCOMPARE(streams.size(), 1);
    QCOMPARE(streams.first().toMap().value(QStringLiteral("appName")).toString(), QStringLiteral("Chromium"));
    QCOMPARE(streams.first().toMap().value(QStringLiteral("volumePercent")).toInt(), 75);

    const QByteArray cardsJson = QByteArrayLiteral(
        "[{\"index\":3,\"name\":\"bluez_card.AA_BB\",\"active_profile\":\"a2dp-sink\","
        "\"properties\":{\"device.description\":\"Sony XM5\",\"device.bus\":\"bluetooth\"},"
        "\"profiles\":{\"a2dp-sink\":{\"description\":\"High Fidelity Playback (A2DP Sink, codec LDAC)\",\"available\":true},"
        "\"headset-head-unit\":{\"description\":\"Handsfree (HFP, codec mSBC)\",\"available\":true}},"
        "\"ports\":{\"headphone-output\":{\"description\":\"Headset\",\"latency_offset\":40000,\"availability\":\"yes\"}}}]");
    const QVariantList cards = AudioBackend::parsePactlCardsJson(cardsJson);
    QCOMPARE(cards.size(), 1);
    QVERIFY(cards.first().toMap().value(QStringLiteral("isBluetooth")).toBool());
    QCOMPARE(cards.first().toMap().value(QStringLiteral("codecBadge")).toString(), QStringLiteral("LDAC"));
    QCOMPARE(cards.first().toMap().value(QStringLiteral("ports")).toList().first().toMap().value(QStringLiteral("latencyOffsetMs")).toInt(), 40);

    const QVariantMap pw = AudioBackend::parsePwMetadataSettings(
        QStringLiteral("update: id:0 key:'clock.rate' value:'48000' type:''\n"
                       "update: id:0 key:'clock.quantum' value:'512' type:''\n"
                       "update: id:0 key:'clock.force-rate' value:'96000' type:''\n"
                       "update: id:0 key:'clock.force-quantum' value:'128' type:''\n"));
    QCOMPARE(pw.value(QStringLiteral("clockRate")).toInt(), 48000);
    QCOMPARE(pw.value(QStringLiteral("forceRate")).toInt(), 96000);
    QCOMPARE(pw.value(QStringLiteral("forceQuantum")).toInt(), 128);

    const QByteArray tone = AudioBackend::synthesizeTestTonePcm(QStringLiteral("stereo"));
    QVERIFY(tone.size() > 30000);
    QVERIFY(AudioBackend::computePcmPeakLevel(tone) > 0.15);
}

void OproAudioTests::mixerRoutingProfilesAndStudioActions() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString cfgPath = tmp.filePath(QStringLiteral("opro-audio.json"));

    struct Call {
        QString prog;
        QStringList args;
        QByteArray stdinData;
    };
    QList<Call> calls;
    QList<QPair<QString, QStringList>> detached;

    AudioBackend::Dependencies deps;
    deps.configPath = cfgPath;
    deps.enableLiveMonitor = false;
    deps.autoLoad = true;
    deps.findExecutable = [](const QString &name) {
        if (name == QLatin1String("pactl") || name == QLatin1String("wpctl")
            || name == QLatin1String("pw-metadata") || name == QLatin1String("parec"))
            return QStringLiteral("/usr/bin/") + name;
        return QString();
    };
    deps.startDetached = [&](const QString &prog, const QStringList &args) {
        detached.append({prog, args});
        return true;
    };
    deps.runAsync = [&](const QString &prog,
                        const QStringList &args,
                        const QByteArray &stdinData,
                        std::function<void(const QString &)>,
                        std::function<void(const AudioBackend::CommandResult &)> done) {
        calls.append({prog, args, stdinData});
        AudioBackend::CommandResult res;
        if (prog == QLatin1String("pactl") && args.contains(QStringLiteral("info"))) {
            res.stdOut = QStringLiteral(
                "{\"server_name\":\"PulseAudio (on PipeWire 1.4)\",\"server_version\":\"15.0\","
                "\"default_sink_name\":\"sink.spk\",\"default_source_name\":\"src.mic\",\"sample_specification\":\"float32le 2ch 48000Hz\"}");
        } else if (prog == QLatin1String("pactl") && args.contains(QStringLiteral("sinks"))) {
            res.stdOut = QStringLiteral(
                "[{\"index\":10,\"name\":\"sink.spk\",\"description\":\"Speakers\",\"state\":\"RUNNING\",\"mute\":false,"
                "\"volume\":{\"front-left\":{\"value_percent\":\"60%\"}},\"properties\":{\"device.bus\":\"pci\"}},"
                "{\"index\":11,\"name\":\"sink.bt\",\"description\":\"BT Headset\",\"state\":\"IDLE\",\"mute\":false,"
                "\"volume\":{\"front-left\":{\"value_percent\":\"80%\"}},\"properties\":{\"device.bus\":\"bluetooth\"}}]");
        } else if (prog == QLatin1String("pactl") && args.contains(QStringLiteral("sources"))) {
            res.stdOut = QStringLiteral(
                "[{\"index\":20,\"name\":\"src.mic\",\"description\":\"USB Mic\",\"state\":\"RUNNING\",\"mute\":false,"
                "\"volume\":{\"mono\":{\"value_percent\":\"70%\"}},\"properties\":{\"device.bus\":\"usb\"}},"
                "{\"index\":21,\"name\":\"sink.spk.monitor\",\"description\":\"Monitor\",\"state\":\"IDLE\",\"mute\":false,"
                "\"volume\":{\"mono\":{\"value_percent\":\"100%\"}}}]");
        } else if (prog == QLatin1String("pactl") && args.contains(QStringLiteral("sink-inputs"))) {
            res.stdOut = QStringLiteral(
                "[{\"index\":77,\"sink\":10,\"mute\":false,\"corked\":false,\"volume\":{\"front-left\":{\"value_percent\":\"75%\"}},"
                "\"properties\":{\"application.name\":\"Firefox\",\"media.name\":\"Video\"}}]");
        } else if (prog == QLatin1String("pactl") && args.contains(QStringLiteral("source-outputs"))) {
            res.stdOut = QStringLiteral(
                "[{\"index\":88,\"source\":20,\"mute\":false,\"corked\":false,\"volume\":{\"mono\":{\"value_percent\":\"85%\"}},"
                "\"properties\":{\"application.name\":\"OBS\",\"media.name\":\"Mic\"}}]");
        } else if (prog == QLatin1String("pactl") && args.contains(QStringLiteral("cards"))) {
            res.stdOut = QStringLiteral(
                "[{\"index\":3,\"name\":\"bluez_card.11\",\"active_profile\":\"a2dp-sink\","
                "\"properties\":{\"device.description\":\"BT Headset\",\"device.bus\":\"bluetooth\"},"
                "\"profiles\":{\"a2dp-sink\":{\"description\":\"LDAC\",\"available\":true},\"a2dp-sink-aac\":{\"description\":\"AAC\",\"available\":true}},"
                "\"ports\":{\"hp\":{\"description\":\"Headphones\",\"latency_offset\":0,\"availability\":\"yes\"}}}]");
        } else if (prog == QLatin1String("pw-metadata") && args.contains(QStringLiteral("-n")) && !args.contains(QStringLiteral("0"))) {
            res.stdOut = QStringLiteral("update: id:0 key:'clock.rate' value:'48000' type:''\nupdate: id:0 key:'clock.quantum' value:'1024' type:''\n");
        }
        done(res);
    };

    AudioBackend backend(deps, nullptr);
    QVERIFY(backend.serverConnected());
    QCOMPARE(backend.sinkCount(), 2);
    QCOMPARE(backend.sourceCount(), 1); // monitor filtered out by default
    QCOMPARE(backend.totalPlaybackCount(), 1);
    QCOMPARE(backend.playbackStreams().first().toMap().value(QStringLiteral("deviceDescription")).toString(), QStringLiteral("Speakers"));

    // Boost clamping + QSaveFile persistence
    backend.setSinkVolume(QStringLiteral("sink.spk"), 130);
    QCOMPARE(backend.defaultSinkVolume(), 100);
    backend.setAllowBoost(true);
    backend.setSinkVolume(QStringLiteral("sink.spk"), 130);
    QCOMPARE(backend.defaultSinkVolume(), 130);
    QVERIFY(QFileInfo::exists(cfgPath));

    // Per-app volume, mute, and stream routing
    backend.setPlaybackVolume(77, 45);
    backend.setPlaybackMute(77, true);
    backend.movePlaybackStream(77, QStringLiteral("sink.bt"));
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("pactl") && c.args == QStringList({QStringLiteral("move-sink-input"), QStringLiteral("77"), QStringLiteral("sink.bt")});
    }));

    backend.moveRecordingStream(88, QStringLiteral("sink.spk.monitor"));
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("pactl") && c.args == QStringList({QStringLiteral("move-source-output"), QStringLiteral("88"), QStringLiteral("sink.spk.monitor")});
    }));

    // Test tone pipes raw PCM stdin to paplay
    backend.playTestTone(QStringLiteral("sink.spk"), QStringLiteral("left"));
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("paplay") && c.args.contains(QStringLiteral("--device=sink.spk")) && c.stdinData.size() > 30000;
    }));

    // Card profile & latency offset (ms -> us)
    backend.setCardProfile(QStringLiteral("bluez_card.11"), QStringLiteral("a2dp-sink-aac"));
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("pactl") && c.args == QStringList({QStringLiteral("set-card-profile"), QStringLiteral("bluez_card.11"), QStringLiteral("a2dp-sink-aac")});
    }));
    backend.setCardPortLatencyOffset(QStringLiteral("bluez_card.11"), QStringLiteral("hp"), 45);
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("pactl") && c.args == QStringList({QStringLiteral("set-port-latency-offset"), QStringLiteral("bluez_card.11"), QStringLiteral("hp"), QStringLiteral("45000")});
    }));

    // PipeWire metadata & stack reset & EasyEffects install fallback
    backend.setClockForceRate(96000);
    backend.setClockForceQuantum(128);
    QCOMPARE(backend.estimatedLatencyMs(), QStringLiteral("1.3"));
    backend.launchOrInstallEasyEffects();
    QCOMPARE(detached.last().first, QStringLiteral("opro-store"));
    backend.restartAudioStack();
    QVERIFY(std::any_of(calls.cbegin(), calls.cend(), [](const Call &c) {
        return c.prog == QLatin1String("systemctl") && c.args.contains(QStringLiteral("pipewire-pulse"));
    }));
}

void OproAudioTests::themeAndTranslatorSmoke() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString themeDir = tmp.filePath(QStringLiteral("current"));
    QVERIFY(writeTextFile(themeDir + QStringLiteral("/theme/colors.toml"),
                          QStringLiteral("accent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n")));

    const QString fakeHyprctl = tmp.filePath(QStringLiteral("hyprctl"));
    QVERIFY(writeTextFile(fakeHyprctl, QStringLiteral("#!/bin/sh\necho '{\"int\": 6}'\n"),
                          QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
    QLocalServer srv;
    const QString sockPath = tmp.filePath(QStringLiteral("hypr.sock"));
    QVERIFY(srv.listen(sockPath));

    Theme theme(themeDir, nullptr, fakeHyprctl, sockPath);
    QTRY_COMPARE(theme.radius(), 6);
    QCOMPARE(theme.accent(), QColor(QStringLiteral("#5e9eff")));

    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    Translator translator(langFile);
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::LeftToRight);
    QVERIFY(writeTextFile(langFile, QStringLiteral("ar\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("ar"));
    QCOMPARE(QGuiApplication::layoutDirection(), Qt::RightToLeft);
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("en"));
}

void OproAudioTests::englishCatalogListsEveryString() {
    const QJsonObject en = loadJsonObject(QStringLiteral(":/i18n/en.json"));
    QVERIFY(!en.isEmpty());

    QDir rootDir(QFileInfo(QStringLiteral(__FILE__)).absoluteDir());
    rootDir.cdUp();
    const QDir realSrc(rootDir.filePath(QStringLiteral("src")));
    const QStringList files = realSrc.entryList({QStringLiteral("*.qml"), QStringLiteral("*.cpp"), QStringLiteral("*.h")}, QDir::Files);
    QVERIFY(!files.isEmpty());

    static const QRegularExpression pat(QStringLiteral("\\b(?:qsTr|tr)\\(\\s*\"((?:[^\"\\\\]|\\\\.)*)\""));
    QSet<QString> expected;

    for (const QString &fname : files) {
        QFile f(realSrc.filePath(fname));
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QString text = QString::fromUtf8(f.readAll());
        auto it = pat.globalMatch(text);
        while (it.hasNext()) {
            QString s = it.next().captured(1);
            s.replace(QStringLiteral("\\\""), QStringLiteral("\""));
            s.replace(QStringLiteral("\\\\"), QStringLiteral("\\"));
            s.replace(QStringLiteral("\\n"), QStringLiteral("\n"));
            expected.insert(s);
        }
    }

    for (const QString &k : expected) {
        QVERIFY2(en.contains(k), qPrintable(QStringLiteral("Missing key in en.json: ") + k));
        if (k.contains(QStringLiteral("%Ln"))) {
            const QJsonObject obj = en.value(k).toObject();
            QVERIFY(obj.contains(QStringLiteral("one")));
            QCOMPARE(obj.value(QStringLiteral("other")).toString(), k);
        }
    }
    for (const QString &k : en.keys()) {
        QVERIFY2(expected.contains(k), qPrintable(QStringLiteral("Extra unused key in en.json: ") + k));
    }
}

void OproAudioTests::catalogsMatchTheEnglishOne() {
    const QJsonObject en = loadJsonObject(QStringLiteral(":/i18n/en.json"));
    const QStringList langs = {QStringLiteral("da"), QStringLiteral("fr"), QStringLiteral("es"), QStringLiteral("ar")};
    for (const QString &lang : langs) {
        const QJsonObject cat = loadJsonObject(QStringLiteral(":/i18n/%1.json").arg(lang));
        QVERIFY2(!cat.isEmpty(), qPrintable(lang));
        QCOMPARE(cat.keys(), en.keys());
        for (const QString &k : en.keys()) {
            const QJsonValue ev = en.value(k);
            const QJsonValue cv = cat.value(k);
            if (ev.isObject()) {
                QVERIFY(cv.isObject());
                const QJsonObject cObj = cv.toObject();
                QVERIFY(!cObj.value(QStringLiteral("other")).toString().isEmpty());
                QCOMPARE(placeholdersIn(cObj.value(QStringLiteral("other")).toString()), placeholdersIn(k));
                if (lang == QLatin1String("ar")) {
                    for (const char *f : {"zero", "one", "two", "few", "many", "other"})
                        QVERIFY(!cObj.value(QLatin1String(f)).toString().isEmpty());
                } else {
                    for (const QString &form : cObj.keys())
                        QCOMPARE(placeholdersIn(cObj.value(form).toString()), placeholdersIn(k));
                }
            } else {
                const QString cs = cv.toString();
                QVERIFY2(!cs.isEmpty(), qPrintable(lang + QLatin1Char(':') + k));
                QCOMPARE(placeholdersIn(cs), placeholdersIn(k));
            }
        }
    }
}

void OproAudioTests::windowLoadsNavigatesAllTabsDialogsWithoutWarnings() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString langFile = tmp.filePath(QStringLiteral("language"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    Translator translator(langFile);
    Theme theme(tmp.filePath(QStringLiteral("missing_theme")));
    AudioBackend::Dependencies deps;
    deps.configPath = tmp.filePath(QStringLiteral("cfg.json"));
    deps.enableLiveMonitor = false;
    deps.autoLoad = false;
    AudioBackend backend(deps, nullptr);
    backend.loadDemoData();

    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    QList<QQmlError> qmlWarnings;
    QObject::connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &warnings) {
        qmlWarnings.append(warnings);
    });
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);

    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));

    QVERIFY(!engine.rootObjects().isEmpty());
    QObject *root = engine.rootObjects().constFirst();

    QVERIFY(triggerShortcut(root, QStringLiteral("2")));
    QCOMPARE(backend.activeTab(), QStringLiteral("apps"));
    QVERIFY(triggerShortcut(root, QStringLiteral("3")));
    QCOMPARE(backend.activeTab(), QStringLiteral("devices"));
    QVERIFY(triggerShortcut(root, QStringLiteral("4")));
    QCOMPARE(backend.activeTab(), QStringLiteral("profiles"));
    QVERIFY(triggerShortcut(root, QStringLiteral("5")));
    QCOMPARE(backend.activeTab(), QStringLiteral("studio"));
    QVERIFY(triggerShortcut(root, QStringLiteral("1")));
    QCOMPARE(backend.activeTab(), QStringLiteral("overview"));

    QVERIFY(!backend.defaultSinkMuted());
    QVERIFY(triggerShortcut(root, QStringLiteral("M")));
    QVERIFY(backend.defaultSinkMuted());
    QVERIFY(triggerShortcut(root, QStringLiteral("M")));
    QVERIFY(!backend.defaultSinkMuted());

    QVERIFY(triggerShortcut(root, QStringLiteral("L")));
    QVERIFY(backend.logDrawerOpen());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QVERIFY(!backend.logDrawerOpen());

    QVERIFY(triggerShortcut(root, QStringLiteral("?")));
    auto *helpDlg = root->findChild<QObject *>(QStringLiteral("helpDialog"));
    QVERIFY(helpDlg);
    QTRY_VERIFY(helpDlg->property("opened").toBool());
    QVERIFY(triggerShortcut(root, QStringLiteral("Escape")));
    QTRY_VERIFY(!helpDlg->property("visible").toBool());

    if (QObject *navTab = root->findChild<QObject *>(QStringLiteral("nav_overview"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(navTab))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }
    if (QObject *sf = root->findChild<QObject *>(QStringLiteral("streamSearchField"))) {
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(sf))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
    }

    QVERIFY(writeTextFile(langFile, QStringLiteral("ar\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("ar"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("fr\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("fr"));
    QVERIFY(writeTextFile(langFile, QStringLiteral("en\n")));
    QTRY_COMPARE(translator.language(), QStringLiteral("en"));

    for (const QQmlError &err : qmlWarnings)
        qWarning() << "Unexpected QML warning:" << err.toString();
    QVERIFY(qmlWarnings.isEmpty());
}

QTEST_MAIN(OproAudioTests)
#include "opro_audio_tests.moc"
