/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopwidgets.h"

#include <QStandardPaths>
#include <QTest>

using namespace Qt::StringLiterals;

// The desktop widgets keep their positions per screen, the note on disk,
// and the weather stays off until the user agrees (Nightly 2.2).
class DesktopWidgetsTest : public QObject
{
    Q_OBJECT

    static QVariantMap widget(const QString &id, const QString &type, int column, int row)
    {
        return {{u"id"_s, id}, {u"type"_s, type}, {u"column"_s, column}, {u"row"_s, row}};
    }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
    }

    void positionsComeBackPerScreen()
    {
        {
            DesktopWidgets first;
            first.saveLayout(u"DP-1"_s, {widget(u"a"_s, u"calendar"_s, 2, 3), widget(u"b"_s, u"notes"_s, 5, 1)});
            first.saveLayout(u"HDMI-1"_s, {widget(u"c"_s, u"music"_s, 0, 0)});
        }
        DesktopWidgets second;
        const QVariantList one = second.layout(u"DP-1"_s);
        QCOMPARE(one.size(), 2);
        QCOMPARE(one.at(0).toMap().value(u"type"_s).toString(), u"calendar"_s);
        QCOMPARE(one.at(0).toMap().value(u"column"_s).toInt(), 2);
        QCOMPARE(one.at(0).toMap().value(u"row"_s).toInt(), 3);
        QCOMPARE(one.at(1).toMap().value(u"column"_s).toInt(), 5);
        const QVariantList other = second.layout(u"HDMI-1"_s);
        QCOMPARE(other.size(), 1);
        QCOMPARE(other.at(0).toMap().value(u"id"_s).toString(), u"c"_s);
        QVERIFY(second.layout(u"unknown"_s).isEmpty());
    }

    void removingAWidgetIsRemembered()
    {
        DesktopWidgets widgets;
        widgets.saveLayout(u"DP-1"_s, {widget(u"b"_s, u"notes"_s, 5, 1)});
        QCOMPARE(DesktopWidgets().layout(u"DP-1"_s).size(), 1);
    }

    // Subvolumes and bind mounts repeat the disk they are on.
    void everyDiskIsListedOnce()
    {
        QStringList devices;
        const QVariantList disks = DesktopWidgets().disks();
        for (const QVariant &disk : disks) {
            const QString device = disk.toMap().value(u"device"_s).toString();
            QVERIFY2(!devices.contains(device), qPrintable(device));
            devices.append(device);
        }
    }

    void weatherIsOffByDefault()
    {
        DesktopWidgets widgets;
        QVERIFY(!widgets.weatherEnabled());
        QCOMPARE(widgets.weatherState(), u"off"_s);
        // Refreshing while off must not start anything.
        widgets.refreshWeather();
        QCOMPARE(widgets.weatherState(), u"off"_s);
    }

    // One note per widget: several Notes widgets keep their own text.
    void noteIsKeptPerWidget()
    {
        DesktopWidgets widgets;
        widgets.saveNote(u"notes-1"_s, u"buy milk\nsecond line"_s);
        widgets.saveNote(u"notes-2"_s, u"something else"_s);
        QCOMPARE(DesktopWidgets().loadNote(u"notes-1"_s), u"buy milk\nsecond line"_s);
        QCOMPARE(DesktopWidgets().loadNote(u"notes-2"_s), u"something else"_s);
    }
};

QTEST_GUILESS_MAIN(DesktopWidgetsTest)
#include "desktopwidgetstest.moc"
