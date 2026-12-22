/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QWindow>
#include <QPointF>
#include <QPointer>
#include <QRect>

class QQuickWindow;
class QWindow;

// Window helpers the QML side of the shell needs.
class ShellSurface : public QObject
{
    Q_OBJECT
    // A trace of the surfaces' state for hunting flicker and hide-and-show
    // loops, on with @DISTRO_ID@_SURFACE_TRACE=1 in the shell's environment.
    Q_PROPERTY(bool tracing READ tracing CONSTANT)
    // This is the shell's first start in this login (autologin included):
    // the opening of the session (the rings and the reveal, ADR-0502)
    // plays then and never again until the next login, not when the shell
    // is started again inside the same session.
    Q_PROPERTY(bool loginStart READ loginStart CONSTANT)

public:
    using QObject::QObject;

    bool tracing() const;
    bool loginStart() const;
    // Writes a line of the trace, with the time in milliseconds.
    Q_INVOKABLE void trace(const QString &line);
    // Traces the window's frames and its visibility from now on.
    Q_INVOKABLE void traceWindow(QQuickWindow *window, const QString &name);

    // Restricts where the window receives pointer input. On Wayland this is
    // the surface input region: outside it clicks reach the windows below.
    // An empty rectangle means no input at all.
    Q_INVOKABLE void setInputRegion(QWindow *window, const QRect &rect);
    // Places a layer surface anchored to the top and left edges at a point
    // of the screen (its layer-shell margins), so a popup's surface can be
    // only as large as what it draws (ADR-0172).
    Q_INVOKABLE void setLayerPosition(QWindow *window, int x, int y);
    Q_INVOKABLE void setLayerMargins(QWindow *window, int left, int top, int right, int bottom);
    // Anchors a layer surface along one edge of the screen, "bottom", "top",
    // "left" or "right", for the whole length of that edge, with its
    // exclusion zone along it.
    Q_INVOKABLE void setEdge(QWindow *window, const QString &edge);
    // A surface that is hidden most of the time (popups) gives back its
    // graphics context, buffers and scene graph when hidden, and builds
    // them again when shown. With software rendering each popup otherwise
    // keeps about 65 MB of memory after its first use (ADR-0137).
    Q_INVOKABLE void releaseWhenHidden(QWindow *window);
};

// Whether the pointer is on a window, and where, from the window's own
// events. A hover handler cannot tell: a control under the pointer takes
// the hover for itself, and the handlers of the items around it then say
// the pointer has left. On Wayland "on the window" means on the part of
// the surface that takes input.
class PointerWatcher : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QWindow *window READ window WRITE setWindow NOTIFY windowChanged)
    Q_PROPERTY(bool inside READ inside NOTIFY insideChanged)
    Q_PROPERTY(QPointF position READ position NOTIFY positionChanged)

public:
    using QObject::QObject;

    QWindow *window() const;
    void setWindow(QWindow *window);
    bool inside() const;
    QPointF position() const;

    bool eventFilter(QObject *watched, QEvent *event) override;

Q_SIGNALS:
    void windowChanged();
    void insideChanged();
    void positionChanged();

private:
    void setInside(bool inside);

    QPointer<QWindow> m_window;
    bool m_inside = false;
    QPointF m_position;
};
