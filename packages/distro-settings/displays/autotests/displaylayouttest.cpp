// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "displaylayout.h"

#include <QTest>

using namespace Qt::StringLiterals;

using namespace DisplayLayout;

class DisplayLayoutTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void offersEverySizeOnceLargestFirst();
    void ordersRefreshRatesOfOneSize();
    void offersTheSameRefreshRateOnce();
    void readsAScaleAsAPercentage();
    void namesAResolutionAndARefreshRate();
    void numbersTheRotations();
    void turnsAWarmthIntoKelvin();
    void keepsADraggedDisplayBesideAnother();
    void letsADisplayStayWhereItIs();
    void refusesTwoDisplaysInTheSamePlace();
    void pushesADroppedDisplayBesideTheOther();
    void letsAnArrowKeyLeaveAnEdge();
    void measuresTheWholeArrangement();
};

namespace
{
QList<ModeEntry> modes()
{
    return {
        {u"1"_s, QSize(1920, 1080), 60},
        {u"2"_s, QSize(1920, 1080), 50},
        {u"3"_s, QSize(1280, 720), 60},
        {u"4"_s, QSize(2560, 1440), 144},
        {u"5"_s, QSize(1920, 1200), 60},
    };
}
}

void DisplayLayoutTest::offersEverySizeOnceLargestFirst()
{
    const QList<QSize> sizes = sizesDescending(modes());
    QCOMPARE(sizes.size(), 4);
    QCOMPARE(sizes.at(0), QSize(2560, 1440));
    QCOMPARE(sizes.at(1), QSize(1920, 1200));
    QCOMPARE(sizes.at(2), QSize(1920, 1080));
    QCOMPARE(sizes.at(3), QSize(1280, 720));
}

void DisplayLayoutTest::ordersRefreshRatesOfOneSize()
{
    const QList<ModeEntry> ofSize = modesOfSize(modes(), QSize(1920, 1080));
    QCOMPARE(ofSize.size(), 2);
    QCOMPARE(ofSize.at(0).id, u"1"_s);
    QCOMPARE(ofSize.at(0).refresh, 60.0f);
    QCOMPARE(ofSize.at(1).id, u"2"_s);
}

void DisplayLayoutTest::offersTheSameRefreshRateOnce()
{
    QList<ModeEntry> list = modes();
    // A second mode with the same size and refresh rate: two ways to the
    // same picture, offered once.
    list.append({u"6"_s, QSize(1920, 1080), 59.995f});
    QCOMPARE(modesOfSize(list, QSize(1920, 1080)).size(), 2);
}

void DisplayLayoutTest::readsAScaleAsAPercentage()
{
    QCOMPARE(scaleForPercent(125), 1.25);
    QCOMPARE(percentForScale(1.0), 100);
    QCOMPARE(percentForScale(1.25), 125);
    QCOMPARE(percentForScale(2.0), 200);
    // A scale the page does not offer is shown as the nearest one.
    QCOMPARE(percentForScale(1.7), 150);
    QCOMPARE(percentForScale(1.1), 100);
    QCOMPARE(scalePercents.size(), 4);
}

void DisplayLayoutTest::namesAResolutionAndARefreshRate()
{
    QCOMPARE(resolutionText(QSize(1920, 1080)), u"1920 × 1080"_s);
    QCOMPARE(refreshText(60.0f), u"60 Hz"_s);
    QCOMPARE(refreshText(59.94f), u"59.94 Hz"_s);
    QCOMPARE(refreshText(144.0f), u"144 Hz"_s);
    QCOMPARE(refreshText(59.951f), u"59.95 Hz"_s);
}

void DisplayLayoutTest::numbersTheRotations()
{
    QCOMPARE(rotationIndex(1), 0); // None
    QCOMPARE(rotationIndex(2), 1); // Left
    QCOMPARE(rotationIndex(4), 2); // Inverted
    QCOMPARE(rotationIndex(8), 3); // Right
    QCOMPARE(rotationFlag(0), 1);
    QCOMPARE(rotationFlag(1), 2);
    QCOMPARE(rotationFlag(2), 4);
    QCOMPARE(rotationFlag(3), 8);
    // A rotation the page does not know is drawn as upright.
    QCOMPARE(rotationIndex(16), 0);
}

void DisplayLayoutTest::turnsAWarmthIntoKelvin()
{
    QCOMPARE(temperatureForWarmth(0), 6500);
    QCOMPARE(temperatureForWarmth(100), 3000);
    QCOMPARE(temperatureForWarmth(50), 4750);
    // Nothing warmer than 3000 K.
    QCOMPARE(temperatureForWarmth(200), 3000);
    QCOMPARE(warmthForTemperature(4500), 57);
    QCOMPARE(temperatureText(4750), u"4750 K"_s);
}

