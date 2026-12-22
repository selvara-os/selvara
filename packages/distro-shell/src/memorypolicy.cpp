/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "memorypolicy.h"

#include <algorithm>

qint64 MemoryPolicy::wait(const MemorySample &sample) const
{
    qint64 shortest = -1;
    const auto consider = [&shortest](bool holds, qint64 ms) {
        if (holds && (shortest < 0 || ms < shortest)) {
            shortest = ms;
        }
    };
    consider(sample.someAvg10 >= warnSome, warnSomeAfterMs);
    consider(sample.fullAvg10 >= warnFull, warnFullAfterMs);
    consider(sample.available <= warnAvailable && sample.swapUsed >= warnSwapUsed, warnLowMemoryAfterMs);
    return shortest;
}

bool MemoryPolicy::worse(const MemorySample &sample) const
{
    return sample.fullAvg10 >= worseFull || sample.available <= worseAvailable;
}

bool MemoryPolicy::idle(const MemorySample &sample) const
{
    return !m_warned && m_elevatedSince < 0 && sample.fullAvg10 < calmPressure && sample.someAvg10 < calmPressure * 2 && sample.available > calmAvailable;
}

MemoryPolicy::Action MemoryPolicy::update(const MemorySample &sample)
{
    const qint64 now = sample.timeMs;
    const qint64 needed = wait(sample);

    if (m_warned) {
        // Calm again after a while: the next shortage may warn again.
        if (sample.fullAvg10 < calmPressure && sample.someAvg10 < calmPressure * 2 && sample.available > calmAvailable) {
            if (m_calmSince < 0) {
                m_calmSince = now;
            }
            if (now - m_calmSince >= calmAfterMs) {
                m_warned = false;
                m_elevatedSince = -1;
                m_calmSince = -1;
            }
        } else {
            m_calmSince = -1;
        }
        // Still short, and worse than before: ask again sooner.
        if (!m_warned || !worse(sample) || now - m_lastWarn < rewarnWorseAfterMs) {
            return Action::None;
        }
        m_lastWarn = now;
        return Action::Warn;
    }

    if (needed < 0) {
        m_elevatedSince = -1;
        return Action::None;
    }
    if (m_elevatedSince < 0) {
        m_elevatedSince = now;
    }
    if (now - m_elevatedSince < needed || (m_lastWarn >= 0 && now - m_lastWarn < rewarnAfterMs)) {
        return Action::None;
    }
    m_warned = true;
    m_lastWarn = now;
    m_calmSince = -1;
    return Action::Warn;
}
