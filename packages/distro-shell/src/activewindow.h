/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QRect>

// The place of the active window on the screen, for the apps that need it:
// on Wayland an app does not know where its own window is, and Quick Look
// grows out of the icon selected in Files (item 12). The shell's task model
// knows it (Shell.qml keeps geometry up to date); D-Bus:
// org.@DISTRO_ID@.ActiveWindow on /ActiveWindow of the shell's bus name.
class ActiveWindow : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.ActiveWindow")
    // The active window's frame (decoration included), in screen pixels.
    Q_PROPERTY(QRect geometry READ geometry WRITE setGeometry NOTIFY geometryChanged FINAL)
    Q_PROPERTY(int pid READ pid WRITE setPid NOTIFY geometryChanged FINAL)

public:
    using QObject::QObject;

    void exportOnBus();

    QRect geometry() const { return m_geometry; }
    void setGeometry(const QRect &geometry);
    int pid() const { return m_pid; }
    void setPid(int pid);

    // D-Bus: the frame of the active window and its process id (0 when
    // no window is active).
    Q_INVOKABLE Q_SCRIPTABLE QRect Geometry() const { return m_geometry; }
    Q_INVOKABLE Q_SCRIPTABLE int Pid() const { return m_pid; }

Q_SIGNALS:
    void geometryChanged();

private:
    QRect m_geometry;
    int m_pid = 0;
};
