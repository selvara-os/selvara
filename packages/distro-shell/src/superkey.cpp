/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "superkey.h"

#include <KConfigGroup>
#include <KGlobalAccel>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QAction>
#include <QDBusPendingCall>
#include <QKeySequence>

#include <KLocalizedString>

#include <functional>

using namespace Qt::StringLiterals;

namespace
{
// Panorama is a KWin effect that registers the global shortcut "Panorama"
// (its ShortcutHandler); without it, KWin's own overview has "Overview".
// Both are run through the global shortcut daemon, in KWin's component.
void invokeKWinShortcut(const QString &name)
{
    QDBusMessage call = QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s,
                                                       u"/component/kwin"_s,
                                                       u"org.kde.kglobalaccel.Component"_s,
                                                       u"invokeShortcut"_s);
    call << name;
    QDBusConnection::sessionBus().asyncCall(call);
}
}

SuperKey::SuperKey(QObject *parent)
    : SuperKey(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), parent)
{
}

SuperKey::SuperKey(const KSharedConfig::Ptr &config, QObject *parent)
    : QObject(parent)
    , m_config(config)
{
    m_panorama = [] {
        // Panorama takes the place of the overview and turns it off, so
        // only one of the two answers.
        invokeKWinShortcut(u"Panorama"_s);
        invokeKWinShortcut(u"Overview"_s);
    };
}

void SuperKey::exportOnBus()
{
    QDBusConnection::sessionBus().registerObject(u"/SuperKey"_s, this, QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableInvokables);
}

// Plasma 6.3's global shortcut daemon takes the Super key on its own as a
// shortcut: it fires when the key is released without any other key having
// been pressed with it (KWin 6.3.6 has no [ModifierOnlyShortcuts] any more:
// the string is in no KWin binary of the dev VM; it is in libKGlobalAccelD).
void SuperKey::registerShortcut()
{
    m_action = new QAction(this);
    m_action->setObjectName(u"super-key"_s);
    m_action->setText(i18nc("@action global shortcut", "Super key on its own"));
    const QList<QKeySequence> keys = {QKeySequence(Qt::Key_Meta)};
    KGlobalAccel::self()->setDefaultShortcut(m_action, keys, KGlobalAccel::NoAutoloading);
    KGlobalAccel::self()->setShortcut(m_action, keys, KGlobalAccel::NoAutoloading);
    connect(m_action, &QAction::triggered, this, &SuperKey::activate);
}

void SuperKey::setPanoramaHandler(const Panorama &handler)
{
    m_panorama = handler;
}

QString SuperKey::action() const
{
    m_config->reparseConfiguration();
    const KConfigGroup input = m_config->group(u"Input"_s);
    // The default depends on the shortcut scheme: Linux is the default one.
    const bool macos = input.readEntry("ShortcutScheme", u"linux"_s) == u"macos"_s;
    const QString action = input.readEntry("SuperKey", macos ? u"none"_s : u"search"_s);
    if (action == u"search"_s || action == u"startmenu"_s || action == u"applications"_s || action == u"panorama"_s || action == u"app"_s) {
        return action == u"app"_s && appId().isEmpty() ? u"none"_s : action;
    }
    return u"none"_s;
}

QString SuperKey::appId() const
{
    return m_config->group(u"Input"_s).readEntry("SuperKeyApp", QString());
}

void SuperKey::activate()
{
    const QString chosen = action();
    if (chosen == u"search"_s) {
        Q_EMIT searchRequested();
    } else if (chosen == u"startmenu"_s) {
        Q_EMIT startMenuRequested();
    } else if (chosen == u"applications"_s) {
        Q_EMIT applicationsRequested();
    } else if (chosen == u"panorama"_s) {
        m_panorama();
    } else if (chosen == u"app"_s) {
        Q_EMIT appRequested(appId());
    }
}
