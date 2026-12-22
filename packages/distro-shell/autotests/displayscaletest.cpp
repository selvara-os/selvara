/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "displayscale.h"

#include <QTest>

// The default display scale (ADR-0163) for common monitors and laptops.
class DisplayScaleTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void defaultScale_data()
    {
        QTest::addColumn<QSize>("pixels");
        QTest::addColumn<QSize>("millimetres");
        QTest::addColumn<bool>("internal");
        QTest::addColumn<qreal>("scale");

        QTest::newRow("24in full HD monitor") << QSize(1920, 1080) << QSize(527, 296) << false << 1.0;
        QTest::newRow("27in QHD monitor") << QSize(2560, 1440) << QSize(597, 336) << false << 1.25;
        QTest::newRow("27in 4K monitor") << QSize(3840, 2160) << QSize(597, 336) << false << 1.5;
        QTest::newRow("24in 4K monitor") << QSize(3840, 2160) << QSize(527, 296) << false << 2.0;
        QTest::newRow("15.6in full HD laptop") << QSize(1920, 1080) << QSize(344, 194) << true << 1.25;
        QTest::newRow("15.6in HD laptop") << QSize(1366, 768) << QSize(344, 194) << true << 1.0;
        QTest::newRow("14in high density laptop") << QSize(2880, 1800) << QSize(302, 189) << true << 2.0;
        QTest::newRow("no physical size") << QSize(1920, 1080) << QSize(0, 0) << false << 1.0;
        // At least 800 logical pixels stay: 1280x800 never scales.
        QTest::newRow("small high density panel") << QSize(1280, 800) << QSize(150, 94) << true << 1.0;
    }

    void defaultScale()
    {
        QFETCH(QSize, pixels);
        QFETCH(QSize, millimetres);
        QFETCH(bool, internal);
        QFETCH(qreal, scale);
        QCOMPARE(DisplayScale::defaultScale(pixels, millimetres, internal), scale);
    }
};

QTEST_GUILESS_MAIN(DisplayScaleTest)

#include "displayscaletest.moc"
