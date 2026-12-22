/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "nightlight.h"

#include <KConfigGroup>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>

using namespace Qt::StringLiterals;

NightLight::NightLight(QObject *parent)
    : QObject(parent)
    , m_watcher(KConfigWatcher::create(KSharedConfig::openConfig(u"kwinrc"_s)))
{
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"NightColor"_s) {
            Q_EMIT onChanged();
        }
    });
}

bool NightLight::isOn() const
{
    return m_watcher->config()->group(u"NightColor"_s).readEntry("Active", false);
}

void NightLight::setOn(bool on)
{
    if (on == isOn()) {
        return;
    }
    KConfigGroup group = m_watcher->config()->group(u"NightColor"_s);
    group.writeEntry("Active", on, KConfig::Notify);
    group.sync();
    // KWin reads its settings again.
    QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));
    Q_EMIT onChanged();
}
