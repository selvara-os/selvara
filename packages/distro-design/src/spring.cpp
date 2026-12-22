// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "spring.h"

#include "appearance.h"
#include "motionclock.h"

#include <QQmlEngine>

#include <private/qqmlproperty_p.h>

#include <algorithm>
#include <cmath>
#include <numbers>

namespace
{
// The length of the cross-fade that replaces a spring when motion is
// reduced, in seconds.
constexpr double s_fade = 0.15;
}

Spring::Spring(QObject *parent)
    : QObject(parent)
{
}

Spring::~Spring()
{
    if (m_running) {
        MotionClock::instance()->remove(this);
    }
}

SpringPreset *Spring::preset() const
{
    return m_preset;
}

void Spring::setPreset(SpringPreset *preset)
{
    if (m_preset == preset) {
        return;
    }
    m_preset = preset;
    Q_EMIT presetChanged();
}

bool Spring::isRunning() const
{
    return m_running;
}

qreal Spring::velocity() const
{
    return m_velocity;
}

qreal Spring::target() const
{
    return m_target;
}

void Spring::classBegin()
{
}

void Spring::componentComplete()
{
    // The values the bindings give while the component is created are
    // where things start, not movements.
    QMetaObject::invokeMethod(
        this,
        [this] {
            m_ready = true;
        },
        Qt::QueuedConnection);
}

void Spring::setTarget(const QQmlProperty &property)
{
    m_property = property;
    m_value = m_property.read().toDouble();
    m_target = m_value;
}

int Spring::animationLevel() const
{
    if (QQmlEngine *engine = qmlEngine(this)) {
        if (auto *appearance = engine->singletonInstance<Appearance *>("org.@DISTRO_ID@.design", "Appearance")) {
            return appearance->animationLevel();
        }
    }
    return Appearance::Full;
}

void Spring::set(qreal value)
{
    m_value = value;
    QQmlPropertyPrivate::write(m_property, value, QQmlPropertyData::BypassInterceptor | QQmlPropertyData::DontRemoveBinding);
}

void Spring::jump(qreal value)
{
    m_target = value;
    Q_EMIT targetChanged();
    set(value);
    finish();
}

void Spring::push(qreal velocity)
{
    m_startOffset = m_value - m_target;
    m_startVelocity = velocity;
    m_velocity = velocity;
    m_fading = false;
    MotionClock *clock = MotionClock::instance();
    m_startTime = clock->now();
    if (!m_running) {
        m_running = true;
        clock->add(this);
        Q_EMIT runningChanged();
    }
}

void Spring::write(const QVariant &value)
{
    bool isNumber = false;
    const double target = value.toDouble(&isNumber);
    const int level = animationLevel();
    if (!isNumber || !m_enabled || !m_ready || (level == Appearance::Minimal && m_reduced == Jump)) {
        m_target = isNumber ? target : m_target;
        if (isNumber) {
            Q_EMIT targetChanged();
            set(target);
        } else {
            QQmlPropertyPrivate::write(m_property, value, QQmlPropertyData::BypassInterceptor | QQmlPropertyData::DontRemoveBinding);
        }
        finish();
        return;
    }
    if (target == m_target && m_running) {
        return;
    }

    if (!m_running) {
        // Something else may have moved the value since the spring rested.
        m_value = m_property.read().toDouble();
        m_velocity = 0;
    }
    m_target = target;
    Q_EMIT targetChanged();
    m_startOffset = m_value - m_target;
    m_startVelocity = m_velocity;
    m_fading = level == Appearance::Minimal;
    m_response = std::max(0.01, m_preset ? m_preset->response() : 0.25);
    m_damping = std::clamp(m_preset ? m_preset->damping() : 1.0, 0.05, 1.0);
    if (level == Appearance::Reduced) {
        m_damping = 1;
    }
    m_rest = m_epsilon > 0 ? m_epsilon : std::clamp(std::abs(m_startOffset) * 0.001, 0.0002, 0.1);

    if (std::abs(m_startOffset) < m_rest && std::abs(m_startVelocity) < m_rest) {
        set(m_target);
        finish();
        return;
    }
    MotionClock *clock = MotionClock::instance();
    m_startTime = clock->now();
    if (!m_running) {
        m_running = true;
        clock->add(this);
        Q_EMIT runningChanged();
    }
}

// The offset from the target and the velocity of the spring, elapsed
// seconds after it was let go at m_startOffset with m_startVelocity.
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

void Spring::step(double time)
{
    const double elapsed = std::max(0.0, time - m_startTime);
    double offset = 0;
    double velocity = 0;
    if (m_fading) {
        const double left = std::max(0.0, 1 - elapsed / s_fade);
        offset = m_startOffset * left;
        velocity = left > 0 ? -m_startOffset / s_fade : 0;
    } else {
        solve(elapsed, offset, velocity);
    }
    const double restVelocity = m_rest * 2 * std::numbers::pi / m_response;
    const bool rests = m_fading ? elapsed >= s_fade : (std::abs(offset) < m_rest && std::abs(velocity) < restVelocity);
    if (rests) {
        set(m_target);
        finish();
        Q_EMIT settled();
        return;
    }
    m_velocity = velocity;
    set(m_target + offset);
    Q_EMIT velocityChanged();
}

void Spring::finish()
{
    m_velocity = 0;
    if (m_running) {
        m_running = false;
        MotionClock::instance()->remove(this);
        Q_EMIT runningChanged();
        Q_EMIT velocityChanged();
    }
}
