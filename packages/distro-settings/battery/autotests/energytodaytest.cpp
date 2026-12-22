// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "energytoday.h"

#include <QTest>

using namespace Qt::StringLiterals;

// What used the battery today (ADR-0485): unit names, the journal's lines for
// apps that closed, systemd's blocks for apps that are open, the ranking.
class EnergyTodayTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void desktopNameForUnit_data()
    {
        QTest::addColumn<QString>("unit");
        QTest::addColumn<QString>("name");
        QTest::newRow("KIO scope") << u"app-org.kde.dolphin-8c6a1e0b2f3d4e5f8a9b0c1d2e3f4a5b.scope"_s << u"org.kde.dolphin"_s;
        QTest::newRow("KIO scope, escaped dash") << u"app-selvara\\x2dsettings-0123456789abcdef0123456789abcdef.scope"_s << u"selvara-settings"_s;
        QTest::newRow("KIO service") << u"app-firefox\\x2desr@0123456789abcdef0123456789abcdef.service"_s << u"firefox-esr"_s;
        QTest::newRow("Flatpak") << u"app-flatpak-org.mozilla.firefox-12345.scope"_s << u"org.mozilla.firefox"_s;
        QTest::newRow("not an app") << u"dbus.service"_s << QString();
        QTest::newRow("a container's scope") << u"libpod-3cbae19dd4e3.scope"_s << QString();
    }

    void desktopNameForUnit()
    {
        QFETCH(QString, unit);
        QFETCH(QString, name);
        QCOMPARE(EnergyToday::desktopNameForUnit(unit), name);
    }

    void journal()
    {
        // journalctl --output=json: every value is text; two units of one
        // app add up; a unit that is not an app and a value systemd could
        // not read are left out.
        const QByteArray lines =
            R"({"USER_UNIT":"app-org.kde.dolphin-8c6a1e0b2f3d4e5f8a9b0c1d2e3f4a5b.scope","CPU_USAGE_NSEC":"2000000000"})" "\n"
            R"({"USER_UNIT":"app-org.kde.dolphin-00000000000000000000000000000001.scope","CPU_USAGE_NSEC":"3000000000"})" "\n"
            R"({"USER_UNIT":"libpod-3cbae19dd4e3.scope","CPU_USAGE_NSEC":"380135000"})" "\n"
            R"({"USER_UNIT":"app-firefox\\x2desr@0123456789abcdef0123456789abcdef.service","CPU_USAGE_NSEC":"18446744073709551615"})" "\n"
            "not json\n"
            "\n";
        const EnergyToday::Usage usage = EnergyToday::parseJournal(lines);
        QCOMPARE(usage.size(), 1);
        QCOMPARE(usage.value(u"org.kde.dolphin"_s), 5000000000LL);
    }

    void runningToday()
    {
        // Now is 10 h after the computer started; today began 4 h ago.
        const qint64 hour = 3600LL * 1000000;
        const qint64 now = 10 * hour;
        const qint64 today = 4 * hour;
        const QByteArray blocks =
            "Id=app-org.kde.kate-8c6a1e0b2f3d4e5f8a9b0c1d2e3f4a5b.scope\n"
            "CPUUsageNSEC=120000000000\n"
            "ActiveEnterTimestampMonotonic=" + QByteArray::number(8 * hour) + "\n"
            "\n"
            // No start time (0): counted as it is.
            "Id=app-org.mozilla.firefox-1234.scope\n"
            "CPUUsageNSEC=1000000000\n"
            "ActiveEnterTimestampMonotonic=0\n"
            "\n"
            "Id=app-org.kde.okular-8c6a1e0b2f3d4e5f8a9b0c1d2e3f4a5b.scope\n"
            "CPUUsageNSEC=[not set]\n"
            "ActiveEnterTimestampMonotonic=" + QByteArray::number(9 * hour) + "\n";
        const EnergyToday::Usage usage = EnergyToday::parseRunning(blocks, now, today);
        QCOMPARE(usage.value(u"org.kde.kate"_s), 120000000000LL);
        QCOMPARE(usage.value(u"org.mozilla.firefox"_s), 1000000000LL);
        // A number systemd could not give is left out.
        QVERIFY(!usage.contains(u"org.kde.okular"_s));
    }

    void startedBeforeTodayCountsOnlyToday()
    {
        const qint64 hour = 3600LL * 1000000;
        const QByteArray blocks =
            "Id=app-org.kde.kate-8c6a1e0b2f3d4e5f8a9b0c1d2e3f4a5b.scope\n"
            "CPUUsageNSEC=1000000000\n"
            "ActiveEnterTimestampMonotonic=" + QByteArray::number(hour) + "\n";
        // Open for 9 h, 4 h of them today: 4/9 of its time.
        const EnergyToday::Usage usage = EnergyToday::parseRunning(blocks, 10 * hour, 4 * hour);
        QCOMPARE(usage.value(u"org.kde.kate"_s), qint64(1000000000.0 * 4.0 / 9.0));
    }

    void rank()
    {
        const qint64 second = 1000000000LL;
        const EnergyToday::Usage usage{
            {u"a"_s, 600 * second},
            {u"b"_s, 300 * second},
            {u"c"_s, 100 * second},
            {u"tiny"_s, 5 * second},
        };
        const QList<EnergyToday::Entry> list = EnergyToday::rank(usage, 5);
        QCOMPARE(list.size(), 3);
        QCOMPARE(list.at(0).name, u"a"_s);
        QCOMPARE(list.at(1).name, u"b"_s);
        QCOMPARE(list.at(2).name, u"c"_s);
        QCOMPARE(list.at(0).share, 0.6);
        QCOMPARE(list.at(2).share, 0.1);
        QCOMPARE(EnergyToday::rank(usage, 2).size(), 2);
        QVERIFY(EnergyToday::rank({}, 5).isEmpty());
    }

    void levels()
    {
        QCOMPARE(EnergyToday::levelFor(0.60), u"high"_s);
        QCOMPARE(EnergyToday::levelFor(0.40), u"high"_s);
        QCOMPARE(EnergyToday::levelFor(0.39), u"medium"_s);
        QCOMPARE(EnergyToday::levelFor(0.15), u"medium"_s);
        QCOMPARE(EnergyToday::levelFor(0.14), u"low"_s);
        QCOMPARE(EnergyToday::levelText(u"high"_s), u"A lot"_s);
        QCOMPARE(EnergyToday::levelText(u"medium"_s), u"Some"_s);
        QCOMPARE(EnergyToday::levelText(u"low"_s), u"A little"_s);
    }
};

QTEST_GUILESS_MAIN(EnergyTodayTest)

#include "energytodaytest.moc"
