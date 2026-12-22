// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "noticewatcher.h"

#include <KLocalizedString>

#include <QLocale>

using namespace Qt::StringLiterals;

PendingNotice::PendingNotice(RingsCore *core, std::function<uint(const QString &, const QString &, const QStringList &, uint)> post,
                             std::function<void(uint)> close, std::function<void(bool)> state, QObject *parent)
    : QObject(parent)
    , m_core(core)
    , m_post(std::move(post))
    , m_close(std::move(close))
    , m_state(std::move(state))
{
}

void PendingNotice::update()
{
    const QString pending = m_core->pending();
    if (pending.isEmpty()) {
        if (m_id != 0) {
            m_close(m_id);
            m_id = 0;
        }
        m_shown.clear();
        m_state(false);
        return;
    }
    m_state(true);
    // The same request stays as it is, also when the user closed the notice.
    if (pending == m_shown) {
        return;
    }
    m_shown = pending;
    const QDateTime time = m_core->ring(pending).value(u"time"_s).toDateTime();
    const QString when = time.isValid() ? QLocale().toString(time, QLocale::ShortFormat) : pending;
    QString where;
    const QString source = m_core->pendingSource();
    if (source == u"settings"_s || source == u"drivers"_s) {
        where = i18nc("@info where a going back was asked", "in Settings");
    } else if (source == u"recovery"_s) {
        where = i18nc("@info where a going back was asked", "in the recovery menu");
    } else if (source == u"driver-failure"_s) {
        where = i18nc("@info where a going back was asked", "because a driver change did not finish");
    } else if (source == u"cli"_s) {
        where = i18nc("@info where a going back was asked", "from a terminal");
    } else if (source == u"app"_s) {
        where = i18nc("@info where a going back was asked", "in Rings");
    } else {
        where = i18nc("@info where a going back was asked", "by an unknown caller");
    }
    const QString asked = m_core->pendingTime().isValid() ? QLocale().toString(m_core->pendingTime(), QLocale::ShortFormat) : QString();
    const uint id = m_post(i18nc("@title notification %1 is a date and time", "The system will go back to %1 when you shut down", when),
                           i18nc("@info notification %1 is where it was asked, %2 a date and time",
                                 "Asked %1, %2. What the system changed since then is lost; your files stay as they are. If you did not ask for this, cancel it.", where, asked),
                           {u"default"_s, i18nc("@action:button", "Open Rings"), u"cancel"_s, i18nc("@action:button", "Cancel Going Back")},
                           m_id);
    m_id = id;
}

void PendingNotice::actionInvoked(uint id, const QString &action)
{
    if (id != m_id) {
        return;
    }
    if (action == QLatin1String("cancel")) {
        // The password dialog may be dismissed: then the request stays and
        // so does the notice.
        m_core->cancelGoBack();
    } else {
        QProcess::startDetached(QStringLiteral("@DISTRO_ID@-rings"), {});
    }
}

void PendingNotice::notificationClosed(uint id, uint reason)
{
    Q_UNUSED(reason);
    if (id == m_id) {
        m_id = 0;
    }
}
