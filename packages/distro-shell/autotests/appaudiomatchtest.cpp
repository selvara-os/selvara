/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "appaudiomatch.h"

#include <QTest>

using namespace Qt::StringLiterals;
using namespace AppAudioMatch;

// Whisper (ADR-0475): which application a stream of sound belongs to, and
// how the wheel and the touchpad become steps of volume.
class AppAudioMatchTest : public QObject
{
    Q_OBJECT

    static TaskIdentity task(const QString &id, const QString &name, const QList<qint64> &processes = {})
    {
        return TaskIdentity{id, name, processes};
    }
    static StreamIdentity stream()
    {
        return StreamIdentity{};
    }

private Q_SLOTS:
    void idsAreComparedWithoutSuffixAndCase()
    {
        QCOMPARE(normalizeAppId(u"org.mozilla.Firefox.desktop"_s), u"org.mozilla.firefox"_s);
        QCOMPARE(normalizeAppId(u"  Firefox "_s), u"firefox"_s);
        QCOMPARE(normalizeAppId(QString()), QString());
    }

    void controlGroupUnitIsFound_data()
    {
        QTest::addColumn<QString>("content");
        QTest::addColumn<QString>("unit");
        QTest::newRow("scope") << u"0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-org.mozilla.firefox-4242.scope\n"_s
                               << u"app-org.mozilla.firefox-4242.scope"_s;
        QTest::newRow("service with a random part") << u"0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-org.kde.dolphin@a1b2c3.service\n"_s
                                                    << u"app-org.kde.dolphin@a1b2c3.service"_s;
        QTest::newRow("a group below the unit") << u"0::/user.slice/user@1000.service/app.slice/app-firefox-1.scope/tab\n"_s
                                                << u"app-firefox-1.scope"_s;
        QTest::newRow("not an application") << u"0::/user.slice/user-1000.slice/session-2.scope\n"_s << QString();
        QTest::newRow("old hierarchy lines") << u"12:cpu:/x\n1:name=systemd:/user.slice/app-foo-1.scope\n"_s << u"app-foo-1.scope"_s;
        QTest::newRow("empty") << QString() << QString();
    }
    void controlGroupUnitIsFound()
    {
        QFETCH(QString, content);
        QFETCH(QString, unit);
        QCOMPARE(applicationUnit(content), unit);
    }

    void unitNamesTheApplication_data()
    {
        QTest::addColumn<QString>("unit");
        QTest::addColumn<QString>("appId");
        QTest::addColumn<bool>("yes");
        QTest::newRow("scope") << u"app-org.mozilla.firefox-4242.scope"_s << u"org.mozilla.firefox.desktop"_s << true;
        QTest::newRow("service") << u"app-org.kde.dolphin@a1b2c3.service"_s << u"org.kde.dolphin"_s << true;
        QTest::newRow("a launcher before the id") << u"app-gnome-firefox-77.scope"_s << u"firefox"_s << true;
        QTest::newRow("case does not matter") << u"app-org.mozilla.Firefox-4242.scope"_s << u"org.mozilla.firefox"_s << true;
        QTest::newRow("the dash of an id is escaped") << u"app-firefox\\x2desr-12.scope"_s << u"firefox-esr"_s << true;
        QTest::newRow("another app that starts the same") << u"app-firefox\\x2desr-12.scope"_s << u"firefox"_s << false;
        QTest::newRow("part of a longer id") << u"app-org.mozilla.firefox-4242.scope"_s << u"firefox"_s << false;
        QTest::newRow("another app") << u"app-org.kde.dolphin-1.scope"_s << u"org.mozilla.firefox"_s << false;
        QTest::newRow("not an application unit") << u"session-2.scope"_s << u"firefox"_s << false;
        QTest::newRow("no id") << u"app-firefox-1.scope"_s << QString() << false;
        QTest::newRow("no unit") << QString() << u"firefox"_s << false;
    }
    void unitNamesTheApplication()
    {
        QFETCH(QString, unit);
        QFETCH(QString, appId);
        QFETCH(bool, yes);
        QCOMPARE(unitHasAppId(unit, appId), yes);
    }

    void parentIsReadFromStat()
    {
        QCOMPARE(parentFromStat("4242 (firefox) S 1100 4242 4242 0 -1"), qint64(1100));
        // A name with spaces and brackets.
        QCOMPARE(parentFromStat("77 (Web Content (x) y) S 4242 77 77 0 -1"), qint64(4242));
        QCOMPARE(parentFromStat("garbage"), qint64(0));
        QCOMPARE(parentFromStat("5 (x) S"), qint64(0));
        QCOMPARE(parentFromStat("5 (x) S abc 1"), qint64(0));
        QCOMPARE(parentFromStat("5 (x) S 0 1"), qint64(0));
    }

