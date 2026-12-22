/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QtGlobal>

// For a moment after a seek a player still reports where it was: the
// scrubber jumped back there and then forward again. A position that cannot
// follow from the seek is not believed during that moment.
namespace SeekHold
{
// How long the old place may still be reported, in milliseconds.
inline constexpr qint64 window = 1500;

inline bool isStale(qreal reported, qreal target, qint64 since)
{
    if (since < 0 || since >= window) {
        return false;
    }
    // From a second before the target to what playing since could add.
    return reported < target - 1.0 || reported > target + 1.0 + since / 1000.0 * 2.0;
}
}
