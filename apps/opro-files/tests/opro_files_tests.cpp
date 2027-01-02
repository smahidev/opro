#include <QAccessible>
#include <QAccessibleInterface>
#include <QDir>
#include <QFile>
#include <QImage>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSet>
#include <QTemporaryDir>
#include <QtTest>

#include "filesbackend.h"
#include "theme.h"
#include "translator.h"

namespace {
QJsonObject readCatalog(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

QSet<QString> collectTranslatables(const QString &srcDir) {
    QSet<QString> out;
    const QRegularExpression re(QStringLiteral("\\b(?:qsTr|tr)\\s*\\(\\s*\"((?:\\\\.|[^\"\\\\])*)\""));
    const QRegularExpression noopRe(QStringLiteral("\\bQT_TR_NOOP\\s*\\(\\s*\"((?:\\\\.|[^\"\\\\])*)\""));
    for (const QFileInfo &fi : QDir(srcDir).entryInfoList({QStringLiteral("*.qml"), QStringLiteral("*.cpp")}, QDir::Files)) {
        QFile f(fi.filePath());
        if (!f.open(QIODevice::ReadOnly))
            continue;
        const QString text = QString::fromUtf8(f.readAll());
        for (const auto *rx : {&re, &noopRe}) {
            auto it = rx->globalMatch(text);
            while (it.hasNext()) {
                QString key = it.next().captured(1);
                key.replace(QStringLiteral("\\\""), QStringLiteral("\""));
                out.insert(key);
            }
        }
    }
    return out;
}

bool writeTextFile(const QString &path, const QByteArray &data) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    return f.write(data) == data.size();
}
} // namespace

class OproFilesTests : public QObject {
    Q_OBJECT

private slots:
    void formatBytesAndClassify() {
        QCOMPARE(FilesBackend::formatBytes(0), QStringLiteral("0 B"));
        QCOMPARE(FilesBackend::formatBytes(512), QStringLiteral("512 B"));
        QCOMPARE(FilesBackend::formatBytes(2048), QStringLiteral("2 KB"));
        QCOMPARE(FilesBackend::formatBytes(5LL * 1024 * 1024), QStringLiteral("5.0 MB"));
        QCOMPARE(FilesBackend::formatBytes(2LL * 1024 * 1024 * 1024), QStringLiteral("2.0 GB"));

        QCOMPARE(FilesBackend::classifyExtension(QStringLiteral("src"), true).value(QStringLiteral("category")).toString(),
                 QStringLiteral("folder"));
        QCOMPARE(FilesBackend::classifyExtension(QStringLiteral("photo.webp"), false).value(QStringLiteral("category")).toString(),
                 QStringLiteral("image"));
        QCOMPARE(FilesBackend::classifyExtension(QStringLiteral("main.cpp"), false).value(QStringLiteral("category")).toString(),
                 QStringLiteral("code"));
        QCOMPARE(FilesBackend::classifyExtension(QStringLiteral("notes.md"), false).value(QStringLiteral("category")).toString(),
                 QStringLiteral("text"));
        QCOMPARE(FilesBackend::classifyExtension(QStringLiteral("archive.tar.gz"), false).value(QStringLiteral("category")).toString(),
                 QStringLiteral("archive"));
        QVERIFY(FilesBackend::isPreviewableText(QStringLiteral("a.txt"), QByteArray("hello world\n")));
        QVERIFY(!FilesBackend::isPreviewableText(QStringLiteral("a.bin"), QByteArray("\x00\x01\x02", 3)));
    }

    void navigationHistoryAndBreadcrumbs() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QDir(dir.path()).mkpath(QStringLiteral("sub/nested"));

        FilesBackend::Dependencies deps;
        deps.homeDir = dir.path();
        deps.configDir = dir.path() + QStringLiteral("/cfg");
        deps.trashDir = dir.path() + QStringLiteral("/trash");
        deps.autoLoad = true;
        FilesBackend backend(deps);

        QCOMPARE(backend.currentPath(), QDir::cleanPath(dir.path()));
        QVERIFY(!backend.canGoBack());
        QVERIFY(!backend.canGoForward());

        backend.navigate(dir.path() + QStringLiteral("/sub/nested"));
        QVERIFY(backend.canGoBack());
        QVERIFY(backend.breadcrumbs().size() >= 3);

        backend.goBack();
        QCOMPARE(backend.currentPath(), QDir::cleanPath(dir.path()));
        QVERIFY(backend.canGoForward());

        backend.goForward();
        QCOMPARE(backend.currentPath(), QDir::cleanPath(dir.path() + QStringLiteral("/sub/nested")));

