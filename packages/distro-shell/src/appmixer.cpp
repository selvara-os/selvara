/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "appmixer.h"

#include "appaudio.h"

#include <KService>

using namespace Qt::StringLiterals;

namespace
{
// The symbol of an application: its desktop file's icon, or its id, which
// icon themes often use as a name too.
QString iconFor(const QString &appId)
{
    KService::Ptr service = KService::serviceByDesktopName(appId);
    if (!service) {
        service = KService::serviceByStorageId(appId + u".desktop"_s);
    }
    return service && !service->icon().isEmpty() ? service->icon() : appId;
}
}

AppMixer::AppMixer(AppAudio *audio, QObject *parent)
    : QObject(parent)
    , m_audio(audio)
{
    m_clock.start();
    m_wake.setSingleShot(true);
    connect(&m_wake, &QTimer::timeout, this, &AppMixer::refresh);
}

void AppMixer::setActive(bool active)
{
    if (m_active == active) {
        return;
    }
    m_active = active;
    if (active) {
        m_connection = connect(m_audio, &AppAudio::changed, this, &AppMixer::refresh);
        refresh();
    } else {
        disconnect(m_connection);
        m_wake.stop();
        m_policy.clear();
        if (!m_rows.isEmpty()) {
            m_rows.clear();
            Q_EMIT rowsChanged();
        }
    }
    Q_EMIT activeChanged();
}

void AppMixer::refresh()
{
    if (!m_active) {
        return;
    }
    QList<MixerRows::App> apps;
    const QVariantList sounding = m_audio->soundApps();
    for (const QVariant &entry : sounding) {
        const QVariantMap app = entry.toMap();
        apps.append({app.value(u"appId"_s).toString(), app.value(u"name"_s).toString(), app.value(u"playing"_s).toBool()});
    }
    const qint64 now = m_clock.elapsed();
    if (m_policy.update(now, apps)) {
        const auto rows = m_policy.rows();
        m_rows.clear();
        for (const MixerRows::Row &row : rows) {
            m_rows.append(QVariantMap{{u"appId"_s, row.appId}, {u"name"_s, row.name}, {u"available"_s, !row.leaving}, {u"icon"_s, iconFor(row.appId)}});
        }
        Q_EMIT rowsChanged();
    }
    const qint64 wait = m_policy.nextChange(now);
    if (wait >= 0) {
        m_wake.start(int(wait) + 20);
    } else {
        m_wake.stop();
    }
}
