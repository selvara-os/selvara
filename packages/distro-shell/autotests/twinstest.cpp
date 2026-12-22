/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "twins.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// Twins (ADR-0472, ADR-0473): the list, the matching and "Don't ask again".
class TwinsTest : public QObject
{
    Q_OBJECT

    static QString fixture(const char *name)
    {
        return QStringLiteral(SOURCE_DIR "/autotests/data/twins/") + QLatin1String(name);
    }

    // A fixture copied under another name, the way a download is named.
    static QFileInfo copyAs(const QTemporaryDir &dir, const char *fixtureName, const QString &newName)
    {
        const QString target = dir.filePath(newName);
        QFile::remove(target);
        if (!QFile::copy(fixture(fixtureName), target)) {
            qFatal("cannot copy the fixture");
        }
        return QFileInfo(target);
    }

    static QByteArray listJson(const QByteArray &entries)
    {
        return "{\"schema\":1,\"twins\":[" + entries + "]}";
    }

    static const QByteArray &firefoxEntry()
    {
        static const QByteArray entry = "{\"id\":\"firefox\",\"name\":\"Firefox\",\"store\":\"org.mozilla.firefox\", \"product\":[\"^(mozilla )?firefox\\\\b\"],\"company\":[\"mozilla\"],\"files\":[\"^firefox[ _-]*(setup|installer)\"]}";
        return entry;
    }
    static const QByteArray &vlcEntry()
    {
        static const QByteArray entry = "{\"id\":\"vlc\",\"name\":\"VLC media player\",\"store\":\"org.videolan.VLC\", \"product\":[\"^vlc\\\\b\"],\"company\":[\"videolan\"],\"files\":[\"^vlc-\\\\d\"]}";
        return entry;
    }
    static const QByteArray &libreOfficeEntry()
    {
        static const QByteArray entry = "{\"id\":\"libreoffice\",\"name\":\"LibreOffice\",\"store\":\"org.libreoffice.LibreOffice\", \"product\":[\"^libreoffice\\\\b\"],\"files\":[\"^libreoffice[_-]\\\\d\"]}";
        return entry;
    }

    static Twins::List standardList()
    {
        return Twins::parseList(listJson(firefoxEntry() + "," + vlcEntry() + "," + libreOfficeEntry()));
    }

private Q_SLOTS:
    void theStandardListIsValid()
    {
        const Twins::List list = standardList();
        QVERIFY2(list.isValid(), qPrintable(list.error));
        QCOMPARE(list.twins.size(), 3);
        QCOMPARE(list.twins.at(0).storeId, u"org.mozilla.firefox"_s);
    }

    void aListWithAMistakeIsRefusedAsAWhole_data()
    {
        QTest::addColumn<QByteArray>("json");
        QTest::newRow("not json") << QByteArray("hello");
        QTest::newRow("not an object") << QByteArray("[1,2]");
        QTest::newRow("another schema") << QByteArray("{\"schema\":2,\"twins\":[]}");
        QTest::newRow("empty") << listJson("");
        QTest::newRow("repeated id") << listJson(firefoxEntry() + "," + firefoxEntry());
        QTest::newRow("bad id") << listJson("{\"id\":\"Fire Fox\",\"name\":\"x\",\"store\":\"org.mozilla.firefox\",\"product\":[\"a\"]}");
        QTest::newRow("no name") << listJson("{\"id\":\"a\",\"name\":\"\",\"store\":\"org.mozilla.firefox\",\"product\":[\"a\"]}");
        QTest::newRow("store id too short") << listJson("{\"id\":\"a\",\"name\":\"A\",\"store\":\"firefox\",\"product\":[\"a\"]}");
        QTest::newRow("store id with a slash") << listJson("{\"id\":\"a\",\"name\":\"A\",\"store\":\"org.mozilla/firefox\",\"product\":[\"a\"]}");
        QTest::newRow("bad pattern") << listJson("{\"id\":\"a\",\"name\":\"A\",\"store\":\"org.a.A\",\"product\":[\"(unclosed\"]}");
        QTest::newRow("empty pattern") << listJson("{\"id\":\"a\",\"name\":\"A\",\"store\":\"org.a.A\",\"product\":[\"\"]}");
        QTest::newRow("patterns not a list") << listJson("{\"id\":\"a\",\"name\":\"A\",\"store\":\"org.a.A\",\"product\":\"a\"}");
        QTest::newRow("no way to recognise it") << listJson("{\"id\":\"a\",\"name\":\"A\",\"store\":\"org.a.A\"}");
        QTest::newRow("company alone") << listJson("{\"id\":\"a\",\"name\":\"A\",\"store\":\"org.a.A\",\"company\":[\"x\"],\"files\":[\"^a\"]}");
        QTest::newRow("one bad entry spoils the list") << listJson(firefoxEntry() + ",{\"id\":\"b\",\"name\":\"B\"}");
    }
    void aListWithAMistakeIsRefusedAsAWhole()
    {
        QFETCH(QByteArray, json);
        const Twins::List list = Twins::parseList(json);
        QVERIFY(!list.isValid());
        QVERIFY(!list.error.isEmpty());
    }

