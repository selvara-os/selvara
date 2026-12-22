/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "roundedimageprovider.h"

#include <QImage>
#include <QTemporaryDir>
#include <QTest>

// The cover of the media card, cut to a square with rounded corners
// (ADR-0948).
class RoundedImageProviderTest : public QObject
{
    Q_OBJECT

    // A wide picture, all red but a blue left edge.
    static QString makePicture(const QTemporaryDir &dir)
    {
        QImage image(200, 100, QImage::Format_RGB32);
        image.fill(Qt::red);
        for (int y = 0; y < 100; ++y) {
            for (int x = 0; x < 10; ++x) {
                image.setPixel(x, y, qRgb(0, 0, 255));
            }
        }
        const QString path = dir.path() + QStringLiteral("/cover.png");
        Q_ASSERT(image.save(path));
        return path;
    }

private Q_SLOTS:
    void theCornersAreTransparentAndTheMiddleIsThePicture()
    {
        QTemporaryDir dir;
        const QImage image = RoundedImageProvider::rounded(makePicture(dir), 64, 12);
        QCOMPARE(image.size(), QSize(64, 64));
        QCOMPARE(qAlpha(image.pixel(0, 0)), 0);
        QCOMPARE(qAlpha(image.pixel(63, 0)), 0);
        QCOMPARE(qAlpha(image.pixel(0, 63)), 0);
        QCOMPARE(qAlpha(image.pixel(63, 63)), 0);
        // The middle of the edges is the picture itself.
        QCOMPARE(qAlpha(image.pixel(32, 0)), 255);
        QCOMPARE(qAlpha(image.pixel(32, 32)), 255);
        QCOMPARE(qRed(image.pixel(32, 32)), 255);
    }

    void aWidePictureIsCutAtTheCentre()
    {
        QTemporaryDir dir;
        const QImage image = RoundedImageProvider::rounded(makePicture(dir), 64, 12);
        // 200x100 covers 64x64 at 128x64: the blue edge (10 of 200 pixels)
        // falls outside the centre cut.
        QCOMPARE(qBlue(image.pixel(2, 32)), 0);
        QCOMPARE(qRed(image.pixel(2, 32)), 255);
    }

    void theRadiusFollowsTheSizeAskedFor()
    {
        QTemporaryDir dir;
        const QString path = makePicture(dir);
        // Shown at 50 pixels with a radius of 8, asked for at 100: the
        // corners are 16 pixels there, so a pixel 12 along the diagonal is
        // still cut, and the same pixel of a radius-8 image of 100 is not.
        QSize size;
        const QImage scaled = RoundedImageProvider().requestImage(RoundedImageProvider::idFor(path, 8, 50), &size, QSize(100, 100));
        QCOMPARE(size, QSize(100, 100));
        QCOMPARE(qAlpha(scaled.pixel(2, 2)), 0);
        QCOMPARE(qAlpha(scaled.pixel(14, 14)), 255);
        const QImage plain = RoundedImageProvider::rounded(path, 100, 8);
        QVERIFY(qAlpha(plain.pixel(3, 3)) > 0);
    }

    void aPictureThatCannotBeReadIsAnError()
    {
        QVERIFY(RoundedImageProvider::rounded(QStringLiteral("/nonexistent/selvara-test/cover.png"), 64, 8).isNull());
        QSize size;
        QVERIFY(RoundedImageProvider().requestImage(RoundedImageProvider::idFor(QStringLiteral("/nonexistent/x.png"), 8, 50), &size, QSize(64, 64)).isNull());
        QVERIFY(RoundedImageProvider().requestImage(QStringLiteral("not-an-id"), &size, QSize(64, 64)).isNull());
    }

    void aPathWithSpacesAndSlashesComesBack()
    {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkdir(QStringLiteral("my covers")));
        QImage red(40, 40, QImage::Format_RGB32);
        red.fill(Qt::red);
        const QString path = dir.path() + QStringLiteral("/my covers/Canopy Hours #1.png");
        QVERIFY(red.save(path));
        QSize size;
        const QImage image = RoundedImageProvider().requestImage(RoundedImageProvider::idFor(path, 8, 50), &size, QSize(50, 50));
        QVERIFY(!image.isNull());
        QCOMPARE(qRed(image.pixel(25, 25)), 255);
    }
};

QTEST_GUILESS_MAIN(RoundedImageProviderTest)
#include "roundedimageprovidertest.moc"
