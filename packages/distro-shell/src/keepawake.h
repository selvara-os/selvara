/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDBusConnection>
#include <QDBusServiceWatcher>
#include <QObject>
#include <QTimer>

#include <functional>

// Keep awake (ADR-0492, ADR-0499): while on, the computer does not go to
// sleep on its own, until turned off or for a chosen time. PowerDevil's
// PolicyAgent holds it. With the screen kept on the policy is
// ChangeScreenSettings, which implies InterruptSession and which the screen
// locker asks for too: nothing dims, turns off or locks. Without it the
// policy is InterruptSession alone: the screen follows the power settings
// and only the sleep is held back. What the user does on purpose (Sleep in
// the menu, the lid, the power button) still works. PowerDevil drops the
// hold when the shell's connection ends, so none is ever left behind; what
// was chosen is written in the session's runtime directory, so a restarted
// shell takes it up again and a new session does not.
class KeepAwake : public QObject
{
    Q_OBJECT
    // On, whatever the length; writing true means until turned off.
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    // The last attempt failed (no power service, or it refused): active
    // went back to false.
    Q_PROPERTY(bool failed READ failed NOTIFY failedChanged)
    // On for a length of time, which ends by itself.
    Q_PROPERTY(bool timed READ timed NOTIFY timeChanged)
    // Seconds left and the whole length; 0 when not timed.
    Q_PROPERTY(int remaining READ remaining NOTIFY timeChanged)
    Q_PROPERTY(int total READ total NOTIFY timeChanged)
    // "1 h 12 min", rounded up to the minute; empty when not timed.
    Q_PROPERTY(QString remainingText READ remainingText NOTIFY timeChanged)
    // The time of day it ends, as this language writes it.
    Q_PROPERTY(QString endText READ endText NOTIFY timeChanged)
    // Kept between sessions.
    Q_PROPERTY(bool keepScreenOn READ keepScreenOn WRITE setKeepScreenOn NOTIFY keepScreenOnChanged)

public:
    using Clock = std::function<qint64()>;
    using Notifier = std::function<void(const QString &title, const QString &body)>;

    struct Options {
        // Milliseconds of wall time.
        Clock clock;
        Notifier notifier;
        // What a restarted shell reads; empty keeps nothing.
        QString statePath;
        // Where keepScreenOn is kept; empty keeps nothing.
        QString preferencesPath;
        // The login session the state belongs to.
        QString session;
    };

    // The paths and the session of the running shell.
    static Options sessionOptions();

    explicit KeepAwake(QObject *parent = nullptr, const QDBusConnection &bus = QDBusConnection::sessionBus(), Options options = {});
    ~KeepAwake() override;

    bool active() const;
    void setActive(bool active);
    bool failed() const;
    bool timed() const;
    int remaining() const;
    int total() const;
    QString remainingText() const;
    QString endText() const;
    bool keepScreenOn() const;
    void setKeepScreenOn(bool on);
    // The cookie PowerDevil gave, 0 while none is held, and the policy it
    // was asked with (for tests).
    uint cookie() const;
    uint heldPolicy() const;

    // On for this many seconds from now; 0 until turned off. Choosing
    // again while on starts the new length.
    Q_INVOKABLE void startFor(int seconds);
    // On until the next time the clock reads hour:minute.
    Q_INVOKABLE void startUntil(int hour, int minute);
    Q_INVOKABLE bool isTomorrow(int hour, int minute) const;
    // Longer, while timed.
    Q_INVOKABLE void addTime(int seconds);
    Q_INVOKABLE void stop();
    Q_INVOKABLE static QString durationText(int seconds);

    // PolicyAgent::RequiredPolicy (powerdevil 6.3.6 powerdevilpolicyagent.h).
    static constexpr uint interruptSession = 1;
    static constexpr uint changeScreenSettings = 4;
    // On battery at this charge or less, Keep awake turns itself off.
    static constexpr int lowBattery = 15;

public Q_SLOTS:
    void setBattery(bool onBattery, int percent);
    // Reads the clock again; the timer calls it.
    void update();

Q_SIGNALS:
    void activeChanged();
    void failedChanged();
    void cookieChanged();
    void timeChanged();
    void keepScreenOnChanged();

private:
    // Makes what PowerDevil holds match what is wanted.
    void reconcile();
    void releaseCookie(uint cookie);
    void turnOff();
    bool endForLowBattery();
    qint64 until(int hour, int minute) const;
    void restore();
    void store() const;
    void setFailed(bool failed);
    void setCookie(uint cookie);

    QDBusConnection m_bus;
    QDBusServiceWatcher m_watcher;
    Options m_options;
    QTimer m_timer;
    bool m_active = false;
    bool m_failed = false;
    bool m_keepScreenOn = true;
    // A hold is being asked for.
    bool m_asking = false;
    uint m_cookie = 0;
    uint m_policy = 0;
    // 0 while not timed.
    qint64 m_end = 0;
    int m_total = 0;
    int m_remaining = 0;
    bool m_onBattery = false;
    int m_percent = -1;
};
