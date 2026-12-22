/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>

// Show Desktop (Nightly 3, Block 1 item 13). KWin hides the windows and
// brings them back itself, with its animation, and it ends the state on its
// own when a window opens or is activated (KWin 6.3.6 workspace.cpp,
// activation.cpp), so an application opened from the dock or Spotlight
// brings back the other windows with it. The hot corner and Meta+D are
// KWin's toggles. What KWin does not do and the shell does here: a click on
// the empty desktop brings the windows back, and the Control Center has a
// tile for it. The state comes from KWindowSystem (the window management
// protocol on Wayland, EWMH on X11), so it follows every way in and out.
class ShowDesktop : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)

public:
    explicit ShowDesktop(QObject *parent = nullptr);

    bool active() const;

    // Hides every window, or brings them back.
    Q_INVOKABLE void toggle();
    // Brings the windows back; nothing happens when they are not hidden.
    Q_INVOKABLE void restore();

Q_SIGNALS:
    void activeChanged();

private:
    bool m_active = false;
};
