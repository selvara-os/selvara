// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QDBusConnection>
#include <QList>
#include <QObject>

namespace Monitor
{
struct Service {
    QString unit;
    QString description;
    QString active; // "active", "inactive", "failed", ...
    QString detail; // "running", "exited", "dead", ...
    bool system = false;
};

// The background services of the computer and of this user, asked from the
// service manager over the message bus, without waiting for the answer.
class Services : public QObject
{
    Q_OBJECT
public:
    explicit Services(QObject *parent = nullptr);

    void refresh();
    const QList<Service> &list() const
    {
        return m_all;
    }
    // action is "StartUnit", "StopUnit" or "RestartUnit".
    void control(const QString &unit, bool system, const QString &action);

Q_SIGNALS:
    void changed();
    void failed(const QString &unit);

private:
    void ask(bool system);
    QList<Service> m_system;
    QList<Service> m_user;
    QList<Service> m_all;
};
}
