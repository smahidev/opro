#include <QAccessible>
#include <QAccessibleInterface>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "appiconprovider.h"
#include "portalfilepicker.h"
#include "storebackend.h"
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

bool writeFile(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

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

QQuickItem *findItem(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = findItem(child, name))
            return found;
    }
    return nullptr;
}

struct RecordedOp {
    QString program;
    QStringList args;
};

StoreBackend::Dependencies makeStubDeps(const QSet<QString> &executables,
                                        std::function<StoreBackend::CommandResult(const QString &, const QStringList &)> onCmd,
                                        std::function<StoreBackend::HttpResponse(const QString &)> onHttp,
                                        QList<RecordedOp> *streamCalls = nullptr) {
    StoreBackend::Dependencies deps;
    deps.autoLoadOnStart = false;
    deps.keepAliveDuringOps = false;
    deps.findExecutable = [executables](const QString &bin) {
        return executables.contains(bin) ? "/mock/bin/" + bin : QString();
    };
    deps.runAsync = [onCmd](const QString &prog, const QStringList &args,
                            std::function<void(const StoreBackend::CommandResult &)> done) {
        done(onCmd(prog, args));
    };
    deps.runStreaming = [streamCalls](const QString &prog, const QStringList &args,
                                      std::function<void(const QString &)> onLine,
                                      std::function<void(int, const QString &)> onDone) {
        if (streamCalls)
            streamCalls->append({prog, args});
        onLine("Running " + prog + " " + args.join(' '));
        onDone(0, {});
    };
    deps.cancelStreaming = [] {};
    deps.httpGet = [onHttp](const QString &url, std::function<void(const StoreBackend::HttpResponse &)> done) {
        done(onHttp(url));
    };
    deps.notifyPolkit = [](const QStringList &, const QString &) {};
    return deps;
}

} // namespace

class OproStoreTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void packageNameValidation() {
        QVERIFY(StoreBackend::isValidPackageName("firefox"));
        QVERIFY(StoreBackend::isValidPackageName("visual-studio-code-bin"));
        QVERIFY(StoreBackend::isValidPackageName("org.mozilla.firefox"));
        QVERIFY(StoreBackend::isValidPackageName("python3_12+extra@1.0"));

