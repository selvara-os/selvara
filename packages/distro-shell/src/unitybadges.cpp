/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "unitybadges.h"

#include <QDBusConnection>
#include <QDBusMessage>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
// "application://org.telegram.desktop.desktop" -> "org.telegram.desktop"
QString appIdFromUri(QString uri)
{
    if (uri.startsWith(u"application://"_s)) {
        uri.remove(0, 14);
    }
    if (uri.endsWith(u".desktop"_s)) {
        uri.chop(8);
    }
    return uri;
}
}

UnityBadges::UnityBadges(QObject *parent)
    : QObject(parent)
{
    auto bus = QDBusConnection::sessionBus();
    bus.registerService(u"com.canonical.Unity"_s);
    // An empty object, like Plasma's smartlauncher backend registers.
    bus.registerObject(u"/Unity"_s, new QObject(this), QDBusConnection::ExportAllContents);
    bus.connect(QString(), QString(), u"com.canonical.Unity.LauncherEntry"_s, u"Update"_s, this, SLOT(update(QString, QVariantMap)));

    m_watcher.setConnection(bus);
    m_watcher.setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
    connect(&m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, &UnityBadges::forgetSender);
}

void UnityBadges::update(const QString &appUri, const QVariantMap &properties)
{
    const QString appId = appIdFromUri(appUri);
    if (appId.isEmpty()) {
        return;
    }
    if (!m_entries.contains(appId)) {
        m_entries[appId].sequence = ++m_sequence;
    }
    Entry &entry = m_entries[appId];
    if (calledFromDBus()) {
        entry.sender = message().service();
        if (!m_watcher.watchedServices().contains(entry.sender)) {
            m_watcher.addWatchedService(entry.sender);
        }
    }
    // Updates may carry only the properties that changed.
    for (auto it = properties.cbegin(); it != properties.cend(); ++it) {
        entry.properties.insert(it.key(), it.value());
    }
    notify();
}

void UnityBadges::forgetSender(const QString &sender)
{
    m_watcher.removeWatchedService(sender);
    bool removed = false;
    for (auto it = m_entries.begin(); it != m_entries.end();) {
        if (it->sender == sender) {
            it = m_entries.erase(it);
            removed = true;
        } else {
            ++it;
        }
    }
    if (removed) {
        notify();
    }
}

QVariantMap UnityBadges::badge(const QString &appId) const
{
    // TasksModel's AppId carries the ".desktop" suffix in Plasma 6.3.
    const auto it = m_entries.constFind(appIdFromUri(appId));
    if (it == m_entries.cend()) {
        return {};
    }
    return describe(it->properties);
}

QVariantMap UnityBadges::describe(const QVariantMap &p)
{
    return {
        {u"count"_s, p.value(u"count"_s).toLongLong()},
        {u"countVisible"_s, p.value(u"count-visible"_s).toBool()},
        {u"progress"_s, std::clamp(p.value(u"progress"_s).toDouble(), 0.0, 1.0)},
        {u"progressVisible"_s, p.value(u"progress-visible"_s).toBool()},
        {u"urgent"_s, p.value(u"urgent"_s).toBool()},
    };
}

QVariantList UnityBadges::active() const
{
    QList<std::pair<quint64, QVariantMap>> found;
    for (auto it = m_entries.cbegin(); it != m_entries.cend(); ++it) {
        QVariantMap badge = describe(it->properties);
        const bool counting = badge.value(u"countVisible"_s).toBool() && badge.value(u"count"_s).toLongLong() > 0;
        if (!counting && !badge.value(u"progressVisible"_s).toBool()) {
            continue;
        }
        badge.insert(u"appId"_s, it.key());
        found.append({it->sequence, badge});
    }
    std::sort(found.begin(), found.end(), [](const auto &a, const auto &b) {
        return a.first < b.first;
    });
    QVariantList list;
    list.reserve(found.size());
    for (const auto &item : std::as_const(found)) {
        list.append(item.second);
    }
    return list;
}

int UnityBadges::revision() const
{
    return m_revision;
}

void UnityBadges::notify()
{
    ++m_revision;
    Q_EMIT changed();
}
