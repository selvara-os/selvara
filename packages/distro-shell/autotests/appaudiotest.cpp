/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "appaudio.h"

#include <PulseAudioQt/Context>
#include <PulseAudioQt/Server>
#include <PulseAudioQt/Sink>
#include <PulseAudioQt/SinkInput>

#include <QDir>
#include <QFile>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

#include <csignal>
#include <unistd.h>

using namespace Qt::StringLiterals;
using namespace AppAudioMatch;

// Whisper (ADR-0475) against a real sound server: two players that say they
// are two applications, and the dock's calls for one of them. Needs a
// PulseAudio server (PipeWire's, in a session or in tests/whisper/run.sh);
// without one every test is skipped, which is what a package build sees.
class AppAudioTest : public QObject
{
    Q_OBJECT

    QTemporaryDir m_dir;
    QList<QProcess *> m_players;

    QString records() const
    {
        return m_dir.filePath(u"app-audio.json"_s);
    }

    // A stream of sound that says it is an application: pacat with the
    // properties a real application sets.
    QProcess *play(const QString &appId, const QStringList &more = {})
    {
        auto *player = new QProcess(this);
        QStringList args{u"-p"_s, u"--raw"_s, u"--rate=44100"_s, u"--channels=2"_s, u"--format=s16le"_s, u"--client-name=Test %1"_s.arg(appId)};
        if (!appId.isEmpty()) {
            args << u"--property=application.id=%1"_s.arg(appId);
        }
        args << more << u"/dev/zero"_s;
        // A group of its own, so that its children go with it.
        player->setChildProcessModifier([]() {
            setsid();
        });
        player->start(u"pacat"_s, args);
        if (!player->waitForStarted(5000)) {
            qFatal("pacat does not start");
        }
        m_players.append(player);
        return player;
    }

    // The player and what it started; a finished one has no process to signal.
    static void stop(QProcess *player)
    {
        if (player->processId() > 1) {
            ::kill(-pid_t(player->processId()), SIGKILL);
        }
        player->waitForFinished(3000);
    }

    static PulseAudioQt::SinkInput *input(const QString &appId)
    {
        const auto inputs = PulseAudioQt::Context::instance()->sinkInputs();
        for (PulseAudioQt::SinkInput *candidate : inputs) {
            if (candidate->properties().value(u"application.id"_s).toString() == appId) {
                return candidate;
            }
        }
        return nullptr;
    }

    static QList<PulseAudioQt::SinkInput *> inputs(const QString &appId)
    {
        QList<PulseAudioQt::SinkInput *> found;
        const auto all = PulseAudioQt::Context::instance()->sinkInputs();
        for (PulseAudioQt::SinkInput *candidate : all) {
            if (candidate->properties().value(u"application.id"_s).toString() == appId) {
                found.append(candidate);
            }
        }
        return found;
    }

    static PulseAudioQt::Sink *standardSink()
    {
        return PulseAudioQt::Context::instance()->server()->defaultSink();
    }
    static PulseAudioQt::Sink *otherSink()
    {
        const auto sinks = PulseAudioQt::Context::instance()->sinks();
        for (PulseAudioQt::Sink *sink : sinks) {
            if (sink != standardSink()) {
                return sink;
            }
        }
        return nullptr;
    }

private Q_SLOTS:
    void initTestCase()
    {
        const QString socket = qEnvironmentVariable("XDG_RUNTIME_DIR") + u"/pulse/native"_s;
        if (qEnvironmentVariableIsEmpty("PULSE_SERVER") && !QFile::exists(socket)) {
            QSKIP("no sound server: run tests/whisper/run.sh");
        }
        if (QStandardPaths::findExecutable(u"pacat"_s).isEmpty()) {
            QSKIP("pacat (pulseaudio-utils) is needed to play test streams");
        }
        QVERIFY(m_dir.isValid());
        // The server answers a moment after the context is made.
        QTRY_VERIFY_WITH_TIMEOUT(PulseAudioQt::Context::instance()->server()->defaultSink(), 10000);
    }

