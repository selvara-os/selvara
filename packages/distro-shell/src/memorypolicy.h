/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QtGlobal>

// When the shell speaks up about memory (Nightly 3, Block 2 item 3; Canopy
// Beta 1: it never closes an application by itself, ADR-0173). Pure logic, no
// clock and no files: MemoryGuard feeds it one sample after another and does
// what it answers.
//
// The shell only ever asks: when memory is really short the "Your computer is
// running out of memory" window opens with the applications and what each
// uses, and the user chooses what to close. Nothing is closed for them.
// systemd-oomd stays below, as the last resort of a machine that is frozen
// (pressure over 95% for 60 s, 50-@DISTRO_ID@-oomd-*.conf, ADR-0173).
//
// Opens when one of:
//   - memory is nearly gone: MemAvailable at or under 6% of the memory and
//     the swap at least 85% used, for 5 s. On 4 GB that is 245 MB left, on
//     32 GB 1.9 GB; swap is counted as a share, so it scales with the size.
//   - every task stalls on memory: the "full" avg10 of the session's memory
//     pressure at 25% or more for 5 s (what oomd compares, so the window
//     always comes well before it).
//   - the session waits on memory a good part of the time: "some" avg10 at
//     40% or more for 10 s.
// Not again for 5 minutes, unless it got worse (full avg10 at 50% or more,
// or under 3% of the memory available) and 90 s have passed.
struct MemorySample {
    qint64 timeMs = 0;
    double someAvg10 = 0; // percent of the last 10 s that some task stalled on memory
    double fullAvg10 = 0; // percent of the last 10 s that every task stalled on memory
    double available = 1; // MemAvailable / MemTotal
    double swapUsed = 0; // (SwapTotal - SwapFree) / SwapTotal, 0 without swap
};

class MemoryPolicy
{
public:
    enum class Action { None, Warn };

    // The thresholds are fields so that the test can check the rules, not
    // the numbers; the defaults are the shipped ones.
    qreal warnSome = 40; // percent
    qint64 warnSomeAfterMs = 10000;
    qreal warnFull = 25; // percent
    qint64 warnFullAfterMs = 5000;
    qreal warnAvailable = 0.06; // little memory left ...
    qreal warnSwapUsed = 0.85; // ... and the swap nearly used
    qint64 warnLowMemoryAfterMs = 5000;
    qint64 rewarnAfterMs = 300000; // between two warnings
    qint64 rewarnWorseAfterMs = 90000; // ... when it got worse
    qreal worseFull = 50; // percent
    qreal worseAvailable = 0.03;
    qreal calmPressure = 10; // percent: calm again ...
    qreal calmAvailable = 0.15;
    qint64 calmAfterMs = 15000; // ... after this long

    Action update(const MemorySample &sample);

    // Memory is short now (a warning was given and it has not calmed down).
    bool warned() const
    {
        return m_warned;
    }
    // Whether the pressure is back to nothing, so polling can stop.
    bool idle(const MemorySample &sample) const;

private:
    // How long in ms the sample has to hold: 0 when it does not hold at all, -1 for none.
    qint64 wait(const MemorySample &sample) const;
    bool worse(const MemorySample &sample) const;

    bool m_warned = false;
    qint64 m_elevatedSince = -1;
    qint64 m_lastWarn = -1;
    qint64 m_calmSince = -1;
};