    void ancestryFollowsParentsAndStops()
    {
        const QHash<qint64, qint64> parents{{300, 200}, {200, 100}, {100, 1}};
        const auto parentOf = [&](qint64 pid) {
            return parents.value(pid, 0);
        };
        QCOMPARE(ancestry(300, parentOf), (QList<qint64>{300, 200, 100}));
        QCOMPARE(ancestry(300, parentOf, 2), (QList<qint64>{300, 200}));
        QCOMPARE(ancestry(0, parentOf), QList<qint64>{});
        QCOMPARE(ancestry(1, parentOf), QList<qint64>{});
        // A loop ends.
        const QHash<qint64, qint64> loop{{5, 6}, {6, 5}};
        QCOMPARE(ancestry(5, [&](qint64 pid) { return loop.value(pid, 0); }), (QList<qint64>{5, 6}));
    }

    void thePlayersOwnWordComesFirst()
    {
        StreamIdentity s = stream();
        s.appId = u"org.example.one"_s;
        s.processes = {900};
        // The id decides even when another application has the process.
        const QList<TaskIdentity> tasks{task(u"org.example.two"_s, u"Two"_s, {900}), task(u"org.example.one.desktop"_s, u"One"_s)};
        QCOMPARE(bestTask(tasks, s), 1);
        QCOMPARE(score(tasks.at(1), s), int(SameAppId));
    }

    void aHelperProcessBelongsToItsApplication()
    {
        // Firefox's audio is played by a child of the window's process.
        StreamIdentity s = stream();
        s.processes = {5001, 4242, 1100};
        const QList<TaskIdentity> tasks{task(u"org.kde.dolphin"_s, u"Files"_s, {777}), task(u"org.mozilla.firefox"_s, u"Firefox"_s, {4242})};
        QCOMPARE(bestTask(tasks, s), 1);
        QCOMPARE(score(tasks.at(1), s), int(SameProcess));
    }

    void theControlGroupFindsSandboxedApps()
    {
        // The process numbers of a sandbox mean nothing outside it, the
        // control group does.
        StreamIdentity s = stream();
        s.processes = {2};
        s.unit = u"app-flatpak-org.mozilla.firefox-9001.scope"_s;
        const QList<TaskIdentity> tasks{task(u"org.mozilla.firefox"_s, u"Firefox"_s, {123456}), task(u"org.kde.dolphin"_s, u"Files"_s, {2})};
        // The unit (90) beats the process number that happens to be the same (80).
        QCOMPARE(bestTask(tasks, s), 0);
        QCOMPARE(score(tasks.at(0), s), int(SameUnit));
    }

    void weakerSignsStillFindTheApplication()
    {
        const QList<TaskIdentity> tasks{task(u"org.telegram.desktop"_s, u"Telegram"_s), task(u"org.videolan.vlc"_s, u"VLC media player"_s)};
        StreamIdentity byIcon = stream();
        byIcon.iconName = u"vlc"_s;
        QCOMPARE(bestTask(tasks, byIcon), 1);
        QCOMPARE(score(tasks.at(1), byIcon), int(SameIcon));
        StreamIdentity byBinary = stream();
        byBinary.binary = u"vlc"_s;
        QCOMPARE(bestTask(tasks, byBinary), 1);
        QCOMPARE(score(tasks.at(1), byBinary), int(SameBinary));
        StreamIdentity byName = stream();
        byName.name = u"telegram"_s;
        QCOMPARE(bestTask(tasks, byName), 0);
        QCOMPARE(score(tasks.at(0), byName), int(SameName));
    }

    void nobodysSoundStaysNobodys()
    {
        const QList<TaskIdentity> tasks{task(u"org.example.one"_s, u"One"_s, {10}), task(u"org.example.two"_s, u"Two"_s, {20})};
        StreamIdentity stranger = stream();
        stranger.processes = {30};
        stranger.name = u"Something else"_s;
        QCOMPARE(bestTask(tasks, stranger), -1);
        QCOMPARE(bestTask({}, stranger), -1);
        QCOMPARE(bestTask(tasks, stream()), -1);
    }

