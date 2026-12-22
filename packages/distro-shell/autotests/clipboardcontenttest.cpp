/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "clipboardcontent.h"

#include <QBuffer>
#include <QImage>
#include <QMimeData>
#include <QTest>
#include <QUrl>

using namespace Qt::StringLiterals;
using namespace ClipboardContent;

// The clipboard history's rules (docs/brief.md 5.6): what is kept, in which
// form, and what is never stored.
class ClipboardContentTest : public QObject
{
    Q_OBJECT

    static QByteArray png(int width, int height)
    {
        QImage image(width, height, QImage::Format_ARGB32);
        image.fill(Qt::red);
        QByteArray bytes;
        QBuffer buffer(&bytes);
        buffer.open(QIODevice::WriteOnly);
        image.save(&buffer, "PNG");
        return bytes;
    }

private Q_SLOTS:
    void passwordHintsAreSecret_data()
    {
        QTest::addColumn<QString>("format");
        QTest::newRow("kde") << u"x-kde-passwordManagerHint"_s;
        QTest::newRow("kde application") << u"application/x-kde-passwordManagerHint"_s;
        QTest::newRow("concealed") << u"org.nspasteboard.ConcealedType"_s;
        QTest::newRow("transient") << u"org.nspasteboard.TransientType"_s;
    }
    void passwordHintsAreSecret()
    {
        QFETCH(QString, format);
        QMimeData mime;
        mime.setText(u"hunter2"_s);
        QVERIFY(!isSecret(&mime));
        mime.setData(format, "secret");
        QVERIFY(isSecret(&mime));
    }

    void plainText()
    {
        QMimeData mime;
        mime.setText(u"hello"_s);
        const auto content = classify(&mime);
        QVERIFY(content);
        QCOMPARE(content->kind, Kind::Text);
        QCOMPARE(content->key, u"hello"_s);
        QVERIFY(!classify(nullptr));
        QMimeData blank;
        blank.setText(u"  \n"_s);
        QVERIFY(!classify(&blank));
    }

    void imageIsKeptAsPng()
    {
        QMimeData mime;
        mime.setData(u"image/png"_s, png(40, 30));
        const auto content = classify(&mime);
        QVERIFY(content);
        QCOMPARE(content->kind, Kind::Image);
        QCOMPARE(content->imageSize, QSize(40, 30));
        QVERIFY(!content->image.isEmpty());
        // The same picture has the same key.
        QCOMPARE(classify(&mime)->key, content->key);
    }

    void imageGivenAsImageData()
    {
        QImage image(10, 10, QImage::Format_ARGB32);
        image.fill(Qt::blue);
        QMimeData mime;
        mime.setImageData(image);
        const auto content = classify(&mime);
        QVERIFY(content);
        QCOMPARE(content->kind, Kind::Image);
        QCOMPARE(content->imageSize, QSize(10, 10));
    }

    void imageAboveTheCapIsSkipped()
    {
        QImage image(4096, 4096, QImage::Format_ARGB32);
        // Noise does not compress: the PNG goes above the cap.
        uint seed = 1;
        for (int y = 0; y < image.height(); ++y) {
            auto line = reinterpret_cast<QRgb *>(image.scanLine(y));
            for (int x = 0; x < image.width(); ++x) {
                seed = seed * 1664525u + 1013904223u;
                line[x] = seed | 0xff000000u;
            }
        }
        QByteArray bytes;
        QBuffer buffer(&bytes);
        buffer.open(QIODevice::WriteOnly);
        image.save(&buffer, "PNG", 0);
        QVERIFY(bytes.size() > maxImageBytes);
        QMimeData mime;
        mime.setData(u"image/png"_s, bytes);
        QVERIFY(!classify(&mime));
    }

    void localFilesAreReferences()
    {
        QMimeData mime;
        mime.setUrls({QUrl::fromLocalFile(u"/home/u/movie.mkv"_s), QUrl::fromLocalFile(u"/home/u/a b.png"_s)});
        mime.setText(u"/home/u/movie.mkv\n/home/u/a b.png"_s);
        const auto content = classify(&mime);
        QVERIFY(content);
        QCOMPARE(content->kind, Kind::Files);
        QVERIFY(content->image.isEmpty());
        const QStringList uris = fileUris(content->key);
        QCOMPARE(uris.size(), 2);
        QCOMPARE(QUrl(uris.at(1)).toLocalFile(), u"/home/u/a b.png"_s);
        QCOMPARE(fileUris(content->text), uris);
    }

    void remoteAddressesAreText()
    {
        QMimeData mime;
        mime.setUrls({QUrl(u"https://example.org/x"_s)});
        mime.setText(u"https://example.org/x"_s);
        const auto content = classify(&mime);
        QVERIFY(content);
        QCOMPARE(content->kind, Kind::Text);
    }

    void thumbnailIsBounded()
    {
        QImage image(1000, 500, QImage::Format_ARGB32);
        image.fill(Qt::green);
        const QImage thumbnail = QImage::fromData(thumbnailPng(image), "PNG");
        QCOMPARE(thumbnail.width(), thumbnailSide);
        QCOMPARE(thumbnail.height(), thumbnailSide / 2);
        QVERIFY(thumbnailPng(QImage()).isEmpty());
    }
};

QTEST_GUILESS_MAIN(ClipboardContentTest)
#include "clipboardcontenttest.moc"
