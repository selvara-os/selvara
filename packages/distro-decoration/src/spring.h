// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <chrono>

namespace Selvara
{

/**
 * A damped spring between a value and its target, in the terms of the
 * design's spring presets (docs/beta1-spec.md 7.2): the response is the
 * period of the undamped spring in seconds, the damping a ratio (1 settles
 * without overshoot). For a unit mass that is a stiffness of
 * (2 pi / response)^2 and a damping coefficient of 4 pi damping / response.
 *
 * The motion is solved in closed form from the moment it was let go, so
 * the value at any presentation time is exact whatever the frame rate, and
 * a new target continues from the current value and velocity. The same
 * solution drives the window motion (packages/distro-window-motion) and
 * the springs of the shell (packages/distro-design).
 */
class Spring
{
public:
    Spring(double response, double damping);

    void setResponse(double response);

    /**
     * Starts moving from @p value with @p velocity (units per second)
     * towards @p target. The motion starts at the first presentation time
     * given to update().
     */
    void start(double value, double velocity, double target);

    /**
     * Moves the spring to @p presentTime; returns the value there.
     */
    double update(std::chrono::milliseconds presentTime);

    double value() const;
    double velocity() const;
    double target() const;
    bool isSettled() const;

private:
    void solve(double elapsed, double &offset, double &velocity) const;

    double m_response;
    double m_damping;
    double m_target = 0;
    double m_startOffset = 0;
    double m_startVelocity = 0;
    double m_value = 0;
    double m_velocity = 0;
    std::chrono::milliseconds m_startTime{0};
    bool m_started = false;
    bool m_settled = true;
};

} // namespace Selvara
