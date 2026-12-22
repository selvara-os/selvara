// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "spring.h"

#include <algorithm>
#include <cmath>
#include <numbers>

namespace Selvara
{

namespace
{
// Closer than this to the target, and slower than this, the spring rests.
// The values are fractions of a whole motion (0 to 1).
constexpr double s_restOffset = 0.001;
constexpr double s_restVelocity = 0.01;
}

Spring::Spring(double response, double damping)
    : m_response(std::max(0.01, response))
    , m_damping(std::clamp(damping, 0.05, 1.0))
{
}

void Spring::setResponse(double response)
{
    m_response = std::max(0.01, response);
}

void Spring::start(double value, double velocity, double target)
{
    m_target = target;
    m_value = value;
    m_velocity = velocity;
    m_startOffset = value - target;
    m_startVelocity = velocity;
    m_started = false;
    m_settled = std::abs(m_startOffset) < s_restOffset && std::abs(velocity) < s_restVelocity;
    if (m_settled) {
        m_value = target;
        m_velocity = 0;
    }
}

double Spring::update(std::chrono::milliseconds presentTime)
{
    if (m_settled) {
        return m_value;
    }
    if (!m_started) {
        m_started = true;
        m_startTime = presentTime;
    }
    const double elapsed = std::max<double>(0, (presentTime - m_startTime).count()) / 1000.0;
    double offset = 0;
    double velocity = 0;
    solve(elapsed, offset, velocity);
    m_value = m_target + offset;
    m_velocity = velocity;
    if (std::abs(offset) < s_restOffset && std::abs(velocity) < s_restVelocity) {
        m_value = m_target;
        m_velocity = 0;
        m_settled = true;
    }
    return m_value;
}

double Spring::value() const
{
    return m_value;
}

double Spring::velocity() const
{
    return m_velocity;
}

double Spring::target() const
{
    return m_target;
}

bool Spring::isSettled() const
{
    return m_settled;
}

// The offset from the target and the velocity, elapsed seconds after the
// spring was let go at m_startOffset with m_startVelocity.
void Spring::solve(double elapsed, double &offset, double &velocity) const
{
    const double omega = 2 * std::numbers::pi / m_response;
    const double a = m_startOffset;
    if (m_damping < 1) {
        const double decay = m_damping * omega;
        const double omegaD = omega * std::sqrt(1 - m_damping * m_damping);
        const double b = (m_startVelocity + decay * a) / omegaD;
        const double envelope = std::exp(-decay * elapsed);
        const double c = std::cos(omegaD * elapsed);
        const double s = std::sin(omegaD * elapsed);
        offset = envelope * (a * c + b * s);
        velocity = envelope * ((b * omegaD - decay * a) * c - (a * omegaD + decay * b) * s);
    } else {
        const double b = m_startVelocity + omega * a;
        const double envelope = std::exp(-omega * elapsed);
        offset = envelope * (a + b * elapsed);
        velocity = envelope * (b - omega * (a + b * elapsed));
    }
}

} // namespace Selvara
