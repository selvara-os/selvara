/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QByteArray>
#include <QElapsedTimer>
#include <QObject>

class QDBusMessage;
class QSocketNotifier;

// The short sounds of the system (ADR-0984): a USB device or the charger
// connected or taken away, a screenshot, the Trash emptied. Turned off in
// Settings > Notifications ([Sounds] Events). It listens to the kernel's own
// announcements and to UPower: nothing polls, and a computer where either is
// missing only stays silent.
class SystemSounds : public QObject
{
    Q_OBJECT

public:
    explicit SystemSounds(QObject *parent = nullptr);
    ~SystemSounds() override;

    // Plays a sound of the set by its name; returns at once.
    static void play(const QString &name);

    // "add" or "remove" when the message says that a USB device came or
    // went (not one of its interfaces, nor a hub inside the computer);
    // empty for everything else.
    static QByteArray usbAction(const QByteArray &uevent);

private Q_SLOTS:
    void powerChanged(const QDBusMessage &message);
    void prepareForSleep(bool asleep);

private:
    void readKernel();
    void deviceSound(const QByteArray &action);

    int m_socket = -1;
    QSocketNotifier *m_notifier = nullptr;
    // Since the last change of a device: several at once (a dock, a hub)
    // make one sound.
    QElapsedTimer m_lastDevice;
    // Since the start or the last wake, when every device reports again.
    QElapsedTimer m_awake;
    bool m_asleep = false;
};
