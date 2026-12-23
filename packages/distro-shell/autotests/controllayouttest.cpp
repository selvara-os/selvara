/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "controllayout.h"

#include <KConfig>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;
using ControlLayout::Layout;

namespace
{
QStringList ids(const Layout &layout)
{
    QStringList list;
    for (const ControlLayout::Item &item : layout) {
        list.append(item.id);
    }
    return list;
}
// "id@row.column+span" for each control.
QStringList grid(const Layout &layout, bool stretch)
{
    QStringList list;
    for (const ControlLayout::Place &place : ControlLayout::pack(layout, stretch)) {
        list.append(u"%1@%2.%3+%4"_s.arg(place.id).arg(place.row).arg(place.column).arg(place.span));
    }
    return list;
}
}

class ControlLayoutTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void theDefaultIsThePanelAsItWas()
    {
        const Layout layout = ControlLayout::defaultLayout();
        QCOMPARE(ids(layout), ControlLayout::allIds());
        QCOMPARE(grid(layout, true),
                 QStringList({u"wifi@0.0+2"_s, u"bluetooth@0.2+2"_s, u"airplane@1.0+1"_s, u"donotdisturb@1.1+1"_s, u"darkmode@1.2+1"_s,
                              u"nightlight@1.3+1"_s, u"showdesktop@2.0+1"_s, u"tiling@2.1+1"_s, u"timer@2.2+1"_s, u"keepawake@2.3+1"_s,
                              u"keyboard@3.0+4"_s, u"battery@4.0+4"_s, u"powermode@5.0+4"_s, u"brightness@6.0+4"_s, u"sound@7.0+4"_s,
                              u"media@8.0+4"_s}));
    }

    void thePowerModeIsAFullWidthControlOnly()
    {
        QCOMPARE(ControlLayout::sizes(u"powermode"_s), QStringList{u"full"_s});
        // A layout stored before it existed does not show it until it is added.
        const Layout stored = ControlLayout::parse({u"wifi:wide"_s, u"battery:full"_s});
        QCOMPARE(ControlLayout::indexOf(stored, u"powermode"_s), -1);
    }

    void aLoneWideControlFillsItsRow()
    {
        const Layout layout = ControlLayout::parse({u"wifi:wide"_s, u"airplane:small"_s, u"darkmode:small"_s, u"timer:small"_s});
        QCOMPARE(grid(layout, true).first(), u"wifi@0.0+2"_s);
        const Layout alone = ControlLayout::parse({u"wifi:wide"_s, u"battery:full"_s});
        QCOMPARE(grid(alone, true).first(), u"wifi@0.0+4"_s);
        QCOMPARE(grid(alone, false).first(), u"wifi@0.0+2"_s);
    }

    void rowsBreakWhenAControlDoesNotFit()
    {
        const Layout layout = ControlLayout::parse({u"airplane:small"_s, u"timer:wide"_s, u"darkmode:wide"_s, u"tiling:small"_s});
        QCOMPARE(grid(layout, false), QStringList({u"airplane@0.0+1"_s, u"timer@0.1+2"_s, u"darkmode@1.0+2"_s, u"tiling@1.2+1"_s}));
    }

    void unknownControlsRepeatsAndSizesAreDropped()
    {
        const Layout layout = ControlLayout::parse({u"nonsense:wide"_s, u"sound:small"_s, u"wifi"_s, u"sound:full"_s, u""_s, u"timer:wide"_s});
        QCOMPARE(ControlLayout::serialize(layout), QStringList({u"sound:full"_s, u"wifi:wide"_s, u"timer:wide"_s}));
    }

    void arranging()
    {
        Layout layout = ControlLayout::defaultLayout();
        QVERIFY(ControlLayout::move(layout, u"media"_s, 0));
        QCOMPARE(layout.first().id, u"media"_s);
        QVERIFY(!ControlLayout::move(layout, u"media"_s, 99));
        QVERIFY(!ControlLayout::move(layout, u"nonsense"_s, 1));
        QVERIFY(ControlLayout::setSize(layout, u"wifi"_s, u"small"_s));
        QVERIFY(!ControlLayout::setSize(layout, u"airplane"_s, u"full"_s));
        QVERIFY(!ControlLayout::setSize(layout, u"sound"_s, u"small"_s));
        QVERIFY(ControlLayout::remove(layout, u"sound"_s));
        QVERIFY(!ControlLayout::remove(layout, u"sound"_s));
        QVERIFY(ControlLayout::add(layout, u"sound"_s));
        QVERIFY(!ControlLayout::add(layout, u"sound"_s));
        QVERIFY(!ControlLayout::add(layout, u"nonsense"_s));
        QCOMPARE(layout.last().id, u"sound"_s);
    }

    void theEarlierTilesAreMigrated()
    {
        QTemporaryDir dir;
        KConfig config(dir.filePath(u"rc"_s), KConfig::SimpleConfig);
        KConfigGroup group = config.group(u"ControlCenter"_s);
        QCOMPARE(ControlLayout::read(group), ControlLayout::defaultLayout());

        // Hidden tiles stay hidden, the order holds, the connections stay
        // at the top and the fixed cards stay below.
        group.writeEntry("Tiles", QStringList({u"timer"_s, u"bluetooth"_s, u"airplane"_s, u"wifi"_s, u"nonsense"_s}));
        QCOMPARE(ids(ControlLayout::read(group)),
                 QStringList({u"bluetooth"_s, u"wifi"_s, u"timer"_s, u"airplane"_s, u"battery"_s, u"brightness"_s, u"sound"_s, u"media"_s}));

        // A connection alone had the whole row.
        group.writeEntry("Tiles", QStringList({u"airplane"_s, u"wifi"_s}));
        QCOMPARE(ControlLayout::serialize(ControlLayout::read(group)).first(), u"wifi:full"_s);
        group.writeEntry("Tiles", QStringList({u"timer"_s, u"bluetooth"_s, u"wifi"_s}));

        ControlLayout::write(group, ControlLayout::read(group));
        QVERIFY(!group.hasKey("Tiles"));
        QCOMPARE(ids(ControlLayout::read(group)).first(), u"bluetooth"_s);

        // Everything removed stays removed.
        ControlLayout::write(group, {});
        QVERIFY(ControlLayout::read(group).isEmpty());

        ControlLayout::reset(group);
        QCOMPARE(ControlLayout::read(group), ControlLayout::defaultLayout());
    }
};

QTEST_GUILESS_MAIN(ControlLayoutTest)

#include "controllayouttest.moc"