    void cleanup()
    {
        for (QProcess *player : std::as_const(m_players)) {
            stop(player);
            delete player;
        }
        m_players.clear();
        QFile::remove(records());
        QTRY_COMPARE(PulseAudioQt::Context::instance()->sinkInputs().size(), 0);
    }

    // The wheel over one icon changes that application's stream and no other.
    void scrollingChangesOnlyThatApplication()
    {
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s, two = u"org.example.two"_s;
        play(one);
        play(two);
        QTRY_VERIFY(input(one) && input(two));
        audio.setTask(one, u"One"_s, {});
        audio.setTask(two, u"Two"_s, {});
        QTRY_VERIFY(audio.controllable(one) && audio.controllable(two));
        // A stream the server has just made says 0 for a moment (before its
        // first report of the volume), then the real one.
        QTRY_COMPARE(audio.volume(one), 100);
        QTRY_COMPARE(audio.volume(two), 100);

        // Four notches down: 20 percent.
        for (int i = 0; i < 4; ++i) {
            QCOMPARE(audio.scroll(one, false, -120), 100 - 5 * (i + 1));
        }
        QTRY_COMPARE(input(one)->volume(), volumeFromPercent(80));
        QTest::qWait(400);
        QCOMPARE(input(two)->volume(), volumeFromPercent(100));
        QCOMPARE(audio.volume(two), 100);
        // The server's number, once its answer is in, is what is read.
        QTest::qWait(1000);
        QCOMPARE(audio.volume(one), 80);

        // And up, never past the normal volume.
        audio.scroll(one, false, 120 * 10);
        QTRY_COMPARE(input(one)->volume(), volumeFromPercent(100));
        QCOMPARE(input(two)->volume(), volumeFromPercent(100));
    }

    // The bar replaces an icon: the new one comes before the old one goes.
    // The Control Center's app mixer goes to twice the normal volume (ADR-0935)
    // for one application; the system's own volume stays where it is.
    void anApplicationCanBeRaisedToTwoHundredPercent()
    {
        const QString one = u"org.example.one"_s;
        const qint64 systemVolume = standardSink()->volume();
        const bool systemMuted = standardSink()->isMuted();
        {
            AppAudio audio(nullptr, records());
            play(one);
            QTRY_VERIFY(input(one));
            audio.setTask(one, u"One"_s, {});
            QTRY_VERIFY(audio.controllable(one));
            QTRY_COMPARE(audio.volume(one), 100);

            audio.setVolume(one, 150);
            QTRY_COMPARE(input(one)->volume(), volumeFromPercent(150));
            QCOMPARE(audio.volume(one), 150);
            // Muting keeps the level; the level is not lost by the mute.
            audio.toggleMute(one);
            QTRY_VERIFY(input(one)->isMuted());
            QCOMPARE(input(one)->volume(), volumeFromPercent(150));
            QVERIFY(audio.muted(one));
            QCOMPARE(audio.volume(one), 150);
            QCOMPARE(audio.record(one).value(u"volume"_s).toInt(), 150);
            QVERIFY(audio.record(one).value(u"muted"_s).toBool());
            audio.toggleMute(one);
            QTRY_VERIFY(!input(one)->isMuted());
            QCOMPARE(input(one)->volume(), volumeFromPercent(150));

            // Past the end and below the start the level is held.
            audio.setVolume(one, 500);
            QTRY_COMPARE(input(one)->volume(), volumeFromPercent(200));
            QCOMPARE(audio.volume(one), 200);
            audio.setVolume(one, -20);
            QTRY_COMPARE(input(one)->volume(), qint64(0));

            // A slider's writes: the last one always arrives.
            for (int level = 100; level <= 180; level += 10) {
                audio.setVolumePaced(one, level);
            }
            QTRY_COMPARE_WITH_TIMEOUT(input(one)->volume(), volumeFromPercent(180), 3000);

            // The wheel lowers a level above 100 and never raises it.
            audio.setVolume(one, 150);
            QTRY_COMPARE(input(one)->volume(), volumeFromPercent(150));
            QTest::qWait(900);
            QCOMPARE(audio.scroll(one, false, 120), 150);
            QCOMPARE(audio.scroll(one, false, -120), 145);
            QTRY_COMPARE(input(one)->volume(), volumeFromPercent(145));
            audio.setVolume(one, 170);
            QTest::qWait(1200);
        }
        // What was chosen above 100 is kept in the records and loaded again.
        {
            AppAudio audio(nullptr, records());
            QCOMPARE(audio.record(one).value(u"volume"_s).toInt(), 170);
        }
        QCOMPARE(standardSink()->volume(), systemVolume);
        QCOMPARE(standardSink()->isMuted(), systemMuted);
    }

