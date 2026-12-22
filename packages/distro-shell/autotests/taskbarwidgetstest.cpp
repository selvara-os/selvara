/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "islandsources.h"
#include "taskbarwidgets.h"
#include "taskbarwidgetstore.h"

#include <QDir>
#include <QFile>
#include <QJSEngine>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// The taskbar's widgets and background applications (ADR-0918): the stored
// list, what the store reads and when, the next appointment and the fit.
class TaskbarWidgetsTest : public QObject
{
    Q_OBJECT

    static KSharedConfig::Ptr configIn(const QTemporaryDir &root)
    {
        return KSharedConfig::openConfig(root.path() + u"/rc"_s, KConfig::SimpleConfig);
    }
    static void write(const QString &path, const QByteArray &text)
    {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(text);
    }
    static QByteArray event(const QByteArray &start, const QByteArray &title)
    {
        return "BEGIN:VEVENT\nDTSTART:" + start + "\nSUMMARY:" + title + "\nEND:VEVENT\n";
    }

private Q_SLOTS:
    void noWidgetsByDefault()
    {
        QTemporaryDir root;
        QVERIFY(TaskbarWidgetList::read(configIn(root)).isEmpty());
    }

    void theFiguresAreTheSystemWidget()
    {
        QTemporaryDir root;
        auto config = configIn(root);
        config->group(u"TopBar"_s).writeEntry("ShowMemory", true);
        QCOMPARE(TaskbarWidgetList::read(config), QStringList{u"system"_s});
        TaskbarWidgetList::setShown(config, u"battery"_s, true);
        QCOMPARE(TaskbarWidgetList::read(config), (QStringList{u"system"_s, u"battery"_s}));
        TaskbarWidgetList::move(config, 1, 0);
        QCOMPARE(TaskbarWidgetList::read(config), (QStringList{u"battery"_s, u"system"_s}));
        TaskbarWidgetList::setShown(config, u"system"_s, false);
        QCOMPARE(TaskbarWidgetList::read(config), QStringList{u"battery"_s});
        QVERIFY(!TaskbarWidgetList::figuresShown(config));
        TaskbarWidgetList::setShown(config, u"system"_s, true);
        QVERIFY(config->group(u"TopBar"_s).readEntry("ShowCpu", false));
        TaskbarWidgetList::restoreDefaults(config);
        QVERIFY(TaskbarWidgetList::read(config).isEmpty());
    }

    void unknownAndRepeatedEntriesAreDropped()
    {
        QCOMPARE(TaskbarWidgetList::parse({u"disk"_s, u"nothing"_s, u"disk"_s, u"system"_s}, false), QStringList{u"disk"_s});
        // The timer is the pill's: no widget for it.
        QVERIFY(TaskbarWidgetList::parse({u"timer"_s}, false).isEmpty());
    }

    void readsOnlyWhileWatched()
    {
        QTemporaryDir root;
        write(root.path() + u"/a.ics"_s, "BEGIN:VCALENDAR\nEND:VCALENDAR\n");
        TaskbarWidgetStore store({configIn(root), root.path(), root.path(), 50});
        QTest::qWait(150);
        QVERIFY(store.disks().isEmpty());
        {
            QObject viewer;
            store.watch(&viewer, u"disk"_s, true);
            QVERIFY(store.watching(u"disk"_s));
            QTRY_VERIFY(!store.disks().isEmpty());
            QVERIFY(store.disks().first().toMap().value(u"size"_s).toLongLong() > 0);
        }
        QVERIFY(!store.watching(u"disk"_s));
    }

    void readsTheNetworkOnlyWhileWatched()
    {
        QTemporaryDir root;
        QDir().mkpath(root.path() + u"/cards/real/device"_s);
        const QString counters = root.path() + u"/dev"_s;
        write(counters, "  real: 1000 0 0 0 0 0 0 0 500 0\n  bridge: 9 0 0 0 0 0 0 0 9 0\n");
        write(root.path() + u"/uptime"_s, "93784.2 1.0\n");
        TaskbarWidgetStore store({configIn(root), root.path(), root.path(), 60000, counters, root.path() + u"/cards"_s,
                                  root.path() + u"/uptime"_s, 30});
        QTest::qWait(100);
        QVERIFY(store.network().isEmpty());
        QCOMPARE(store.uptime(), qint64(0));
        QObject viewer;
        store.watch(&viewer, u"network"_s, true);
        store.watch(&viewer, u"uptime"_s, true);
        QCOMPARE(store.uptime(), qint64(93784));
        write(counters, "  real: 101000 0 0 0 0 0 0 0 500 0\n  bridge: 900000 0 0 0 0 0 0 0 9 0\n");
        QTRY_VERIFY(!store.network().isEmpty() && store.network().value(u"down"_s).toDouble() > 0);
        QCOMPARE(store.network().value(u"up"_s).toDouble(), 0.0);
        // One figure let go leaves the other watched.
        store.watch(&viewer, u"network"_s, false);
        QVERIFY(store.network().isEmpty());
        QVERIFY(store.watching(u"uptime"_s));
    }

