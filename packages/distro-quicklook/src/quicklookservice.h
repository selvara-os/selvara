/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDBusContext>
#include <QDBusServiceWatcher>
#include <QElapsedTimer>
#include <QObject>
#include <QRect>
#include <QStringList>
#include <QTimer>

class QuickLookBackend;

// Quick Look stays running between two looks, with its window ready, so the
// space bar shows the panel within one or two frames instead of waiting for
// a program to start (item 12: 100 ms budget). Files asks for it over D-Bus
// (org.@DISTRO_ID@.QuickLook, activated on demand and woken by Files when it
// opens); after some minutes without a look the program leaves, so the
// memory is given back on a 4 GB computer.
class QuickLookService : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.QuickLook")
    // For the window: where the selected icon is on the screen (empty when
    // unknown), and whether the up and down keys move too (list view).
    Q_PROPERTY(QRect origin READ origin NOTIFY showRequested FINAL)
    Q_PROPERTY(bool vertical READ vertical NOTIFY showRequested FINAL)

public:
    QuickLookService(QuickLookBackend *backend, bool resident, QObject *parent = nullptr);

    QRect origin() const { return m_origin; }
    bool vertical() const { return m_vertical; }
    bool isOpen() const { return m_open; }

    // Called by the window when its closing animation has ended.
    Q_INVOKABLE void notifyClosed();
    // Called by the window when the first frame of a look is on screen.
    Q_INVOKABLE void notifyShown();
    // Called by the window after an animation with the time between its
    // frames, in milliseconds (logged with the timing category).
    Q_INVOKABLE void reportFrames(const QString &animation, const QList<qreal> &intervals);

public Q_SLOTS:
    // Shows the panel for current, moving through files (the order of the
    // view in Files; empty: the folder of current). x, y, width and height
    // are the selected icon in the caller's window, whose size is
    // windowWidth by windowHeight; width 0 when unknown.
    Q_SCRIPTABLE void Show(const QStringList &files, const QString &current, int x, int y, int width, int height, bool vertical, int windowWidth, int windowHeight);
    // The same with the icon already on the screen (standalone program).
    void showAt(const QStringList &files, const QString &current, const QRect &origin, bool vertical);
    // Closes the panel, as the space bar does.
    Q_SCRIPTABLE void Close();
    // Does nothing: calling it starts Quick Look ahead of the first look.
    Q_SCRIPTABLE void Prepare();

Q_SIGNALS:
    // The file shown changed: Files selects it.
    Q_SCRIPTABLE void Selected(const QString &path);
    // The panel has closed.
    Q_SCRIPTABLE void Closed();

    void showRequested();
    void closeRequested();
    // Files has opened: the window draws once, unseen, so the first look
    // does not pay for loading its graphics.
    void warmUpRequested();

private:
    // The panel belongs to the window that asked for it: it closes when
    // that program ends or another application's window becomes active.
    void follow(const QString &caller);
    void checkOwner();

    QDBusServiceWatcher m_callerWatcher;
    QTimer m_ownerCheck;
    uint m_callerPid = 0;
    QuickLookBackend *m_backend;
    bool m_resident;
    bool m_open = false;
    QRect m_origin;
    bool m_vertical = false;
    QTimer m_idle;
    QElapsedTimer m_since;
};