void DisplayLayoutTest::keepsADraggedDisplayBesideAnother()
{
    // A 1920x1080 screen to the left has to move 3 px away from the right
    // edge of the first one: it sticks to it.
    const QRect first(0, 0, 1920, 1080);
    const QRect wanted(1923, 0, 1280, 720);
    // The right edge of the first is at 1920, so the dragged one starts
    // there when its left edge is within the tolerance.
    const QPoint snapped = snappedPosition(wanted, {first});
    QCOMPARE(snapped, QPoint(1920, 0));

    // Vertically over it: the top edge sticks to the top edge.
    const QRect below(1920, 1075, 1280, 720);
    QCOMPARE(snappedPosition(below, {first}), QPoint(1920, 1080));

    // Far from every edge, nothing moves.
    const QRect far(2500, 1300, 1280, 720);
    QCOMPARE(snappedPosition(far, {first}), QPoint(2500, 1300));

    // A display dragged above the first one sticks to its top edge too.
    const QRect above(200, -723, 1280, 720);
    QCOMPARE(snappedPosition(above, {first}), QPoint(200, -720));
}

void DisplayLayoutTest::letsADisplayStayWhereItIs()
{
    const QRect first(0, 0, 1920, 1080);
    const QRect wanted(2600, 40, 1280, 720);
    QCOMPARE(snappedPosition(wanted, {first}, 24), QPoint(2600, 40));
    // The tolerance is what decides: 30 px away from an edge is not close.
    QCOMPARE(snappedPosition(QRect(1950, 0, 1280, 720), {first}, 24), QPoint(1950, 0));
    QCOMPARE(snappedPosition(QRect(1942, 0, 1280, 720), {first}, 24), QPoint(1920, 0));
}

void DisplayLayoutTest::pushesADroppedDisplayBesideTheOther()
{
    const QRect first(0, 0, 1920, 1080);
    // Let go mostly to the right of the first one, over its right edge:
    // it goes to the right of it.
    QCOMPARE(placedPosition(QRect(1500, 100, 1280, 800), {first}, 24), QPoint(1920, 100));
    // Let go over its left part: it goes to the left of it.
    QCOMPARE(placedPosition(QRect(-1000, 200, 1280, 800), {first}, 24), QPoint(-1280, 200));
    // Let go over its bottom: below it, its left edge snapped to the first's.
    QCOMPARE(placedPosition(QRect(10, 900, 1280, 800), {first}, 24), QPoint(0, 1080));
    // Dropped where nothing is in the way: only the snapping applies.
    QCOMPARE(placedPosition(QRect(1930, 5, 1280, 800), {first}, 24), QPoint(1920, 0));
    QCOMPARE(placedPosition(QRect(2600, 40, 1280, 800), {first}, 24), QPoint(2600, 40));
    QVERIFY(!overlaps(QRect(placedPosition(QRect(900, 500, 1280, 800), {first}, 24), QSize(1280, 800)), {first}));
}

void DisplayLayoutTest::letsAnArrowKeyLeaveAnEdge()
{
    const QRect first(1280, 0, 1920, 1080);
    // Beside the first one at the origin: a 20 px step to the left would
    // snap back to the origin, so the step is taken as it is.
    QCOMPARE(steppedPosition(QRect(0, 140, 1280, 800), -20, 0, {first}, 24), QPoint(-20, 140));
    // Away from the right edge of the first one, too.
    QCOMPARE(steppedPosition(QRect(3200, 0, 1280, 800), 20, 0, {first}, 24), QPoint(3220, 0));
    // A step that comes close to an edge still sticks to it.
    QCOMPARE(steppedPosition(QRect(3240, 0, 1280, 800), -20, 0, {first}, 24), QPoint(3200, 0));
}

void DisplayLayoutTest::refusesTwoDisplaysInTheSamePlace()
{
    const QRect first(0, 0, 1920, 1080);
    QVERIFY(overlaps(QRect(100, 100, 1280, 720), {first}));
    QVERIFY(overlaps(QRect(1919, 1079, 1280, 720), {first}));
    QVERIFY(!overlaps(QRect(1920, 0, 1280, 720), {first}));
    QVERIFY(!overlaps(QRect(0, 1080, 1280, 720), {first}));
    QVERIFY(!overlaps(QRect(0, 0, 1280, 720), {}));
}

void DisplayLayoutTest::measuresTheWholeArrangement()
{
    QVERIFY(bounds({}).isNull());
    const QRect total = bounds({QRect(0, 0, 1920, 1080), QRect(1920, 0, 1280, 720), QRect(-1280, 200, 1280, 1024)});
    QCOMPARE(total, QRect(-1280, 0, 4480, 1224));
}

QTEST_MAIN(DisplayLayoutTest)

#include "displaylayouttest.moc"