        QVERIFY(!StoreBackend::isValidPackageName(""));
        QVERIFY(!StoreBackend::isValidPackageName("-rf"));
        QVERIFY(!StoreBackend::isValidPackageName("foo bar"));
        QVERIFY(!StoreBackend::isValidPackageName("foo;rm"));
        QVERIFY(!StoreBackend::isValidPackageName("foo../bar"));
        QVERIFY(!StoreBackend::isValidPackageName("$(whoami)"));
    }

    void parsesPacmanSearchInstalledAndUpdates() {
        const QString searchOut =
            "extra/firefox 134.0-1 [installed]\n"
            "    Fast, Private & Safe Web Browser\n"
            "extra/chromium 132.0-1 (95.4 MiB 310.0 MiB)\n"
            "    Browser built for speed\n";
        const QVariantList sr = StoreBackend::parsePacmanSearch(searchOut);
        QCOMPARE(sr.size(), 2);
        QCOMPARE(sr[0].toMap().value("name").toString(), QString("firefox"));
        QCOMPARE(sr[0].toMap().value("repo").toString(), QString("extra"));
        QCOMPARE(sr[0].toMap().value("installed").toBool(), true);
        QCOMPARE(sr[1].toMap().value("installed").toBool(), false);
        QCOMPARE(sr[1].toMap().value("source").toString(), QString("arch"));

        const QString qiOut =
            "Name            : firefox\n"
            "Version         : 134.0-1\n"
            "Description     : Fast Web Browser\n"
            "URL             : https://mozilla.org\n"
            "Licenses        : MPL-2.0\n"
            "Depends On      : gtk3  nss\n"
            "Installed Size  : 260.4 MiB\n"
            "\n"
            "Name            : brave-bin\n"
            "Version         : 1.74-1\n"
            "Description     : Privacy browser\n"
            "Licenses        : MPL-2.0\n"
            "Installed Size  : 410.0 MiB\n";
        const QVariantList inst = StoreBackend::parsePacmanInstalled(qiOut, {"brave-bin"});
        QCOMPARE(inst.size(), 2);
        QCOMPARE(inst[0].toMap().value("name").toString(), QString("brave-bin"));
        QCOMPARE(inst[0].toMap().value("source").toString(), QString("aur"));
        QCOMPARE(inst[1].toMap().value("name").toString(), QString("firefox"));
        QCOMPARE(inst[1].toMap().value("source").toString(), QString("arch"));

        const QString updOut = ":: Starting check\nfirefox 134.0-1 -> 134.0.1-1\nlinux 6.12.1-1 -> 6.12.2-1\n";
        const QVariantList upds = StoreBackend::parsePacmanUpdates(updOut, "arch");
        QCOMPARE(upds.size(), 2);
        QCOMPARE(upds[0].toMap().value("currentVersion").toString(), QString("134.0-1"));
        QCOMPARE(upds[0].toMap().value("version").toString(), QString("134.0.1-1"));

        const QVariantMap info = StoreBackend::parsePacmanInfo("Repository : extra\nName : vlc\nVersion : 3.0.21-1\n", "arch");
        QCOMPARE(info.value("repo").toString(), QString("extra"));
        QCOMPARE(info.value("name").toString(), QString("vlc"));
    }

    void parsesAurRpcSearchAndInfo() {
        const QByteArray searchJson =
            "{\"version\":5,\"type\":\"search\",\"results\":["
            "{\"Name\":\"app-low\",\"PackageBase\":\"app-low\",\"Version\":\"1.0\","
            "\"Description\":\"Low votes\",\"NumVotes\":5,\"Popularity\":0.2},"
            "{\"Name\":\"visual-studio-code-bin\",\"PackageBase\":\"visual-studio-code-bin\","
            "\"Version\":\"1.96-1\",\"Description\":\"VS Code\",\"NumVotes\":4200,"
            "\"Popularity\":45.1,\"Maintainer\":\"dcelasun\"}"
            "]}";
        const QVariantList aur = StoreBackend::parseAurRpcSearch(searchJson);
        QCOMPARE(aur.size(), 2);
        QCOMPARE(aur[0].toMap().value("name").toString(), QString("visual-studio-code-bin"));
        QCOMPARE(aur[0].toMap().value("votes").toInt(), 4200);
        QCOMPARE(aur[0].toMap().value("source").toString(), QString("aur"));

        const QByteArray infoJson =
            "{\"version\":5,\"type\":\"info\",\"results\":[{"
            "\"Name\":\"visual-studio-code-bin\",\"PackageBase\":\"visual-studio-code-bin\","
            "\"Version\":\"1.96-1\",\"Description\":\"Editor\","
            "\"URL\":\"https://code.visualstudio.com/\",\"Maintainer\":\"dcelasun\","
            "\"NumVotes\":4200,\"License\":[\"custom\"],\"Depends\":[\"libxkbfile\",\"gnupg\"]"
            "}]}";
        const QVariantMap info = StoreBackend::parseAurRpcInfo(infoJson);
        QCOMPARE(info.value("license").toString(), QString("custom"));
        QVERIFY(info.value("depends").toString().contains("gnupg"));
    }

    void parsesFlatpakAndSnapOutputs() {
        const QString fpSearch = "Name\tDescription\tApplication ID\tVersion\tRemotes\nFirefox\tWeb browser\torg.mozilla.firefox\t134.0\tflathub\n";
        const QVariantList fps = StoreBackend::parseFlatpakSearch(fpSearch);
        QCOMPARE(fps.size(), 1);
        QCOMPARE(fps[0].toMap().value("name").toString(), QString("org.mozilla.firefox"));
        QCOMPARE(fps[0].toMap().value("source").toString(), QString("flatpak"));

        const QVariantList fpi = StoreBackend::parseFlatpakInstalled("Obsidian\tmd.obsidian.Obsidian\t1.7.7\tflathub\t420 MB\n");
        QCOMPARE(fpi.size(), 1);
        QCOMPARE(fpi[0].toMap().value("installed").toBool(), true);
        QCOMPARE(fpi[0].toMap().value("size").toString(), QString("420 MB"));

        const QVariantList fpu = StoreBackend::parseFlatpakUpdates("Obsidian\tmd.obsidian.Obsidian\t1.8.0\tflathub\n");
        QCOMPARE(fpu.size(), 1);
        QCOMPARE(fpu[0].toMap().value("version").toString(), QString("1.8.0"));

        const QString snapSearchOut =
            "Name     Version  Publisher  Notes  Summary\n"
            "spotify  1.2.50   spotify*   -      Music for everyone\n";
        const QVariantList ss = StoreBackend::parseSnapSearch(snapSearchOut);
        QCOMPARE(ss.size(), 1);
        QCOMPARE(ss[0].toMap().value("name").toString(), QString("spotify"));
        QCOMPARE(ss[0].toMap().value("summary").toString(), QString("Music for everyone"));

        const QString snapListOut =
            "Name     Version  Rev  Tracking       Publisher  Notes\n"
            "spotify  1.2.50   78   latest/stable  spotify*   -\n";
        const QVariantList si = StoreBackend::parseSnapInstalled(snapListOut);
        QCOMPARE(si.size(), 1);
        QCOMPARE(si[0].toMap().value("source").toString(), QString("snap"));

        const QVariantList suNone = StoreBackend::parseSnapUpdates("All snaps up to date.\n");
        QCOMPARE(suNone.size(), 0);
        const QVariantList suOne = StoreBackend::parseSnapUpdates("Name  Version  Rev  Size  Publisher  Notes\nvlc  3.0.21  3777  320MB  videolan*  -\n");
        QCOMPARE(suOne.size(), 1);
        QCOMPARE(suOne[0].toMap().value("name").toString(), QString("vlc"));
    }

    void detectsSourcesAndRunsOneClickEnablement() {
        QList<RecordedOp> ops;
        auto deps = makeStubDeps(
            {"pacman", "yay", "pkexec"},
            [](const QString &, const QStringList &) { return StoreBackend::CommandResult{0, {}, {}, {}}; },
            [](const QString &) { return StoreBackend::HttpResponse{200, {}, {}}; },
            &ops);
        StoreBackend backend(deps);

        QVERIFY(backend.archAvailable());
        QVERIFY(backend.aurAvailable());
        QVERIFY(!backend.flatpakAvailable());
        QVERIFY(!backend.snapAvailable());
        QCOMPARE(backend.enabledSourceCount(), 2);

        backend.enableFlatpak();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].program, QString("/mock/bin/pkexec"));
        QVERIFY(ops[0].args.join(' ').contains("pacman -S --noconfirm --needed flatpak"));
        QVERIFY(ops[0].args.join(' ').contains("flathub"));

        ops.clear();
        backend.enableSnap();
        QCOMPARE(ops.size(), 2);
        QCOMPARE(ops[0].program, QString("/mock/bin/yay"));
        QVERIFY(ops[0].args.contains("snapd"));
        QCOMPARE(ops[1].program, QString("/mock/bin/pkexec"));
        QVERIFY(ops[1].args.join(' ').contains("snapd.socket"));
    }

    void unifiedSearchMergesAllEnabledSources() {
        auto deps = makeStubDeps(
            {"pacman", "yay", "flatpak", "snap", "systemctl", "pkexec"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult res;
                res.exitCode = 0;
                if (prog.endsWith("/pacman") && args.contains("-Ss")) {
                    res.stdoutText = "extra/firefox 134.0-1 [installed]\n    Fast Web Browser\n";
                } else if (prog.endsWith("/pacman") && args.contains("-Qm")) {
                    res.stdoutText = "zen-browser-bin 1.0-1\n";
                } else if (prog.endsWith("/pacman") && args.contains("-Qi")) {
                    res.stdoutText = "Name : firefox\nVersion : 134.0-1\nDescription : Fast Web Browser\n";
                } else if (prog.endsWith("/flatpak") && args.contains("remotes")) {
                    res.stdoutText = "flathub\n";
                } else if (prog.endsWith("/flatpak") && args.contains("search")) {
                    res.stdoutText = "Firefox\tWeb browser\torg.mozilla.firefox\t134.0\tflathub\n";
                } else if (prog.endsWith("/snap") && args.contains("find")) {
                    res.stdoutText = "firefox 134.0 mozilla* - Mozilla Firefox snap\n";
                }
                return res;
            },
            [](const QString &url) {
                StoreBackend::HttpResponse r;
                r.statusCode = 200;
                if (url.contains("/rpc/v5/search/")) {
                    r.body = "{\"results\":[{\"Name\":\"firefox-bin\",\"PackageBase\":\"firefox-bin\","
                             "\"Version\":\"134.0-1\",\"Description\":\"AUR bin\",\"NumVotes\":15}]}";
                } else if (url.contains("PKGBUILD")) {
                    r.body = "pkgname=firefox-bin\npkgver=134.0\n";
                }
                return r;
            });

        StoreBackend backend(deps);
        backend.refreshAll();
        QCOMPARE(backend.enabledSourceCount(), 4);

        backend.search("firefox", "all");
        const QVariantList results = backend.searchResults();
        QCOMPARE(results.size(), 4);
        QStringList sources;
        for (const QVariant &v : results)
            sources << v.toMap().value("source").toString();
        QVERIFY(sources.contains("arch"));
        QVERIFY(sources.contains("aur"));
        QVERIFY(sources.contains("flatpak"));
        QVERIFY(sources.contains("snap"));

        backend.fetchPkgbuild("firefox-bin");
        QVERIFY(backend.pkgbuildContent().contains("pkgname=firefox-bin"));
        QCOMPARE(backend.pkgbuildError(), QString());
    }

    void installRemoveUpdateAndOrphanCleanupDispatch() {
        QList<RecordedOp> ops;
        auto deps = makeStubDeps(
            {"pacman", "yay", "flatpak", "snap", "pkexec", "paccache", "checkupdates"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/pacman") && args.contains("-Qdtq"))
                    r.stdoutText = "unused-lib\nold-dep\n";
                else if (prog.endsWith("/checkupdates"))
                    r.stdoutText = "firefox 134.0-1 -> 134.1-1\n";
                return r;
            },
            [](const QString &) { return StoreBackend::HttpResponse{404, {}, "Not found"}; },
            &ops);

        QTemporaryDir stateTmp;
        QVERIFY(stateTmp.isValid());
        deps.stateDir = stateTmp.path();

        StoreBackend backend(deps);
        backend.refreshInstalled();
        backend.checkUpdates();
        QCOMPARE(backend.orphanCount(), 2);
        QCOMPARE(backend.updatesCount(), 1);
        const QJsonObject cached = readCatalog(stateTmp.filePath("opro-store-status.json"));
        QCOMPARE(cached.value("updatesCount").toInt(), 1);
        QVERIFY(cached.value("checkedAt").toDouble() > 0);

        backend.installPackage("arch", "neovim");
        QCOMPARE(ops.last().program, QString("/mock/bin/pkexec"));
        QVERIFY(ops.last().args.contains("-S"));
        QVERIFY(ops.last().args.contains("neovim"));

        backend.installPackage("aur", "spotify");
        QCOMPARE(ops.last().program, QString("/mock/bin/yay"));
        QVERIFY(ops.last().args.contains("--sudo"));
        QVERIFY(ops.last().args.contains("pkexec"));

        backend.installPackage("flatpak", "com.spotify.Client");
        QCOMPARE(ops.last().program, QString("/mock/bin/flatpak"));
        QVERIFY(ops.last().args.contains("install"));

        backend.removePackage("snap", "vlc");
        QCOMPARE(ops.last().program, QString("/mock/bin/pkexec"));
        QVERIFY(ops.last().args.contains("remove"));

        ops.clear();
        backend.updateAll();
        QCOMPARE(ops.size(), 3);
        QCOMPARE(ops[0].program, QString("/mock/bin/yay"));
        QCOMPARE(ops[1].program, QString("/mock/bin/flatpak"));
        QCOMPARE(ops[2].program, QString("/mock/bin/pkexec"));

        ops.clear();
        backend.cleanOrphans();
        QCOMPARE(ops.size(), 1);
        QVERIFY(ops[0].args.contains("unused-lib"));
        QVERIFY(ops[0].args.contains("old-dep"));

        ops.clear();
        backend.installPackage("arch", "bad;pkg");
        QCOMPARE(ops.size(), 0);
        QCOMPARE(backend.statusCode(), QString("invalidPkg"));
    }

    void themeAndTranslatorSmoke() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(writeFile(dir.path() + "/theme/colors.toml", "mode = \"light\"\naccent = \"#1d63eb\"\nbackground = \"#f5f7fb\"\nforeground = \"#1a1f2c\"\n"));
        Theme theme(dir.path());
        QCOMPARE(theme.light(), true);
        QCOMPARE(theme.accent(), QColor("#1d63eb"));

        QVERIFY(writeFile(dir.path() + "/language", "ar\n"));
        Translator translator(dir.path() + "/language");
        QCOMPARE(translator.language(), QString("ar"));
        QVERIFY(!translator.translate("Main", "Discover").isEmpty());
    }

    void englishCatalogListsEveryString() {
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
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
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

    void windowLoadsNavigatesAndOpensDialogsWithoutWarnings() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(writeFile(dir.path() + "/theme/colors.toml", "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(writeFile(dir.path() + "/language", "en\n"));

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());

        auto deps = makeStubDeps(
            {"pacman", "yay", "pkexec"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/pacman") && args.contains("-Qi"))
                    r.stdoutText = "Name : firefox\nVersion : 134.0-1\nDescription : Fast Web Browser\n";
                else if (prog.endsWith("/pacman") && args.contains("-Qu"))
                    r.stdoutText = "firefox 134.0-1 -> 134.1-1\n";
                return r;
            },
            [](const QString &url) {
                StoreBackend::HttpResponse r;
                r.statusCode = 200;
                if (url.contains("PKGBUILD"))
                    r.body = "pkgname=visual-studio-code-bin\npkgver=1.96\n";
                else
                    r.body = "{\"results\":[{\"Name\":\"visual-studio-code-bin\","
                             "\"PackageBase\":\"visual-studio-code-bin\",\"Version\":\"1.96\","
                             "\"Description\":\"Editor\"}]}";
                return r;
            });
        StoreBackend backend(deps);
        backend.refreshAll();

        TestFilePicker filePicker;
        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        engine.addImageProvider(QStringLiteral("appicon"), new AppIconProvider(backend.iconResolver()));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &e : errors)
                warnings << e.toString();
        });
        connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("filePicker", &filePicker);
        engine.rootContext()->setContextProperty("initialSection", 0);
        engine.rootContext()->setContextProperty("initialQuery", "");
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *pages = findItem(window->contentItem(), "pages");
        QVERIFY(pages);
        for (int i = 0; i < 5; ++i) {
            QTest::keyClick(window, Qt::Key_1 + i);
            QTRY_COMPARE(pages->property("currentIndex").toInt(), i);
        }
        QTest::keyClick(window, Qt::Key_1);
        QTRY_COMPARE(pages->property("currentIndex").toInt(), 0);

        auto *help = window->findChild<QObject *>("helpDialog");
        QVERIFY(help);
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        // Toggle live log drawer with L.
        auto *drawer = findItem(window->contentItem(), "logDrawer");
        QVERIFY(drawer);
        QVERIFY(!backend.logDrawerOpen());
        QTest::keyClick(window, Qt::Key_L);
        QTRY_VERIFY(backend.logDrawerOpen());
        QVERIFY(drawer->property("visible").toBool());
        QTest::keyClick(window, Qt::Key_L);
        QTRY_VERIFY(!backend.logDrawerOpen());

        // Single-key shortcuts remain inactive while typing in searchField.
        auto *searchField = findItem(window->contentItem(), "searchField");
        QVERIFY(searchField);
        QTest::keyClick(window, '/');
        QTRY_VERIFY(searchField->property("activeFocus").toBool());
        QTest::keyClick(window, Qt::Key_R);
        QTest::keyClick(window, Qt::Key_3);
        QTest::keyClick(window, Qt::Key_Q);
        QCOMPARE(pages->property("currentIndex").toInt(), 0);
        QCOMPARE(searchField->property("text").toString(), QString("r3q"));
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!searchField->property("activeFocus").toBool());
        auto *nav0 = findItem(window->contentItem(), "nav_0");
        QVERIFY(nav0);
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(nav0))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(searchField))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());

        // Open an AUR package detail dialog and inspect its PKGBUILD.
        backend.loadPackageDetails({{"source", "aur"}, {"name", "visual-studio-code-bin"}, {"packageBase", "visual-studio-code-bin"}, {"title", "VS Code"}});
        auto *detailDlg = window->findChild<QObject *>("detailDialog");
        QVERIFY(detailDlg);
        QMetaObject::invokeMethod(detailDlg, "open");
        QTRY_VERIFY(detailDlg->property("opened").toBool());

        auto *pkgbuildDlg = window->findChild<QObject *>("pkgbuildDialog");
        QVERIFY(pkgbuildDlg);
        backend.fetchPkgbuild("visual-studio-code-bin");
        QMetaObject::invokeMethod(pkgbuildDlg, "open");
        QTRY_VERIFY(pkgbuildDlg->property("opened").toBool());
        QVERIFY(backend.pkgbuildContent().contains("pkgname=visual-studio-code-bin"));
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!pkgbuildDlg->property("visible").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!detailDlg->property("visible").toBool());

        // Live RTL language switch emits zero QML warnings.
        QVERIFY(writeFile(dir.path() + "/language", "ar\n"));
        QTRY_COMPARE(translator.language(), QString("ar"));
        QVERIFY(window->property("rightToLeft").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void parsesMiseSearchInstalledUpdatesAndInfo() {
        const QString searchOut =
            "Tool  Description\n"
            "node  Node.js runtime environment. https://mise.jdx.dev/lang/node.html\n"
            "uv    An extremely fast Python package manager. https://github.com/astral-sh/uv\n";
        const QVariantList sr = StoreBackend::parseMiseSearch(searchOut);
        QCOMPARE(sr.size(), 2);
        QCOMPARE(sr[0].toMap().value("source").toString(), QString("mise"));
        QCOMPARE(sr[0].toMap().value("name").toString(), QString("node"));
        QCOMPARE(sr[0].toMap().value("url").toString(), QString("https://mise.jdx.dev/lang/node.html"));
        QCOMPARE(sr[0].toMap().value("summary").toString(), QString("Node.js runtime environment"));

        const QByteArray lsJson =
            "{\"node\":[{\"version\":\"26.15.1\",\"install_path\":\"/tmp/mise/node/26.15.1\",\"installed\":true,\"active\":true,\"source\":{\"type\":\"mise.toml\",\"path\":\"/tmp/config.toml\"}}],"
            "\"python\":[{\"version\":\"3.13.1\",\"install_path\":\"/tmp/mise/python/3.13.1\",\"installed\":true,\"active\":false}]}";
        const QVariantList inst = StoreBackend::parseMiseInstalled(lsJson);
        QCOMPARE(inst.size(), 2);
        QCOMPARE(inst[0].toMap().value("name").toString(), QString("node"));
        QCOMPARE(inst[0].toMap().value("hasConfigSource").toBool(), true);
        QCOMPARE(inst[1].toMap().value("name").toString(), QString("python"));
        QCOMPARE(inst[1].toMap().value("hasConfigSource").toBool(), false);

        const QByteArray updJson =
            "{\"node\":{\"name\":\"node\",\"current\":\"24.0.0\",\"latest\":\"26.15.1\",\"requested\":\"latest\"},"
            "\"same\":{\"name\":\"same\",\"current\":\"1.0\",\"latest\":\"1.0\",\"requested\":\"1.0\"}}";
        const QVariantList upds = StoreBackend::parseMiseUpdates(updJson);
        QCOMPARE(upds.size(), 1);
        QCOMPARE(upds[0].toMap().value("source").toString(), QString("mise"));
        QCOMPARE(upds[0].toMap().value("currentVersion").toString(), QString("24.0.0"));
        QCOMPARE(upds[0].toMap().value("version").toString(), QString("26.15.1"));

        const QByteArray toolJson =
            "{\"backend\":\"core:node\","
            "\"description\":\"Node.js JavaScript runtime\","
            "\"url\":\"https://nodejs.org\","
            "\"installed_versions\":[\"26.15.1\"],"
            "\"active_versions\":[\"26.15.1\"],"
            "\"config_source\":{\"type\":\"mise.toml\",\"path\":\"/home/user/.config/mise/config.toml\"}}";
        const QVariantMap info = StoreBackend::parseMiseToolInfo(toolJson, "node");
        QCOMPARE(info.value("repo").toString(), QString("core:node"));
        QCOMPARE(info.value("version").toString(), QString("26.15.1"));
        QCOMPARE(info.value("summary").toString(), QString("Node.js JavaScript runtime"));
    }

    void miseProviderSearchInstallRemoveUpdateAndEnable() {
        QList<RecordedOp> ops;
        auto deps = makeStubDeps(
            {"pacman", "pkexec", "mise"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/mise") && args == QStringList{"--version"})
                    r.stdoutText = "2026.12.16 linux-x64\n";
                else if (prog.endsWith("/mise") && args.contains("ls"))
                    r.stdoutText = "{\"node\":[{\"version\":\"26.15.1\",\"install_path\":\"/tmp/node\",\"installed\":true,\"active\":true,\"source\":{\"type\":\"mise.toml\"}}],\"zig\":[{\"version\":\"0.14.0\",\"install_path\":\"/tmp/zig\",\"installed\":true,\"active\":false}]}";
                else if (prog.endsWith("/mise") && args.contains("search"))
                    r.stdoutText = "node  Node.js runtime. https://nodejs.org\n";
                else if (prog.endsWith("/mise") && args.contains("outdated"))
                    r.stdoutText = "{\"node\":{\"name\":\"node\",\"current\":\"24.0.0\",\"latest\":\"26.15.1\"}}";
                return r;
            },
            [](const QString &) { return StoreBackend::HttpResponse{404, {}, "Not found"}; },
            &ops);

        StoreBackend backend(deps);
        backend.refreshAll();
        QVERIFY(backend.miseAvailable());
        QCOMPARE(backend.miseVersion(), QString("2026.12.16"));
        QCOMPARE(backend.enabledSourceCount(), 2);
        QCOMPARE(backend.installedCount(), 2);
        QCOMPARE(backend.updatesCount(), 1);

        backend.search("node", "mise");
        QCOMPARE(backend.searchResults().size(), 1);
        QCOMPARE(backend.searchResults()[0].toMap().value("source").toString(), QString("mise"));

        backend.installPackage("mise", "python");
        QCOMPARE(ops.last().program, QString("/mock/bin/mise"));
        QCOMPARE(ops.last().args, (QStringList{"use", "--global", "-y", "python@latest"}));

        backend.removePackage("mise", "node");
        QCOMPARE(ops.last().program, QString("/mock/bin/mise"));
        QCOMPARE(ops.last().args, (QStringList{"unuse", "--global", "node"}));

        backend.removePackage("mise", "zig");
        QCOMPARE(ops.last().program, QString("/mock/bin/mise"));
        QCOMPARE(ops.last().args, (QStringList{"uninstall", "--all", "-y", "zig"}));

        backend.updatePackage("mise", "node");
        QCOMPARE(ops.last().args, (QStringList{"upgrade", "--yes", "--bump", "node"}));

        ops.clear();
        backend.updateAll();
        QCOMPARE(ops.size(), 2);
        QCOMPARE(ops[0].program, QString("/mock/bin/pkexec"));
        QCOMPARE(ops[1].program, QString("/mock/bin/mise"));
        QCOMPARE(ops[1].args, (QStringList{"upgrade", "--yes"}));

        // 1-click enableMise when mise binary is missing
        auto depsNoMise = makeStubDeps(
            {"pacman", "pkexec"},
            [](const QString &, const QStringList &) { return StoreBackend::CommandResult{0, {}, {}, {}}; },
            [](const QString &) { return StoreBackend::HttpResponse{404, {}, {}}; },
            &ops);
        ops.clear();
        StoreBackend noMiseBackend(depsNoMise);
        QVERIFY(!noMiseBackend.miseAvailable());
        noMiseBackend.enableMise();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].program, QString("/mock/bin/pkexec"));
        QVERIFY(ops[0].args.contains("mise"));
    }

    void resolvesRealDesktopThemeAndCachedAppIcons() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("apps"));
        QVERIFY(QDir(dir.path()).mkpath("icons/hicolor/scalable/apps"));
        QVERIFY(QDir(dir.path()).mkpath("cache"));

        QVERIFY(writeFile(dir.path() + "/apps/code.desktop",
                          "[Desktop Entry]\nType=Application\nName=VS Code\nExec=/usr/bin/code\nIcon=vscode\n"));
        const QByteArray sampleSvg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"64\" height=\"64\" viewBox=\"0 0 64 64\"><rect width=\"64\" height=\"64\" rx=\"12\" fill=\"#007ACC\"/></svg>";
        QVERIFY(writeFile(dir.path() + "/icons/hicolor/scalable/apps/vscode.svg", sampleSvg));

        AppIconResolver::Config cfg;
        cfg.applicationDirs = {dir.path() + "/apps"};
        cfg.iconRoots = {dir.path() + "/icons"};
        cfg.cacheDir = dir.path() + "/cache";

        auto resolver = std::make_shared<AppIconResolver>(cfg);
        const QString resolved = resolver->resolveLocalIcon("aur", "visual-studio-code-bin");
        QVERIFY(resolved.endsWith("/vscode.svg"));

        AppIconProvider provider(resolver);
        QSize outSz;
        const QImage realImg = provider.requestImage("aur/visual-studio-code-bin?v=0", &outSz, QSize(48, 48));
        QVERIFY(!realImg.isNull());
        QCOMPARE(outSz, QSize(48, 48));

        const QImage fallbackImg = provider.requestImage("arch/totally-unknown-cli?v=0", &outSz, QSize(48, 48));
        QVERIFY(!fallbackImg.isNull());
        QCOMPARE(outSz, QSize(48, 48));

        // Validates remote URL mapping and host allowlist
        QVERIFY(AppIconResolver::remoteIconUrlFor("mise", "node").contains("nodejs.svg"));
        QVERIFY(AppIconResolver::remoteIconUrlFor("flatpak", "org.acme.CustomApp").contains("dl.flathub.org"));
        QVERIFY(!AppIconResolver::remoteIconUrlFor("arch", "custom", {}, "https://evil.invalid/bad.svg").contains("evil.invalid"));

        // Rejects unsafe SVG script payloads and saves clean ones via StoreBackend async download
        QVERIFY(!resolver->saveCachedIcon("mise_node", "<svg><script>alert(1)</script></svg>", "https://cdn.jsdelivr.net/x.svg"));
        QVERIFY(!resolver->saveCachedIcon("mise_big", QByteArray(600 * 1024, 'a'), "https://cdn.jsdelivr.net/x.svg"));

        auto deps = makeStubDeps(
            {"pacman", "mise"},
            [](const QString &, const QStringList &) { return StoreBackend::CommandResult{0, {}, {}, {}}; },
            [sampleSvg](const QString &url) {
                if (url.contains("nodejs.svg"))
                    return StoreBackend::HttpResponse{200, sampleSvg, {}};
                return StoreBackend::HttpResponse{404, {}, "Not found"};
            });
        deps.iconConfig = cfg;

        StoreBackend backend(deps);
        QSignalSpy iconSpy(&backend, &StoreBackend::iconsUpdated);
        const QString imgUrl = backend.iconUrlFor("mise", "node");
        QVERIFY(imgUrl.startsWith("image://appicon/mise/node"));
        QTRY_COMPARE(iconSpy.count(), 1);
        QCOMPARE(backend.iconRevision(), 1);
        QVERIFY(QFileInfo::exists(dir.path() + "/cache/mise_node.svg"));
    }

    void providerFilterFiltersDiscoverSearchInstalledAndUpdates() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(writeFile(dir.path() + "/theme/colors.toml", "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(writeFile(dir.path() + "/language", "en\n"));

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());

        auto deps = makeStubDeps(
            {"pacman", "yay", "mise", "pkexec"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/pacman")) {
                    if (args.contains("-Qm")) {
                        r.stdoutText = "brave-bin 1.74-1\n";
                    } else if (args.contains("-Qi")) {
                        r.stdoutText =
                            "Name            : firefox\n"
                            "Version         : 134.0-1\n"
                            "Description     : Fast Web Browser\n"
                            "Installed Size  : 260.4 MiB\n"
                            "\n"
                            "Name            : brave-bin\n"
                            "Version         : 1.74-1\n"
                            "Description     : Privacy browser\n"
                            "Installed Size  : 410.0 MiB\n";
                    } else if (args.contains("-Qu")) {
                        r.stdoutText = "firefox 134.0-1 -> 134.1-1\n";
                    } else if (args.contains("-Ss")) {
                        r.stdoutText =
                            "extra/nodejs 22.12.0-1\n"
                            "    Evented I/O for V8 javascript\n";
                    }
                } else if (prog.endsWith("/mise")) {
                    if (args.contains("--installed")) {
                        r.stdoutText =
                            "{\"node\":[{\"version\":\"22.12.0\",\"install_path\":\"/mock/mise/node/22.12.0\",\"installed\":true,\"active\":true}]}";
                    } else if (args.contains("outdated")) {
                        r.stdoutText = "{\"node\":{\"name\":\"node\",\"current\":\"22.12.0\",\"latest\":\"22.13.0\"}}";
                    } else if (args.contains("search")) {
                        r.stdoutText = "node  Node.js runtime environment. https://mise.jdx.dev/lang/node.html\n";
                    }
                }
                return r;
            },
            [](const QString &url) {
                StoreBackend::HttpResponse r;
                r.statusCode = 200;
                if (url.contains("/search/")) {
                    r.body = "{\"results\":[{\"Name\":\"nodejs-bin\",\"PackageBase\":\"nodejs-bin\","
                             "\"Version\":\"22.12.0\",\"Description\":\"Prebuilt Node.js binary\","
                             "\"NumVotes\":42}]}";
                }
                return r;
            });
        StoreBackend backend(deps);
        backend.refreshAll();

        TestFilePicker filePicker;
        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        engine.addImageProvider(QStringLiteral("appicon"), new AppIconProvider(backend.iconResolver()));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &e : errors)
                warnings << e.toString();
        });
        connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("filePicker", &filePicker);
        engine.rootContext()->setContextProperty("initialSection", 0);
        engine.rootContext()->setContextProperty("initialQuery", "");
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto clickItem = [window](QQuickItem *item) {
            QVERIFY(item);
            QVERIFY(item->isVisible());
            const QPoint pt = item->mapToScene(QPointF(item->width() / 2.0, item->height() / 2.0)).toPoint();
            QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, pt);
        };
        // Lazily loaded pages: visit each section once so its items exist.
        for (int section = 0; section < 5; ++section) {
            window->setProperty("section", section);
            QTest::qWait(20);
        }
        window->setProperty("section", 0);
        QTest::qWait(20);

        auto *discoverRepeater = findItem(window->contentItem(), "discoverRepeater");
        auto *searchList = findItem(window->contentItem(), "searchList");
        auto *installedList = findItem(window->contentItem(), "installedList");
        auto *updatesList = findItem(window->contentItem(), "updatesList");
        auto *resetBtn = findItem(window->contentItem(), "resetCuratedFiltersBtn");
        auto *chipAll = findItem(window->contentItem(), "sourceChip_all");
        auto *chipArch = findItem(window->contentItem(), "sourceChip_arch");
        auto *chipAur = findItem(window->contentItem(), "sourceChip_aur");
        auto *chipFlatpak = findItem(window->contentItem(), "sourceChip_flatpak");
        auto *chipMise = findItem(window->contentItem(), "sourceChip_mise");
        auto *searchField = findItem(window->contentItem(), "searchField");
        QVERIFY(discoverRepeater && searchList && installedList && updatesList && resetBtn);
        QVERIFY(chipAll && chipArch && chipAur && chipFlatpak && chipMise && searchField);

        // 1. Discover provider filtering & per-source projection
        const int totalCurated = backend.curatedApps().size();
        QVERIFY(totalCurated > 40);
        QCOMPARE(discoverRepeater->property("count").toInt(), totalCurated);

        clickItem(chipMise);
        QCOMPARE(backend.sourceFilter(), QString("mise"));
        QTRY_COMPARE(discoverRepeater->property("count").toInt(), 18);
        const QVariantList miseCurated = discoverRepeater->property("model").toList();
        bool sawNodeInstalled = false;
        bool sawNeovimProjected = false;
        for (const QVariant &v : miseCurated) {
            const QVariantMap m = v.toMap();
            QCOMPARE(m.value("source").toString(), QString("mise"));
            if (m.value("id").toString() == "node") {
                QVERIFY(m.value("installed").toBool());
                sawNodeInstalled = true;
            }
            if (m.value("id").toString() == "neovim") {
                QCOMPARE(m.value("name").toString(), QString("neovim"));
                QVERIFY(!m.value("installed").toBool());
                sawNeovimProjected = true;
            }
        }
        QVERIFY(sawNodeInstalled && sawNeovimProjected);

        // Projecting Firefox under Flatpak must report Flatpak ID & installed == false
        clickItem(chipFlatpak);
        QCOMPARE(backend.sourceFilter(), QString("flatpak"));
        const QVariantList flatpakCurated = discoverRepeater->property("model").toList();
        QVERIFY(!flatpakCurated.isEmpty());
        bool sawFlatpakFirefox = false;
        for (const QVariant &v : flatpakCurated) {
            const QVariantMap m = v.toMap();
            QCOMPARE(m.value("source").toString(), QString("flatpak"));
            if (m.value("id").toString() == "firefox") {
                QCOMPARE(m.value("name").toString(), QString("org.mozilla.firefox"));
                QVERIFY(!m.value("installed").toBool());
                sawFlatpakFirefox = true;
            }
        }
        QVERIFY(sawFlatpakFirefox);

        // Empty Discover filter combination shows reset button and clicking resets both
        window->setProperty("curatedCategory", "gaming");
        clickItem(chipMise);
        QTRY_COMPARE(discoverRepeater->property("count").toInt(), 0);
        QTRY_VERIFY(resetBtn->isVisible());
        clickItem(resetBtn);
        QTRY_COMPARE(backend.sourceFilter(), QString("all"));
        QCOMPARE(window->property("curatedCategory").toString(), QString("all"));
        QTRY_COMPARE(discoverRepeater->property("count").toInt(), totalCurated);

        // 2. Installed tab respects provider filter
        window->setProperty("section", 2);
        QTRY_COMPARE(installedList->property("count").toInt(), 3);
        clickItem(chipArch);
        QTRY_COMPARE(installedList->property("count").toInt(), 1);
        clickItem(chipAur);
        QTRY_COMPARE(installedList->property("count").toInt(), 1);
        clickItem(chipMise);
        QTRY_COMPARE(installedList->property("count").toInt(), 1);
        clickItem(chipFlatpak);
        QTRY_COMPARE(installedList->property("count").toInt(), 0);

        // 3. Updates tab respects provider filter
        window->setProperty("section", 3);
        clickItem(chipAll);
        QTRY_COMPARE(updatesList->property("count").toInt(), 2);
        clickItem(chipArch);
        QTRY_COMPARE(updatesList->property("count").toInt(), 1);
        clickItem(chipMise);
        QTRY_COMPARE(updatesList->property("count").toInt(), 1);
        clickItem(chipAur);
        QTRY_COMPARE(updatesList->property("count").toInt(), 0);

        // 4. Search tab re-queries on chip clicks, clears on unavailable source, works offline for mise, and syncs on tab switch
        window->setProperty("section", 1);
        clickItem(chipAll);
        searchField->setProperty("text", "node");
        backend.search("node", backend.sourceFilter());
        QTRY_COMPARE(searchList->property("count").toInt(), 3);

        clickItem(chipMise);
        QTRY_COMPARE(searchList->property("count").toInt(), 1);
        QCOMPARE(backend.searchResults().first().toMap().value("source").toString(), QString("mise"));

        // Unavailable provider clears prior results cleanly
        clickItem(chipFlatpak);
        QTRY_COMPARE(backend.searchResults().size(), 0);
        QTRY_COMPARE(searchList->property("count").toInt(), 0);

        // Offline mode still supports local mise search
        backend.setOfflineMode(true);
        clickItem(chipMise);
        QTRY_COMPARE(searchList->property("count").toInt(), 1);

        // Switching provider outside Search tab refreshes Search when returning
        window->setProperty("section", 0);
        clickItem(chipArch);
        window->setProperty("section", 1);
        QTRY_COMPARE(backend.lastSearchFilter(), QString("arch"));
        QTRY_COMPARE(searchList->property("count").toInt(), 1);
        QCOMPARE(backend.searchResults().first().toMap().value("source").toString(), QString("arch"));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void parsesFlathubAndSnapcraftBrowseApis() {
        const QByteArray flathubJson =
            "{\"hits\":[{\"app_id\":\"org.gimp.GIMP\",\"id\":\"org_gimp_GIMP\","
            "\"name\":\"GIMP\",\"summary\":\"Create images\",\"developer_name\":\"The GIMP Team\","
            "\"icon\":\"https://dl.flathub.org/repo/appstream/x86_64/icons/128x128/org.gimp.GIMP.png\"}],"
            "\"totalHits\":60,\"totalPages\":2,\"page\":1}";
        bool hasMore = false;
        int total = 0;
        const QVariantList flatItems = StoreBackend::parseFlathubCollection(flathubJson, &hasMore, &total);
        QCOMPARE(flatItems.size(), 1);
        QVERIFY(hasMore);
        QCOMPARE(total, 60);
        QCOMPARE(flatItems[0].toMap().value("source").toString(), QString("flatpak"));
        QCOMPARE(flatItems[0].toMap().value("name").toString(), QString("org.gimp.GIMP"));
        QCOMPARE(flatItems[0].toMap().value("title").toString(), QString("GIMP"));
        QCOMPARE(flatItems[0].toMap().value("maintainer").toString(), QString("The GIMP Team"));
        QVERIFY(flatItems[0].toMap().value("iconUrl").toString().contains("dl.flathub.org"));

        const QByteArray flatArrayJson =
            "[{\"id\":\"org.mozilla.firefox\",\"name\":\"Firefox\",\"summary\":\"Browser\"}]";
        bool arrMore = true;
        int arrTotal = 0;
        const QVariantList arrItems = StoreBackend::parseFlathubCollection(flatArrayJson, &arrMore, &arrTotal);
        QCOMPARE(arrItems.size(), 1);
        QVERIFY(!arrMore);
        QCOMPARE(arrTotal, 1);

        const QByteArray snapJson =
            "{\"results\":[{\"snap\":{\"name\":\"firefox\",\"title\":\"Mozilla Firefox\","
            "\"summary\":\"Web browser\",\"version\":\"135.0\","
            "\"publisher\":{\"display-name\":\"Mozilla\",\"username\":\"mozilla\"},"
            "\"media\":[{\"type\":\"screenshot\",\"url\":\"https://assets.ubuntu.com/shot.png\"},"
            "{\"type\":\"icon\",\"url\":\"https://assets.ubuntu.com/v1/firefox.png\"}]}}]}";
        const QVariantList snapItems = StoreBackend::parseSnapcraftFind(snapJson);
        QCOMPARE(snapItems.size(), 1);
        QCOMPARE(snapItems[0].toMap().value("source").toString(), QString("snap"));
        QCOMPARE(snapItems[0].toMap().value("name").toString(), QString("firefox"));
        QCOMPARE(snapItems[0].toMap().value("title").toString(), QString("Mozilla Firefox"));
        QCOMPARE(snapItems[0].toMap().value("version").toString(), QString("135.0"));
        QCOMPARE(snapItems[0].toMap().value("repo").toString(), QString("Mozilla"));
        QCOMPARE(snapItems[0].toMap().value("iconUrl").toString(), QString("https://assets.ubuntu.com/v1/firefox.png"));

        QCOMPARE(AppIconResolver::remoteIconUrlFor("snap", "firefox", {}, "https://assets.ubuntu.com/v1/firefox.png"),
                 QString("https://assets.ubuntu.com/v1/firefox.png"));
    }

    void catalogAutoLoadsPaginatesAndFiltersRealPackages() {
        QString pacmanFull;
        for (int i = 0; i < 20; ++i) {
            pacmanFull += QString("extra/libfoo-%1 1.0-1\n    Library %1\n").arg(i, 2, 10, QLatin1Char('0'));
        }
        for (int i = 0; i < 56; ++i) {
            pacmanFull += QString("extra/tool-%1 2.0-1\n    Tool %1\n").arg(i, 2, 10, QLatin1Char('0'));
        }
        for (int i = 0; i < 4; ++i) {
            pacmanFull += QString("opro/opro-app-%1 1.2-1\n    Opro App %1\n").arg(i);
        }

        QString pacmanSearchNode;
        for (int i = 0; i < 90; ++i) {
            pacmanSearchNode += QString("extra/nodepkg-%1 1.0-1\n    Node match %1\n").arg(i, 2, 10, QLatin1Char('0'));
        }

        QString miseFull;
        for (int i = 0; i < 70; ++i) {
            miseFull += QString("devtool-%1  Runtime tool %1. https://mise.jdx.dev\n").arg(i, 2, 10, QLatin1Char('0'));
        }

        QByteArray flathubPage1 = "{\"hits\":[";
        for (int i = 0; i < 48; ++i) {
            if (i > 0) flathubPage1 += ",";
            flathubPage1 += QString("{\"app_id\":\"org.flatpak.App%1\",\"name\":\"FlatApp %1\",\"summary\":\"Desc %1\"}")
                                .arg(i, 2, 10, QLatin1Char('0')).toUtf8();
        }
        flathubPage1 += "],\"totalHits\":60,\"totalPages\":2,\"page\":1}";

        QByteArray flathubPage2 = "{\"hits\":[";
        for (int i = 48; i < 60; ++i) {
            if (i > 48) flathubPage2 += ",";
            flathubPage2 += QString("{\"app_id\":\"org.flatpak.App%1\",\"name\":\"FlatApp %1\",\"summary\":\"Desc %1\"}")
                                .arg(i, 2, 10, QLatin1Char('0')).toUtf8();
        }
        flathubPage2 += "],\"totalHits\":60,\"totalPages\":2,\"page\":2}";

        auto deps = makeStubDeps(
            {"pacman", "yay", "mise", "pkexec"},
            [pacmanFull, pacmanSearchNode, miseFull](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/pacman") && args.size() >= 2 && args[0] == "-Ss") {
                    r.stdoutText = args[1].isEmpty() ? pacmanFull : pacmanSearchNode;
                } else if (prog.endsWith("/mise") && args.contains("search")) {
                    r.stdoutText = args.last().isEmpty() ? miseFull : QString("node  Node runtime\n");
                }
                return r;
            },
            [flathubPage1, flathubPage2](const QString &url) {
                StoreBackend::HttpResponse r;
                r.statusCode = 200;
                if (url.contains("flathub.org/api/v2/collection/popular")) {
                    r.body = url.contains("page=2") ? flathubPage2 : flathubPage1;
                } else if (url.contains("aur.archlinux.org/rpc/v5/search/")) {
                    const QString kw = url.section("/search/", 1).section('?', 0, 0);
                    r.body = QString("{\"results\":[{\"Name\":\"aur-%1-app\",\"PackageBase\":\"aur-%1-app\","
                                     "\"Version\":\"1.0\",\"Description\":\"AUR pkg\",\"NumVotes\":50}]}")
                                 .arg(kw).toUtf8();
                } else if (url.contains("api.snapcraft.io/v2/snaps/find")) {
                    const QString sec = url.section("section=", 1).section('&', 0, 0);
                    r.body = QString("{\"results\":[{\"snap\":{\"name\":\"snap-%1-a\",\"title\":\"Snap %1 A\",\"summary\":\"Snap summary\"}}]}")
                                 .arg(sec).toUtf8();
                }
                return r;
            });

        StoreBackend backend(deps);
        backend.refreshAll();

        // All mode interleaves loaded providers up to initial 48 items
        QTRY_COMPARE(backend.catalogItems().size(), 48);
        QVERIFY(backend.catalogHasMore());
        QSet<QString> seenSources;
        for (const QVariant &v : backend.catalogItems())
            seenSources.insert(v.toMap().value("source").toString());
        QVERIFY(seenSources.contains("arch"));
        QVERIFY(seenSources.contains("flatpak"));
        QVERIFY(seenSources.contains("mise"));

        // Arch catalog: 3-tier sort + 48 -> 80 pagination + instant filter across all 80
        backend.setSourceFilter("arch");
        QCOMPARE(backend.catalogItems().size(), 48);
        QCOMPARE(backend.catalogTotalCount(), 80);
        QVERIFY(backend.catalogHasMore());
        QCOMPARE(backend.catalogItems().at(0).toMap().value("repo").toString(), QString("opro"));
        QCOMPARE(backend.catalogItems().at(3).toMap().value("repo").toString(), QString("opro"));
        QCOMPARE(backend.catalogItems().at(4).toMap().value("name").toString(), QString("tool-00"));

        backend.loadMoreCatalog();
        QCOMPARE(backend.catalogItems().size(), 80);
        QCOMPARE(backend.catalogTotalCount(), 80);
        QVERIFY(!backend.catalogHasMore());
        QCOMPARE(backend.catalogItems().last().toMap().value("name").toString(), QString("libfoo-19"));

        backend.setCatalogFilter("libfoo");
        QCOMPARE(backend.catalogItems().size(), 20);
        QCOMPARE(backend.catalogTotalCount(), 20);
        QVERIFY(!backend.catalogHasMore());
        backend.setCatalogFilter("");

        // Mise catalog: full registry (70 tools) paginated 48 -> 70
        backend.setSourceFilter("mise");
        QCOMPARE(backend.catalogItems().size(), 48);
        QCOMPARE(backend.catalogTotalCount(), 70);
        QVERIFY(backend.catalogHasMore());
        backend.loadMoreCatalog();
        QCOMPARE(backend.catalogItems().size(), 70);
        QVERIFY(!backend.catalogHasMore());

        // Remote Flathub API fallback when Flatpak is not installed: page 1 (48) -> page 2 (60)
        backend.setSourceFilter("flatpak");
        QCOMPARE(backend.catalogItems().size(), 48);
        QCOMPARE(backend.catalogTotalCount(), 60);
        QVERIFY(backend.catalogHasMore());
        backend.loadMoreCatalog();
        QCOMPARE(backend.catalogItems().size(), 60);
        QCOMPARE(backend.catalogTotalCount(), 60);
        QVERIFY(!backend.catalogHasMore());

        // Snapcraft API fallback when Snap is not installed
        backend.setSourceFilter("snap");
        QVERIFY(!backend.catalogItems().isEmpty());
        QVERIFY(backend.catalogHasMore());

        // Load QML and verify UI repeaters, catalog filter input, Load More button, and search pagination
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(writeFile(dir.path() + "/theme/colors.toml", "mode = \"dark\"\naccent = \"#5e9eff\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(writeFile(dir.path() + "/language", "en\n"));
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        TestFilePicker filePicker;
        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        engine.addImageProvider(QStringLiteral("appicon"), new AppIconProvider(backend.iconResolver()));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &e : errors)
                warnings << e.toString();
        });
        connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("filePicker", &filePicker);
        engine.rootContext()->setContextProperty("initialSection", 0);
        engine.rootContext()->setContextProperty("initialQuery", "");
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        for (int section = 0; section < 5; ++section) {
            window->setProperty("section", section);
            QTest::qWait(20);
        }
        window->setProperty("section", 0);
        QTest::qWait(20);

        auto *catalogRepeater = findItem(window->contentItem(), "catalogRepeater");
        auto *catalogFilterField = findItem(window->contentItem(), "catalogFilterField");
        auto *loadMoreCatalogBtn = findItem(window->contentItem(), "loadMoreCatalogBtn");
        auto *searchList = findItem(window->contentItem(), "searchList");
        QVERIFY(catalogRepeater && catalogFilterField && loadMoreCatalogBtn && searchList);

        backend.setSourceFilter("arch");
        QTRY_COMPARE(catalogRepeater->property("count").toInt(), 48);
        QVERIFY(loadMoreCatalogBtn->property("visible").toBool());

        catalogFilterField->setProperty("text", "libfoo");
        QTRY_COMPARE(catalogRepeater->property("count").toInt(), 20);
        QVERIFY(!loadMoreCatalogBtn->property("visible").toBool());

        catalogFilterField->setProperty("text", "");
        QTRY_COMPARE(catalogRepeater->property("count").toInt(), 48);
        backend.loadMoreCatalog();
        QTRY_COMPARE(catalogRepeater->property("count").toInt(), 80);
        QVERIFY(!loadMoreCatalogBtn->property("visible").toBool());

        // Search pagination: 90 matches -> first 60, then loadMoreSearch() -> 90
        window->setProperty("section", 1);
        backend.search("node", "arch");
        QTRY_COMPARE(backend.searchTotalCount(), 90);
        QTRY_COMPARE(searchList->property("count").toInt(), 60);
        QVERIFY(backend.searchHasMore());
        backend.loadMoreSearch();
        QTRY_COMPARE(searchList->property("count").toInt(), 90);
        QVERIFY(!backend.searchHasMore());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void launchesGuiAppsAndFallsBackToSnapcraftSearch() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("apps"));
        QVERIFY(writeFile(dir.path() + "/apps/code.desktop",
                          "[Desktop Entry]\nType=Application\nName=VS Code\nExec=/usr/bin/code\nIcon=vscode\n"));
        QVERIFY(writeFile(dir.path() + "/apps/helper.desktop",
                          "[Desktop Entry]\nType=Application\nNoDisplay=true\nName=Helper\nExec=/usr/bin/helper\nIcon=helper\n"));

        auto deps = makeStubDeps(
            {"pacman", "yay", "flatpak", "pkexec"},
            [](const QString &, const QStringList &) { return StoreBackend::CommandResult{0, {}, {}, {}}; },
            [](const QString &url) {
                StoreBackend::HttpResponse r;
                r.statusCode = 200;
                if (url.contains("api.snapcraft.io/v2/snaps/find?q=")) {
                    r.body = "{\"results\":[{\"snap\":{\"name\":\"vlc\",\"title\":\"VLC\",\"summary\":\"Media player\",\"version\":\"3.0\"}}]}";
                }
                return r;
            });
        deps.iconConfig.applicationDirs = {dir.path() + "/apps"};

        StoreBackend backend(deps);
        QCOMPARE(backend.iconResolver()->resolveDesktopId("aur", "visual-studio-code-bin"), QString("code"));
        QCOMPARE(backend.iconResolver()->resolveDesktopId("arch", "helper"), QString());

        QVERIFY(backend.canLaunchPackage("aur", "visual-studio-code-bin"));
        QVERIFY(backend.canLaunchPackage("flatpak", "com.visualstudio.code"));
        QVERIFY(!backend.canLaunchPackage("arch", "nonexistent-cli-tool"));
        QVERIFY(!backend.canLaunchPackage("snap", "vlc")); // snap binary missing
        QVERIFY(!backend.canLaunchPackage("arch", "../bad"));

        // Snap search falls back to Snapcraft HTTP API when snap binary is unavailable
        backend.search("vlc", "snap");
        QCOMPARE(backend.searchResults().size(), 1);
        QCOMPARE(backend.searchResults().first().toMap().value("source").toString(), QString("snap"));
        QCOMPARE(backend.searchResults().first().toMap().value("name").toString(), QString("vlc"));
    }

    void parsesAptDnfAndZypperOutputs() {
        // APT search
        const QVariantList aptSr = StoreBackend::parseAptSearch(
            "firefox - Safe and easy web browser from Mozilla\n"
            "neovim - heavily refactored vim fork\n"
            "not a package line\n");
        QCOMPARE(aptSr.size(), 2);
        QCOMPARE(aptSr[0].toMap().value("source").toString(), QString("apt"));
        QCOMPARE(aptSr[0].toMap().value("name").toString(), QString("firefox"));
        QCOMPARE(aptSr[1].toMap().value("summary").toString(), QString("heavily refactored vim fork"));

        // dpkg-query installed (skips rc leftovers, formats KiB size)
        const QVariantList dpkgInst = StoreBackend::parseDpkgInstalled(
            "ii \tfirefox\t134.0-1\t204800\tweb\tMozilla web browser\n"
            "rc \told-pkg\t1.0-1\t0\tutils\tRemoved config leftover\n"
            "ii \tcurl\t8.5.0\t512\tweb\tCommand line transfer tool\n");
        QCOMPARE(dpkgInst.size(), 2);
        QCOMPARE(dpkgInst[0].toMap().value("name").toString(), QString("curl"));
        QCOMPARE(dpkgInst[0].toMap().value("size").toString(), QString("512.0 KiB"));
        QCOMPARE(dpkgInst[1].toMap().value("name").toString(), QString("firefox"));
        QCOMPARE(dpkgInst[1].toMap().value("size").toString(), QString("200.0 MiB"));
        QCOMPARE(dpkgInst[1].toMap().value("repo").toString(), QString("web"));

        // APT updates: apt list --upgradable + apt-get -s upgrade fallback
        const QVariantList aptUpd = StoreBackend::parseAptUpdates(
            "Listing...\n"
            "firefox/noble-updates 135.0-1 amd64 [upgradable from: 134.0-1]\n");
        QCOMPARE(aptUpd.size(), 1);
        QCOMPARE(aptUpd[0].toMap().value("source").toString(), QString("apt"));
        QCOMPARE(aptUpd[0].toMap().value("repo").toString(), QString("noble-updates"));
        QCOMPARE(aptUpd[0].toMap().value("currentVersion").toString(), QString("134.0-1"));
        QCOMPARE(aptUpd[0].toMap().value("version").toString(), QString("135.0-1"));

        const QVariantList aptSimUpd = StoreBackend::parseAptUpdates(
            "Reading package lists...\n"
            "Inst curl [8.5.0-1] (8.6.0-1 Ubuntu:24.04/noble-updates [amd64])\n");
        QCOMPARE(aptSimUpd.size(), 1);
        QCOMPARE(aptSimUpd[0].toMap().value("name").toString(), QString("curl"));
        QCOMPARE(aptSimUpd[0].toMap().value("currentVersion").toString(), QString("8.5.0-1"));
        QCOMPARE(aptSimUpd[0].toMap().value("version").toString(), QString("8.6.0-1"));

        // APT info (stops at blank line before second stanza)
        const QVariantMap aptInfo = StoreBackend::parseAptInfo(
            "Package: firefox\n"
            "Version: 134.0-1\n"
            "Section: web\n"
            "Installed-Size: 1024\n"
            "Maintainer: Ubuntu Mozilla Team\n"
            "Homepage: https://www.mozilla.org/firefox/\n"
            "Depends: libc6, libgtk-3-0\n"
            "Description: Safe and easy web browser\n"
            " Extended second line description.\n"
            "\n"
            "Package: firefox\n"
            "Version: 133.0-1\n",
            true);
        QCOMPARE(aptInfo.value("name").toString(), QString("firefox"));
        QCOMPARE(aptInfo.value("version").toString(), QString("134.0-1"));
        QCOMPARE(aptInfo.value("repo").toString(), QString("web"));
        QCOMPARE(aptInfo.value("size").toString(), QString("1.0 MiB"));
        QCOMPARE(aptInfo.value("summary").toString(), QString("Safe and easy web browser"));
        QCOMPARE(aptInfo.value("installed").toBool(), true);

        // APT orphans
        QCOMPARE(StoreBackend::parseAptOrphans(
                     "Reading package lists...\n"
                     "Remv libunused1 [1.0-1]\n"
                     "Remv old-helper [2.0-1]\n"),
                 (QStringList{"libunused1", "old-helper"}));

        // RPM installed (skips gpg-pubkey, clears (none), formats bytes)
        const QVariantList rpmInst = StoreBackend::parseRpmInstalled(
            "gpg-pubkey\tabc123\t0\t(none)\t(none)\t(none)\tPGP key\n"
            "firefox\t134.0-1.fc41\t262144000\tMPL-2.0\thttps://mozilla.org\tFedora Project\tMozilla Firefox Web browser\n"
            "bash\t5.2-1.fc41\t8388608\tGPL-3.0\t(none)\tFedora Project\tGNU shell\n",
            QStringLiteral("dnf"));
        QCOMPARE(rpmInst.size(), 2);
        QCOMPARE(rpmInst[0].toMap().value("name").toString(), QString("bash"));
        QCOMPARE(rpmInst[0].toMap().value("url").toString(), QString());
        QCOMPARE(rpmInst[0].toMap().value("size").toString(), QString("8.0 MiB"));
        QCOMPARE(rpmInst[1].toMap().value("name").toString(), QString("firefox"));
        QCOMPARE(rpmInst[1].toMap().value("size").toString(), QString("250.0 MiB"));

        // DNF repoquery (skips dnf5 progress lines with pipes, preserves pipes inside summary, deduplicates)
        const QVariantList rq = StoreBackend::parseDnfRepoquery(
            "Updating and loading repositories:\n"
            " Fedora 45 - x86_64 - Updates           100% |  18.0 KiB/s |  45.5 KiB |  00m03s\n"
            " Copr repo for hyprland owned by sdegle 100% |   1.0 KiB/s |   1.5 KiB |  00m02s\n"
            "Repositories loaded.\n"
            "grep|3.11-1.fc41|fedora|Print lines matching foo|bar pattern\n"
            "grep|3.10-1.fc41|fedora|Duplicate older entry\n");
        QCOMPARE(rq.size(), 1);
        QCOMPARE(rq[0].toMap().value("name").toString(), QString("grep"));
        QCOMPARE(rq[0].toMap().value("repo").toString(), QString("fedora"));
        QCOMPARE(rq[0].toMap().value("summary").toString(), QString("Print lines matching foo|bar pattern"));

        // DNF search (dnf4 + dnf5 tab + dnf5 spaces, preserves python3.12, strips .x86_64)
        const QVariantList dnfSr = StoreBackend::parseDnfSearch(
            "=== Name Matched: python ===\n"
            "Matched fields: name\n"
            "Last metadata expiration check: 0:12:00 ago.\n"
            "Updating and loading repositories:\n"
            "Repositories loaded.\n"
            "python3.12.x86_64 : Version 3.12 of Python\n"
            "firefox.x86_64\tMozilla Firefox Web browser\n"
            "neovim.x86_64   Vim-fork focused on extensibility\n"
            "firefox.i686\tDuplicate arch\n");
        QCOMPARE(dnfSr.size(), 3);
        QCOMPARE(dnfSr[0].toMap().value("name").toString(), QString("python3.12"));
        QCOMPARE(dnfSr[1].toMap().value("name").toString(), QString("firefox"));
        QCOMPARE(dnfSr[2].toMap().value("name").toString(), QString("neovim"));

        // DNF check-update (stops at Obsoleting Packages/packages, skips repo noise, preserves python3.12)
        const QVariantList dnfUpd = StoreBackend::parseDnfUpdates(
            "Updating repositories...\n"
            "Repositories loaded.\n"
            "python3.12.x86_64  3.12.8-1.fc41  updates\n"
            "curl.x86_64        8.9.1-2.fc41   updates\n"
            "bad;pkg.x86_64     1.0-1.fc41     updates\n"
            "Obsoleting packages\n"
            "legacy.x86_64      1.0-1.fc41     updates\n");
        QCOMPARE(dnfUpd.size(), 2);
        QCOMPARE(dnfUpd[0].toMap().value("name").toString(), QString("python3.12"));
        QCOMPARE(dnfUpd[0].toMap().value("version").toString(), QString("3.12.8-1.fc41"));
        QCOMPARE(dnfUpd[1].toMap().value("name").toString(), QString("curl"));

        // DNF5 info (ignores leading repo-loading lines, handles ": " continuations, stops at second Name)
        const QVariantMap dnfInfo = StoreBackend::parseDnfInfo(
            "Updating and loading repositories:\n"
            "Vendor: Ignored Header\n"
            "Installed packages\n"
            "Name            : bash\n"
            "Version         : 5.2.32\n"
            "Release         : 1.fc41\n"
            "Size            : 8388608\n"
            "From repository : fedora\n"
            "URL             : (none)\n"
            "License         : GPL-3.0-or-later\n"
            "Description     : The GNU Bourne Again shell\n"
            "                : compatible with sh.\n"
            "Vendor          : Fedora Project\n"
            "\n"
            "Name            : other\n"
            "Version         : 1.0\n",
            QStringLiteral("dnf"), true);
        QCOMPARE(dnfInfo.value("name").toString(), QString("bash"));
        QCOMPARE(dnfInfo.value("version").toString(), QString("5.2.32-1.fc41"));
        QCOMPARE(dnfInfo.value("repo").toString(), QString("fedora"));
        QCOMPARE(dnfInfo.value("size").toString(), QString("8.0 MiB"));
        QCOMPARE(dnfInfo.value("url").toString(), QString());
        QVERIFY(dnfInfo.value("summary").toString().contains("compatible with sh."));
        QCOMPARE(dnfInfo.value("maintainer").toString(), QString("Fedora Project"));

        // Zypper search (4-col & 5-col repo layout)
        const QVariantList zypSr1 = StoreBackend::parseZypperSearch(
            "Loading repository data...\n"
            "S | Name           | Summary                      | Type\n"
            "--+----------------+------------------------------+--------\n"
            "i | MozillaFirefox | Mozilla Firefox Web Browser  | package\n"
            "  | bad;pkg        | Invalid name                 | package\n"
            "  | neovim         | Vim-fork editor              | package\n");
        QCOMPARE(zypSr1.size(), 2);
        QCOMPARE(zypSr1[0].toMap().value("name").toString(), QString("MozillaFirefox"));
        QCOMPARE(zypSr1[0].toMap().value("installed").toBool(), true);
        QCOMPARE(zypSr1[1].toMap().value("installed").toBool(), false);

        const QVariantList zypSr2 = StoreBackend::parseZypperSearch(
            "S | Repository | Name   | Version | Arch\n"
            "--+------------+--------+---------+-------\n"
            "i | repo-oss   | neovim | 0.10.2  | x86_64\n");
        QCOMPARE(zypSr2.size(), 1);
        QCOMPARE(zypSr2[0].toMap().value("repo").toString(), QString("repo-oss"));
        QCOMPARE(zypSr2[0].toMap().value("name").toString(), QString("neovim"));
        QCOMPARE(zypSr2[0].toMap().value("version").toString(), QString("0.10.2"));

        // Zypper updates
        const QVariantList zypUpd = StoreBackend::parseZypperUpdates(
            "S | Repository | Name           | Current Version | Available Version | Arch\n"
            "--+------------+----------------+-----------------+-------------------+-------\n"
            "v | repo-oss   | MozillaFirefox | 133.0-1.1       | 134.0-1.1         | x86_64\n");
        QCOMPARE(zypUpd.size(), 1);
        QCOMPARE(zypUpd[0].toMap().value("source").toString(), QString("zypper"));
        QCOMPARE(zypUpd[0].toMap().value("currentVersion").toString(), QString("133.0-1.1"));
        QCOMPARE(zypUpd[0].toMap().value("version").toString(), QString("134.0-1.1"));

        // Zypper info (ignores leading header lines, preserves Repository before Name)
        const QVariantMap zypInfo = StoreBackend::parseZypperInfo(
            "Information for package neovim:\n"
            "-------------------------------\n"
            "Repository     : repo-oss\n"
            "Name           : neovim\n"
            "Version        : 0.10.2-1.1\n"
            "Vendor         : openSUSE\n"
            "Installed Size : 32.5 MiB\n"
            "Installed      : Yes\n"
            "Summary        : Vim-fork focused on extensibility\n"
            "Upstream URL   : https://neovim.io\n"
            "\n"
            "Name           : neovim-other\n");
        QCOMPARE(zypInfo.value("name").toString(), QString("neovim"));
        QCOMPARE(zypInfo.value("repo").toString(), QString("repo-oss"));
        QCOMPARE(zypInfo.value("url").toString(), QString("https://neovim.io"));
        QCOMPARE(zypInfo.value("maintainer").toString(), QString("openSUSE"));
        QCOMPARE(zypInfo.value("installed").toBool(), true);

        // APT metadata staleness helper
        QTemporaryDir aptDir;
        QVERIFY(aptDir.isValid());
        const QString listsDir = aptDir.filePath("lists");
        const QString stampPath = aptDir.filePath("update-success-stamp");
        const qint64 nowEpoch = QDateTime::currentSecsSinceEpoch();
        QVERIFY(StoreBackend::isAptMetadataStale(listsDir, stampPath, nowEpoch));
        QVERIFY(QDir().mkpath(listsDir));
        QVERIFY(writeFile(listsDir + "/lock", ""));
        QVERIFY(writeFile(stampPath, ""));
        // Empty lists dir (only lock) must stay stale even if stamp is fresh.
        QVERIFY(StoreBackend::isAptMetadataStale(listsDir, stampPath, nowEpoch));
        QVERIFY(writeFile(listsDir + "/deb.debian.org_Packages", "Package: bash\n"));
        QVERIFY(!StoreBackend::isAptMetadataStale(listsDir, stampPath, nowEpoch));
        QVERIFY(StoreBackend::isAptMetadataStale(listsDir, stampPath, nowEpoch + 7 * 3600));

        // Zypper orphans
        QCOMPARE(StoreBackend::parseZypperOrphans(
                     "S | Repository | Name       | Version | Arch\n"
                     "--+------------+------------+---------+-------\n"
                     "i | repo-oss   | libunused1 | 1.0-1.1 | x86_64\n"
                     "i+| libkeep2   | libkeep2   | 2.0-1.1 | x86_64\n"),
                 (QStringList{"libunused1", "libkeep2"}));
    }

    void aptProviderWorkflowAndCuratedProjection() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(QDir(dir.path()).mkpath("apps"));
        QVERIFY(writeFile(dir.path() + "/theme/colors.toml", "mode = \"dark\"\naccent = \"#e95420\"\nbackground = \"#11131a\"\nforeground = \"#eef2f9\"\n"));
        QVERIFY(writeFile(dir.path() + "/language", "en\n"));
        QVERIFY(writeFile(dir.path() + "/apps/firefox.desktop",
                          "[Desktop Entry]\nType=Application\nName=Firefox\nExec=/usr/bin/firefox\nIcon=firefox\n"));

        bool sawAurHttpInAll = false;
        QList<RecordedOp> ops;
        auto deps = makeStubDeps(
            {"apt", "apt-get", "apt-cache", "dpkg-query", "pkexec"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/dpkg-query") && args.contains("-W")) {
                    r.stdoutText =
                        "ii \tfirefox\t134.0-1\t204800\tweb\tMozilla web browser\n"
                        "rc \toldpkg\t1.0-1\t0\tutils\tRemoved leftover\n";
                } else if (prog.endsWith("/dpkg-query") && args.contains("-s")) {
                    r.stdoutText =
                        "Package: firefox\n"
                        "Version: 134.0-1\n"
                        "Section: web\n"
                        "Description: Fallback from dpkg-query\n";
                } else if (prog.endsWith("/apt-cache") && args.contains("search")) {
                    r.stdoutText = "firefox - Safe and easy web browser\nneovim - Vim fork\n";
                } else if (prog.endsWith("/apt-cache") && args.contains("show")) {
                    r.exitCode = 1; // Exercise dpkg-query -s fallback for installed package
                } else if (prog.endsWith("/apt-get") && args.contains("autoremove")) {
                    r.stdoutText = "Remv libold0 [1.0]\n";
                } else if (prog.endsWith("/apt") && args.contains("list")) {
                    r.stdoutText = "Listing...\nfirefox/noble-updates 135.0-1 amd64 [upgradable from: 134.0-1]\n";
                }
                return r;
            },
            [&sawAurHttpInAll](const QString &url) {
                if (url.contains("aur.archlinux.org"))
                    sawAurHttpInAll = true;
                return StoreBackend::HttpResponse{200, "{\"hits\":[]}", {}};
            },
            &ops);
        deps.iconConfig.applicationDirs = {dir.path() + "/apps"};
        const QString freshLists = dir.path() + "/apt-lists-fresh";
        const QString emptyLists = dir.path() + "/apt-lists-empty";
        QVERIFY(QDir().mkpath(freshLists));
        QVERIFY(writeFile(freshLists + "/archive.ubuntu.com_Packages", "Package: neovim\n"));
        deps.aptListsDir = freshLists;
        deps.aptUpdateStampPath = dir.path() + "/missing-stamp";
        deps.nowEpochSecs = [] { return QDateTime::currentSecsSinceEpoch(); };

        StoreBackend backend(deps);
        backend.refreshAll();
        QVERIFY(backend.aptAvailable());
        QVERIFY(!backend.archAvailable());
        QCOMPARE(backend.nativeSource(), QString("apt"));
        QVERIFY(backend.nativeMaintenanceAvailable());
        QCOMPARE(backend.enabledSourceCount(), 1);
        QVERIFY(!sawAurHttpInAll);
        QCOMPARE(backend.installedCount(), 1);
        QCOMPARE(backend.orphanCount(), 1);
        QCOMPARE(backend.updatesCount(), 1);
        QVERIFY(!backend.catalogItems().isEmpty());

        // Curated projection on APT host
        QVariantMap firefoxApp, dockerApp, steamApp, braveApp;
        for (const QVariant &v : backend.curatedApps()) {
            const QVariantMap m = v.toMap();
            const QString id = m.value("id").toString();
            if (id == "firefox") firefoxApp = m;
            else if (id == "docker") dockerApp = m;
            else if (id == "steam") steamApp = m;
            else if (id == "brave") braveApp = m;
        }
        QCOMPARE(firefoxApp.value("source").toString(), QString("apt"));
        QCOMPARE(firefoxApp.value("name").toString(), QString("firefox"));
        QVERIFY(firefoxApp.value("installed").toBool());
        for (const QVariant &av : firefoxApp.value("alternatives").toList()) {
            const QString s = av.toMap().value("source").toString();
            QVERIFY(s != "arch" && s != "aur");
        }
        QCOMPARE(dockerApp.value("source").toString(), QString("apt"));
        QCOMPARE(dockerApp.value("name").toString(), QString("docker.io"));
        QCOMPARE(steamApp.value("source").toString(), QString("apt"));
        QCOMPARE(steamApp.value("name").toString(), QString("steam-installer"));
        QCOMPARE(braveApp.value("source").toString(), QString("flatpak"));
        QCOMPARE(braveApp.value("name").toString(), QString("com.brave.Browser"));

        backend.search("firefox", "apt");
        QCOMPARE(backend.searchResults().size(), 2);
        QCOMPARE(backend.searchResults()[0].toMap().value("source").toString(), QString("apt"));

        // Details fall back to dpkg-query -s when apt-cache show fails for installed package
        backend.loadPackageDetails({{"source", "apt"}, {"name", "firefox"}});
        QCOMPARE(backend.selectedPackage().value("summary").toString(), QString("Fallback from dpkg-query"));
        QVERIFY(backend.canLaunchPackage("apt", "firefox"));

        // Operations with fresh metadata run apt-get directly.
        backend.installPackage("apt", "neovim");
        QCOMPARE(ops.last().program, QString("/mock/bin/pkexec"));
        QCOMPARE(ops.last().args.at(0), QString("env"));
        QVERIFY(ops.last().args.contains("install") && ops.last().args.contains("neovim"));

        backend.removePackage("apt", "neovim");
        QVERIFY(ops.last().args.contains("remove") && ops.last().args.contains("neovim"));

        backend.updatePackage("apt", "firefox");
        QCOMPARE(ops.last().args.at(0), QString("env"));
        QVERIFY(ops.last().args.contains("--only-upgrade") && ops.last().args.contains("firefox"));

        // Stale/missing metadata triggers single-pkexec apt-get update && install.
        auto staleDeps = deps;
        staleDeps.aptListsDir = emptyLists;
        QList<RecordedOp> staleOps;
        staleDeps.runStreaming = [&staleOps](const QString &prog, const QStringList &args,
                                             std::function<void(const QString &)> onLine,
                                             std::function<void(int, const QString &)> onDone) {
            staleOps.append({prog, args});
            onLine("ok");
            onDone(0, {});
        };
        StoreBackend staleBackend(staleDeps);
        staleBackend.installPackage("apt", "neovim");
        QCOMPARE(staleOps.size(), 1);
        QCOMPARE(staleOps[0].program, QString("/mock/bin/pkexec"));
        QCOMPARE(staleOps[0].args.at(0), QString("/bin/sh"));
        QVERIFY(staleOps[0].args.at(2).contains("\"$1\" update &&") && staleOps[0].args.at(2).contains("\"$1\" install -y -- \"$2\""));
        QCOMPARE(staleOps[0].args.at(4), QString("/mock/bin/apt-get"));
        QCOMPARE(staleOps[0].args.at(5), QString("neovim"));

        staleOps.clear();
        staleBackend.updatePackage("apt", "firefox");
        QCOMPARE(staleOps.size(), 1);
        QCOMPARE(staleOps[0].args.at(0), QString("/bin/sh"));
        QVERIFY(staleOps[0].args.at(2).contains("\"$1\" update &&") && staleOps[0].args.at(2).contains("--only-upgrade -y -- \"$2\""));
        QCOMPARE(staleOps[0].args.at(5), QString("firefox"));

        ops.clear();
        backend.updateAll();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args.at(0), QString("sh"));
        QVERIFY(ops[0].args.at(2).contains("apt-get update") && ops[0].args.at(2).contains("apt-get upgrade"));

        ops.clear();
        backend.cleanOrphans();
        QCOMPARE(ops.size(), 1);
        QVERIFY(ops[0].args.contains("autoremove"));

        ops.clear();
        backend.cleanCache();
        QCOMPARE(ops.size(), 1);
        QVERIFY(ops[0].args.contains("autoclean"));

        ops.clear();
        backend.enableFlatpak();
        QCOMPARE(ops.size(), 1);
        QVERIFY(ops[0].args.join(' ').contains("apt-get install -y flatpak"));

        ops.clear();
        backend.enableSnap();
        QCOMPARE(ops.size(), 1);
        QVERIFY(ops[0].args.join(' ').contains("apt-get install -y snapd"));

        ops.clear();
        backend.installPackage("apt", "bad;pkg");
        QCOMPARE(ops.size(), 0);
        QCOMPARE(backend.statusCode(), QString("invalidPkg"));

        // QML chip visibility on APT host (zero warnings)
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        TestFilePicker filePicker;
        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        engine.addImageProvider(QStringLiteral("appicon"), new AppIconProvider(backend.iconResolver()));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &e : errors)
                warnings << e.toString();
        });
        connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("filePicker", &filePicker);
        engine.rootContext()->setContextProperty("initialSection", 0);
        engine.rootContext()->setContextProperty("initialQuery", "");
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        QTRY_VERIFY(findItem(window->contentItem(), "sourceChip_apt") != nullptr);
        QVERIFY(findItem(window->contentItem(), "sourceChip_arch") == nullptr);
        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void dnfProviderWorkflow() {
        QList<RecordedOp> ops;
        QStringList recordedDnfUnneededArgs;
        auto deps = makeStubDeps(
            {"dnf5", "rpm", "pkexec"},
            [&recordedDnfUnneededArgs](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/rpm") && args.contains("-qa")) {
                    r.stdoutText = "firefox\t134.0-1.fc41\t209715200\tMPL-2.0\thttps://mozilla.org\tFedora\tWeb browser\n";
                } else if (prog.endsWith("/rpm") && args.contains("-qi")) {
                    r.stdoutText = "Name : firefox\nVersion : 134.0\nRelease : 1.fc41\nSummary : Installed rpm info\n";
                } else if (prog.endsWith("/dnf5") && args.contains("--unneeded")) {
                    recordedDnfUnneededArgs = args;
                    r.stdoutText = "orphan-a\norphan-b\n";
                } else if (prog.endsWith("/dnf5") && args.contains("repoquery")) {
                    r.stdoutText = "firefox|134.0-1.fc41|fedora|Web browser\nneovim|0.10.2-1.fc41|fedora|Editor\n";
                } else if (prog.endsWith("/dnf5") && args.contains("check-update")) {
                    r.exitCode = 100;
                    r.stdoutText = "firefox.x86_64  135.0-1.fc41  updates\n";
                } else if (prog.endsWith("/dnf5") && args.contains("search")) {
                    r.stdoutText = "firefox.x86_64\tMozilla Firefox\n";
                } else if (prog.endsWith("/dnf5") && args.contains("info")) {
                    r.stdoutText = "Name : neovim\nVersion : 0.10.2\nSummary : Remote dnf5 info\n";
                }
                return r;
            },
            [](const QString &) { return StoreBackend::HttpResponse{404, {}, {}}; },
            &ops);

        StoreBackend backend(deps);
        backend.refreshAll();
        QVERIFY(backend.dnfAvailable());
        QCOMPARE(backend.nativeSource(), QString("dnf"));
        QVERIFY(backend.nativeMaintenanceAvailable());
        QCOMPARE(backend.enabledSourceCount(), 1);
        QCOMPARE(backend.installedCount(), 1);
        QCOMPARE(backend.orphanCount(), 2);
        QCOMPARE(backend.updatesCount(), 1);
        QCOMPARE(backend.updates().first().toMap().value("currentVersion").toString(), QString("134.0-1.fc41"));

        backend.search("firefox", "dnf");
        QCOMPARE(backend.searchResults().size(), 1);
        QCOMPARE(backend.searchResults().first().toMap().value("source").toString(), QString("dnf"));

        // Installed uses rpm -qi, uninstalled uses dnf5 info -q
        backend.loadPackageDetails({{"source", "dnf"}, {"name", "firefox"}});
        QCOMPARE(backend.selectedPackage().value("summary").toString(), QString("Installed rpm info"));
        backend.loadPackageDetails({{"source", "dnf"}, {"name", "neovim"}});
        QCOMPARE(backend.selectedPackage().value("summary").toString(), QString("Remote dnf5 info"));

        backend.installPackage("dnf", "neovim");
        QCOMPARE(ops.last().program, QString("/mock/bin/pkexec"));
        QCOMPARE(ops.last().args, (QStringList{"/mock/bin/dnf5", "install", "-y", "--", "neovim"}));

        backend.removePackage("dnf", "neovim");
        QCOMPARE(ops.last().args, (QStringList{"/mock/bin/dnf5", "remove", "-y", "--", "neovim"}));

        backend.updatePackage("dnf", "firefox");
        QCOMPARE(ops.last().args, (QStringList{"/mock/bin/dnf5", "upgrade", "-y", "--", "firefox"}));

        ops.clear();
        backend.updateAll();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args, (QStringList{"/mock/bin/dnf5", "upgrade", "--refresh", "-y"}));

        ops.clear();
        backend.cleanOrphans();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args, (QStringList{"/mock/bin/dnf5", "autoremove", "-y"}));

        ops.clear();
        backend.cleanCache();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args, (QStringList{"/mock/bin/dnf5", "clean", "packages"}));

        ops.clear();
        backend.enableFlatpak();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args.at(0), QString("/bin/sh"));
        QVERIFY(ops[0].args.at(2).contains("\"$1\" install -y flatpak"));
        QCOMPARE(ops[0].args.at(4), QString("/mock/bin/dnf5"));

        ops.clear();
        backend.enableSnap();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args.at(0), QString("/bin/sh"));
        QVERIFY(ops[0].args.at(2).contains("\"$1\" install -y snapd"));
        QCOMPARE(ops[0].args.at(4), QString("/mock/bin/dnf5"));

        backend.setOfflineMode(true);
        backend.refreshInstalled();
        QVERIFY(recordedDnfUnneededArgs.contains(QString("-C")));
    }

    void zypperProviderWorkflow() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString osRelPath = dir.filePath("os-release");
        const QByteArray oldOsRel = qgetenv("OPRO_OS_RELEASE");
        const bool hadOsRel = qEnvironmentVariableIsSet("OPRO_OS_RELEASE");
        auto restoreEnv = [&] {
            if (hadOsRel)
                qputenv("OPRO_OS_RELEASE", oldOsRel);
            else
                qunsetenv("OPRO_OS_RELEASE");
        };
        const auto envGuard = qScopeGuard(restoreEnv);

        QVERIFY(writeFile(osRelPath, "ID=opensuse-tumbleweed\nPRETTY_NAME=\"openSUSE Tumbleweed\"\n"));
        qputenv("OPRO_OS_RELEASE", osRelPath.toUtf8());

        QList<RecordedOp> ops;
        auto deps = makeStubDeps(
            {"zypper", "rpm", "pkexec"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/rpm") && args.contains("-qa")) {
                    r.stdoutText = "MozillaFirefox\t134.0-1.1\t209715200\tMPL-2.0\thttps://mozilla.org\topenSUSE\tWeb browser\n";
                } else if (prog.endsWith("/rpm") && args.contains("-qi")) {
                    r.stdoutText = "Name : MozillaFirefox\nVersion : 134.0-1.1\nSummary : Installed zypper rpm\n";
                } else if (prog.endsWith("/zypper") && args.contains("search")) {
                    r.stdoutText =
                        "S | Name           | Summary         | Type\n"
                        "--+----------------+-----------------+--------\n"
                        "i | MozillaFirefox | Web browser     | package\n"
                        "  | neovim         | Vim-fork editor | package\n";
                } else if (prog.endsWith("/zypper") && args.contains("list-updates")) {
                    r.stdoutText = "v | repo-oss | MozillaFirefox | 133.0-1.1 | 134.0-1.1 | x86_64\n";
                } else if (prog.endsWith("/zypper") && args.contains("--unneeded")) {
                    r.stdoutText = "i | repo-oss | libunused1 | 1.0-1.1 | x86_64\n";
                } else if (prog.endsWith("/zypper") && args.contains("info")) {
                    r.stdoutText = "Name : neovim\nVersion : 0.10.2-1.1\nSummary : Remote zypper info\n";
                }
                return r;
            },
            [](const QString &) { return StoreBackend::HttpResponse{404, {}, {}}; },
            &ops);

        StoreBackend backend(deps);
        backend.refreshAll();
        QVERIFY(backend.zypperAvailable());
        QCOMPARE(backend.nativeSource(), QString("zypper"));
        QVERIFY(backend.nativeMaintenanceAvailable());
        QCOMPARE(backend.enabledSourceCount(), 1);
        QCOMPARE(backend.installedCount(), 1);
        QCOMPARE(backend.orphanCount(), 1);
        QCOMPARE(backend.updatesCount(), 1);

        backend.search("neovim", "zypper");
        QCOMPARE(backend.searchResults().size(), 2);

        backend.loadPackageDetails({{"source", "zypper"}, {"name", "MozillaFirefox"}});
        QCOMPARE(backend.selectedPackage().value("summary").toString(), QString("Installed zypper rpm"));
        backend.loadPackageDetails({{"source", "zypper"}, {"name", "neovim"}});
        QCOMPARE(backend.selectedPackage().value("summary").toString(), QString("Remote zypper info"));

        backend.installPackage("zypper", "neovim");
        QCOMPARE(ops.last().args, (QStringList{"/mock/bin/zypper", "--non-interactive", "install", "--", "neovim"}));
        backend.removePackage("zypper", "neovim");
        QCOMPARE(ops.last().args, (QStringList{"/mock/bin/zypper", "--non-interactive", "remove", "--", "neovim"}));
        backend.updatePackage("zypper", "MozillaFirefox");
        QCOMPARE(ops.last().args, (QStringList{"/mock/bin/zypper", "--non-interactive", "update", "--", "MozillaFirefox"}));

        // Tumbleweed uses dup
        ops.clear();
        backend.updateAll();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args, (QStringList{"/mock/bin/zypper", "--non-interactive", "dup"}));

        // Leap uses up
        QVERIFY(writeFile(osRelPath, "ID=opensuse-leap\nPRETTY_NAME=\"openSUSE Leap 15.6\"\n"));
        ops.clear();
        backend.updateAll();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args, (QStringList{"/mock/bin/zypper", "--non-interactive", "up"}));

        ops.clear();
        backend.cleanOrphans();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args, (QStringList{"/mock/bin/zypper", "--non-interactive", "remove", "--clean-deps", "--", "libunused1"}));

        ops.clear();
        backend.cleanCache();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args, (QStringList{"/mock/bin/zypper", "--non-interactive", "clean", "--packages"}));

        ops.clear();
        backend.enableFlatpak();
        QCOMPARE(ops.size(), 1);
        QVERIFY(ops[0].args.join(' ').contains("zypper --non-interactive install flatpak"));

        ops.clear();
        backend.enableMise();
        QCOMPARE(ops.size(), 1);
        QCOMPARE(ops[0].args, (QStringList{"/mock/bin/zypper", "--non-interactive", "install", "mise"}));

        // Zypper exit code 106 (ZYPPER_EXIT_INF_REPOS_SKIPPED) still parses read-only output.
        auto deps106 = makeStubDeps(
            {"zypper", "rpm", "pkexec"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = prog.endsWith("/zypper") ? 106 : 0;
                if (prog.endsWith("/zypper") && args.contains("search")) {
                    r.stdoutText = "S | Name | Summary | Type\n--+------+---------+--------\n  | neovim | Editor | package\n";
                } else if (prog.endsWith("/zypper") && args.contains("list-updates")) {
                    r.stdoutText = "v | repo-oss | neovim | 0.9 | 0.10 | x86_64\n";
                } else if (prog.endsWith("/zypper") && args.contains("--unneeded")) {
                    r.stdoutText = "i | repo-oss | libold1 | 1.0 | x86_64\n";
                }
                return r;
            },
            [](const QString &) { return StoreBackend::HttpResponse{404, {}, {}}; },
            &ops);
        StoreBackend b106(deps106);
        b106.refreshAll();
        QCOMPARE(b106.updatesCount(), 1);
        QCOMPARE(b106.orphanCount(), 1);
        QVERIFY(!b106.catalogItems().isEmpty());
        b106.search("neovim", "zypper");
        QCOMPARE(b106.searchResults().size(), 1);

        // Invalid orphan package name is filtered at parse time so cleanOrphans skips it.
        auto badDeps = makeStubDeps(
            {"zypper", "rpm", "pkexec"},
            [](const QString &prog, const QStringList &args) {
                StoreBackend::CommandResult r;
                r.exitCode = 0;
                if (prog.endsWith("/zypper") && args.contains("--unneeded"))
                    r.stdoutText = "i | repo-oss | bad;orphan | 1.0-1.1 | x86_64\n";
                return r;
            },
            [](const QString &) { return StoreBackend::HttpResponse{404, {}, {}}; },
            &ops);
        ops.clear();
        StoreBackend badBackend(badDeps);
        badBackend.refreshInstalled();
        QCOMPARE(badBackend.orphanCount(), 0);
        badBackend.cleanOrphans();
        QCOMPARE(ops.size(), 0);
        QCOMPARE(badBackend.statusCode(), QString("noOrphans"));
    }
};

QTEST_MAIN(OproStoreTests)
#include "opro_store_tests.moc"
