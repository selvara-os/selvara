/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "tiling.h"

#include <KConfigGroup>
#include <KGlobalAccel>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QAction>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
const QString scriptGroup = u"Script-@DISTRO_ID@_tiling"_s;
const QString motionEffect = u"@DISTRO_ID@_tiling_motion"_s;
}

Tiling::Tiling(QObject *parent)
    : QObject(parent)
    , m_watcher(KConfigWatcher::create(KSharedConfig::openConfig(u"kwinrc"_s)))
{
    m_available = !QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"kwin/scripts/@DISTRO_ID@_tiling/metadata.json"_s).isEmpty();
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == scriptGroup) {
            Q_EMIT onChanged();
        }
    });

    if (!m_available) {
        return;
    }
    // Free in KWin 6.3.6 and in every @DISTRO_NAME@ component (ADR-0795).
    m_toggle = new QAction(this);
    m_toggle->setObjectName(u"toggle_tiled_windows"_s);
    m_toggle->setText(i18nc("@action global shortcut", "Tiled windows: turn on or off"));
    const QList<QKeySequence> keys{QKeySequence(Qt::META | Qt::SHIFT | Qt::Key_T)};
    KGlobalAccel::self()->setDefaultShortcut(m_toggle, keys);
    KGlobalAccel::self()->setShortcut(m_toggle, keys);
    connect(m_toggle, &QAction::triggered, this, [this] {
        setOn(!isOn());
    });
}

bool Tiling::isAvailable() const
{
    return m_available;
}

bool Tiling::isOn() const
{
    return m_available && m_watcher->config()->group(scriptGroup).readEntry("Enabled", false);
}

void Tiling::setOn(bool on)
{
    if (!m_available || on == isOn()) {
        return;
    }
    apply(on);
    Q_EMIT onChanged();
}

void Tiling::apply(bool on)
{
    KSharedConfig::Ptr kwinrc = KSharedConfig::openConfig(u"kwinrc"_s);
    KConfigGroup group = kwinrc->group(scriptGroup);
    group.writeEntry("Enabled", on, KConfig::Notify);
    // The motion effect comes back with the next session too.
    kwinrc->group(u"Plugins"_s).writeEntry(motionEffect + u"Enabled"_s, on);
    kwinrc->sync();

    auto bus = QDBusConnection::sessionBus();
    auto effect = QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/Effects"_s, u"org.kde.kwin.Effects"_s, on ? u"loadEffect"_s : u"unloadEffect"_s);
    effect.setArguments({motionEffect});
    bus.asyncCall(effect);
    // KWin reads its settings again; the script follows on
    // Options.configChanged.
    bus.asyncCall(QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));
}
