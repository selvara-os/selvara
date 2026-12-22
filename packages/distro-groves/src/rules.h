/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QString>

// What an app is doing right now, as far as the system can see it.
struct Activity {
    bool keepRunning = false; // the user marked the app "keep running"
    bool capturing = false; // a running PipeWire capture stream: a call, a camera, screen sharing
    bool playingAudio = false; // a running PipeWire playback stream
    bool network = false; // a TCP connection moved data in the last moments
    bool disk = false; // the app writes to disk at download speed
};

namespace Rules
{
// Why an app of an inactive Grove stays awake, most important first.
enum class Reason {
    None, // nothing: the app goes to sleep
    KeepRunning,
    Call,
    Audio,
    Network,
    Disk,
};

// How long a TCP connection counts as moving data after its last packet.
inline constexpr unsigned networkWindowMs = 2000;
// The first look at disk writes, before an app goes to sleep.
inline constexpr unsigned diskWindowMs = 500;
// Writing faster than this counts as downloading (bytes per second).
inline constexpr quint64 diskBytesPerSecond = 256 * 1024;
// How often an app kept awake is looked at again.
inline constexpr unsigned recheckMs = 5000;

Reason reason(const Activity &activity);

// The word for a reason on D-Bus and in the logs.
QString name(Reason reason);

// True when the disk writes measured over an interval are a download.
bool isDownloadRate(quint64 bytes, qint64 elapsedMs);
}
