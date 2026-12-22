/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "traymenus.h"

#include <QAction>
#include <QEvent>
#include <QIcon>
#include <QKeySequence>
#include <QMenu>

TrayMenus::TrayMenus(QObject *parent)
    : QObject(parent)
{
}

QVariantList TrayMenus::entries(QObject *actionObject)
{
    auto action = qobject_cast<QAction *>(actionObject);
    if (!action || !action->menu()) {
        return {};
    }
    prepare(action);
    return toEntries(action->menu()->actions(), 0);
}

void TrayMenus::trigger(QObject *actionObject)
{
    if (auto action = qobject_cast<QAction *>(actionObject)) {
        action->trigger();
    }
}

// Rows of the actions. A submenu is asked for its items (the importer
// fills it on aboutToShow) and followed for revision; nesting stops at
// four levels, which no menu of an application reaches.
QVariantList TrayMenus::toEntries(const QList<QAction *> &actions, int depth)
{
    QVariantList rows;
    for (QAction *action : actions) {
        if (!action->isVisible()) {
            continue;
        }
        QVariantMap row;
        if (action->isSeparator()) {
            // Never at the start, never twice in a row.
            if (rows.isEmpty() || rows.constLast().toMap().value(QStringLiteral("kind")) == QLatin1String("separator")) {
                continue;
            }
            row.insert(QStringLiteral("kind"), QStringLiteral("separator"));
            rows.append(row);
            continue;
        }
        // Mnemonic markers are not shown: &File, Save &As.
        QString text = action->text();
        text.replace(QLatin1String("&&"), QLatin1String("\x1f")).remove(QLatin1Char('&')).replace(QLatin1Char('\x1f'), QLatin1Char('&'));
        // KDBusMenuImporter appends the shortcut after a tab.
        text = text.section(QLatin1Char('\t'), 0, 0);
        if (text.isEmpty() && !action->menu()) {
            continue;
        }
        row.insert(QStringLiteral("text"), text);
        row.insert(QStringLiteral("iconName"), action->icon().name());
        row.insert(QStringLiteral("hint"), action->shortcut().toString(QKeySequence::NativeText));
        row.insert(QStringLiteral("enabled"), action->isEnabled());
        row.insert(QStringLiteral("checkable"), action->isCheckable());
        row.insert(QStringLiteral("checked"), action->isChecked());
        row.insert(QStringLiteral("action"), QVariant::fromValue<QObject *>(action));
        if (action->menu() && depth < 4) {
            prepare(action);
            row.insert(QStringLiteral("children"), toEntries(action->menu()->actions(), depth + 1));
        }
        rows.append(row);
    }
    while (!rows.isEmpty() && rows.constLast().toMap().value(QStringLiteral("kind")) == QLatin1String("separator")) {
        rows.removeLast();
    }
    return rows;
}

void TrayMenus::prepare(QAction *action)
{
    if (!action || !action->menu() || action->menu()->property("shellMenuPrepared").toBool()) {
        return;
    }
    QMenu *menu = action->menu();
    menu->setProperty("shellMenuPrepared", true);
    menu->installEventFilter(this);
    // The importer loads a menu's items from the application on this
    // signal; emitting it does not show the menu.
    QMetaObject::invokeMethod(menu, "aboutToShow");
}

int TrayMenus::revision() const
{
    return m_revision;
}

bool TrayMenus::eventFilter(QObject *watched, QEvent *event)
{
    if ((event->type() == QEvent::ActionAdded || event->type() == QEvent::ActionRemoved) && watched->property("shellMenuPrepared").toBool()) {
        ++m_revision;
        Q_EMIT revisionChanged();
    }
    return QObject::eventFilter(watched, event);
}