    void aReplacedIconKeepsItsSound()
    {
        AppAudio audio(nullptr, records());
        const QString app = u"org.example.replaced"_s;
        play(app);
        QTRY_VERIFY(input(app));
        QObject before, after;
        audio.setTask(app, u"Replaced"_s, {}, &before);
        QTRY_VERIFY(audio.playing(app));
        audio.setTask(app, u"Replaced"_s, {}, &after);
        audio.removeTask(app, &before);
        QVERIFY(audio.playing(app));
        audio.removeTask(app, &after);
        QVERIFY(!audio.playing(app));
    }

    void touchpadPixelsMakePercentSteps()
    {
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s;
        play(one);
        QTRY_VERIFY(input(one));
        audio.setTask(one, u"One"_s, {});
        QTRY_VERIFY(audio.controllable(one));
        QTRY_COMPARE(audio.volume(one), 100);
        // 100 pixels is ten percent, in small pieces.
        int level = 100;
        for (int i = 0; i < 20; ++i) {
            level = audio.scroll(one, true, -5);
        }
        QCOMPARE(level, 90);
        QTRY_COMPARE(input(one)->volume(), volumeFromPercent(90));
    }

    void muteChangesOnlyThatApplication()
    {
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s, two = u"org.example.two"_s;
        play(one);
        play(two);
        QTRY_VERIFY(input(one) && input(two));
        audio.setTask(one, u"One"_s, {});
        audio.setTask(two, u"Two"_s, {});
        QTRY_VERIFY(audio.controllable(one) && audio.controllable(two));
        audio.toggleMute(one);
        QVERIFY(audio.muted(one));
        QTRY_VERIFY(input(one)->isMuted());
        QTest::qWait(400);
        QVERIFY(!input(two)->isMuted());
        QVERIFY(!audio.muted(two));
        // Raising the volume of a muted application unmutes it.
        audio.scroll(one, false, 120);
        QVERIFY(!audio.muted(one));
        QTRY_VERIFY(!input(one)->isMuted());
        audio.toggleMute(one);
        audio.toggleMute(one);
        QTRY_VERIFY(!input(one)->isMuted());
    }

    void outputMovesOnlyThatApplication()
    {
        if (!otherSink()) {
            QSKIP("a second output is needed (tests/whisper/run.sh makes one)");
        }
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s, two = u"org.example.two"_s;
        play(one);
        play(two);
        QTRY_VERIFY(input(one) && input(two));
        audio.setTask(one, u"One"_s, {});
        audio.setTask(two, u"Two"_s, {});
        QTRY_VERIFY(audio.controllable(one) && audio.controllable(two));
        const quint32 standard = standardSink()->index();
        const quint32 other = otherSink()->index();
        QVERIFY(audio.automaticOutput(one));

        audio.setOutput(one, int(other));
        QTRY_COMPARE(input(one)->deviceIndex(), other);
        QTest::qWait(400);
        QCOMPARE(input(two)->deviceIndex(), standard);
        QTRY_VERIFY(!audio.automaticOutput(one));
        QVERIFY(audio.automaticOutput(two));
        // The list says where each one goes.
        bool marked = false;
        for (const QVariant &entry : audio.outputs(one)) {
            const QVariantMap output = entry.toMap();
            if (output.value(u"current"_s).toBool()) {
                QCOMPARE(output.value(u"id"_s).toInt(), int(other));
                marked = true;
            }
        }
        QVERIFY(marked);

        // The system's own output changes: the one that was sent away stays.
        PulseAudioQt::Context::instance()->server()->setDefaultSink(otherSink());
        QTest::qWait(500);
        QCOMPARE(input(one)->deviceIndex(), other);
    }

