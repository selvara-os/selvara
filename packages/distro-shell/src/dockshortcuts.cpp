/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "dockshortcuts.h"

#include <KGlobalAccel>
#include <KLocalizedString>

#include <KConfigGroup>
#include <KSharedConfig>

#include <QAction>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QKeySequence>

using namespace Qt::StringLiterals;

namespace
{
// KWin's window switcher is bound to Alt+Tab; its second binding, used
// here for Super+Tab, ships empty. A default is set once, so that a user
// who clears or changes it in Settings > Keyboard keeps the choice. The
// same call sets any other KWin action.
void setSwitcherDefault(const QString &name, const QKeySequence &key)
{
    QDBusMessage call = QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s, u"/kglobalaccel"_s, u"org.kde.KGlobalAccel"_s, u"setForeignShortcut"_s);
    call << QStringList{u"kwin"_s, name, u"KWin"_s, name} << QVariant::fromValue(QList<int>{key[0].toCombined()});
    QDBusConnection::sessionBus().asyncCall(call);
}
}

DockShortcuts::DockShortcuts(QObject *parent)
    : QObject(parent)
{
}

void DockShortcuts::applySwitcherDefaults()
{
    KConfigGroup group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Input"_s);
    if (group.readEntry("SwitcherDefaultsApplied", false)) {
        return;
    }
    setSwitcherDefault(u"Walk Through Windows Alternative"_s, QKeySequence(Qt::META | Qt::Key_Tab));
    setSwitcherDefault(u"Walk Through Windows Alternative (Reverse)"_s, QKeySequence(Qt::META | Qt::SHIFT | Qt::Key_Tab));
    group.writeEntry("SwitcherDefaultsApplied", true);
    group.sync();
}

void DockShortcuts::applyMinimizeDefault()
{
    KConfigGroup group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Input"_s);
    if (group.readEntry("MinimizeDefaultApplied", false)) {
        return;
    }
    setSwitcherDefault(u"Window Minimize"_s, QKeySequence(Qt::META | Qt::Key_M));
    group.writeEntry("MinimizeDefaultApplied", true);
    group.sync();
}

void DockShortcuts::registerShortcuts()
{
    for (int position = 1; position <= 9; ++position) {
        auto *action = new QAction(this);
        action->setObjectName(u"dock-app-%1"_s.arg(position));
        action->setText(i18nc("@action global shortcut, %1 is a number from 1 to 9", "Open or show application %1 of the taskbar", position));
        const QList<QKeySequence> keys = {QKeySequence(Qt::META | (Qt::Key_1 + position - 1))};
        KGlobalAccel::self()->setDefaultShortcut(action, keys, KGlobalAccel::NoAutoloading);
        KGlobalAccel::self()->setShortcut(action, keys);
        connect(action, &QAction::triggered, this, [this, position] {
            Q_EMIT activated(position);
        });
        m_actions.append(action);
    }

    auto *clipboard = new QAction(this);
    clipboard->setObjectName(u"clipboard-history"_s);
    clipboard->setText(i18nc("@action global shortcut", "Show the clipboard history"));
    const QList<QKeySequence> clipboardKeys = {QKeySequence(Qt::META | Qt::Key_V)};
    KGlobalAccel::self()->setDefaultShortcut(clipboard, clipboardKeys, KGlobalAccel::NoAutoloading);
    KGlobalAccel::self()->setShortcut(clipboard, clipboardKeys);
    connect(clipboard, &QAction::triggered, this, &DockShortcuts::clipboardRequested);
    m_actions.append(clipboard);
}
