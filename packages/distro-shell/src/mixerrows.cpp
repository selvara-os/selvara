/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "mixerrows.h"

#include <algorithm>

MixerRows::Entry *MixerRows::find(const QString &appId)
{
    for (auto &entry : m_entries) {
        if (entry.first == appId) {
            return &entry.second;
        }
    }
    return nullptr;
}

bool MixerRows::update(qint64 now, const QList<App> &apps)
{
    const QList<Row> before = rows();
    for (auto &entry : m_entries) {
        entry.second.touched = false;
    }
    for (const App &app : apps) {
        Entry *entry = find(app.appId);
        if (!entry) {
            m_entries.append({app.appId, Entry{}});
            entry = &m_entries.last().second;
        }
        if (entry->since < 0) {
            entry->since = now;
        }
        entry->touched = true;
        entry->name = app.name;
        if (!entry->shown && (app.playing || now - entry->since >= settleMs)) {
            entry->shown = true;
        }
    }
    for (auto it = m_entries.begin(); it != m_entries.end();) {
        Entry &entry = it->second;
        // The sound has gone: from the moment it is noticed (the updates
        // come with what the sound server says, not with the clock) it stays
        // lingerMs.
        if (!entry.touched && entry.since >= 0) {
            entry.since = -1;
            entry.last = now;
        }
        const bool gone = !entry.touched && (!entry.shown || now - entry.last >= lingerMs);
        it = gone ? m_entries.erase(it) : it + 1;
    }
    return rows() != before;
}

QList<MixerRows::Row> MixerRows::rows() const
{
    QList<Row> out;
    for (const auto &entry : m_entries) {
        if (entry.second.shown) {
            out.append({entry.first, entry.second.name, entry.second.since < 0});
        }
    }
    std::sort(out.begin(), out.end(), [](const Row &a, const Row &b) {
        const int order = a.name.localeAwareCompare(b.name);
        return order != 0 ? order < 0 : a.appId < b.appId;
    });
    return out;
}

qint64 MixerRows::nextChange(qint64 now) const
{
    qint64 next = -1;
    const auto consider = [&next, now](qint64 at) {
        const qint64 wait = std::max<qint64>(0, at - now);
        next = next < 0 ? wait : std::min(next, wait);
    };
    for (const auto &entry : m_entries) {
        const Entry &e = entry.second;
        if (!e.shown && e.since >= 0) {
            consider(e.since + settleMs);
        } else if (e.shown && e.since < 0) {
            consider(e.last + lingerMs);
        }
    }
    return next;
}

void MixerRows::clear()
{
    m_entries.clear();
}
