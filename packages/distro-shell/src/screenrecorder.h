/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDateTime>
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QString>
#include <QStringList>

#include <functional>
#include <memory>

class CaptureWatcher;
class QProcess;
class QTemporaryDir;

// The Record side of the capture bar (Meta+Shift+S). Spectacle records the
// picture, in a process of its own that belongs to the shell, so the end of
// that process means the video is written. Spectacle 6.3 records no sound:
// when the user turns on the system audio or the microphone, one ffmpeg
// process records them through the sound server from the moment the
// recording is seen to start (capturewatcher.h) until it is stopped, and
// the sound is then added to Spectacle's file without encoding the video
// again. With both off, no sound is captured at all.
class ScreenRecorder : public QObject
{
    Q_OBJECT
    // A recording is being prepared, going on or being saved.
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // The program that records sound is installed.
    Q_PROPERTY(bool soundAvailable READ soundAvailable CONSTANT)

public:
    // The sound server's name of the default microphone, empty with none.
    using MicrophoneName = std::function<QString()>;

    ScreenRecorder(CaptureWatcher *capture, MicrophoneName microphone, QObject *parent = nullptr);
    ~ScreenRecorder() override;

    bool busy() const;
    bool soundAvailable() const;
    Q_INVOKABLE bool microphoneAvailable() const;

    // mode is "area", "window" or "screen". The bar has closed by now; the
    // recording starts after a short wait so the bar is not in it.
    Q_INVOKABLE void start(const QString &mode, bool systemSound, bool microphone);
    // Ends the recording and saves it. The sound ends at once.
    void stop();
    // The capture shortcut: ends a screen recording that is going on, or
    // gives up the choice of what to record. False when there was nothing
    // to end.
    bool interrupt();

    // The process that records the sound, the last one when none runs now,
    // 0 before the first; and the names it gives the sound server, by which
    // the microphone warning tells the system audio from the microphone.
    qint64 soundProcessId() const;
    static QString systemSoundClientName();
    static QString microphoneClientName();

    // A free name in directory, as Spectacle names its recordings.
    static QString recordingPath(const QString &directory, const QDateTime &when);
    // Empty when mode is not one of the three.
    static QStringList videoArguments(const QString &mode, const QString &path);
    // Empty when neither source is asked for. microphone is the sound
    // server's name of the source, empty to leave the microphone out.
    static QStringList soundArguments(bool systemSound, const QString &microphone, const QString &path);
    // Adds the sound, which started delayMs after the video, to the video.
    static QStringList combineArguments(const QString &video, const QString &sound, qint64 delayMs, const QString &output);

Q_SIGNALS:
    void busyChanged();

private Q_SLOTS:
    void onActionInvoked(uint id, const QString &action);

private:
    void captureChanged();
    void startVideo(const QStringList &arguments);
    void startSound();
    void stopSound();
    void readSoundProgress();
    void finishIfDone();
    void combine();
    void finish(bool soundMissing);
    void reset();
    void notify(const QString &title, const QString &body, const QString &file);

    CaptureWatcher *m_capture;
    MicrophoneName m_microphoneName;
    bool m_soundAvailable = false;

    bool m_busy = false;
    QString m_path;
    QProcess *m_video = nullptr;
    QProcess *m_sound = nullptr;
    QProcess *m_combine = nullptr;
    std::unique_ptr<QTemporaryDir> m_soundDirectory;
    QString m_soundPath;
    bool m_wantSystemSound = false;
    bool m_wantMicrophone = false;
    // The recording was seen to start.
    bool m_started = false;
    bool m_cancelled = false;
    bool m_videoDone = false;
    bool m_videoCrashed = false;
    bool m_soundStopRequested = false;
    bool m_soundFailed = false;
    // Since the recording was seen to start, and how much later the sound
    // began, -1 while not measured.
    QElapsedTimer m_videoClock;
    qint64 m_soundDelayMs = -1;
    qint64 m_soundProcessId = 0;
    // The files behind the notifications that offer to open them.
    QHash<uint, QString> m_notified;
};
