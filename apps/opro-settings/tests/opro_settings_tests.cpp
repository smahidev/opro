#include <QAccessible>
#include <QAccessibleInterface>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "portalfilepicker.h"
#include "theme.h"
#include "translator.h"

namespace {
class TestFilePicker : public FilePicker {
public:
    QString nextPath;
    QString nextError;
    explicit TestFilePicker(QObject *parent = nullptr) : FilePicker(parent) {}
    void openFile(const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
    void openDirectory(const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
    void saveFile(const QString &, const QString &, const QString &, Callback cb) override { cb(nextPath, nextError); }
};

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class OproSettingsTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void backendReadsStateAndThemes() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-glass-dark/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-glass-light"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state/current"));
        QVERIFY(write(dir.path() + "/config/opro-preset", "macos\n"));
        QVERIFY(write(dir.path() + "/state/current/theme.name", "opro-glass-light\n"));
        QVERIFY(write(dir.path() + "/config/shell.json", R"({
            "version": 1,
            "bar": { "id": "opro.bar", "position": "top", "background": "glassy" },
            "dock": { "position": "bottom", "visibility": "always", "background": "glassy" },
            "idle": { "screensaver": 180, "lock": 600 }
        })"));
        QVERIFY(write(dir.path() + "/config/themes/opro-glass-dark/colors.toml", "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(write(dir.path() + "/config/themes/opro-glass-dark/backgrounds/1-waves.webp", "img"));
        QVERIFY(write(dir.path() + "/config/themes/opro-glass-light/colors.toml", "mode = \"light\"\naccent = \"#1d63eb\"\nbackground = \"#f5f7fb\"\nforeground = \"#1a1f2c\"\n"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        QCOMPARE(backend.activePreset(), QString("macos"));
        QCOMPARE(backend.activeTheme(), QString("opro-glass-light"));
        QCOMPARE(backend.availableThemes().size(), 2);
        QCOMPARE(backend.barPosition(), QString("top"));
        QCOMPARE(backend.dockVisibility(), QString("always"));
        QCOMPARE(backend.idleLockSeconds(), 600);

        backend.setTheme("opro-glass-dark");
        QCOMPARE(backend.availableWallpapers().size(), 1);

        backend.applyPreset("windows");
        QCOMPARE(backend.activePreset(), QString("windows"));
        QCOMPARE(backend.barPosition(), QString("bottom"));
        QCOMPARE(backend.dockVisibility(), QString("off"));
        QVERIFY(calls.contains("opro-preset apply windows"));

        // Verify effects write valid Hyprland Lua without tap-to-click.
        backend.setAnimationPreset("snappy");
        backend.setCornerRadius(14);
        backend.setBlur(true, 8);
        backend.setTouchpad(true, 0.7);
        QFile luaFile(dir.path() + "/hypr/opro-effects.lua");
        QVERIFY(luaFile.open(QIODevice::ReadOnly));
        const QString lua = QString::fromUtf8(luaFile.readAll());
        QVERIFY(lua.contains("rounding = 14"));
        QVERIFY(lua.contains("size = 8"));
        QVERIFY(lua.contains("natural_scroll = true"));
        QVERIFY(lua.contains("scroll_factor = 0.70"));
        QVERIFY(!lua.contains("tap-to-click"));
        QVERIFY(!lua.contains("tap_to_click"));

        backend.setVolume(42);
        QVERIFY(calls.contains("wpctl set-volume @DEFAULT_AUDIO_SINK@ 42%"));
        backend.toggleMute();
        QVERIFY(calls.contains("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"));
        backend.setBrightness(75);
        QVERIFY(calls.contains("brightnessctl set 75%"));

        backend.setDefaultBrowser("firefox");
        QVERIFY(calls.contains("opro-exec default browser firefox"));
        backend.setDefaultTerminal("ghostty");
        QVERIFY(calls.contains("opro-exec default terminal ghostty"));
        backend.setDefaultEditor("zed");
        QVERIFY(calls.contains("opro-exec default editor zed"));

        backend.setIdleTimeouts(240, 900);
        QCOMPARE(backend.idleScreensaverSeconds(), 240);
        QCOMPARE(backend.idleLockSeconds(), 900);
        const QJsonObject saved = readCatalog(dir.path() + "/config/shell.json");
        QCOMPARE(saved.value("idle").toObject().value("lock").toInt(), 900);

        backend.setPowerProfile("performance");
        QVERIFY(calls.contains("powerprofilesctl set performance"));

        backend.runDoctor();
        QVERIFY(backend.doctorOutput().contains("ok"));

        // Verify failure reporting bubbles to errorMessage.
        Backend failing(paths, [](const QString &, const QStringList &, const QString &, std::function<void(bool, const QString &)> done) {
            done(false, "boom");
        });
        failing.setTheme("broken");
        QCOMPARE(failing.errorMessage(), QString("boom"));
    }

    void backendPhase3Features() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-glass-dark/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state/current"));
        QVERIFY(QDir(dir.path()).mkpath("apps"));
        QVERIFY(QDir(dir.path()).mkpath("exports"));

        QVERIFY(write(dir.path() + "/config/opro-preset", "hybrid\n"));
        QVERIFY(write(dir.path() + "/config/language", "en\n"));
        QVERIFY(write(dir.path() + "/config/shell.json", R"({
            "version": 1,
            "bar": { "id": "opro.bar", "position": "top", "background": "glassy" },
            "dock": { "position": "bottom", "visibility": "first-app", "background": "glassy", "pinned": ["folio", "chromium"] }
        })"));
        QVERIFY(write(dir.path() + "/config/themes/opro-glass-dark/colors.toml",
                      "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(write(dir.path() + "/config/themes/opro-glass-dark/backgrounds/1-waves.png", "png"));
        QVERIFY(write(dir.path() + "/apps/folio.desktop", "[Desktop Entry]\nType=Application\nName=Folio\nComment=Files\n"));
        QVERIFY(write(dir.path() + "/apps/chromium.desktop", "[Desktop Entry]\nType=Application\nName=Chromium\nComment=Browser\n"));
        QVERIFY(write(dir.path() + "/apps/ghostty.desktop", "[Desktop Entry]\nType=Application\nName=Ghostty\nComment=Terminal\n"));
        QVERIFY(write(dir.path() + "/apps/hidden.desktop", "[Desktop Entry]\nType=Application\nName=Hidden\nNoDisplay=true\n"));
        QVERIFY(write(dir.path() + "/locales.json", R"({
            "en": { "name": "English", "englishName": "English" },
            "fr": { "name": "Français", "englishName": "French" },
            "ar": { "name": "العربية", "englishName": "Arabic" }
        })"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        // 1. Custom Accent Theme Studio
        backend.createAndApplyCustomTheme("not-a-color", "dark", "glass");
        QVERIFY(!backend.errorMessage().isEmpty());
        backend.clearFeedback();

        backend.createAndApplyCustomTheme("#34d399", "dark", "glass");
        QCOMPARE(backend.activeTheme(), QString("opro-custom"));
        QVERIFY(calls.contains("opro-theme set opro-custom"));
        QFile customColors(dir.path() + "/config/themes/opro-custom/colors.toml");
        QVERIFY(customColors.open(QIODevice::ReadOnly));
        QVERIFY(QString::fromUtf8(customColors.readAll()).contains("#34d399"));
        QFile customShell(dir.path() + "/config/themes/opro-custom/shell.toml");
        QVERIFY(customShell.open(QIODevice::ReadOnly));
        QVERIFY(QString::fromUtf8(customShell.readAll()).contains("#34d399"));
        QVERIFY(QFileInfo::exists(dir.path() + "/config/themes/opro-custom/backgrounds/1-waves.png"));

        // 2. Visual Dock Pin Editor
        QCOMPARE(backend.installedApps().size(), 3); // hidden.desktop excluded
        QCOMPARE(backend.dockPinned(), QStringList({"folio", "chromium"}));
        backend.pinDockApp("ghostty");
        QCOMPARE(backend.dockPinned(), QStringList({"folio", "chromium", "ghostty"}));
        backend.moveDockPin("ghostty", -2);
        QCOMPARE(backend.dockPinned(), QStringList({"ghostty", "folio", "chromium"}));
        backend.unpinDockApp("chromium");
        QCOMPARE(backend.dockPinned(), QStringList({"ghostty", "folio"}));
        const QJsonObject savedShell = readCatalog(dir.path() + "/config/shell.json");
        QCOMPARE(savedShell.value("dock").toObject().value("pinned").toArray().size(), 2);

        // 3. Language & Keyboard Layout Manager
        QCOMPARE(backend.availableLanguages().size(), 3);
        backend.setLanguage("fr");
        QCOMPARE(backend.activeLanguage(), QString("fr"));
        QVERIFY(calls.contains("opro-shell-ipc -q shell reloadPlugins"));

        backend.toggleKeyboardLayout("fr");
        backend.setKeyboardSwitchOption("grp:caps_toggle");
        QCOMPARE(backend.keyboardLayouts(), QStringList({"us", "fr"}));
        QFile effectsLua(dir.path() + "/hypr/opro-effects.lua");
        QVERIFY(effectsLua.open(QIODevice::ReadOnly));
        const QString lua = QString::fromUtf8(effectsLua.readAll());
        QVERIFY(lua.contains("kb_layout = \"us,fr\""));
        QVERIFY(lua.contains("kb_options = \"grp:caps_toggle\""));
        QVERIFY(!lua.contains("tap-to-click"));
        QVERIFY(!lua.contains("tap_to_click"));

        // Cannot remove the last remaining keyboard layout
        backend.toggleKeyboardLayout("us");
        QCOMPARE(backend.keyboardLayouts(), QStringList({"fr"}));
        backend.toggleKeyboardLayout("fr");
        QCOMPARE(backend.keyboardLayouts(), QStringList({"fr"}));

        // 4. Export & Import Profile round-trip + unsafe archive rejection
        backend.exportProfile(dir.path() + "/exports");
        QTRY_VERIFY(!backend.lastExportPath().isEmpty());
        const QString exported = backend.lastExportPath();
        QVERIFY(QFileInfo::exists(exported));

        // Mutate preset & dock pins, then restore from archive
        QVERIFY(write(dir.path() + "/config/opro-preset", "windows\n"));
        backend.unpinDockApp("folio");
        backend.refresh();
        QCOMPARE(backend.activePreset(), QString("windows"));

        backend.importProfile(exported);
        QTRY_COMPARE(backend.activePreset(), QString("hybrid"));
        QCOMPARE(backend.dockPinned(), QStringList({"ghostty", "folio"}));

        // Unsafe path traversal archive must be rejected
        QVERIFY(QDir(dir.path()).mkpath("evil/sub"));
        QVERIFY(write(dir.path() + "/evil/sub/escape.txt", "bad"));
        const QString evilTar = dir.path() + "/evil.tar.gz";
        QProcess tarProc;
        tarProc.start("tar", {"-czf", evilTar, "-C", dir.path() + "/evil/sub", "../sub/escape.txt"});
        QVERIFY(tarProc.waitForFinished(5000));
        backend.clearFeedback();
        backend.importProfile(evilTar);
        QTRY_VERIFY(backend.errorMessage().contains("unsafe", Qt::CaseInsensitive));
    }

    void backendPhaseEFeatures() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-glass-dark/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state/current"));
        QVERIFY(write(dir.path() + "/config/opro-preset", "hybrid\n"));
        QVERIFY(write(dir.path() + "/config/shell.json", R"({"version":1})"));

        // Generate a real vivid teal/emerald PNG wallpaper for accent extraction
        QImage synth(64, 64, QImage::Format_RGB32);
        synth.fill(QColor("#10b981"));
        const QString pngPath = dir.path() + "/config/themes/opro-glass-dark/backgrounds/emerald.png";
        QVERIFY(synth.save(pngPath, "PNG"));

        const QString darkHex = Backend::computeAccentFromImage(synth, false);
        const QColor darkC(darkHex);
        QVERIFY(darkC.isValid());
        QVERIFY(darkC.green() > darkC.red());
        QVERIFY(darkC.lightnessF() >= 0.54f);

        const QString lightHex = Backend::computeAccentFromImage(synth, true);
        const QColor lightC(lightHex);
        QVERIFY(lightC.isValid());
        QVERIFY(lightC.lightnessF() <= 0.54f);

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        const QString extracted = backend.extractAccentFromWallpaper(pngPath, "dark");
        QCOMPARE(extracted, darkHex);
        QCOMPARE(backend.extractedAccent(), darkHex);

        backend.setAutoThemeSchedule(true, "opro-minimal-light", "opro-minimal-dark", 8, 20);
        QCOMPARE(backend.autoThemeEnabled(), true);
        QCOMPARE(backend.autoDayTheme(), QString("opro-minimal-light"));
        QCOMPARE(backend.autoNightTheme(), QString("opro-minimal-dark"));
        QCOMPARE(backend.autoDayHour(), 8);
        QCOMPARE(backend.autoNightHour(), 20);
        QVERIFY(calls.contains("opro auto-theme enable --day opro-minimal-light --night opro-minimal-dark --day-hour 8 --night-hour 20"));

        const QJsonObject autoObj = readCatalog(dir.path() + "/config/opro-auto-theme.json");
        QCOMPARE(autoObj.value("enabled").toBool(), true);
        QCOMPARE(autoObj.value("dayStartHour").toInt(), 8);
        QCOMPARE(autoObj.value("nightStartHour").toInt(), 20);

        backend.applyAutoThemeNow();
        QVERIFY(calls.contains("opro auto-theme apply"));

        backend.setAutoThemeSchedule(false, "opro-glass-light", "opro-glass-dark", 7, 19);
        QVERIFY(calls.contains("opro auto-theme disable"));

        // Verify persistence reloads into a fresh Backend instance
        Backend reloaded(paths, [](const QString &, const QStringList &, const QString &, std::function<void(bool, const QString &)> done) {
            done(true, {});
        });
        QCOMPARE(reloaded.autoThemeEnabled(), false);
        QCOMPARE(reloaded.autoDayTheme(), QString("opro-glass-light"));
        QCOMPARE(reloaded.autoDayHour(), 7);
    }

    void backendPhaseFFeatures() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state"));
        QVERIFY(QDir(dir.path()).mkpath("exports"));
        QVERIFY(write(dir.path() + "/config/opro-preset", "hybrid\n"));
        QVERIFY(write(dir.path() + "/config/shell.json", R"({"version":1})"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        Backend backend(paths, [](const QString &, const QStringList &, const QString &, std::function<void(bool, const QString &)> done) {
            done(true, {});
        });

        QCOMPARE(backend.dockMagnification(), 1.36);
        QCOMPARE(backend.snapOuterGap(), 14);
        QCOMPARE(backend.islandMedia(), true);
        QCOMPARE(backend.lockShowMedia(), true);
        QCOMPARE(backend.powerConfirmSeconds(), 5);
        QCOMPARE(backend.desktopWidgetsEnabled(), false);
        QCOMPARE(backend.desktopWidgetsPosition(), QString("top-right"));

        backend.setDockMagnification(2.4); // clamped to 1.5
        backend.setSnapOuterGap(2); // clamped to 4
        backend.setIslandFlags(false, true, false);
        backend.setLockShowMedia(false);
        backend.setPowerConfirmSeconds(3);
        backend.setDesktopWidgetsEnabled(true);
        backend.setDesktopWidgetsPosition("top-left");

        QCOMPARE(backend.dockMagnification(), 1.5);
        QCOMPARE(backend.snapOuterGap(), 4);
        QCOMPARE(backend.islandMedia(), false);
        QCOMPARE(backend.islandReminders(), true);
        QCOMPARE(backend.islandRecording(), false);
        QCOMPARE(backend.lockShowMedia(), false);
        QCOMPARE(backend.powerConfirmSeconds(), 3);
        QCOMPARE(backend.desktopWidgetsEnabled(), true);
        QCOMPARE(backend.desktopWidgetsPosition(), QString("top-left"));

        const QJsonObject fObj = readCatalog(dir.path() + "/config/opro-features.json");
        QCOMPARE(fObj.value("dockMagnification").toDouble(), 1.5);
        QCOMPARE(fObj.value("snapOuterGap").toInt(), 4);
        QCOMPARE(fObj.value("islandMedia").toBool(), false);
        QCOMPARE(fObj.value("lockShowMedia").toBool(), false);
        QCOMPARE(fObj.value("powerConfirmSeconds").toInt(), 3);
        QCOMPARE(fObj.value("desktopWidgetsEnabled").toBool(), true);
        QCOMPARE(fObj.value("desktopWidgetsPosition").toString(), QString("top-left"));

        // Verify export -> mutate -> import restores opro-features.json
        backend.exportProfile(dir.path() + "/exports");
        QTRY_VERIFY(!backend.lastExportPath().isEmpty());
        const QString exported = backend.lastExportPath();

        backend.setDockMagnification(1.1);
        backend.setPowerConfirmSeconds(8);
        backend.importProfile(exported);
        QTRY_COMPARE(backend.dockMagnification(), 1.5);
        QCOMPARE(backend.powerConfirmSeconds(), 3);

        // Reload fresh Backend instance
        Backend reloaded(paths, [](const QString &, const QStringList &, const QString &, std::function<void(bool, const QString &)> done) {
            done(true, {});
        });
        QCOMPARE(reloaded.dockMagnification(), 1.5);
        QCOMPARE(reloaded.powerConfirmSeconds(), 3);
    }

    void backendDisplayStudioAndProfiles() {
        // Validators reject malformed inputs.
        QVERIFY(Backend::isValidMonitorName("eDP-1"));
        QVERIFY(Backend::isValidMonitorName("HDMI-A-1"));
        QVERIFY(!Backend::isValidMonitorName("DP-1;rm"));
        QVERIFY(!Backend::isValidMonitorName(""));

        QVERIFY(Backend::isValidModeString("2560x1440@144"));
        QVERIFY(Backend::isValidModeString("1920x1080@59.94"));
        QVERIFY(!Backend::isValidModeString("badmode"));

        QVERIFY(Backend::isValidScale(1.25));
        QVERIFY(!Backend::isValidScale(0.1));
        QVERIFY(!Backend::isValidScale(6.0));

        QVERIFY(Backend::isValidRotationDegrees(0));
        QVERIFY(Backend::isValidRotationDegrees(90));
        QVERIFY(Backend::isValidRotationDegrees(180));
        QVERIFY(Backend::isValidRotationDegrees(270));
        QVERIFY(!Backend::isValidRotationDegrees(45));

        const QByteArray sampleJson = QByteArrayLiteral(
            "["
            "{\"name\":\"eDP-1\",\"description\":\"Laptop Panel\",\"width\":1920,\"height\":1080,\"refreshRate\":60.0,"
            "\"x\":0,\"y\":360,\"scale\":1.25,\"transform\":0,\"focused\":false,\"disabled\":false,\"mirrorOf\":\"none\","
            "\"availableModes\":[\"1920x1080@60.00Hz\",\"1280x720@60.00Hz\",\"1280x720@60.00Hz\"]},"
            "{\"name\":\"DP-1\",\"description\":\"Main Monitor\",\"width\":2560,\"height\":1440,\"refreshRate\":144.0,"
            "\"x\":1536,\"y\":0,\"scale\":1.0,\"transform\":0,\"focused\":true,\"disabled\":false,\"mirrorOf\":\"none\","
            "\"availableModes\":[\"2560x1440@144.00Hz\",\"2560x1440@60.00Hz\"]},"
            "{\"name\":\"HDMI-A-1\",\"description\":\"Side Portrait\",\"width\":1920,\"height\":1080,\"refreshRate\":60.0,"
            "\"x\":4096,\"y\":0,\"scale\":1.0,\"transform\":1,\"focused\":false,\"disabled\":false,\"mirrorOf\":\"none\","
            "\"availableModes\":[\"1920x1080@60.00Hz\"]}"
            "]");

        const QVariantList parsed = Backend::parseMonitorsJson(sampleJson);
        QCOMPARE(parsed.size(), 3);
        QCOMPARE(parsed[0].toMap().value("logicalWidth").toInt(), 1536);
        QCOMPARE(parsed[0].toMap().value("logicalHeight").toInt(), 864);
        QCOMPARE(parsed[0].toMap().value("availableModes").toStringList().size(), 2); // deduplicated
        QCOMPARE(parsed[1].toMap().value("currentMode").toString(), QString("2560x1440@144"));
        // Portrait 90 deg swaps logical dimensions
        QCOMPARE(parsed[2].toMap().value("rotationDeg").toInt(), 90);
        QCOMPARE(parsed[2].toMap().value("logicalWidth").toInt(), 1080);
        QCOMPARE(parsed[2].toMap().value("logicalHeight").toInt(), 1920);

        // Magnetic snapping + overlap de-piling + origin normalization
        QVariantList draft;
        draft << QVariantMap{{"name", "eDP-1"}, {"x", 100}, {"y", 100}, {"logicalWidth", 1536}, {"logicalHeight", 864}};
        draft << QVariantMap{{"name", "DP-1"}, {"x", 1650}, {"y", 115}, {"logicalWidth", 2560}, {"logicalHeight", 1440}};
        const QVariantList snapped = Backend::normalizeMonitorLayout(draft);
        QCOMPARE(snapped[0].toMap().value("x").toInt(), 0);
        QCOMPARE(snapped[0].toMap().value("y").toInt(), 0);
        QCOMPARE(snapped[1].toMap().value("x").toInt(), 1536); // magnetically snapped to eDP-1 right edge
        QCOMPARE(snapped[1].toMap().value("y").toInt(), 0);

        // Side-by-side vertical stack
        const QVariantList stacked = Backend::arrangeSideBySide(parsed, true);
        QCOMPARE(stacked.size(), 3);
        QCOMPARE(stacked[0].toMap().value("x").toInt(), 0);
        QCOMPARE(stacked[0].toMap().value("y").toInt(), 0);
        QVERIFY(stacked[1].toMap().value("y").toInt() > 0);

        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state"));
        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        backend.loadMonitorsFromJson(sampleJson);
        QCOMPARE(backend.selectedMonitorName(), QString("DP-1")); // focused default
        QCOMPARE(backend.internalMonitorName(), QString("eDP-1"));
        QVERIFY(backend.internalMonitorEnabled());
        QVERIFY(backend.hasExternalMonitor());
        QVERIFY(!backend.mirrorModeEnabled());

        // Apply mode triggers command + 15s revert safety timer
        backend.applyMonitorMode("DP-1", "2560x1440@60");
        QVERIFY(calls.contains("opro-exec monitor resolution DP-1 2560x1440@60"));
        QCOMPARE(backend.revertSecondsRemaining(), 15);
        QCOMPARE(backend.selectedMonitor().value("currentMode").toString(), QString("2560x1440@60"));

        // Revert restores 144Hz baseline & clears countdown
        calls.clear();
        backend.revertDisplayChanges();
        QCOMPARE(backend.revertSecondsRemaining(), 0);
        QCOMPARE(backend.selectedMonitor().value("currentMode").toString(), QString("2560x1440@144"));
        QVERIFY(calls.contains("opro-exec monitor resolution DP-1 2560x1440@144"));

        // Scale + rotation + keep changes
        calls.clear();
        backend.applyMonitorScale("eDP-1", 1.5);
        QVERIFY(calls.contains("opro-exec monitor scaling eDP-1 1.5"));
        QCOMPARE(backend.revertSecondsRemaining(), 15);
        backend.keepDisplayChanges();
        QCOMPARE(backend.revertSecondsRemaining(), 0);

        calls.clear();
        backend.applyMonitorRotation("HDMI-A-1", 0);
        QVERIFY(calls.contains("opro-exec monitor rotate HDMI-A-1 0"));
        backend.keepDisplayChanges();

        // Save profile, reload from disk, apply profile, delete profile
        backend.saveDisplayProfile("Desk Triple");
        QCOMPARE(backend.displayProfiles().size(), 1);
        Backend reloaded(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });
        QCOMPARE(reloaded.displayProfiles().size(), 1);
        reloaded.loadMonitorsFromJson(sampleJson);
        calls.clear();
        reloaded.applyDisplayProfile("Desk Triple");
        QVERIFY(calls.contains("opro-exec monitor layout eDP-1=0x360 DP-1=1536x0 HDMI-A-1=4096x0"));
        reloaded.keepDisplayChanges();
        reloaded.deleteDisplayProfile("Desk Triple");
        QCOMPARE(reloaded.displayProfiles().size(), 0);

        // Internal off succeeds with external connected, refuses when alone
        calls.clear();
        backend.setInternalMonitorEnabled(false);
        QVERIFY(calls.contains("opro-exec monitor internal eDP-1 off"));
        backend.setMirrorMode(true);
        QVERIFY(calls.contains("opro-exec monitor mirror eDP-1 DP-1 on"));
        backend.identifyDisplays();
        QVERIFY(calls.last().startsWith("notify-send -i video-display"));

        const QByteArray singleJson = QByteArrayLiteral(
            "[{\"name\":\"eDP-1\",\"width\":1920,\"height\":1080,\"refreshRate\":60.0,\"x\":0,\"y\":0,\"scale\":1.0,\"transform\":0,\"focused\":true}]");
        backend.loadMonitorsFromJson(singleJson);
        QVERIFY(!backend.hasExternalMonitor());
        calls.clear();
        backend.setInternalMonitorEnabled(false);
        QVERIFY(!backend.errorMessage().isEmpty());
        QVERIFY(calls.isEmpty());
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/opro to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/opro/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("opro"));
        QVERIFY(write(dir.path() + "/opro/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language, theme, and fake runner so the test never mutates the desktop.
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-glass-dark"));
        QVERIFY(write(dir.path() + "/config/themes/opro-glass-dark/colors.toml", "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        TestFilePicker filePicker;
        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("filePicker", &filePicker);
        engine.rootContext()->setContextProperty("startInWelcome", false);
        engine.rootContext()->setContextProperty("initialSection", QVariant(0));
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // Walk all 8 sidebar sections via number keys.
        auto *pages = item(window->contentItem(), "pages");
        QVERIFY(pages);
        for (int i = 0; i < 8; ++i) {
            QTest::keyClick(window, Qt::Key_1 + i);
            QTRY_COMPARE(pages->property("currentIndex").toInt(), i);
        }

        // Test Displays tab + auto-revert dialog lifecycle without warnings.
        QTest::keyClick(window, Qt::Key_5);
        QTRY_COMPARE(pages->property("currentIndex").toInt(), 4);
        backend.loadMonitorsFromJson(QByteArrayLiteral(
            "[{\"name\":\"eDP-1\",\"width\":1920,\"height\":1080,\"refreshRate\":60.0,\"x\":0,\"y\":0,\"scale\":1.0,\"transform\":0,\"focused\":true},"
            "{\"name\":\"DP-1\",\"width\":2560,\"height\":1440,\"refreshRate\":144.0,\"x\":1920,\"y\":0,\"scale\":1.0,\"transform\":0,\"focused\":false}]"));
        auto *revertDlg = window->findChild<QObject *>("displayRevertDialog");
        QVERIFY(revertDlg);
        backend.applyMonitorScale("DP-1", 1.5);
        QTRY_VERIFY(revertDlg->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_COMPARE(backend.revertSecondsRemaining(), 0);
        QTRY_VERIFY(!revertDlg->property("visible").toBool());

        QTest::keyClick(window, Qt::Key_1);
        QTRY_COMPARE(pages->property("currentIndex").toInt(), 0);

        // Help dialog opens with '?' and closes with Escape.
        auto *help = window->findChild<QObject *>("helpDialog");
        QVERIFY(help);
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        // Welcome wizard opens with 'W', walks steps 0 -> 1 -> 2 -> 3, and closes with Escape.
        auto *welcomeDlg = window->findChild<QObject *>("welcomeDialog");
        auto *welcomeStack = item(window->contentItem(), "welcomeStack");
        QVERIFY(welcomeDlg);
        QTest::keyClick(window, 'w');
        QTRY_VERIFY(welcomeDlg->property("opened").toBool());
        QVERIFY(welcomeStack || window->property("welcomeStep").toInt() == 0);
        QCOMPARE(window->property("welcomeStep").toInt(), 0);
        QTest::keyClick(window, Qt::Key_Right);
        QTRY_COMPARE(window->property("welcomeStep").toInt(), 1);
        QTest::keyClick(window, Qt::Key_Right);
        QTRY_COMPARE(window->property("welcomeStep").toInt(), 2);
        QTest::keyClick(window, Qt::Key_Right);
        QTRY_COMPARE(window->property("welcomeStep").toInt(), 3);
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!welcomeDlg->property("visible").toBool());

        filePicker.nextPath = QStringLiteral("/tmp/demo-profile.tar.gz");
        filePicker.pickFile(QStringLiteral("importProfile"), QStringLiteral("Pick"), QString());
        auto *importField = item(window->contentItem(), "importPathField");
        QVERIFY(importField);
        QCOMPARE(importField->property("text").toString(), QStringLiteral("/tmp/demo-profile.tar.gz"));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void defaultPathsUsesOproPreset() {
        const Backend::Paths d = Backend::defaultPaths();
        QVERIFY(d.presetCli.endsWith(QStringLiteral("opro-preset")));
        QVERIFY(!d.presetCli.contains(QStringLiteral("oopro-preset")));
    }

    void welcomeBackupScheduleFirewallAndSuiteLaunchWork() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QDir().mkpath(dir.path() + "/config");
        QDir().mkpath(dir.path() + "/hypr");
        QDir().mkpath(dir.path() + "/state");
        QDir().mkpath(dir.path() + "/systemd/user");
        QFile ufwConf(dir.path() + "/ufw.conf");
        QVERIFY(ufwConf.open(QIODevice::WriteOnly | QIODevice::Truncate));
        ufwConf.write("ENABLED=no\n");
        ufwConf.close();

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
            dir.path() + "/systemd/user",
            dir.path() + "/ufw.conf",
            QStringLiteral("/usr/bin/ufw"),
            QStringLiteral("/usr/bin/opro-backup"),
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        QCOMPARE(backend.backupScheduleFrequency(), QStringLiteral("off"));
        QCOMPARE(backend.firewallState(), QStringLiteral("inactive"));

        backend.setBackupSchedule(QStringLiteral("daily"), 12);
        QCOMPARE(backend.backupScheduleFrequency(), QStringLiteral("daily"));
        QCOMPARE(backend.backupScheduleKeepCount(), 12);
        QVERIFY(QFileInfo::exists(dir.path() + "/config/opro-backup-schedule.json"));
        QVERIFY(QFileInfo::exists(dir.path() + "/systemd/user/opro-backup-auto.service"));
        QVERIFY(QFileInfo::exists(dir.path() + "/systemd/user/opro-backup-auto.timer"));
        QVERIFY(calls.contains(QStringLiteral("systemctl --user daemon-reload")));
        QVERIFY(calls.contains(QStringLiteral("systemctl --user enable --now opro-backup-auto.timer")));

        backend.setBackupSchedule(QStringLiteral("off"), 12);
        QCOMPARE(backend.backupScheduleFrequency(), QStringLiteral("off"));
        QVERIFY(!QFileInfo::exists(dir.path() + "/systemd/user/opro-backup-auto.timer"));
        QVERIFY(calls.contains(QStringLiteral("systemctl --user disable --now opro-backup-auto.timer")));

        backend.applyFirewallSafetyProfile(QStringLiteral("public"));
        QCOMPARE(backend.firewallState(), QStringLiteral("active"));
        QVERIFY(calls.contains(QStringLiteral("pkexec /bin/sh -c ufw default deny incoming && ufw default allow outgoing && ufw --force enable")));

        backend.applyFirewallSafetyProfile(QStringLiteral("home"));
        QVERIFY(calls.contains(QStringLiteral("pkexec /bin/sh -c ufw default deny incoming && ufw default allow outgoing && ufw allow ssh && ufw --force enable")));

        backend.launchSuiteApp(QStringLiteral("opro-audio"), {QStringLiteral("--apps")});
        QVERIFY(calls.contains(QStringLiteral("opro-audio --apps")));
        backend.launchSuiteApp(QStringLiteral("opro-files"), {});
        QVERIFY(calls.contains(QStringLiteral("opro-files ")));
        backend.launchSuiteApp(QStringLiteral("opro-installer"), {});
        QVERIFY(calls.contains(QStringLiteral("opro-installer ")));

        const int beforeReject = calls.size();
        backend.launchSuiteApp(QStringLiteral("rm"), {QStringLiteral("--rf")});
        QCOMPARE(calls.size(), beforeReject);
        QVERIFY(!backend.errorMessage().isEmpty());
    }

    void welcomeWizardAccessibilityLocalizationAndRtlNavigation() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-glass-dark"));
        QVERIFY(write(dir.path() + "/config/themes/opro-glass-dark/colors.toml",
                      "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(write(dir.path() + "/config/language", "en\n"));
        QVERIFY(write(dir.path() + "/locales.json",
                      "[{\"code\":\"en\",\"label\":\"English\"},{\"code\":\"ar\",\"label\":\"العربية\"}]"));

        Translator translator(dir.path() + "/config/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path() + "/config");
        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        TestFilePicker filePicker;
        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("filePicker", &filePicker);
        engine.rootContext()->setContextProperty("startInWelcome", true);
        engine.rootContext()->setContextProperty("initialSection", QVariant(0));
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *welcomeDlg = window->findChild<QObject *>("welcomeDialog");
        QVERIFY(welcomeDlg);
        QTRY_VERIFY(welcomeDlg->property("opened").toBool());
        QTRY_VERIFY(item(window->contentItem(), "welcomeLanguageBox") != nullptr);

        // RTL arrow navigation: Arabic reverses Left/Right step direction.
        backend.setLanguage(QStringLiteral("ar"));
        QTRY_COMPARE(translator.language(), QStringLiteral("ar"));
        QTRY_VERIFY(window->property("rightToLeft").toBool());
        window->setProperty("welcomeStep", 0);
        QTest::keyClick(window, Qt::Key_Left);
        QTRY_COMPARE(window->property("welcomeStep").toInt(), 1);
        QTest::keyClick(window, Qt::Key_Right);
        QTRY_COMPARE(window->property("welcomeStep").toInt(), 0);

        // Switch back to English and verify keyboard focus + Accessible.name/state on preset card & tab.
        backend.setLanguage(QStringLiteral("en"));
        QTRY_COMPARE(translator.language(), QStringLiteral("en"));
        auto *stepTab0 = item(window->contentItem(), "welcomeStepTab_0");
        QVERIFY(stepTab0);
        QAccessibleInterface *tabIface = QAccessible::queryAccessibleInterface(stepTab0);
        QVERIFY(tabIface != nullptr);
        QVERIFY(tabIface->state().selectable);
        auto *macosCard = item(window->contentItem(), "welcomePresetCard_macos");
        QVERIFY(macosCard);
        QVERIFY(macosCard->property("activeFocusOnTab").toBool());
        QCOMPARE(macosCard->property("objectName").toString(), QStringLiteral("welcomePresetCard_macos"));
        QAccessibleInterface *macosIface = QAccessible::queryAccessibleInterface(macosCard);
        QVERIFY(macosIface != nullptr);
        QCOMPARE(macosIface->text(QAccessible::Name), QStringLiteral("macOS"));
        QVERIFY(macosIface->state().checkable);
        macosCard->forceActiveFocus();
        QTRY_VERIFY(macosCard->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Space);
        QTRY_COMPARE(backend.activePreset(), QStringLiteral("macos"));

        // Language ComboBox popup blocks Left/Right step shortcuts even when combo itself lacks activeFocus.
        auto *langBox = item(window->contentItem(), "welcomeLanguageBox");
        QVERIFY(langBox);
        QObject *popup = langBox->property("popup").value<QObject *>();
        QVERIFY(popup);
        QVERIFY(!window->property("welcomeComboFocused").toBool());
        QVERIFY(QMetaObject::invokeMethod(popup, "open"));
        QTRY_VERIFY(window->property("welcomeComboFocused").toBool());
        window->setProperty("welcomeStep", 0);
        QTest::keyClick(window, Qt::Key_Right);
        QTest::qWait(20);
        QCOMPARE(window->property("welcomeStep").toInt(), 0);
        QVERIFY(QMetaObject::invokeMethod(popup, "close"));
        macosCard->forceActiveFocus();
        QTRY_VERIFY(!window->property("welcomeComboFocused").toBool());

        // currentIndex resyncs on backend stateChanged even after an imperative override.
        langBox->setProperty("currentIndex", 1);
        QCOMPARE(backend.activeLanguage(), QStringLiteral("en"));
        backend.setLanguage(QStringLiteral("ar"));
        QTRY_COMPARE(langBox->property("currentIndex").toInt(), 1);
        backend.setLanguage(QStringLiteral("en"));
        QTRY_COMPARE(langBox->property("currentIndex").toInt(), 0);

        // Step 2 lists all 10 suite apps (including Opro Files and Opro Setup).
        window->setProperty("welcomeStep", 2);
        auto *suiteRep = window->findChild<QObject *>("welcomeSuiteRepeater");
        QTRY_VERIFY(suiteRep != nullptr);
        QTRY_COMPARE(suiteRep->property("count").toInt(), 10);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void themeGalleryMetadataAndCustomWallpaperImportWork() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-glass-dark/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("stock-themes/tokyo-night/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state/current"));

        QVERIFY(write(dir.path() + "/config/themes/opro-glass-dark/colors.toml",
                      "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#0f121a\"\n"
                      "lighter_background = \"#161b26\"\nforeground = \"#eef2fa\"\n"
                      "color2 = \"#34d399\"\ncolor4 = \"#72dff2\"\n"));
        QVERIFY(write(dir.path() + "/stock-themes/tokyo-night/colors.toml",
                      "mode = \"dark\"\naccent = \"#7aa2f7\"\nbackground = \"#1a1b26\"\nforeground = \"#c0caf5\"\n"));

        QImage bgImg(64, 36, QImage::Format_RGB32);
        bgImg.fill(QColor("#1e293b"));
        const QString heroBg = dir.path() + "/config/themes/opro-glass-dark/backgrounds/1-hero.png";
        QVERIFY(bgImg.save(heroBg, "PNG"));
        QVERIFY(bgImg.save(dir.path() + "/config/themes/opro-glass-dark/backgrounds/2-alt.png", "PNG"));
        QVERIFY(bgImg.save(dir.path() + "/stock-themes/tokyo-night/backgrounds/1-tokyo.png", "PNG"));
        QVERIFY(write(dir.path() + "/state/current/theme.name", "opro-glass-dark\n"));
        QVERIFY(QFile::link(heroBg, dir.path() + "/state/current/background"));

        const QString uploadSrc = dir.path() + "/upload.webp";
        QImage customImg(96, 54, QImage::Format_RGB32);
        customImg.fill(QColor("#2ee6a6"));
        QVERIFY(customImg.save(uploadSrc, "WEBP"));
        const QString badSrc = dir.path() + "/bad.txt";
        QVERIFY(write(badSrc, "not an image"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        QCOMPARE(backend.availableThemes().size(), 2);
        const QVariantMap proTheme = backend.availableThemes().first().toMap();
        QCOMPARE(proTheme.value("slug").toString(), QStringLiteral("opro-glass-dark"));
        QCOMPARE(proTheme.value("wallpaperCount").toInt(), 2);
        QCOMPARE(proTheme.value("previewPath").toString(), heroBg);
        QCOMPARE(proTheme.value("surface").toString(), QStringLiteral("#161b26"));
        QCOMPARE(proTheme.value("secondary").toString(), QStringLiteral("#34d399"));

        QCOMPARE(backend.availableWallpapers().size(), 2);
        QCOMPARE(backend.availableWallpapers().first().toMap().value("active").toBool(), true);
        QCOMPARE(backend.availableWallpapers().first().toMap().value("resolution").toString(), QStringLiteral("64×36"));

        backend.importCustomWallpaper(badSrc);
        QVERIFY(!backend.errorMessage().isEmpty());

        calls.clear();
        backend.importCustomWallpaper(uploadSrc);
        QCOMPARE(backend.availableWallpapers().size(), 3);
        const QString copiedPath = dir.path() + "/config/backgrounds/opro-glass-dark/upload.webp";
        QVERIFY(QFileInfo::exists(copiedPath));
        QCOMPARE(backend.activeWallpaper(), QFileInfo(copiedPath).canonicalFilePath());
        QVERIFY(calls.contains(QStringLiteral("opro-theme bg-set ") + copiedPath));

        calls.clear();
        backend.openVisualThemePicker();
        backend.openVisualWallpaperPicker();
        QVERIFY(calls.contains(QStringLiteral("opro-shell-ipc shell summon opro.image-picker {\"source\":\"themes\"}")));
        QVERIFY(calls.contains(QStringLiteral("opro-shell-ipc shell summon opro.image-picker {\"source\":\"backgrounds\"}")));
    }

    void startupAppsScanToggleAddAndRemove() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config"));
        QVERIFY(QDir(dir.path()).mkpath("sys-autostart"));
        QVERIFY(QDir(dir.path()).mkpath("usr-autostart"));
        QVERIFY(QDir(dir.path()).mkpath("apps"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state"));

        QVERIFY(write(dir.path() + "/sys-autostart/sys-tray.desktop",
                      "[Desktop Entry]\nType=Application\nName=System Tray\nExec=sys-tray --bg\n"));
        QVERIFY(write(dir.path() + "/usr-autostart/user-note.desktop",
                      "[Desktop Entry]\nType=Application\nName=User Notes\nExec=notes --tray\nHidden=false\nX-GNOME-Autostart-enabled=true\n"));
        QVERIFY(write(dir.path() + "/apps/syncthing.desktop",
                      "[Desktop Entry]\nType=Application\nName=Syncthing\nComment=File sync\nExec=syncthing serve\nIcon=syncthing\n"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
            dir.path() + "/systemd-user",
            dir.path() + "/ufw.conf",
            {},
            {},
            dir.path() + "/usr-autostart",
            dir.path() + "/sys-autostart",
        };
        Backend backend(paths, [](const QString &, const QStringList &, const QString &, std::function<void(bool, const QString &)> done) {
            done(true, {});
        });

        QCOMPARE(backend.startupApps().size(), 2);
        QCOMPARE(backend.startupApps().first().toMap().value("id").toString(), QStringLiteral("sys-tray"));
        QCOMPARE(backend.startupApps().first().toMap().value("source").toString(), QStringLiteral("system"));
        QCOMPARE(backend.startupApps().first().toMap().value("enabled").toBool(), true);

        // Disabling system entry writes a user override without editing sys-autostart.
        backend.setStartupAppEnabled("sys-tray", false);
        QVERIFY(QFileInfo::exists(dir.path() + "/usr-autostart/sys-tray.desktop"));
        QVERIFY(QFile::exists(dir.path() + "/sys-autostart/sys-tray.desktop"));
        const QVariantMap sysDisabled = backend.startupApps().first().toMap();
        QCOMPARE(sysDisabled.value("source").toString(), QStringLiteral("override"));
        QCOMPARE(sysDisabled.value("enabled").toBool(), false);
        QCOMPARE(sysDisabled.value("removable").toBool(), false);

        backend.setStartupAppEnabled("sys-tray", true);
        QCOMPARE(backend.startupApps().first().toMap().value("enabled").toBool(), true);

        // Cannot delete system/override entries.
        backend.removeStartupApp("sys-tray");
        QVERIFY(!backend.errorMessage().isEmpty());

        // Add installed app and custom command (with newline sanitization).
        backend.addStartupAppFromInstalled("syncthing");
        QVERIFY(QFileInfo::exists(dir.path() + "/usr-autostart/syncthing.desktop"));

        backend.addCustomStartupApp("Cloud\nSync", "rclone mount remote:\n", "Background\nsync");
        const QString customPath = dir.path() + "/usr-autostart/opro-startup-cloud-sync.desktop";
        QVERIFY(QFileInfo::exists(customPath));
        QFile cf(customPath);
        QVERIFY(cf.open(QIODevice::ReadOnly));
        const QString customText = QString::fromUtf8(cf.readAll());
        QVERIFY(customText.contains(QStringLiteral("Name=Cloud Sync\n")));
        QVERIFY(customText.contains(QStringLiteral("Exec=rclone mount remote:\n")));

        // User-added entry can be removed cleanly.
        backend.removeStartupApp("user-note");
        QVERIFY(!QFileInfo::exists(dir.path() + "/usr-autostart/user-note.desktop"));
    }

    void fileAssociationsLoadAndUpdateMimeApps() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config"));
        QVERIFY(QDir(dir.path()).mkpath("apps"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state"));

        QVERIFY(write(dir.path() + "/apps/folio.desktop",
                      "[Desktop Entry]\nType=Application\nName=Folio Files\nExec=folio %U\nMimeType=inode/directory;\n"));
        QVERIFY(write(dir.path() + "/apps/papers.desktop",
                      "[Desktop Entry]\nType=Application\nName=Papers\nExec=papers %U\nMimeType=application/pdf;\n"));
        QVERIFY(write(dir.path() + "/apps/okular.desktop",
                      "[Desktop Entry]\nType=Application\nName=Okular\nExec=okular %U\nMimeType=application/pdf;image/png;\n"));
        QVERIFY(write(dir.path() + "/sys-mimeapps.list",
                      "[Default Applications]\ninode/directory=folio.desktop\napplication/pdf=papers.desktop\n"));
        QVERIFY(write(dir.path() + "/usr-mimeapps.list",
                      "[Added Associations]\ntext/plain=plain.desktop\n\n[Default Applications]\napplication/pdf=papers.desktop\n"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
            dir.path() + "/systemd-user",
            dir.path() + "/ufw.conf",
            {},
            {},
            {},
            {},
            dir.path() + "/usr-mimeapps.list",
            dir.path() + "/sys-mimeapps.list",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        QCOMPARE(backend.fileAssociations().size(), 8);
        QVariantMap pdfAssoc;
        for (const QVariant &v : backend.fileAssociations()) {
            const QVariantMap m = v.toMap();
            if (m.value("id").toString() == QLatin1String("pdf"))
                pdfAssoc = m;
        }
        QCOMPARE(pdfAssoc.value("currentDesktopId").toString(), QStringLiteral("papers.desktop"));
        QCOMPARE(pdfAssoc.value("candidates").toList().size(), 2);

        backend.setFileAssociation("pdf", "okular.desktop");
        QVERIFY(calls.contains(QStringLiteral("xdg-mime default okular.desktop application/pdf")));

        QFile mf(dir.path() + "/usr-mimeapps.list");
        QVERIFY(mf.open(QIODevice::ReadOnly));
        const QString updatedMime = QString::fromUtf8(mf.readAll());
        QVERIFY(updatedMime.contains(QStringLiteral("[Added Associations]\ntext/plain=plain.desktop")));
        QVERIFY(updatedMime.contains(QStringLiteral("application/pdf=okular.desktop")));

        backend.setFileAssociation("pdf", "../bad.desktop");
        QVERIFY(!backend.errorMessage().isEmpty());
    }

    void dockAppSearchFindsByNameIdKeywordsAndShowsPinned() {
        const QVariantMap parsed = Backend::parseDesktopEntry(
            "[Desktop Entry]\nType=Application\nName=Folio\nGenericName=File Manager\n"
            "Comment=Browse and organize files\nKeywords=folder;explorer;files;\nExec=folio %U\n",
            "folio");
        QCOMPARE(parsed.value("genericName").toString(), QString("File Manager"));
        QCOMPARE(parsed.value("keywords").toString(), QString("folder explorer files"));

        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-glass-dark"));
        QVERIFY(write(dir.path() + "/config/themes/opro-glass-dark/colors.toml",
                      "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(QDir(dir.path()).mkpath("user-apps"));
        QVERIFY(QDir(dir.path()).mkpath("flatpak-apps"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state"));

        QVERIFY(write(dir.path() + "/config/shell.json",
                      "{\"dock\":{\"pinned\":[\"folio\"]}}"));
        QVERIFY(write(dir.path() + "/user-apps/folio.desktop",
                      "[Desktop Entry]\nType=Application\nName=Folio\nGenericName=File Manager\nKeywords=folder;files;\nExec=folio %U\n"));
        QVERIFY(write(dir.path() + "/flatpak-apps/com.obsproject.Studio.desktop",
                      "[Desktop Entry]\nType=Application\nName=OBS Studio\nGenericName=Screen Recorder\nKeywords=stream;video;capture;\nExec=flatpak run com.obsproject.Studio\n"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/user-apps", dir.path() + "/flatpak-apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
            dir.path() + "/systemd-user",
            dir.path() + "/ufw.conf",
            {},
            {},
            {},
            {},
            dir.path() + "/usr-mimeapps.list",
            dir.path() + "/sys-mimeapps.list",
        };

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path() + "/config");
        TestFilePicker filePicker;
        Backend backend(paths, [](const QString &, const QStringList &, const QString &, std::function<void(bool, const QString &)> done) {
            done(true, {});
        });

        QCOMPARE(backend.installedApps().size(), 2);

        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &e : errors)
                warnings << e.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("filePicker", &filePicker);
        engine.rootContext()->setContextProperty("startInWelcome", false);
        engine.rootContext()->setContextProperty("initialSection", QVariant(3));
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));

        auto *filterField = item(window->contentItem(), "dockAppFilter");
        auto *searchRep = item(window->contentItem(), "dockAppSearchRepeater");
        auto *emptyLbl = item(window->contentItem(), "dockAppSearchEmpty");
        QVERIFY(filterField && searchRep && emptyLbl);

        // Initial list hides already-pinned Folio and shows unpinned OBS Studio
        QCOMPARE(searchRep->property("count").toInt(), 1);
        QVERIFY(!emptyLbl->property("visible").toBool());

        // Search by keyword across extra app dirs ("recorder")
        filterField->setProperty("text", "recorder");
        QTRY_COMPARE(searchRep->property("count").toInt(), 1);
        QCOMPARE(searchRep->property("model").toList().first().toMap().value("id").toString(),
                 QString("com.obsproject.Studio"));

        // Searching an already-pinned app still shows it instead of zero results
        filterField->setProperty("text", "folio");
        QTRY_COMPARE(searchRep->property("count").toInt(), 1);
        QVERIFY(searchRep->property("model").toList().first().toMap().value("pinned").toBool());
        QVERIFY(!emptyLbl->property("visible").toBool());

        // Unknown query displays empty feedback
        filterField->setProperty("text", "no-such-app-xyz");
        QTRY_COMPARE(searchRep->property("count").toInt(), 0);
        QTRY_VERIFY(emptyLbl->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void themeFamiliesAndOnDemandCompanionSynthesisWork() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-aurora/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-aurora-light/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("stock-themes/tokyo-night/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("stock-themes/catppuccin/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("stock-themes/catppuccin-latte/backgrounds"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state/current"));

        QVERIFY(write(dir.path() + "/config/themes/opro-aurora/colors.toml",
                      "mode = \"dark\"\naccent = \"#2ee6a6\"\nbackground = \"#0b1215\"\nforeground = \"#e6f4f1\"\n"));
        QVERIFY(write(dir.path() + "/config/themes/opro-aurora-light/colors.toml",
                      "mode = \"light\"\naccent = \"#0d9468\"\nbackground = \"#f3faf8\"\nforeground = \"#112220\"\n"));
        QVERIFY(write(dir.path() + "/stock-themes/catppuccin/colors.toml",
                      "mode = \"dark\"\naccent = \"#89b4fa\"\nbackground = \"#1e1e2e\"\nforeground = \"#cdd6f4\"\n"));
        QVERIFY(write(dir.path() + "/stock-themes/catppuccin-latte/colors.toml",
                      "mode = \"light\"\naccent = \"#1e66f5\"\nbackground = \"#eff1f5\"\nforeground = \"#4c4f69\"\n"));
        QVERIFY(write(dir.path() + "/stock-themes/tokyo-night/colors.toml",
                      "mode = \"dark\"\naccent = \"#7aa2f7\"\nbackground = \"#1a1b26\"\nforeground = \"#c0caf5\"\n"
                      "red = \"#f7768e\"\ngreen = \"#9ece6a\"\nyellow = \"#e0af68\"\nblue = \"#7aa2f7\"\n"));

        QImage bg(32, 18, QImage::Format_RGB32);
        bg.fill(QColor("#1a1b26"));
        QVERIFY(bg.save(dir.path() + "/stock-themes/tokyo-night/backgrounds/1-tokyo.png", "PNG"));
        QVERIFY(write(dir.path() + "/state/current/theme.name", "opro-aurora\n"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        QCOMPARE(backend.oproVersion(), QStringLiteral(OPRO_SUITE_VERSION));
        QCOMPARE(backend.themeFamilies().size(), 3);
        QCOMPARE(backend.activeThemeFamilyName(), QStringLiteral("Opro Aurora"));
        QCOMPARE(backend.activeThemeMode(), QStringLiteral("dark"));

        const QVariantMap auroraFam = backend.themeFamilies().first().toMap();
        QCOMPARE(auroraFam.value("familyId").toString(), QStringLiteral("opro-aurora"));
        QVERIFY(auroraFam.value("dark").toMap().value("exists").toBool());
        QVERIFY(auroraFam.value("light").toMap().value("exists").toBool());

        // Switching Aurora to light uses existing opro-aurora-light directly.
        backend.setThemeVariant("opro-aurora", "light");
        QCOMPARE(backend.activeTheme(), QStringLiteral("opro-aurora-light"));
        QVERIFY(calls.contains(QStringLiteral("opro-theme set opro-aurora-light")));

        // Catppuccin pairs with catppuccin-latte automatically.
        backend.setThemeVariant("catppuccin", "light");
        QCOMPARE(backend.activeTheme(), QStringLiteral("catppuccin-latte"));
        QVERIFY(calls.contains(QStringLiteral("opro-theme set catppuccin-latte")));

        // Switching single-mode Tokyo Night to light synthesizes tokyo-night-light with valid TOML & wallpapers.
        calls.clear();
        backend.setThemeVariant("tokyo-night", "light");
        QCOMPARE(backend.activeTheme(), QStringLiteral("tokyo-night-light"));
        QVERIFY(calls.contains(QStringLiteral("opro-theme set tokyo-night-light")));
        QFile synthColors(dir.path() + "/config/themes/tokyo-night-light/colors.toml");
        QVERIFY(synthColors.open(QIODevice::ReadOnly));
        const QString synthText = QString::fromUtf8(synthColors.readAll());
        QVERIFY(synthText.contains(QStringLiteral("mode = \"light\"")));
        QVERIFY(synthText.contains(QStringLiteral("bright_magenta =")));
        QVERIFY(QFileInfo::exists(dir.path() + "/config/themes/tokyo-night-light/light.mode"));
        QVERIFY(QFileInfo::exists(dir.path() + "/config/themes/tokyo-night-light/backgrounds/1-tokyo.png"));
    }

    void followCurrentAutoThemeNightLightAndProfileRoundTripWork() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("config/branding"));
        QVERIFY(QDir(dir.path()).mkpath("fastfetch"));
        QVERIFY(QDir(dir.path()).mkpath("config/themes/opro-custom"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        QVERIFY(QDir(dir.path()).mkpath("state"));
        QVERIFY(QDir(dir.path()).mkpath("exports"));

        QVERIFY(write(dir.path() + "/config/opro-preset", "hybrid\n"));
        QVERIFY(write(dir.path() + "/config/shell.json", "{\"version\":1}"));
        QVERIFY(write(dir.path() + "/hypr/hyprsunset.conf", "profile { time = 07:00 identity = true }\n"));
        QVERIFY(write(dir.path() + "/config/branding/about.txt", "OPRO_LOGO\n"));
        QVERIFY(write(dir.path() + "/config/branding/screensaver.txt", "OPRO_SAVER\n"));
        QVERIFY(write(dir.path() + "/fastfetch/config.jsonc", "{\"os\":\"Opro\"}\n"));
        QVERIFY(write(dir.path() + "/hypr/opro-monitors.lua", "hl.monitor({ output = \"eDP-1\", mode = \"1920x1080@60\", position = \"0x0\", scale = 1.5, transform = 0 })\n"));
        QVERIFY(write(dir.path() + "/config/opro-display-profiles.json", "{\"Desk\":[]}\n"));
        QVERIFY(write(dir.path() + "/config/themes/opro-custom/colors.toml", "mode = \"dark\"\n"));

        Backend::Paths paths{
            dir.path() + "/config",
            dir.path() + "/hypr",
            dir.path() + "/state",
            dir.path() + "/config/themes",
            dir.path() + "/stock-themes",
            "opro-preset",
            {dir.path() + "/apps"},
            dir.path() + "/locales.json",
            dir.path() + "/exports",
        };
        QStringList calls;
        Backend backend(paths, [&](const QString &prog, const QStringList &args, const QString &, std::function<void(bool, const QString &)> done) {
            calls << prog + " " + args.join(' ');
            done(true, {});
        });

        // Follow-current Auto Day/Night hours
        backend.setAutoThemeHours(true, 6, 20);
        QCOMPARE(backend.autoThemeEnabled(), true);
        QCOMPARE(backend.autoDayHour(), 6);
        QCOMPARE(backend.autoNightHour(), 20);
        QVERIFY(calls.contains(QStringLiteral("opro auto-theme enable --day-hour 6 --night-hour 20")));
        const QJsonObject autoObj = readCatalog(dir.path() + "/config/opro-auto-theme.json");
        QCOMPARE(autoObj.value("mode").toString(), QStringLiteral("follow-current"));

        // Scheduled Night Light
        backend.setNightLightSchedule(true, 21, 7, 3600);
        QCOMPARE(backend.nightLightScheduled(), true);
        QCOMPARE(backend.nightLightStartHour(), 21);
        QCOMPARE(backend.nightLightEndHour(), 7);
        QCOMPARE(backend.nightLightTemperature(), 3600);
        QVERIFY(calls.contains(QStringLiteral("opro nightlight enable --start 21 --end 7 --temp 3600")));
        QVERIFY(QFileInfo::exists(dir.path() + "/hypr/hyprsunset.conf.pre-opro"));
        QFile nlLua(dir.path() + "/hypr/opro-nightlight.lua");
        QVERIFY(nlLua.open(QIODevice::ReadOnly));
        QVERIFY(QString::fromUtf8(nlLua.readAll()).contains(QStringLiteral("hl.exec_cmd(\"hyprsunset\")")));

        // Full profile export -> mutate -> import restores nightlight, branding, fastfetch & display profiles.
        backend.exportProfile(dir.path() + "/exports");
        QTRY_VERIFY(!backend.lastExportPath().isEmpty());
        const QString exported = backend.lastExportPath();

        backend.setNightLightSchedule(false, 20, 8, 4200);
        QCOMPARE(backend.nightLightScheduled(), false);
        QVERIFY(write(dir.path() + "/config/branding/about.txt", "CHANGED\n"));
        QFile::remove(dir.path() + "/hypr/opro-monitors.lua");

        backend.importProfile(exported);
        QTRY_COMPARE(backend.nightLightScheduled(), true);
        QCOMPARE(backend.nightLightStartHour(), 21);
        QFile restoredMon(dir.path() + "/hypr/opro-monitors.lua");
        QVERIFY(restoredMon.open(QIODevice::ReadOnly));
        QVERIFY(QString::fromUtf8(restoredMon.readAll()).contains(QStringLiteral("scale = 1.5")));
        QCOMPARE(backend.nightLightTemperature(), 3600);
        QFile restoredAbout(dir.path() + "/config/branding/about.txt");
        QVERIFY(restoredAbout.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(restoredAbout.readAll()), QStringLiteral("OPRO_LOGO\n"));
        QFile restoredFf(dir.path() + "/fastfetch/config.jsonc");
        QVERIFY(restoredFf.open(QIODevice::ReadOnly));
        QVERIFY(QString::fromUtf8(restoredFf.readAll()).contains(QStringLiteral("Opro")));
    }

    void standaloneThemeDirectoryLoadsColors() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString themeDir = dir.path() + "/opro/current/theme";
        QVERIFY(QDir().mkpath(themeDir));
        QVERIFY(write(themeDir + "/colors.toml",
                      "mode = \"light\"\naccent = \"#0d9468\"\nbackground = \"#f4faf7\"\nforeground = \"#10201a\"\n"));
        const QByteArray oldOproState = qgetenv("OPRO_STATE_DIR");
        const QByteArray oldXdgState = qgetenv("XDG_STATE_HOME");
        qunsetenv("OPRO_STATE_DIR");
        qputenv("XDG_STATE_HOME", dir.path().toUtf8());
        Theme standaloneTheme;
        if (oldOproState.isEmpty()) qunsetenv("OPRO_STATE_DIR"); else qputenv("OPRO_STATE_DIR", oldOproState);
        if (oldXdgState.isEmpty()) qunsetenv("XDG_STATE_HOME"); else qputenv("XDG_STATE_HOME", oldXdgState);
        QCOMPARE(standaloneTheme.accent(), QColor("#0d9468"));
        QCOMPARE(standaloneTheme.light(), true);
    }

    void parseUpdateCheckJsonHandlesAllStates() {
        const QVariantMap avail = Backend::parseUpdateCheckJson(QStringLiteral(
            "{\"currentVersion\":\"2.1.3\",\"latestVersion\":\"2.1.5\",\"latestTag\":\"v2.1.5\","
            "\"updateAvailable\":true,\"releaseUrl\":\"https://github.com/smahidev/opro/releases/tag/v2.1.5\","
            "\"releaseNotes\":\"Self-updater and polish\"}"));
        QVERIFY(avail.value("ok").toBool());
        QVERIFY(avail.value("updateAvailable").toBool());
        QCOMPARE(avail.value("latestVersion").toString(), QString("2.1.5"));
        QCOMPARE(avail.value("releaseNotes").toString(), QString("Self-updater and polish"));

        const QVariantMap upToDate = Backend::parseUpdateCheckJson(QStringLiteral(
            "{\"currentVersion\":\"2.1.5\",\"latestVersion\":\"2.1.5\",\"latestTag\":\"v2.1.5\",\"updateAvailable\":false}"));
        QVERIFY(upToDate.value("ok").toBool());
        QVERIFY(!upToDate.value("updateAvailable").toBool());

        const QVariantMap bad = Backend::parseUpdateCheckJson("not json");
        QVERIFY(!bad.value("ok").toBool());
        const QVariantMap missingVer = Backend::parseUpdateCheckJson("{}");
        QVERIFY(!missingVer.value("ok").toBool());
    }

    void parseUnifiedUpdatesJsonHandlesCrossDistroStates() {
        const QVariantMap both = Backend::parseUnifiedUpdatesJson(QStringLiteral(
            "{\"distro\":\"fedora\",\"distroPretty\":\"Fedora Linux 41\",\"packageManager\":\"dnf\","
            "\"opro\":{\"currentVersion\":\"2.1.5\",\"latestVersion\":\"2.2.0\",\"updateAvailable\":true,"
            "\"releaseUrl\":\"https://github.com/smahidev/opro/releases/tag/v2.2.0\",\"releaseNotes\":\"Unified updates\"},"
            "\"system\":{\"available\":true,\"count\":5,\"oproUpdate\":false,\"repoCount\":3,\"flatpakCount\":2}}"));
        QVERIFY(both.value("ok").toBool());
        QVERIFY(both.value("updateAvailable").toBool());
        QCOMPARE(both.value("latestVersion").toString(), QString("2.2.0"));
        QCOMPARE(both.value("systemCount").toInt(), 5);
        QCOMPARE(both.value("packageManager").toString(), QString("dnf"));
        QVERIFY(both.value("systemSummary").toString().contains("3 repo"));
        QVERIFY(both.value("systemSummary").toString().contains("2 Flatpak"));

        const QVariantMap okEmpty = Backend::parseUnifiedUpdatesJson(QStringLiteral(
            "{\"distro\":\"debian\",\"distroPretty\":\"Ubuntu 24.04\",\"packageManager\":\"apt\","
            "\"opro\":{\"currentVersion\":\"2.1.5\",\"latestVersion\":\"2.1.5\",\"updateAvailable\":false},"
            "\"system\":{\"available\":false,\"count\":0,\"oproUpdate\":false}}"));
        QVERIFY(okEmpty.value("ok").toBool());
        QVERIFY(!okEmpty.value("updateAvailable").toBool());
        QCOMPARE(okEmpty.value("systemCount").toInt(), 0);

        const QVariantMap bad = Backend::parseUnifiedUpdatesJson("not json");
        QVERIFY(!bad.value("ok").toBool());
        const QVariantMap missing = Backend::parseUnifiedUpdatesJson("{}");
        QVERIFY(!missing.value("ok").toBool());

        const QVariantMap prog = Backend::parseUpdateProgressJson(QStringLiteral(
            "{\"running\":true,\"phase\":\"opro\",\"percent\":72,\"label\":\"Updating Opro Suite...\",\"startedAt\":100}"));
        QVERIFY(prog.value("ok").toBool());
        QVERIFY(prog.value("running").toBool());
        QCOMPARE(prog.value("phase").toString(), QString("opro"));
        QCOMPARE(prog.value("percent").toInt(), 72);
        QVERIFY(!Backend::parseUpdateProgressJson("bad").value("ok").toBool());
    }

    void gesturesAndCustomShortcutsRoundTrip() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QDir(dir.path()).mkpath("config");
        QDir(dir.path()).mkpath("hypr");
        QDir(dir.path()).mkpath("state");
        QDir(dir.path()).mkpath("themes");
        QDir(dir.path()).mkpath("stock");

        Backend::Paths p;
        p.configDir = dir.path() + "/config";
        p.hyprDir = dir.path() + "/hypr";
        p.stateDir = dir.path() + "/state";
        p.userThemesDir = dir.path() + "/themes";
        p.stockThemesDir = dir.path() + "/stock";

        QStringList calls;
        auto runner = [&](const QString &prog, const QStringList &args, const QString &,
                          std::function<void(bool, const QString &)> done) {
            calls << (prog + " " + args.join(' '));
            done(true, "ok");
        };

        {
            Backend b(p, runner);
            QCOMPARE(b.gesture3Up(), QString("overview"));
            QCOMPARE(b.gesture3Down(), QString("launcher"));
            QCOMPARE(b.gesture4Up(), QString("drawer"));

            b.setGestureAction("3down", "capture");
            QCOMPARE(b.gesture3Down(), QString("capture"));
            b.setGestureAction("3down", "invalid_action");
            QCOMPARE(b.gesture3Down(), QString("capture"));

            b.addCustomShortcut("SUPER + SHIFT + X", "Calc", "omacalc");
            QCOMPARE(b.customShortcuts().size(), 1);
            const QString id = b.customShortcuts().first().toMap().value("id").toString();

            const QString luaPath = p.hyprDir + "/opro-gestures.lua";
            QVERIFY(QFileInfo::exists(luaPath));
            QFile f(luaPath);
            QVERIFY(f.open(QIODevice::ReadOnly));
            const QString lua = QString::fromUtf8(f.readAll());
            QVERIFY(lua.contains("opro.capture"));
            QVERIFY(lua.contains("SUPER + SHIFT + X"));
            QVERIFY(lua.contains("omacalc"));

            // Reload preserves state
            Backend b2(p, runner);
            QCOMPARE(b2.gesture3Down(), QString("capture"));
            QCOMPARE(b2.customShortcuts().size(), 1);

            b2.removeCustomShortcut(id);
            QCOMPARE(b2.customShortcuts().size(), 0);
        }
    }
};

QTEST_MAIN(OproSettingsTests)
#include "opro_settings_tests.moc"
