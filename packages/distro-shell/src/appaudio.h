/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QList>
#include <QMap>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QThreadPool>
#include <QTimer>
#include <QVariantList>

#include "appaudiomatch.h"
#include "pacedwrite.h"

#include <memory>
#include <utility>

namespace PulseAudioQt
{
class SinkInput;
}

// Whisper (docs/features/whisper.md): the volume, mute and output of one
// application, from its icon in the dock. The streams of sound of the
// sound server (PipeWire through its PulseAudio server, with PulseAudioQt
// as the sound menu and the control center use) are matched to the
// applications of the dock; everything is driven by the server's own
// events, nothing is polled, and nothing here waits for the server.
class AppAudio : public QObject
{
    Q_OBJECT
    // Changes when a stream appears, goes, starts or stops playing, or
    // changes device, and when the applications of the dock change which
    // stream is whose. Bind to it to read playing(), controllable() and
    // the outputs.
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    // Changes with every volume or mute change (many times a second
    // while the wheel turns): only what shows a level binds to it.
    Q_PROPERTY(int levelRevision READ levelRevision NOTIFY levelChanged)

public:
    // recordsPath: where what the user chose is kept (default: the shell's
    // data folder); a test gives its own.
    explicit AppAudio(QObject *parent = nullptr, const QString &recordsPath = {});
    ~AppAudio() override;

    int revision() const
    {
        return m_revision;
    }
    int levelRevision() const
    {
        return m_levelRevision;
    }

    // The applications of the dock: their id, the name people know and
    // the processes of their windows. The dock tells when one appears,
    // changes or goes; an application with no window (a pinned one, or one
    // that keeps playing after its window closed) is told with no
    // processes. Each icon tells for itself (owner): when the bar replaces
    // one icon of an application with another, the old one goes after the
    // new one has come, and must take only its own word with it.
    Q_INVOKABLE void setTask(const QString &appId, const QString &name, const QVariantList &processes, QObject *owner = nullptr);
    Q_INVOKABLE void removeTask(const QString &appId, QObject *owner = nullptr);

    // A stream of this application is playing (not paused) and has been for
    // long enough not to be a notification (playingDelayMs); false as soon
    // as it stops.
    Q_INVOKABLE bool playing(const QString &appId) const;
    // The application has sound whose volume can be changed (playing or
    // paused: a person lowers a player before pressing play).
    Q_INVOKABLE bool controllable(const QString &appId) const;
    // 0 to 200 (above 100 the sound can distort): the loudest of its
    // streams; the level just set while the server's answer is on its way.
    Q_INVOKABLE int volume(const QString &appId) const;
    // Every stream of the application is muted.
    Q_INVOKABLE bool muted(const QString &appId) const;

    // One event of a wheel (device angle units) or of a touchpad (pixels):
    // turns it into steps (AppAudioMatch::VolumeStepper), applies them and
    // returns the level, or -1 when the application has no sound to
    // change. Raising the volume of a muted application unmutes it.
    Q_INVOKABLE int scroll(const QString &appId, bool touchpad, qreal delta);
    // A step of the keyboard or of a menu row, in percent.
    Q_INVOKABLE int step(const QString &appId, int percent);
    Q_INVOKABLE void setVolume(const QString &appId, int percent);
    // The same for a slider: the server is asked no more than every
    // volumeWriteMs, and always for the last level (PacedWrite). Up to 200.
    Q_INVOKABLE void setVolumePaced(const QString &appId, int percent);
    Q_INVOKABLE void toggleMute(const QString &appId);

    // The outputs, as maps with "id", "name" (as people know the device)
    // and "current": this application's sound goes there, by the user's
    // choice. automaticOutput() says the sound follows the system's
    // output.
    Q_INVOKABLE QVariantList outputs(const QString &appId) const;
    Q_INVOKABLE bool automaticOutput(const QString &appId) const;
    Q_INVOKABLE void setOutput(const QString &appId, int sinkId);
    // Back to following the system's output.
    Q_INVOKABLE void useAutomaticOutput(const QString &appId);

    // The applications of the dock that have sound to control, for the
    // Activity Island's volume mixer (ADR-0498): maps with "appId",
    // "name" and "playing", in the dock's order of names. Bind to
    // revision.
    Q_INVOKABLE QVariantList soundApps() const;

    // The choices kept for an application, for tests and for a future
    // reset: volume (-1 when never set), muted, output (the device's
    // name, empty when automatic).
    QVariantMap record(const QString &appId) const;

Q_SIGNALS:
    void changed();
    void levelChanged();

private:
    struct Tracked {
        QPointer<PulseAudioQt::SinkInput> input;
        AppAudioMatch::StreamIdentity identity;
        // The application (normalised id) this stream is matched to.
        QString appId;
        bool applied = false;
        // When it last started to sound (m_clock), -1 while paused.
        qint64 soundingSince = -1;
    };
    struct Record {
        int volume = -1;
        bool muted = false;
        QString output;
        bool isDefault() const
        {
            return volume < 0 && !muted && output.isEmpty();
        }
    };
    // What was just asked, until the server has answered.
    struct Pending {
        int volume = -1;
        int muted = -1;
        qint64 until = 0;
    };

    void addStream(PulseAudioQt::SinkInput *input);
    void removeStream(PulseAudioQt::SinkInput *input);
    AppAudioMatch::StreamIdentity identify(PulseAudioQt::SinkInput *input) const;
    void reconcile();
    // Wakes when the next stream has sounded long enough, and says so.
    void scheduleSounding();
    void applyRemembered(const Tracked &stream, const Record &record);
    QList<Tracked *> matched(const QString &appId, bool onlyControllable) const;
    void setPending(const QString &appId, int volume, int muted);
    void remember(const QString &appId, const std::function<void(Record &)> &change);
    void bump();
    void bumpLevel();

    void load();
    void scheduleSave();
    void save();
    QByteArray serialise() const;
    void write(const QByteArray &data);

    QHash<PulseAudioQt::SinkInput *, Tracked> m_streams;
    // One application as its icons told it, joined.
    void joinOwners(const QString &key);

    QMap<QString, AppAudioMatch::TaskIdentity> m_tasks;
    QMap<QString, QList<std::pair<QObject *, AppAudioMatch::TaskIdentity>>> m_owners;
    QHash<QString, Record> m_records;
    // Oldest first, to keep the file to a fixed number of applications.
    QStringList m_recordOrder;
    QHash<QString, Pending> m_pending;
    // One for each application whose slider is being dragged.
    QHash<QString, std::shared_ptr<PacedWrite>> m_paced;
    struct Wheel {
        AppAudioMatch::VolumeStepper stepper;
        qint64 last = 0;
    };
    QHash<QString, Wheel> m_wheels;
    QElapsedTimer m_clock;
    QTimer m_soundTimer;
    QTimer m_saveTimer;
    QThreadPool m_writer;
    QString m_path;
    bool m_dirty = false;
    int m_revision = 0;
    int m_levelRevision = 0;
};