        backend.goUp();
        QCOMPARE(backend.currentPath(), QDir::cleanPath(dir.path() + QStringLiteral("/sub")));
    }

    void createRenameCopyCutPasteAndTrash() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());

        FilesBackend::Dependencies deps;
        deps.homeDir = dir.path();
        deps.configDir = dir.path() + QStringLiteral("/cfg");
        deps.trashDir = dir.path() + QStringLiteral("/trash");
        FilesBackend backend(deps);

        QVERIFY(backend.createFolder(QStringLiteral("Alpha")));
        QVERIFY(backend.createFile(QStringLiteral("hello.txt")));
        QVERIFY(writeTextFile(dir.path() + QStringLiteral("/hello.txt"), QByteArray("Opro")));

        QVERIFY(backend.renameItem(dir.path() + QStringLiteral("/hello.txt"), QStringLiteral("greeting.txt")));
        QVERIFY(QFileInfo::exists(dir.path() + QStringLiteral("/greeting.txt")));

        backend.copyPath(dir.path() + QStringLiteral("/greeting.txt"));
        QVERIFY(backend.hasClipboard());
        QVERIFY(backend.pasteHere());
        QVERIFY(QFileInfo::exists(dir.path() + QStringLiteral("/greeting (copy).txt")));

        backend.cutPath(dir.path() + QStringLiteral("/greeting (copy).txt"));
        backend.navigate(dir.path() + QStringLiteral("/Alpha"));
        QVERIFY(backend.pasteHere());
        QVERIFY(QFileInfo::exists(dir.path() + QStringLiteral("/Alpha/greeting (copy).txt")));
        QVERIFY(!QFileInfo::exists(dir.path() + QStringLiteral("/greeting (copy).txt")));

        QVERIFY(backend.trashItem(dir.path() + QStringLiteral("/Alpha/greeting (copy).txt")));
        QVERIFY(!QFileInfo::exists(dir.path() + QStringLiteral("/Alpha/greeting (copy).txt")));
        QVERIFY(QFileInfo::exists(deps.trashDir + QStringLiteral("/greeting (copy).txt")));
    }

    void quickLookTextImageAndDirectory() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString txtPath = dir.path() + QStringLiteral("/note.md");
        const QString imgPath = dir.path() + QStringLiteral("/pic.png");
        const QString subPath = dir.path() + QStringLiteral("/folder");
        QVERIFY(writeTextFile(txtPath, QByteArray("line1\nline2\nline3")));
        QDir().mkpath(subPath);
        QVERIFY(writeTextFile(subPath + QStringLiteral("/inside.txt"), QByteArray("hi")));
        QImage img(16, 12, QImage::Format_RGBA8888);
        img.fill(Qt::blue);
        QVERIFY(img.save(imgPath));

        FilesBackend::Dependencies deps;
        deps.homeDir = dir.path();
        deps.configDir = dir.path() + QStringLiteral("/cfg");
        deps.trashDir = dir.path() + QStringLiteral("/trash");
        FilesBackend backend(deps);

        backend.openQuickLook(txtPath);
        QVERIFY(backend.quickLookOpen());
        QCOMPARE(backend.quickLookData().value(QStringLiteral("kind")).toString(), QStringLiteral("text"));
        QCOMPARE(backend.quickLookData().value(QStringLiteral("lineCount")).toInt(), 3);

        backend.openQuickLook(imgPath);
        QCOMPARE(backend.quickLookData().value(QStringLiteral("kind")).toString(), QStringLiteral("image"));
        QCOMPARE(backend.quickLookData().value(QStringLiteral("imageDimensions")).toString(), QStringLiteral("16 × 12"));

        backend.openQuickLook(subPath);
        QCOMPARE(backend.quickLookData().value(QStringLiteral("kind")).toString(), QStringLiteral("directory"));
        QCOMPARE(backend.quickLookData().value(QStringLiteral("dirCount")).toInt(), 1);

        backend.closeQuickLook();
        QVERIFY(!backend.quickLookOpen());
    }

    void bookmarksAndPrefsPersistence() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString docs = dir.path() + QStringLiteral("/Docs");
        QDir().mkpath(docs);

        {
            FilesBackend::Dependencies deps;
            deps.homeDir = dir.path();
            deps.configDir = dir.path() + QStringLiteral("/cfg");
            deps.trashDir = dir.path() + QStringLiteral("/trash");
            FilesBackend backend(deps);
            backend.addBookmark(docs);
            QVERIFY(backend.isBookmarked(docs));
            backend.setViewMode(QStringLiteral("grid"));
            backend.setShowHidden(true);
            backend.setSortBy(QStringLiteral("size"));
        }

        FilesBackend::Dependencies deps2;
        deps2.homeDir = dir.path();
        deps2.configDir = dir.path() + QStringLiteral("/cfg");
        deps2.trashDir = dir.path() + QStringLiteral("/trash");
        FilesBackend backend2(deps2);
        QVERIFY(backend2.isBookmarked(docs));
        QCOMPARE(backend2.viewMode(), QStringLiteral("grid"));
        QCOMPARE(backend2.showHidden(), true);
        QCOMPARE(backend2.sortBy(), QStringLiteral("size"));
        backend2.removeBookmark(docs);
        QVERIFY(!backend2.isBookmarked(docs));
    }

    void searchAndHiddenFilter() {
        QTemporaryDir dir;
        QTemporaryDir meta;
        QVERIFY(dir.isValid());
        QVERIFY(meta.isValid());
        QVERIFY(writeTextFile(dir.path() + QStringLiteral("/visible.txt"), QByteArray("a")));
        QVERIFY(writeTextFile(dir.path() + QStringLiteral("/report.pdf"), QByteArray("b")));
        QVERIFY(writeTextFile(dir.path() + QStringLiteral("/.secret"), QByteArray("c")));

        FilesBackend::Dependencies deps;
        deps.homeDir = dir.path();
        deps.configDir = meta.path() + QStringLiteral("/cfg");
        deps.trashDir = meta.path() + QStringLiteral("/trash");
        FilesBackend backend(deps);

        QCOMPARE(backend.itemCount(), 2);
        backend.setShowHidden(true);
        QCOMPARE(backend.itemCount(), 3);
        backend.setSearchQuery(QStringLiteral("rep"));
        QCOMPARE(backend.itemCount(), 1);
        QCOMPARE(backend.entries().first().toMap().value(QStringLiteral("name")).toString(), QStringLiteral("report.pdf"));
    }

    void englishCatalogListsEveryString() {
        const QString srcDir = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        const QSet<QString> used = collectTranslatables(srcDir);
        const QJsonObject en = readCatalog(srcDir + QStringLiteral("/i18n/en.json"));
        QStringList problems;
        for (const QString &k : used) {
            if (!en.contains(k))
                problems << QStringLiteral("missing from en.json: ") + k;
            else if (en.value(k).toString() != k)
                problems << QStringLiteral("en.json value mismatch: ") + k;
        }
        for (const QString &k : en.keys()) {
            if (!used.contains(k))
                problems << QStringLiteral("unused in en.json: ") + k;
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join(QLatin1Char('\n'))));
    }

    void windowLoadsWithAccessibleItemsAndKeyboardNav() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QFile a(dir.filePath("alpha.txt"));
        QVERIFY(a.open(QIODevice::WriteOnly));
        a.write("a");
        a.close();
        QFile b(dir.filePath("beta.txt"));
        QVERIFY(b.open(QIODevice::WriteOnly));
        b.write("b");
        b.close();

        QQuickStyle::setStyle(QStringLiteral("Material"));
        Translator translator(dir.filePath("missing-lang"));
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        FilesBackend::Dependencies deps = FilesBackend::defaultDependencies();
        deps.autoLoad = false;
        FilesBackend backend(deps, nullptr);
        backend.navigate(dir.path());
        QVERIFY(backend.itemCount() >= 2);

        QQmlApplicationEngine engine;
        engine.addImportPath(QStringLiteral("qrc:/"));
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errs) {
            for (const auto &e : errs)
                warnings << e.toString();
        });
        engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
        engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
        engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
        engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));

        if (QObject *place0 = window->findChild<QObject *>(QStringLiteral("place_0"))) {
            if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(place0))
                QVERIFY(!iface->text(QAccessible::Name).isEmpty());
        }
        auto *sf = window->findChild<QObject *>(QStringLiteral("searchField"));
        QVERIFY(sf);
        if (QAccessibleInterface *iface = QAccessible::queryAccessibleInterface(sf))
            QVERIFY(!iface->text(QAccessible::Name).isEmpty());

        auto triggerShortcut = [&](const QString &seq) {
            for (QObject *obj : window->findChildren<QObject *>()) {
                if (qstrcmp(obj->metaObject()->className(), "QQuickShortcut") == 0
                    && obj->property("enabled").toBool()
                    && QKeySequence(obj->property("sequence").toString()) == QKeySequence(seq)) {
                    QMetaObject::invokeMethod(obj, "activated");
                    return true;
                }
            }
            return false;
        };
        backend.selectIndex(0);
        QVERIFY(triggerShortcut(QStringLiteral("Down")));
        QCOMPARE(backend.selectedIndex(), 1);
        QVERIFY(triggerShortcut(QStringLiteral("Up")));
        QCOMPARE(backend.selectedIndex(), 0);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join(QLatin1Char('\n'))));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(OproFilesTests)
#include "opro_files_tests.moc"