    void automaticOutputFollowsTheSystemAgain()
    {
        if (!otherSink() || QStandardPaths::findExecutable(u"pw-metadata"_s).isEmpty()) {
            QSKIP("a second output and pw-metadata are needed");
        }
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s;
        play(one);
        QTRY_VERIFY(input(one));
        audio.setTask(one, u"One"_s, {});
        QTRY_VERIFY(audio.controllable(one));
        const quint32 standard = standardSink()->index();
        const quint32 other = otherSink()->index();
        audio.setOutput(one, int(other));
        QTRY_COMPARE(input(one)->deviceIndex(), other);
        audio.useAutomaticOutput(one);
        QTRY_COMPARE(input(one)->deviceIndex(), standard);
        QVERIFY(audio.record(one).value(u"output"_s).toString().isEmpty());
        // Now it follows the system's output: change that one.
        PulseAudioQt::Context::instance()->server()->setDefaultSink(otherSink());
        QTRY_COMPARE(input(one)->deviceIndex(), other);
        PulseAudioQt::Context::instance()->server()->setDefaultSink(PulseAudioQt::Context::instance()->sinks().first());
    }

    void whatWasChosenIsAppliedToTheNextStream()
    {
        if (!otherSink()) {
            QSKIP("a second output is needed");
        }
        const QString one = u"org.example.one"_s, two = u"org.example.two"_s;
        const quint32 standard = standardSink()->index();
        const quint32 other = otherSink()->index();
        {
            AppAudio audio(nullptr, records());
            QProcess *player = play(one);
            QTRY_VERIFY(input(one));
            audio.setTask(one, u"One"_s, {});
            QTRY_VERIFY(audio.controllable(one));
            audio.setVolume(one, 30);
            audio.toggleMute(one);
            audio.setOutput(one, int(other));
            QTRY_VERIFY(input(one)->deviceIndex() == other && input(one)->isMuted());
            stop(player);
            QTRY_VERIFY(!input(one));
            QVERIFY(!audio.controllable(one));

            // The same application plays again, and another that was never touched.
            play(one);
            play(two);
            audio.setTask(two, u"Two"_s, {});
            QTRY_VERIFY(input(one) && input(two));
            QTRY_COMPARE(input(one)->volume(), volumeFromPercent(30));
            QTRY_VERIFY(input(one)->isMuted());
            QTRY_COMPARE(input(one)->deviceIndex(), other);
            QTest::qWait(400);
            QCOMPARE(input(two)->volume(), volumeFromPercent(100));
            QVERIFY(!input(two)->isMuted());
            QCOMPARE(input(two)->deviceIndex(), standard);
        }
        // And after the shell restarts: the file has it.
        AppAudio again(nullptr, records());
        const QVariantMap kept = again.record(one);
        QCOMPARE(kept.value(u"volume"_s).toInt(), 30);
        QVERIFY(kept.value(u"muted"_s).toBool());
        QCOMPARE(kept.value(u"output"_s).toString(), otherSink()->name());
        QCOMPARE(again.record(two).value(u"volume"_s).toInt(), -1);
    }

    // An application with two streams (two tabs, two players) is one
    // volume: both follow, and no other application does.
    void severalStreamsOfOneApplicationChangeTogether()
    {
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s, two = u"org.example.two"_s;
        play(one);
        play(one);
        play(two);
        QTRY_COMPARE(inputs(one).size(), 2);
        QTRY_VERIFY(input(two));
        audio.setTask(one, u"One"_s, {});
        audio.setTask(two, u"Two"_s, {});
        QTRY_VERIFY(audio.controllable(one) && audio.controllable(two));
        QTRY_COMPARE(audio.volume(one), 100);
        audio.scroll(one, false, -240);
        QTRY_VERIFY(inputs(one).at(0)->volume() == volumeFromPercent(90) && inputs(one).at(1)->volume() == volumeFromPercent(90));
        QTest::qWait(400);
        QCOMPARE(input(two)->volume(), volumeFromPercent(100));
        audio.toggleMute(one);
        QTRY_VERIFY(inputs(one).at(0)->isMuted() && inputs(one).at(1)->isMuted());
        QVERIFY(!input(two)->isMuted());
    }

