/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QList>
#include <QVariantList>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QScreen>
#include <QString>
#include <QTimer>
#include <QWindow>

// The outputs the shell may put surfaces on, and the recovery of surfaces the
// compositor took away (Nightly 4, item 3).
//
// When the last output goes (a monitor in standby, a cable pulled) Qt creates
// a placeholder screen, KWin closes every layer surface that was on the
// output (zwlr_layer_surface_v1.closed), and LayerShellQt closes the window.
// A window closed that way stays closed: the shell opened it once, at its
// start. When an output comes back nothing opened the windows again, so the
// bar, the dock and the widgets were gone until the shell was restarted.
//
// This class
//  - lists only the real outputs (never the placeholder), so no surface is
//    ever created for the placeholder screen;
//  - reports whether there is one at all (available), which the always
//    visible windows follow with their visible property;
//  - opens again, on a real output, a window that the compositor closed
//    (a Close event the shell did not ask for) as soon as one exists.
namespace QtWaylandClient
{
class QWaylandShellIntegration;
}

class ScreenGuard : public QObject
{
    Q_OBJECT
    // The real outputs, in the order of QGuiApplication::screens().
    Q_PROPERTY(QVariantList screens READ screens NOTIFY screensChanged)
    // The first real output, or null when there is none. Like the entries
    // of screens, an object of QML's Screen type (width, height, name, ...),
    // the one the shell's windows take as their screen.
    Q_PROPERTY(QObject *primary READ primary NOTIFY screensChanged)
    // Whether there is a real output. Changes after screensChanged, so a
    // window that follows it already has its screen when it is shown.
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)

public:
    explicit ScreenGuard(QObject *parent = nullptr);

    QVariantList screens() const;
    QObject *primary() const;
    bool available() const;

    // The QScreen behind a QML Screen object (or a QScreen).
    static QScreen *screenOfObject(QObject *object) { return screenOf(object); }

    // Whether the screen is Qt's stand-in for "no output".
    static bool isPlaceholder(const QScreen *screen);

    // Registers a layer-shell window of the shell: when the compositor
    // closes it as its output goes, it is opened again on its targetScreen
    // (a property of the window) once that output is back. Windows that
    // were not registered (popups, menus) are never touched.
    Q_INVOKABLE void keep(QWindow *window);
    // Registers a layer-shell window that is shown and hidden by the shell's
    // own logic (popups, banners): it only gets the layer-shell role back on
    // each new platform window; its visibility is not touched.
    Q_INVOKABLE void keepRole(QWindow *window);

    bool eventFilter(QObject *watched, QEvent *event) override;

Q_SIGNALS:
    void screensChanged();
    void availableChanged();

private:
    friend class ScreenGuardTest;

    struct Closed {
        QPointer<QWindow> window;
        int attempts = 0;
    };

    // The QML Screen object of a screen, made once and kept until the
    // screen goes (QML reads width and height from it, which a QScreen
    // does not have).
    QObject *info(QScreen *screen) const;
    // The QScreen behind a QML Screen object or a QScreen.
    static QScreen *screenOf(QObject *object);

    // Remembers the layer-shell integration LayerShellQt put on this
    // window's platform window.
    void learnLayerShell(QWindow *window);
    void trackWindow(QWindow *window);
    void forgetWindow(const QWindow *window);

    void refresh();
    // Opens the kept windows on their target screens (the start-up order:
    // create, role, show).
    void showKept();
    bool hasRole(const QWindow *window) const;
    void reopenSoon();
    void reopen();

    QList<QScreen *> m_screens;
    mutable QHash<QScreen *, QObject *> m_infos;
    bool m_available = false;
    QList<QPointer<QWindow>> m_kept;
    QList<QPointer<QWindow>> m_roleOnly;
    QSet<const QWindow *> m_registered;
    // LayerShellQt gives a window the layer-shell role once, when its QML
    // attached object is made, and only on the platform window that exists
    // then. A platform window made later (after the compositor closed the
    // surface, or after the window changed screen) is an ordinary xdg
    // toplevel, and the compositor ends the connection when it gets a buffer
    // before the configure. The integration is put back on each new platform
    // window of a kept window.
    QtWaylandClient::QWaylandShellIntegration *m_layerShell = nullptr;
    QList<Closed> m_closed;
    // When each window was last opened again, and how many times in a row
    // within the settle window: a window the compositor keeps closing is
    // left alone.
    struct History {
        qint64 last = 0;
        int streak = 0;
    };
    QHash<const QWindow *, History> m_history;
    QTimer m_reopen;
    // When an output last went: the compositor closes the surfaces of an
    // output as it goes, so only a close right after that is its doing; the
    // shell closes windows of its own (the startup curtains) at other times.
    QElapsedTimer m_sinceRemoval;
};
