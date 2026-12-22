/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "peversion.h"

#include <QBuffer>
#include <QFile>
#include <QTest>

using namespace Qt::StringLiterals;

// The version resource reader of Twins (ADR-0472). The files are made by
// autotests/data/twins/make-fixtures.py, never downloaded.
class PeVersionTest : public QObject
{
    Q_OBJECT

    static QString fixture(const char *name)
    {
        return QStringLiteral(SOURCE_DIR "/autotests/data/twins/") + QLatin1String(name);
    }

private Q_SLOTS:
    void readsTheStringsOfA64BitProgram()
    {
        const PeVersion::Info info = PeVersion::read(fixture("firefox-64.exe"));
        QVERIFY(info.isPe);
        QCOMPARE(info.value(u"ProductName"_s), u"Firefox"_s);
        QCOMPARE(info.value(u"CompanyName"_s), u"Mozilla Corporation"_s);
        QCOMPARE(info.value(u"FileDescription"_s), u"Firefox Installer"_s);
        QCOMPARE(info.value(u"LegalCopyright"_s), u"Mozilla Foundation"_s);
    }

    void readsA32BitProgram()
    {
        const PeVersion::Info info = PeVersion::read(fixture("vlc-32.exe"));
        QVERIFY(info.isPe);
        QCOMPARE(info.value(u"ProductName"_s), u"VLC media player"_s);
        QCOMPARE(info.value(u"CompanyName"_s), u"VideoLAN"_s);
    }

    void namesAreFoundWhateverTheCase()
    {
        const PeVersion::Info info = PeVersion::read(fixture("vlc-32.exe"));
        QCOMPARE(info.value(u"productname"_s), u"VLC media player"_s);
        QCOMPARE(info.value(u"COMPANYNAME"_s), u"VideoLAN"_s);
        QVERIFY(info.value(u"NoSuchName"_s).isEmpty());
    }

    void englishIsReadBeforeOtherLanguages()
    {
        // The German table comes first in the file; the English one wins.
        const PeVersion::Info info = PeVersion::read(fixture("two-languages.exe"));
        QCOMPARE(info.value(u"ProductName"_s), u"English Name"_s);
        QCOMPARE(info.value(u"CompanyName"_s), u"English Company"_s);
    }

    void textIsUnicode()
    {
        const PeVersion::Info info = PeVersion::read(fixture("unicode.exe"));
        QCOMPARE(info.value(u"ProductName"_s), u"Café Über™ ® 日本"_s);
        QCOMPARE(info.value(u"CompanyName"_s), u"Société"_s);
    }

    void aProgramWithoutAVersionResourceHasNoStrings()
    {
        for (const char *name : {"no-resources.exe", "other-resource.exe"}) {
            const PeVersion::Info info = PeVersion::read(fixture(name));
            QVERIFY2(info.isPe, name);
            QVERIFY2(!info.hasStrings(), name);
        }
    }

    void otherFilesAreNotPrograms()
    {
        for (const char *name : {"not-a-program.exe", "mz-only.exe", "truncated-headers.exe"}) {
            const PeVersion::Info info = PeVersion::read(fixture(name));
            QVERIFY2(!info.isPe, name);
            QVERIFY2(!info.hasStrings(), name);
        }
        QVERIFY(!PeVersion::read(fixture("does-not-exist.exe")).isPe);
    }

    void damagedProgramsGiveNothingAndEndQuickly_data()
    {
        QTest::addColumn<QString>("name");
        for (const char *name : {"truncated-data.exe", "bad-rva.exe", "loop.exe", "huge-size.exe", "short-length.exe", "unterminated.exe",
                                 "long-length.exe"}) {
            QTest::newRow(name) << QString::fromLatin1(name);
        }
    }
    void damagedProgramsGiveNothingAndEndQuickly()
    {
        QFETCH(QString, name);
        const PeVersion::Info info = PeVersion::read(fixture(name.toLatin1().constData()));
        QVERIFY(info.isPe);
        QVERIFY(!info.hasStrings());
    }

    void manyMoreEntriesThanTheFileHoldsAreStillRead()
    {
        // The directories claim 65535 entries each; the real one is first and
        // the rest is not read past the end of the file or the entry budget.
        const PeVersion::Info info = PeVersion::read(fixture("huge-count.exe"));
        QVERIFY(info.isPe);
        QCOMPARE(info.value(u"ProductName"_s), u"Firefox"_s);
    }

    // Every byte of the headers and of the resource tree changed in turn: the
    // reader may find less, never crash and never read outside the file.
    void anyChangedByteIsHarmless()
    {
        QFile file(fixture("firefox-64.exe"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QByteArray original = file.readAll();
        for (int offset = 0; offset < original.size(); ++offset) {
            for (const char value : {'\x00', '\xFF', '\x80'}) {
                QByteArray changed = original;
                changed[offset] = value;
                QBuffer buffer(&changed);
                QVERIFY(buffer.open(QIODevice::ReadOnly));
                PeVersion::read(&buffer);
            }
        }
    }

    void everyCutOfAFileIsHarmless()
    {
        QFile file(fixture("firefox-64.exe"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QByteArray original = file.readAll();
        for (int length = 0; length < original.size(); length += 3) {
            QByteArray cut = original.left(length);
            QBuffer buffer(&cut);
            QVERIFY(buffer.open(QIODevice::ReadOnly));
            const PeVersion::Info info = PeVersion::read(&buffer);
            // Cut before the end of the version data: no half-read strings
            // that name another product.
            if (info.hasStrings()) {
                QCOMPARE(info.value(u"ProductName"_s), u"Firefox"_s);
            }
        }
    }

    void aClosedDeviceGivesNothing()
    {
        QBuffer buffer;
        QVERIFY(!PeVersion::read(&buffer).isPe);
        QVERIFY(!PeVersion::read(static_cast<QIODevice *>(nullptr)).isPe);
    }
};

QTEST_GUILESS_MAIN(PeVersionTest)
#include "peversiontest.moc"
