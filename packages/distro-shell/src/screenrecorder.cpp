/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "screenrecorder.h"

#include "capturewatcher.h"

#include <KIO/OpenFileManagerWindowJob>
#include <KIO/OpenUrlJob>
#include <KLocalizedString>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTimer>
#include <QUrl>

#include <csignal>
#include <cstdio>
#include <sys/prctl.h>

using namespace Qt::StringLiterals;

namespace
{
// The wait between the bar closing and the recording: the bar's exit
// animation must be gone from the screen.
constexpr int startDelayMs = 450;
// How long the sound recorder may take to close its file.
constexpr int soundStopTimeoutMs = 5000;
// A later start than this is a wrong measure, not a delay.
constexpr qint64 largestSoundDelayMs = 3000;

const QString notificationService = u"org.freedesktop.Notifications"_s;
const QString notificationPath = u"/org/freedesktop/Notifications"_s;

QString recordingsDirectory()
{
    QString videos = QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);
    if (videos.isEmpty()) {
        videos = QDir::homePath() + u"/Videos"_s;
    }
    return videos + u"/Screencasts"_s;
}
}

ScreenRecorder::ScreenRecorder(CaptureWatcher *capture, MicrophoneName microphone, QObject *parent)
    : QObject(parent)
    , m_capture(capture)
    , m_microphoneName(std::move(microphone))
    , m_soundAvailable(!QStandardPaths::findExecutable(u"ffmpeg"_s).isEmpty())
{
    connect(m_capture, &CaptureWatcher::changed, this, &ScreenRecorder::captureChanged);
    QDBusConnection::sessionBus().connect(notificationService, notificationPath, notificationService, u"ActionInvoked"_s, this,
                                          SLOT(onActionInvoked(uint, QString)));
}

ScreenRecorder::~ScreenRecorder()
{
    // The microphone is never left recording behind the shell.
    for (QProcess *process : {m_sound, m_combine}) {
        if (process) {
            process->disconnect(this);
            process->terminate();
            if (!process->waitForFinished(1000)) {
                process->kill();
                process->waitForFinished(1000);
            }
        }
    }
    if (m_video) {
        m_video->disconnect(this);
    }
}

bool ScreenRecorder::busy() const
{
    return m_busy;
}

bool ScreenRecorder::soundAvailable() const
{
    return m_soundAvailable;
}

bool ScreenRecorder::microphoneAvailable() const
{
    return m_soundAvailable && m_microphoneName && !m_microphoneName().isEmpty();
}

qint64 ScreenRecorder::soundProcessId() const
{
    return m_soundProcessId;
}

QString ScreenRecorder::systemSoundClientName()
{
    return u"@DISTRO_ID@-system-audio-recorder"_s;
}

QString ScreenRecorder::microphoneClientName()
{
    // The microphone warning shows it: "Screen Recording is using your
    // microphone".
    return i18nc("@title the application recording from the microphone", "Screen Recording");
}

QString ScreenRecorder::recordingPath(const QString &directory, const QDateTime &when)
{
    const QString stamp = when.toString(u"yyyyMMdd_HHmmss"_s);
    QString path = u"%1/Screencast_%2.webm"_s.arg(directory, stamp);
    for (int n = 1; QFileInfo::exists(path); ++n) {
        path = u"%1/Screencast_%2-%3.webm"_s.arg(directory, stamp).arg(n);
    }
    return path;
}

QStringList ScreenRecorder::videoArguments(const QString &mode, const QString &path)
{
    QString record;
    if (mode == u"area"_s) {
        record = u"region"_s;
    } else if (mode == u"window"_s) {
        record = u"window"_s;
    } else if (mode == u"screen"_s) {
        record = u"screen"_s;
    } else {
        return {};
    }
    // A new instance is not reachable over D-Bus and quits once the file is
    // written. In background mode the pointer is in the video only with
    // --pointer, and the .webm ending chooses the format.
    return {u"--new-instance"_s, u"--background"_s, u"--nonotify"_s, u"--pointer"_s, u"--record"_s, record, u"--output"_s, path};
}

