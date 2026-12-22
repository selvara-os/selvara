/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QPointer>
#include <QRegion>
#include <QSet>

class QWindow;

// The shell's surfaces in the X11 session (ADR-0219). On Wayland they are
// layer-shell surfaces; on X11 the same windows, with the same layer-shell
// properties set from QML, become ordinary windows that KWin X11 stacks,
// places and focuses the same way through EWMH: the window type follows
// the layer and scope (desktop, dock, notification, popups above the
// rest), the position and size follow the anchors and margins on the
// window's screen, an exclusion zone becomes a _NET_WM_STRUT_PARTIAL, the
// keyboard interactivity decides whether the window takes focus, and the
// input region is the window's XShape input shape. QML keeps one code path.
class X11ShellWindows : public QObject
{
    Q_OBJECT

public:
    // True in an X11 session (Qt's xcb platform).
    static bool isActive();

    explicit X11ShellWindows(QObject *parent = nullptr);

    // Places a window again after its margins changed.
    static void place(QWindow *window);
    // Input shape: where the window takes pointer input; an empty region
    // takes none, a null region the whole window.
    static void setInputRegion(QWindow *window, const QRegion &region);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void prepare(QWindow *window);
    static void applyStrut(QWindow *window);
    static void takeKeyboard(QWindow *window);

    QSet<QWindow *> m_prepared;
    // Shown windows that take the keyboard once they are on screen.
    QSet<QWindow *> m_focusOnExpose;
};