    void keepsIconsOnTheBar()
    {
        QTemporaryDir root;
        TaskbarWidgetStore store({configIn(root), root.path(), root.path()});
        QVERIFY(store.trayPinned().isEmpty());
        store.setTrayPinned(u"chat"_s, true);
        store.setTrayPinned(u"chat"_s, true);
        QCOMPARE(store.trayPinned(), QStringList{u"chat"_s});
        store.setTrayPinned(u"chat"_s, false);
        QVERIFY(store.trayPinned().isEmpty());
    }

    void findsTheNextAppointment()
    {
        QTemporaryDir root;
        const QDateTime now(QDate(2026, 12, 4), QTime(10, 0));
        QVERIFY(CalendarEvents::nextAfter(root.path(), now).isEmpty());
        write(root.path() + u"/a.ics"_s,
              "BEGIN:VCALENDAR\n" + event("20261204T090000", "Past") + event("20261206T080000", "Later")
                  + event("20261204T110000", "Next") + "END:VCALENDAR\n");
        const QVariantMap next = CalendarEvents::nextAfter(root.path(), now);
        QCOMPARE(next.value(u"title"_s).toString(), u"Next"_s);
        QCOMPARE(next.value(u"startMs"_s).toLongLong(), QDateTime(now.date(), QTime(11, 0)).toMSecsSinceEpoch());
        QCOMPARE(CalendarEvents::nextAfter(root.path(), now.addSecs(2 * 3600)).value(u"title"_s).toString(), u"Later"_s);
        // Nothing beyond a week.
        QVERIFY(CalendarEvents::nextAfter(root.path(), now.addDays(-30)).isEmpty());
    }

    void turnsCompactThenOverflowsFromTheLast()
    {
        QJSEngine engine;
        for (const QString &path : {QStringLiteral(FIT_JS), QStringLiteral(KEYS_JS)}) {
            QFile file(path);
            QVERIFY(file.open(QIODevice::ReadOnly));
            QString source = QString::fromUtf8(file.readAll());
            source.remove(u".pragma library"_s);
            QVERIFY(!engine.evaluate(source).isError());
        }
        engine.evaluate(u"var w = [{full: 100, compact: 50}, {full: 100, compact: 50}, {full: 100, compact: 50}];"
                        u"function at(room) { return fit(w, room, 4, 30).join(); }"_s);
        const auto at = [&engine](int room) {
            return engine.evaluate(u"at(%1)"_s.arg(room)).toString();
        };
        QCOMPARE(at(308), u"full,full,full"_s);
        QCOMPARE(at(307), u"full,full,compact"_s);
        QCOMPARE(at(158), u"compact,compact,compact"_s);
        QCOMPARE(at(157), u"compact,compact,overflow"_s);
        QCOMPARE(at(0), u"overflow,overflow,overflow"_s);
        // Empty room is kept by compact widgets, never by hiding one.
        const auto roomy = [&engine](int room) {
            return engine.evaluate(u"fit(w, %1, 4, 30, 100).join()"_s.arg(room)).toString();
        };
        QCOMPARE(roomy(408), u"full,full,full"_s);
        QCOMPARE(roomy(407), u"full,full,compact"_s);
        QCOMPARE(roomy(158), u"compact,compact,compact"_s);
        QCOMPARE(roomy(157), u"compact,compact,overflow"_s);
        QCOMPARE(engine.evaluate(u"keyOf('chat', 'Chat 3')"_s).toString(), u"chat"_s);
        QCOMPARE(engine.evaluate(u"keyOf('chrome_status_icon_1', 'Chat')"_s).toString(), u"chrome_status_icon_1/Chat"_s);
    }
};

QTEST_GUILESS_MAIN(TaskbarWidgetsTest)

#include "taskbarwidgetstest.moc"
