/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDBusContext>
#include <QDBusServiceWatcher>
#include <QHash>
#include <QObject>
#include <QVariantMap>

// Listener for the Unity LauncherEntry D-Bus API (com.canonical.Unity.LauncherEntry),
// which applications use for badge counts, progress and urgency. Like
// Plasma's smartlauncher backend it accepts Update signals from any sender,
// owns com.canonical.Unity and registers /Unity, because libunity-based
// senders (Electron, Chromium) only emit when that name has an owner.
class UnityBadges : public QObject, protected QDBusContext
{
    Q_OBJECT
    // Increases on every change, so QML bindings on badges re-evaluate.
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    // The applications that report progress or show a count now, in the
    // order they first reported, for the dock's activity total
    // (ADR-0497): each as { appId (without ".desktop"), count,
    // countVisible, progress (0 to 1), progressVisible, urgent }.
    Q_PROPERTY(QVariantList active READ active NOTIFY changed)

public:
    explicit UnityBadges(QObject *parent = nullptr);

    // Badge of an application by desktop file id (TasksModel AppId), as
    // { count, countVisible, progress, progressVisible, urgent }.
    Q_INVOKABLE QVariantMap badge(const QString &appId) const;
    int revision() const;
    QVariantList active() const;

Q_SIGNALS:
    void changed();

private Q_SLOTS:
    void update(const QString &appUri, const QVariantMap &properties);

private:
    struct Entry {
        QString sender;
        QVariantMap properties;
        // When the application first reported, for the order of active().
        quint64 sequence = 0;
    };

    static QVariantMap describe(const QVariantMap &properties);

    void forgetSender(const QString &sender);

    void notify();

    QHash<QString, Entry> m_entries;
    int m_revision = 0;
    quint64 m_sequence = 0;
    QDBusServiceWatcher m_watcher;
};
