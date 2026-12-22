// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QQmlParserStatus>
#include <QQmlProperty>
#include <QtQmlIntegration>

#include <private/qqmlpropertyvalueinterceptor_p.h>

// A spring of the motion system (docs/beta1-spec.md, section 7.2):
// response is roughly the time to reach the target, in seconds, and
// damping the damping ratio, 1 for no overshoot.
class SpringPreset : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal response MEMBER m_response NOTIFY changed)
    Q_PROPERTY(qreal damping MEMBER m_damping NOTIFY changed)

public:
    using QObject::QObject;

    qreal response() const
    {
        return m_response;
    }
    qreal damping() const
    {
        return m_damping;
    }

Q_SIGNALS:
    void changed();

private:
    qreal m_response = 0.25;
    qreal m_damping = 1.0;
};

// Moves a number towards the values written to it like a damped spring:
//
//     scale: open ? 1 : 0.6
//     Spring on scale { preset: Motion.snappy }
//
// The position is the exact solution of the spring at the time of each
// frame, not a simulation in fixed steps, so the motion is the same at
// every refresh rate. A new value while it moves continues from the
// current position and velocity: nothing jumps and nothing restarts.
//
// With motion reduced (the Minimal animation level) the value is set at
// once, or crosses over in a short linear fade when reduced is Fade, for
// opacities. With the Reduced level the spring does not overshoot.
class Spring : public QObject, public QQmlPropertyValueInterceptor, public QQmlParserStatus
{
    Q_OBJECT
    Q_INTERFACES(QQmlPropertyValueInterceptor QQmlParserStatus)
    QML_ELEMENT
    Q_PROPERTY(SpringPreset *preset READ preset WRITE setPreset NOTIFY presetChanged)
    Q_PROPERTY(bool enabled MEMBER m_enabled NOTIFY enabledChanged)
    // The distance from the target under which the spring comes to rest;
    // 0 picks it from the length of the movement.
    Q_PROPERTY(qreal epsilon MEMBER m_epsilon NOTIFY epsilonChanged)
    Q_PROPERTY(Reduced reduced MEMBER m_reduced NOTIFY reducedChanged)
    Q_PROPERTY(bool running READ isRunning NOTIFY runningChanged)
    Q_PROPERTY(qreal velocity READ velocity NOTIFY velocityChanged)
    Q_PROPERTY(qreal target READ target NOTIFY targetChanged)

public:
    enum Reduced {
        Jump,
        Fade,
    };
    Q_ENUM(Reduced)

    explicit Spring(QObject *parent = nullptr);
    ~Spring() override;

    SpringPreset *preset() const;
    void setPreset(SpringPreset *preset);
    bool isRunning() const;
    qreal velocity() const;
    qreal target() const;

    // Sets the value at once and stops.
    Q_INVOKABLE void jump(qreal value);
    // Gives the spring a velocity, in units a second: the hand-over from a
    // gesture that was moving the value itself.
    Q_INVOKABLE void push(qreal velocity);

    void setTarget(const QQmlProperty &property) override;
    void write(const QVariant &value) override;
    void classBegin() override;
    void componentComplete() override;

    // By MotionClock, once per frame, with the frame's time in seconds.
    void step(double time);

Q_SIGNALS:
    void presetChanged();
    void enabledChanged();
    void epsilonChanged();
    void reducedChanged();
    void runningChanged();
    void velocityChanged();
    void targetChanged();
    // The value has reached the target and rests there.
    void settled();

private:
    void solve(double elapsed, double &offset, double &velocity) const;
    void set(qreal value);
    void finish();
    int animationLevel() const;

    QQmlProperty m_property;
    SpringPreset *m_preset = nullptr;
    bool m_enabled = true;
    bool m_ready = false;
    bool m_running = false;
    bool m_fading = false;
    Reduced m_reduced = Jump;
    qreal m_epsilon = 0;

    // The movement under way: the value's offset from the target and its
    // velocity when the target was last set, and that moment.
    double m_target = 0;
    double m_startOffset = 0;
    double m_startVelocity = 0;
    double m_startTime = 0;
    double m_response = 0.25;
    double m_damping = 1;
    double m_rest = 0.0005;
    // Now.
    double m_value = 0;
    double m_velocity = 0;
};
