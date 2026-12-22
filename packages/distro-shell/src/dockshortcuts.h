/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>

class QAction;

// Super+1 to Super+9 (Nightly 2): each opens the application at that place
// in the dock, or brings it to the front when it is running. The shortcuts
// are registered with the global shortcut daemon, so the user can change
// them in Settings > Keyboard; the shell reacts to activated(). Super+V
// (the clipboard history) is registered the same way.
class DockShortcuts : public QObject
{
    Q_OBJECT

public:
    explicit DockShortcuts(QObject *parent = nullptr);

    void registerShortcuts();
    // Super+Tab and Super+Shift+Tab switch windows like Alt+Tab, once.
    void applySwitcherDefaults();
    // Super+M minimizes the window in front, once.
    void applyMinimizeDefault();

Q_SIGNALS:
    // position counts from 1.
    void activated(int position);
    // Super+V shows the clipboard history.
    void clipboardRequested();

private:
    QList<QAction *> m_actions;
};