    void twoApplicationsAgreeingEquallyIsNobodys()
    {
        // Two windows of different applications that share the stream's
        // parent (a launcher script, say): no guess.
        StreamIdentity s = stream();
        s.processes = {50, 40};
        const QList<TaskIdentity> tasks{task(u"a"_s, u"A"_s, {40}), task(u"b"_s, u"B"_s, {40})};
        QCOMPARE(bestTask(tasks, s), -1);
        // One that agrees better is not a tie.
        s.appId = u"b"_s;
        QCOMPARE(bestTask(tasks, s), 1);
    }

    void systemSoundsAreNotMedia()
    {
        StreamIdentity s = stream();
        QVERIFY(isMediaStream(s));
        s.role = u"music"_s;
        QVERIFY(isMediaStream(s));
        s.role = u"event"_s;
        QVERIFY(!isMediaStream(s));
        s.role = u"A11y"_s;
        QVERIFY(!isMediaStream(s));
        s.role = u"Notification"_s;
        QVERIFY(!isMediaStream(s));
        // With no role, only a sound that lasts counts as playing.
        QCOMPARE(playingDelayMs(QString()), 2000);
        QCOMPARE(playingDelayMs(u"phone"_s), 400);
        QCOMPARE(playingDelayMs(u"Music"_s), 400);
    }

    void volumeNumbers()
    {
        QCOMPARE(percentFromVolume(65536), 100);
        QCOMPARE(percentFromVolume(32768), 50);
        QCOMPARE(percentFromVolume(0), 0);
        // Above the normal volume up to twice it is kept; beyond that, or
        // below nothing, it is held to the range.
        QCOMPARE(percentFromVolume(98304), 150);
        QCOMPARE(percentFromVolume(131072), 200);
        QCOMPARE(percentFromVolume(200000), 200);
        QCOMPARE(percentFromVolume(-5), 0);
        QCOMPARE(volumeFromPercent(100), qint64(65536));
        QCOMPARE(volumeFromPercent(50), qint64(32768));
        QCOMPARE(volumeFromPercent(150), qint64(98304));
        QCOMPARE(volumeFromPercent(200), qint64(131072));
        QCOMPARE(volumeFromPercent(250), qint64(131072));
        QCOMPARE(volumeFromPercent(-4), qint64(0));
        for (int percent = 0; percent <= 200; ++percent) {
            QCOMPARE(percentFromVolume(volumeFromPercent(percent)), percent);
        }
    }

    void aWheelNotchIsFivePercent()
    {
        VolumeStepper stepper;
        QCOMPARE(stepper.add(VolumeStepper::Wheel, 120), 5);
        QCOMPARE(stepper.add(VolumeStepper::Wheel, -120), -5);
        QCOMPARE(stepper.add(VolumeStepper::Wheel, 240), 10);
    }

    void smallWheelMovementsAddUp()
    {
        // A wheel that turns in sixteenths of a notch (high resolution).
        VolumeStepper stepper;
        int total = 0;
        for (int i = 0; i < 16; ++i) {
            total += stepper.add(VolumeStepper::Wheel, 7.5);
        }
        QCOMPARE(total, 5);
    }

    void aTouchpadCountsPixels()
    {
        VolumeStepper stepper;
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 4), 0);
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 4), 0);
        // 12 pixels in all: one percent, and two pixels are left.
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 4), 1);
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 9), 1);
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 300), 30);
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 100000), 100);
    }

    void turningBackAtOnceTurnsBack()
    {
        VolumeStepper stepper;
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 9), 0);
        // The nine pixels up do not hold the swipe back down.
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, -10), -1);
        // Nor does a wheel's rest carry into the touchpad.
        QCOMPARE(stepper.add(VolumeStepper::Wheel, 60), 2);
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 5), 0);
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 5), 1);
    }

    void resetForgetsTheRest()
    {
        VolumeStepper stepper;
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 9), 0);
        stepper.reset();
        QCOMPARE(stepper.add(VolumeStepper::Touchpad, 1), 0);
        QCOMPARE(stepper.add(VolumeStepper::Wheel, 0), 0);
    }

    void levelsStayInRange()
    {
        QCOMPARE(stepped(50, 5), 55);
        QCOMPARE(stepped(98, 5), 100);
        QCOMPARE(stepped(2, -5), 0);
        QCOMPARE(stepped(0, -1), 0);
        QCOMPARE(stepped(100, 1), 100);
        // A level set above 100 in the Control Center: the wheel can lower
        // it, and cannot raise it.
        QCOMPARE(stepped(150, -5), 145);
        QCOMPARE(stepped(150, 5), 150);
        QCOMPARE(stepped(200, 5), 200);
        QCOMPARE(stepped(104, -10), 94);
    }
};

QTEST_GUILESS_MAIN(AppAudioMatchTest)
#include "appaudiomatchtest.moc"
