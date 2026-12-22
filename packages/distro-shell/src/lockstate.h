/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>

// Whether the screen is locked (kscreenlocker's org.freedesktop.ScreenSaver):
// the shell holds back the notifications of applications that are set to stay
// off the lock screen (Settings > Notifications) while it is.
class LockState : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool locked READ locked NOTIFY lockedChanged)

public:
    explicit LockState(QObject *parent = nullptr);

    bool locked() const;

Q_SIGNALS:
    void lockedChanged();

private Q_SLOTS:
    void setLocked(bool locked);

private:

    bool m_locked = false;
};
