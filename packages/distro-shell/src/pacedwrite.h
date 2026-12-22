/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QTimer>

#include <functional>
#include <optional>
#include <utility>

// A value written no more often than once an interval: the first one at
// once, then only the latest of those asked for meanwhile. A slider asks for
// a new value with every movement of the pointer, far faster than the sound
// services answer; each write queued there and the on-screen display ran
// seconds behind the slider.
class PacedWrite
{
public:
    PacedWrite(int interval, std::function<void(int)> write)
        : m_write(std::move(write))
    {
        m_timer.setSingleShot(true);
        m_timer.setInterval(interval);
        QObject::connect(&m_timer, &QTimer::timeout, &m_timer, [this] { elapsed(); });
    }

    void set(int value)
    {
        m_wanted = value;
        if (m_timer.isActive()) {
            m_waiting = true;
            return;
        }
        m_write(value);
        m_timer.start();
    }

    // The value last asked for, until the target has had time to take it.
    std::optional<int> wanted() const
    {
        return m_wanted;
    }

    // Forgets what waits: the target changed.
    void cancel()
    {
        m_timer.stop();
        m_wanted.reset();
        m_waiting = false;
    }

    // Called when the value asked for no longer stands in for the real one.
    std::function<void()> settled;

private:
    void elapsed()
    {
        if (m_waiting) {
            m_waiting = false;
            m_write(*m_wanted);
            m_timer.start();
            return;
        }
        m_wanted.reset();
        if (settled) {
            settled();
        }
    }

    QTimer m_timer;
    std::function<void(int)> m_write;
    std::optional<int> m_wanted;
    bool m_waiting = false;
};