    void aMissingListFileIsRefused()
    {
        QVERIFY(!Twins::loadList(u"/nonexistent/twins.json"_s).isValid());
    }

    void theVersionResourceNamesTheProgram()
    {
        QTemporaryDir dir;
        const auto match = Twins::identify(standardList(), copyAs(dir, "firefox-64.exe", u"setup.exe"_s));
        QVERIFY(match.has_value());
        QCOMPARE(match->twin.id, u"firefox"_s);
        QVERIFY(match->via == Twins::Via::VersionResource);
        const auto vlc = Twins::identify(standardList(), copyAs(dir, "vlc-32.exe", u"anything.exe"_s));
        QVERIFY(vlc.has_value());
        QCOMPARE(vlc->twin.id, u"vlc"_s);
    }

    void theCompanyMustAgreeWhenTheListNamesOne()
    {
        // Same product name, another publisher: not Firefox.
        const Twins::List list = Twins::parseList(listJson("{\"id\":\"vlc\",\"name\":\"VLC\",\"store\":\"org.videolan.VLC\",\"product\":[\"^vlc\\\\b\"],\"company\":[\"no such company\"]}"));
        QTemporaryDir dir;
        QVERIFY(!Twins::identify(list, copyAs(dir, "vlc-32.exe", u"x.exe"_s)).has_value());
    }

    void theVersionResourceBeatsTheFileName()
    {
        QTemporaryDir dir;
        // A Firefox file named like a VLC download is Firefox.
        const auto match = Twins::identify(standardList(), copyAs(dir, "firefox-64.exe", u"vlc-3.0.21-win64.exe"_s));
        QVERIFY(match.has_value());
        QCOMPARE(match->twin.id, u"firefox"_s);
        QVERIFY(match->via == Twins::Via::VersionResource);
    }

    void theFileNameIsTheFallback()
    {
        QTemporaryDir dir;
        // No version resource at all.
        auto match = Twins::identify(standardList(), copyAs(dir, "no-resources.exe", u"Firefox Setup 130.0.exe"_s));
        QVERIFY(match.has_value());
        QCOMPARE(match->twin.id, u"firefox"_s);
        QVERIFY(match->via == Twins::Via::FileName);
        // A resource that is damaged counts as none.
        match = Twins::identify(standardList(), copyAs(dir, "truncated-data.exe", u"vlc-3.0.21-win64.exe"_s));
        QVERIFY(match.has_value());
        QCOMPARE(match->twin.id, u"vlc"_s);
        // A Windows installer package has no PE header: the name decides.
        match = Twins::identify(standardList(), copyAs(dir, "not-a-program.exe", u"LibreOffice_25.2.0_Win_x86-64.msi"_s));
        QVERIFY(match.has_value());
        QCOMPARE(match->twin.id, u"libreoffice"_s);
    }