    // WirePlumber keeps a stream's volume and device by its role before its
    // application (the file the shell installs turns that off): what was
    // chosen for one player must not reach another that plays music too.
    void aRoleSharedByTwoApplicationsDoesNotShareChoices()
    {
        if (!otherSink()) {
            QSKIP("a second output is needed");
        }
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s, two = u"org.example.two"_s;
        const QString role = u"--property=media.role=music"_s;
        QProcess *player = play(one, {role});
        QTRY_VERIFY(input(one));
        audio.setTask(one, u"One"_s, {});
        QTRY_VERIFY(audio.controllable(one));
        audio.setVolume(one, 40);
        audio.setOutput(one, int(otherSink()->index()));
        QTRY_VERIFY(input(one)->volume() == volumeFromPercent(40) && input(one)->deviceIndex() == otherSink()->index());
        // The server saves what it was told a moment after.
        QTest::qWait(1500);
        stop(player);
        QTRY_VERIFY(!input(one));

        play(two, {role});
        QTRY_VERIFY(input(two));
        QTest::qWait(800);
        QCOMPARE(input(two)->volume(), volumeFromPercent(100));
        QCOMPARE(input(two)->deviceIndex(), standardSink()->index());
    }

    void aStreamNobodyOwnsIsLeftAlone()
    {
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s, stranger = u"org.example.stranger"_s;
        play(one);
        play(stranger);
        QTRY_VERIFY(input(one) && input(stranger));
        audio.setTask(one, u"One"_s, {});
        QTRY_VERIFY(audio.controllable(one));
        QTRY_COMPARE(audio.volume(one), 100);
        QCOMPARE(audio.scroll(stranger, false, -120), -1);
        audio.scroll(one, false, -240);
        QTRY_COMPARE(input(one)->volume(), volumeFromPercent(90));
        QTest::qWait(400);
        QCOMPARE(input(stranger)->volume(), volumeFromPercent(100));
    }

    void theSystemsOwnSoundsAreNotAnApplications()
    {
        AppAudio audio(nullptr, records());
        const QString one = u"org.example.one"_s;
        play(one, {u"--property=media.role=a11y"_s});
        QTRY_VERIFY(input(one));
        audio.setTask(one, u"One"_s, {});
        QTest::qWait(500);
        QVERIFY(!audio.controllable(one));
        QVERIFY(!audio.playing(one));
    }

    void aPlayerWithNoIdIsFoundByItsProcess()
    {
        AppAudio audio(nullptr, records());
        // The window belongs to a shell that started the player, as a
        // browser's window belongs to its main process.
        auto *parent = new QProcess(this);
        parent->setChildProcessModifier([]() {
            setsid();
        });
        parent->start(u"sh"_s, {u"-c"_s, u"pacat -p --raw --rate=44100 --channels=2 --format=s16le --client-name=Child /dev/zero; true"_s});
        QVERIFY(parent->waitForStarted(5000));
        m_players.append(parent);
        QTRY_COMPARE(PulseAudioQt::Context::instance()->sinkInputs().size(), 1);
        const QString app = u"org.example.window"_s;
        audio.setTask(app, u"Window"_s, {QVariant::fromValue<qlonglong>(parent->processId())});
        QTRY_VERIFY(audio.controllable(app));
        QVERIFY(audio.playing(app));
        // Another application's window does not own it.
        audio.setTask(u"org.example.other"_s, u"Other"_s, {QVariant::fromValue<qlonglong>(1234567)});
        QVERIFY(!audio.controllable(u"org.example.other"_s));
    }
};

QTEST_GUILESS_MAIN(AppAudioTest)
#include "appaudiotest.moc"