QStringList ScreenRecorder::soundArguments(bool systemSound, const QString &microphone, const QString &path)
{
    QStringList inputs;
    int count = 0;
    const auto addInput = [&](const QString &clientName, const QString &source) {
        inputs << u"-thread_queue_size"_s << u"1024"_s << u"-f"_s << u"pulse"_s << u"-name"_s << clientName << u"-i"_s << source;
        ++count;
    };
    if (systemSound) {
        // What the default output plays.
        addInput(systemSoundClientName(), u"@DEFAULT_MONITOR@"_s);
    }
    if (!microphone.isEmpty()) {
        addInput(microphoneClientName(), microphone);
    }
    if (count == 0) {
        return {};
    }
    QStringList arguments{u"-nostdin"_s, u"-hide_banner"_s, u"-loglevel"_s, u"error"_s, u"-stats_period"_s, u"0.2"_s, u"-progress"_s, u"pipe:1"_s};
    arguments += inputs;
    if (count == 2) {
        arguments << u"-filter_complex"_s << u"[0:a][1:a]amix=inputs=2:duration=longest:normalize=0[sound]"_s << u"-map"_s << u"[sound]"_s;
    } else {
        arguments << u"-map"_s << u"0:a:0"_s;
    }
    arguments << u"-c:a"_s << u"libopus"_s << u"-b:a"_s << u"160k"_s << u"-f"_s << u"matroska"_s << u"-y"_s << path;
    return arguments;
}

QStringList ScreenRecorder::combineArguments(const QString &video, const QString &sound, qint64 delayMs, const QString &output)
{
    // No -shortest: the video has a frame only when the screen changes, so
    // it can end before what is said over a still picture.
    return {u"-nostdin"_s, u"-hide_banner"_s, u"-loglevel"_s, u"error"_s,
            u"-i"_s,       video,
            u"-itsoffset"_s, QString::number(qBound<qint64>(0, delayMs, largestSoundDelayMs) / 1000.0, 'f', 3),
            u"-i"_s,       sound,
            u"-map"_s,     u"0:v:0"_s,
            u"-map"_s,     u"1:a:0"_s,
            u"-c"_s,       u"copy"_s,
            u"-f"_s,       u"webm"_s,
            u"-y"_s,       output};
}

void ScreenRecorder::start(const QString &mode, bool systemSound, bool microphone)
{
    if (m_busy || m_capture->recording()) {
        return;
    }
    const QString directory = recordingsDirectory();
    const bool folder = QDir().mkpath(directory);
    const QString path = recordingPath(directory, QDateTime::currentDateTime());
    const QStringList arguments = videoArguments(mode, path);
    if (arguments.isEmpty()) {
        return;
    }
    if (!folder) {
        notify(i18nc("@title notification", "The screen wasn't recorded"),
               i18nc("@info notification", "The Videos folder could not be used. Check that the disk has free space, then try again."), QString());
        return;
    }
    reset();
    m_path = path;
    m_wantSystemSound = systemSound && m_soundAvailable;
    m_wantMicrophone = microphone && m_soundAvailable;
    m_busy = true;
    Q_EMIT busyChanged();
    QTimer::singleShot(startDelayMs, this, [this, arguments] {
        if (m_cancelled) {
            reset();
        } else {
            startVideo(arguments);
        }
    });
}

void ScreenRecorder::startVideo(const QStringList &arguments)
{
    m_video = new QProcess(this);
    m_video->setStandardOutputFile(QProcess::nullDevice());
    m_video->setStandardErrorFile(QProcess::nullDevice());
    const auto ended = [this](bool crashed) {
        m_video->disconnect(this);
        m_video->deleteLater();
        m_video = nullptr;
        m_videoDone = true;
        m_videoCrashed = crashed;
        stopSound();
        finishIfDone();
    };
    connect(m_video, &QProcess::finished, this, [ended](int exitCode, QProcess::ExitStatus status) {
        ended(status != QProcess::NormalExit || exitCode != 0);
    });
    connect(m_video, &QProcess::errorOccurred, this, [ended](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            ended(true);
        }
    });
    m_video->start(u"spectacle"_s, arguments);
}

void ScreenRecorder::captureChanged()
{
    if (!m_video) {
        return;
    }
    if (m_capture->recording()) {
        if (!m_started) {
            // The area, window or screen is chosen: the sound starts now,
            // not while the user was choosing.
            m_started = true;
            m_videoClock.start();
            startSound();
        }
    } else if (m_started) {
        stopSound();
    }
}