    void otherFilesAreLeftAlone()
    {
        QTemporaryDir dir;
        QVERIFY(!Twins::identify(standardList(), copyAs(dir, "no-resources.exe", u"notes.exe"_s)).has_value());
        // The name has to look like an installer, not only contain the word.
        QVERIFY(!Twins::identify(standardList(), copyAs(dir, "no-resources.exe", u"my-firefox-theme.exe"_s)).has_value());
        QVERIFY(!Twins::identify(standardList(), copyAs(dir, "not-a-program.exe", u"report.msi"_s)).has_value());
        // A program that names a product not in the list.
        QVERIFY(!Twins::identify(standardList(), copyAs(dir, "two-languages.exe", u"Other Setup.exe"_s)).has_value());
        // A folder, a missing file.
        QVERIFY(!Twins::identify(standardList(), QFileInfo(dir.path())).has_value());
        QVERIFY(!Twins::identify(standardList(), QFileInfo(dir.filePath(u"missing.exe"_s))).has_value());
    }

    void trademarkSignsAndSpacesDoNotBreakAMatch()
    {
        const Twins::List list = Twins::parseList(listJson("{\"id\":\"cafe\",\"name\":\"Cafe\",\"store\":\"org.example.Cafe\",\"product\":[\"^café über 日本$\"]}"));
        QTemporaryDir dir;
        const auto match = Twins::identify(list, copyAs(dir, "unicode.exe", u"cafe.exe"_s));
        QVERIFY(match.has_value());
        QCOMPARE(match->twin.id, u"cafe"_s);
    }

    void aDamagedFileNeverMatchesByItsStrings()
    {
        QTemporaryDir dir;
        for (const char *name : {"bad-rva.exe", "loop.exe", "huge-size.exe", "short-length.exe", "unterminated.exe", "long-length.exe"}) {
            QVERIFY2(!Twins::identify(standardList(), copyAs(dir, name, u"x.exe"_s)).has_value(), name);
        }
    }

    void noListMeansNoTwin()
    {
        QTemporaryDir dir;
        const Twins::List broken = Twins::parseList("nonsense");
        QVERIFY(!Twins::identify(broken, copyAs(dir, "firefox-64.exe", u"setup.exe"_s)).has_value());
    }

    void dontAskAgainIsRememberedPerApp()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(u"deep/er/twins-dismissed"_s);
        QVERIFY(!Twins::isDismissed(path, u"firefox"_s));
        QVERIFY(Twins::dismiss(path, u"firefox"_s));
        QVERIFY(Twins::isDismissed(path, u"firefox"_s));
        // Only that app.
        QVERIFY(!Twins::isDismissed(path, u"vlc"_s));
        // A longer or shorter id is another app.
        QVERIFY(!Twins::isDismissed(path, u"fire"_s));
        QVERIFY(Twins::dismiss(path, u"vlc"_s));
        QVERIFY(Twins::isDismissed(path, u"firefox"_s));
        QVERIFY(Twins::isDismissed(path, u"vlc"_s));
        QVERIFY(!Twins::isDismissed(path, u"firefox-developer"_s));
    }

    void dontAskAgainIsWrittenOnce()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(u"twins-dismissed"_s);
        QVERIFY(Twins::dismiss(path, u"vlc"_s));
        QVERIFY(Twins::dismiss(path, u"vlc"_s));
        QFile file(path);
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), QByteArray("vlc\n"));
        // No leftover of the safe write.
        QCOMPARE(QDir(dir.path()).entryList(QDir::Files).size(), 1);
    }

    void dontAskAgainKeepsWhatWasThere()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(u"twins-dismissed"_s);
        QFile existing(path);
        QVERIFY(existing.open(QIODevice::WriteOnly));
        existing.write("steam"); // no final newline
        existing.close();
        QVERIFY(Twins::dismiss(path, u"vlc"_s));
        QVERIFY(Twins::isDismissed(path, u"steam"_s));
        QVERIFY(Twins::isDismissed(path, u"vlc"_s));
    }

    void dontAskAgainRefusesAnIdThatCouldSpoilTheFile()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(u"twins-dismissed"_s);
        QVERIFY(!Twins::dismiss(path, QString()));
        QVERIFY(!Twins::dismiss(path, u"a\nb"_s));
        QVERIFY(!QFile::exists(path));
    }

    void dontAskAgainFailsQuietlyWhereNothingCanBeWritten()
    {
        QVERIFY(!Twins::dismiss(u"/proc/twins/twins-dismissed"_s, u"vlc"_s));
    }
};

QTEST_GUILESS_MAIN(TwinsTest)
#include "twinstest.moc"
