/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QString>
#include <QVariantMap>

#include <functional>

// The rules of Whisper (the volume of one application from its dock icon,
// docs/features/whisper.md) that need no sound server: which application
// a stream of sound belongs to, and how the turn of a wheel or the swipe of
// two fingers becomes a step of the volume. Kept apart from PulseAudioQt so
// that unit tests run them with plain data.
namespace AppAudioMatch
{

// What a stream of sound says about the application that plays it
// (the PulseAudio properties pipewire-pulse passes on).
struct StreamIdentity {
    // The process the stream's client says it is (application.process.id),
    // and that process followed up through its parents, itself first.
    QList<qint64> processes;
    // application.id, or the app id the portal gives a sandboxed client.
    QString appId;
    // application.process.binary, application.icon_name and application.name.
    QString binary;
    QString iconName;
    QString name;
    // The unit of the process's control group, "app-....scope" or
    // "app-....service", or empty (the last part of its path).
    QString unit;
    // media.role: "event" and "a11y" are the system's own sounds.
    QString role;
};

// One application of the dock: its desktop file's id, the name people know,
// and the processes of its windows.
struct TaskIdentity {
    QString appId;
    QString name;
    QList<qint64> processes;
};

// How far a stream and an application agree, 0 for not at all. Each kind of
// agreement has its own score so that a strong one always wins over a weak
// one on another application.
enum Score {
    None = 0,
    SameName = 30,
    SameBinary = 40,
    SameIcon = 50,
    SameProcess = 80,
    SameUnit = 90,
    SameAppId = 100,
};
int score(const TaskIdentity &task, const StreamIdentity &stream);

// The task a stream belongs to: its index in tasks, or -1 when no task
// agrees with it or the best two agree equally and are different (then the
// sound is nobody's).
int bestTask(const QList<TaskIdentity> &tasks, const StreamIdentity &stream);

// "org.mozilla.Firefox.desktop" and "org.mozilla.firefox" are one id.
QString normalizeAppId(const QString &id);

// The unit of a control group path as /proc/<pid>/cgroup writes it
// ("0::/user.slice/.../app-org.mozilla.firefox-1234.scope"): the last
// segment when it is an application unit, otherwise empty.
QString applicationUnit(const QString &cgroupFileContent);

// Whether the unit "app-[launcher-]<id>[@random|-random].(scope|service)"
// belongs to this application id. The dash of an id is written \x2d in
// unit names (systemd's XDG desktop application units).
bool unitHasAppId(const QString &unit, const QString &appId);

// The process and its parents, itself first, to at most `depth` entries;
// parentOf returns 0 when it does not know (the end of the chain).
QList<qint64> ancestry(qint64 pid, const std::function<qint64(qint64)> &parentOf, int depth = 8);

// The parent of a process as /proc/<pid>/stat gives it, or 0.
qint64 parentFromStat(const QByteArray &stat);

// A stream that belongs to the user's music, films and calls, not one of
// the system's own sounds (alerts, notifications and accessibility).
bool isMediaStream(const StreamIdentity &stream);

// How long a stream has to sound before the bar says that its application
// is playing. Many applications give no role, and a notification of theirs
// is told from music only by how short it is; one that says it is music, a
// film or a call is believed almost at once.
qint64 playingDelayMs(const QString &role);

// The normal volume is 100 percent; one application may be raised to twice
// that (the Control Center's app mixer), which can distort. The taskbar's
// wheel stops at the normal volume.
constexpr int normalVolumePercent = 100;
constexpr int maxVolumePercent = 200;

// Volume as percent of the normal volume (0 to 200) and the sound server's
// number for it (65536 is 100 percent), clamped.
int percentFromVolume(qint64 volume);
qint64 volumeFromPercent(int percent);

// The turns of a wheel and the swipes of a touchpad as steps of volume.
// A notch of a wheel (120 units of angle) is five percent; a touchpad's
// pixels count one percent for ten pixels. What is left over from one event
// is added to the next, so slow, small movements still move the volume and
// a hard flick moves it far.
class VolumeStepper
{
public:
    enum Device { Wheel, Touchpad };

    // Adds one event; returns the whole percent steps to apply now (signed:
    // up is positive). delta is the angle units for a wheel and the pixels
    // for a touchpad, in the direction the user's own scroll setting gives.
    int add(Device device, qreal delta);
    // Forgets what is left over (a pause between two movements).
    void reset();

    static constexpr int wheelNotch = 120;
    static constexpr int wheelPercentPerNotch = 5;
    static constexpr int touchpadPixelsPerPercent = 10;

private:
    qreal m_rest = 0;
    Device m_device = Wheel;
};

// The new level after steps, clamped to 0 to 100; a level already above 100
// (set in the Control Center) may go down or stay, but a step never raises it.
int stepped(int percent, int steps);

} // namespace AppAudioMatch
