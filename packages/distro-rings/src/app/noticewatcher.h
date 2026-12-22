// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "ringscore.h"

#include <QCoreApplication>
#include <QObject>
#include <QProcess>

#include <functional>

// Waits for the answer to one of the rings' notifications: "Open Rings"
// starts the app, "Undo" starts it on the question for the way back;
// closing the notification ends the wait.
class NoticeWatcher : public QObject
{
    Q_OBJECT

public:
    NoticeWatcher(uint id, std::function<void()> done, QObject *parent = nullptr)
        : QObject(parent)
        , m_id(id)
        , m_done(std::move(done))
    {
    }

public Q_SLOTS:
    void actionInvoked(uint id, const QString &action)
    {
        if (id != m_id) {
            return;
        }
        if (action == QLatin1String("default") || action == QLatin1String("open")) {
            QProcess::startDetached(QStringLiteral("@DISTRO_ID@-rings"), {});
        } else if (action == QLatin1String("undo") || action == QLatin1String("offer")) {
            QProcess::startDetached(QStringLiteral("@DISTRO_ID@-rings"), {action});
        }
        finish();
    }
    void notificationClosed(uint id, uint reason)
    {
        Q_UNUSED(reason);
        if (id == m_id) {
            finish();
        }
    }

private:
    void finish()
    {
        if (m_done) {
            auto done = std::move(m_done);
            m_done = nullptr;
            done();
        }
    }

    uint m_id;
    std::function<void()> m_done;
};

// The notice of a going back that waits for the shutdown (ADR-0949): it
// stays on the screen until the request is cancelled or carried out, with
// the one action that matters, Cancel. It follows the rings' state: a
// request cancelled from the app or Settings closes it.
class PendingNotice : public QObject
{
    Q_OBJECT

public:
    PendingNotice(RingsCore *core, std::function<uint(const QString &, const QString &, const QStringList &, uint)> post, std::function<void(uint)> close,
                  std::function<void(bool)> state, QObject *parent = nullptr);
    // Looks at the rings' state: shows, replaces or closes the notice.
    void update();

public Q_SLOTS:
    void actionInvoked(uint id, const QString &action);
    void notificationClosed(uint id, uint reason);

private:
    RingsCore *m_core;
    std::function<uint(const QString &, const QString &, const QStringList &, uint)> m_post;
    std::function<void(uint)> m_close;
    // Told whether the notice is on the screen (a request waits) or not.
    std::function<void(bool)> m_state;
    uint m_id = 0;
    QString m_shown;
};