void ScreenRecorder::startSound()
{
    if (!m_wantSystemSound && !m_wantMicrophone) {
        return;
    }
    const QString microphone = m_wantMicrophone && m_microphoneName ? m_microphoneName() : QString();
    if (m_wantMicrophone && microphone.isEmpty()) {
        m_soundFailed = true;
    }
    // In the session's private memory folder: nothing of it stays behind.
    const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    m_soundDirectory = std::make_unique<QTemporaryDir>(runtime + u"/@DISTRO_ID@-recording-XXXXXX"_s);
    m_soundPath = m_soundDirectory->filePath(u"sound.mka"_s);
    const QStringList arguments = soundArguments(m_wantSystemSound, microphone, m_soundPath);
    if (arguments.isEmpty() || !m_soundDirectory->isValid()) {
        m_soundFailed = true;
        notify(i18nc("@title notification", "Sound isn't being recorded"),
               i18nc("@info notification", "The picture is still being recorded. Stop, check Sound in Settings, then record again."), QString());
        return;
    }

    m_sound = new QProcess(this);
    // It ends with the shell, even when the shell ends badly.
    m_sound->setChildProcessModifier([] {
        ::prctl(PR_SET_PDEATHSIG, SIGTERM);
    });
    m_sound->setStandardErrorFile(QProcess::nullDevice());
    const auto ended = [this] {
        m_sound->disconnect(this);
        m_sound->deleteLater();
        m_sound = nullptr;
        if (!m_soundStopRequested) {
            // It ended by itself, in the middle of the recording.
            m_soundFailed = true;
            notify(i18nc("@title notification", "Sound isn't being recorded"),
                   i18nc("@info notification", "The picture is still being recorded. Stop, check Sound in Settings, then record again."), QString());
        }
        finishIfDone();
    };
    connect(m_sound, &QProcess::readyReadStandardOutput, this, &ScreenRecorder::readSoundProgress);
    connect(m_sound, &QProcess::finished, this, ended);
    connect(m_sound, &QProcess::errorOccurred, this, [ended](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            ended();
        }
    });
    connect(m_sound, &QProcess::started, this, [this] {
        m_soundProcessId = m_sound->processId();
    });
    m_sound->start(u"ffmpeg"_s, arguments);
}

// "out_time_us=" says how much sound is written: taken from the time now,
// it gives when the sound began.
void ScreenRecorder::readSoundProgress()
{
    while (m_sound && m_sound->canReadLine()) {
        const QByteArray line = m_sound->readLine().trimmed();
        if (m_soundDelayMs >= 0 || !line.startsWith("out_time_us=")) {
            continue;
        }
        bool number = false;
        const qint64 written = line.mid(line.indexOf('=') + 1).toLongLong(&number);
        if (number && written > 0) {
            m_soundDelayMs = qBound<qint64>(0, m_videoClock.elapsed() - written / 1000, largestSoundDelayMs);
        }
    }
}

void ScreenRecorder::stopSound()
{
    if (!m_sound || m_soundStopRequested) {
        return;
    }
    m_soundStopRequested = true;
    // SIGTERM: ffmpeg closes its file and ends.
    m_sound->terminate();
    QTimer::singleShot(soundStopTimeoutMs, m_sound, &QProcess::kill);
}

void ScreenRecorder::stop()
{
    // At the user's word the microphone stops, while the video is still
    // being written.
    stopSound();
    m_capture->stopRecording();
}

bool ScreenRecorder::interrupt()
{
    if (m_capture->recording()) {
        stop();
        return true;
    }
    if (m_busy && !m_started && !m_videoDone) {
        m_cancelled = true;
        if (m_video) {
            m_video->terminate();
        }
        return true;
    }
    return false;
}

void ScreenRecorder::finishIfDone()
{
    if (!m_videoDone || m_sound || m_combine) {
        return;
    }
    if (QFileInfo(m_path).size() <= 0) {
        QFile::remove(m_path);
        // A choice given up ends with no file and no error.
        if (!m_cancelled && (m_started || m_videoCrashed)) {
            notify(i18nc("@title notification", "The screen wasn't recorded"),
                   i18nc("@info notification", "Something went wrong while recording. Check that the disk has free space, then try again."), QString());
        }
        reset();
        return;
    }
    if (!m_wantSystemSound && !m_wantMicrophone) {
        finish(false);
    } else if (QFileInfo(m_soundPath).size() > 0) {
        combine();
    } else {
        finish(true);
    }
}

