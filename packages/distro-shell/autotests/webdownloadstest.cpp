/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "webdownloads.h"

#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class WebDownloadsTest : public QObject
{
    Q_OBJECT

    static void write(const QString &path, qint64 size)
    {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(QByteArray(size, 'x'));
    }

private Q_SLOTS:
    void namesOfBrowsers()
    {
        QTemporaryDir dir;
        write(dir.filePath(u"system.iso"_s), 0);
        write(dir.filePath(u"system.aB3_-9xY.iso.part"_s), 10);
        write(dir.filePath(u"old.zip"_s), 0);
        write(dir.filePath(u"old.zip.part"_s), 20);
        write(dir.filePath(u"photo.png.crdownload"_s), 30);
        // A copy made by Files, and a name that is not settled.
        write(dir.filePath(u"copy.mkv.part"_s), 40);
        write(dir.filePath(u"Unconfirmed 1234.crdownload"_s), 50);
        QStringList titles;
        const auto found = WebDownloads::scan(dir.path());
        for (const auto &partial : found) {
            titles.append(partial.title);
            QCOMPARE(partial.finalPath, dir.filePath(partial.title));
        }
        titles.sort();
        QCOMPARE(titles, (QStringList{u"old.zip"_s, u"photo.png"_s, u"system.iso"_s}));
    }

    void leftBehindIsNotShown()
    {
        WebDownloads downloads{QString()};
        const auto none = [](const QString &) { return qint64(-1); };
        const QList<WebDownloads::Partial> same{{u"/d/a.iso.part"_s, u"/d/a.iso"_s, u"a.iso"_s, 500}};
        for (qint64 now = 0; now <= 20'000; now += 1000) {
            downloads.apply(same, now, none);
            QVERIFY(downloads.downloads().isEmpty());
        }
    }

    void growsWaitsAndFinishes()
    {
        WebDownloads downloads{QString()};
        QSignalSpy spy(&downloads, &WebDownloads::downloadsChanged);
        qint64 finalSize = 0;
        const auto size = [&finalSize](const QString &) { return finalSize; };
        const auto at = [](qint64 bytes) {
            return QList<WebDownloads::Partial>{{u"/d/a.iso.part"_s, u"/d/a.iso"_s, u"a.iso"_s, bytes}};
        };
        downloads.apply(at(0), 0, size);
        QCOMPARE(spy.count(), 0);
        downloads.apply(at(2'000'000), 1000, size);
        QCOMPARE(spy.count(), 1);
        QCOMPARE(downloads.downloads().size(), 1);
        auto *item = qobject_cast<WebDownload *>(downloads.downloads().constFirst());
        QCOMPARE(item->speed, 2'000'000);
        QVERIFY(!item->paused());
        QCOMPARE(item->percent(), -1);

        downloads.apply(at(2'000'000), 1000 + WebDownloads::StalledAfter, size);
        QVERIFY(item->paused());
        QCOMPARE(item->speed, 0);
        QCOMPARE(downloads.downloads().size(), 1);
        downloads.apply(at(3'000'000), 12'000, size);
        QVERIFY(!item->paused());

        // The browser moves the file into place: it finished.
        finalSize = 3'000'000;
        bool done = false;
        connect(&downloads, &WebDownloads::downloadsChanged, item, [&done, item] { done = item->lastPercent() == 100; });
        downloads.apply({}, 13'000, size);
        QVERIFY(done);
        QVERIFY(downloads.downloads().isEmpty());
    }

    void cancelledIsNotFinished()
    {
        WebDownloads downloads{QString()};
        const auto none = [](const QString &) { return qint64(-1); };
        downloads.apply({{u"/d/a.part"_s, u"/d/a"_s, u"a"_s, 0}}, 0, none);
        downloads.apply({{u"/d/a.part"_s, u"/d/a"_s, u"a"_s, 9}}, 1000, none);
        auto *item = qobject_cast<WebDownload *>(downloads.downloads().constFirst());
        int last = 0;
        connect(&downloads, &WebDownloads::downloadsChanged, item, [&last, item] { last = item->lastPercent(); });
        downloads.apply({}, 2000, none);
        QCOMPARE(last, -1);
    }

    void followsARealFolder()
    {
        QTemporaryDir dir;
        WebDownloads downloads(dir.path());
        write(dir.filePath(u"b.iso"_s), 0);
        QFile part(dir.filePath(u"b.iso.part"_s));
        QVERIFY(part.open(QIODevice::WriteOnly));
        for (int i = 0; i < 40 && downloads.downloads().isEmpty(); ++i) {
            part.write(QByteArray(1000, 'x'));
            part.flush();
            QTest::qWait(100);
        }
        QCOMPARE(downloads.downloads().size(), 1);
        part.close();
        QVERIFY(QFile::remove(dir.filePath(u"b.iso"_s)));
        QVERIFY(part.rename(dir.filePath(u"b.iso"_s)));
        QTRY_VERIFY(downloads.downloads().isEmpty());
    }
};

QTEST_GUILESS_MAIN(WebDownloadsTest)

#include "webdownloadstest.moc"
