// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QtQmlIntegration>

// What the login and lock screens need from the system beyond what SDDM
// and kscreenlocker give them (ADR-0217): the password hint a user set in
// AccountsService, restart and shut down through logind for the lock
// screen, and the other systems of the computer for "Restart into
// Windows" (ADR-0481).
class GreeterSupport : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // [{ id, kind, name }] from /usr/libexec/@DISTRO_ID@/other-system list,
    // read once when the screen starts; empty without another system.
    Q_PROPERTY(QVariantList otherSystems READ otherSystems NOTIFY otherSystemsChanged)

public:
    explicit GreeterSupport(QObject *parent = nullptr);

    QVariantList otherSystems() const;
    // Has the helper choose id for the next start, once (through pkexec:
    // the login screen is the active session at the computer, which the
    // helper's action allows without a password). otherSystemPrepared
    // tells whether it did; the caller then restarts.
    Q_INVOKABLE void prepareOtherSystem(const QString &id);

    // The user's password hint (org.freedesktop.Accounts.User.PasswordHint),
    // empty when none is set.
    Q_INVOKABLE QString passwordHint(const QString &userName) const;
    // Whether unlocking the screen asks for the password: [Daemon]
    // RequirePassword in kscreenlockerrc (kscreenlocker 6.3, default true).
    // False while "Use this computer without a password" is on; the screen
    // locker then unlocks at the first key, click or touch. Only decides
    // what the lock screen shows: the locker itself decides whether it
    // opens without the password.
    Q_INVOKABLE bool unlockNeedsPassword() const;
    // Whether logind allows restarting or shutting down without asking for
    // a password ("yes").
    Q_INVOKABLE bool canReboot() const;
    Q_INVOKABLE bool canPowerOff() const;
    Q_INVOKABLE void reboot() const;
    Q_INVOKABLE void powerOff() const;

Q_SIGNALS:
    void otherSystemsChanged();
    void otherSystemPrepared(const QString &id, bool ok);

private:
    QVariantList m_otherSystems;
};