void ScreenRecorder::combine()
{
    const QFileInfo video(m_path);
    // Beside the video, so that taking its place is one step.
    const QString part = u"%1/.%2.part"_s.arg(video.absolutePath(), video.fileName());
    m_combine = new QProcess(this);
    m_combine->setStandardOutputFile(QProcess::nullDevice());
    m_combine->setStandardErrorFile(QProcess::nullDevice());
    const auto ended = [this, part](bool worked) {
        m_combine->disconnect(this);
        m_combine->deleteLater();
        m_combine = nullptr;
        worked = worked && QFileInfo(part).size() > 0
            && std::rename(QFile::encodeName(part).constData(), QFile::encodeName(m_path).constData()) == 0;
        if (!worked) {
            // The video stays as Spectacle wrote it, without sound.
            QFile::remove(part);
        }
        finish(!worked || m_soundFailed);
    };
    connect(m_combine, &QProcess::finished, this, [ended](int exitCode, QProcess::ExitStatus status) {
        ended(status == QProcess::NormalExit && exitCode == 0);
    });
    connect(m_combine, &QProcess::errorOccurred, this, [ended](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            ended(false);
        }
    });
    m_combine->start(u"ffmpeg"_s, combineArguments(m_path, m_soundPath, m_soundDelayMs, part));
}

void ScreenRecorder::finish(bool soundMissing)
{
    const QString name = QFileInfo(m_path).fileName();
    const QString body = soundMissing
        ? i18nc("@info notification, %1 is the file name", "%1 was saved in the Screencasts folder in Videos. Some or all of the sound is missing.", name)
        : i18nc("@info notification, %1 is the file name", "%1 was saved in the Screencasts folder in Videos.", name);
    notify(i18nc("@title notification", "Screen recording saved"), body, m_path);
    reset();
}

void ScreenRecorder::reset()
{
    m_soundDirectory.reset();
    m_soundPath.clear();
    m_path.clear();
    m_wantSystemSound = false;
    m_wantMicrophone = false;
    m_started = false;
    m_cancelled = false;
    m_videoDone = false;
    m_videoCrashed = false;
    m_soundStopRequested = false;
    m_soundFailed = false;
    m_soundDelayMs = -1;
    if (m_busy) {
        m_busy = false;
        Q_EMIT busyChanged();
    }
}

// The notification server is our own process. With a file, the
// notification offers to open it and to show it in Files.
void ScreenRecorder::notify(const QString &title, const QString &body, const QString &file)
{
    auto message = QDBusMessage::createMethodCall(notificationService, notificationPath, notificationService, u"Notify"_s);
    QStringList actions;
    if (!file.isEmpty()) {
        actions = {u"default"_s, i18nc("@action:button", "Open"),
                   u"open"_s,    i18nc("@action:button", "Open"),
                   u"show"_s,    i18nc("@action:button", "Show in Files")};
    }
    message.setArguments({
        i18nc("@title the application sending the notification", "Screen Recording"),
        uint(0),
        file.isEmpty() ? u"dialog-warning"_s : u"video-x-generic"_s,
        title,
        body,
        actions,
        QVariantMap{{u"desktop-entry"_s, u"@DISTRO_ID@-shell"_s}, {u"urgency"_s, QVariant::fromValue(uchar(1))}},
        int(-1),
    });
    // Asynchronous: the notification server is this process.
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, file](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusPendingReply<uint> reply = *call;
        if (!reply.isError() && !file.isEmpty()) {
            m_notified.insert(reply.value(), file);
        }
    });
}

void ScreenRecorder::onActionInvoked(uint id, const QString &action)
{
    const QString file = m_notified.value(id);
    if (file.isEmpty()) {
        return;
    }
    const QUrl url = QUrl::fromLocalFile(file);
    if (action == u"show"_s) {
        KIO::highlightInFileManager({url});
    } else if (action == u"open"_s || action == u"default"_s) {
        auto *job = new KIO::OpenUrlJob(url);
        job->start();
    }
}
