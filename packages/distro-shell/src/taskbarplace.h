/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QPointer>

// The main screen's taskbar, for the popups that were not opened from a
// button of a bar (a shortcut, the keyboard): a popup stands beside the bar
// it was opened from, or beside this one (ShellPopup.qml reads the bar's
// edge, depth and ends from the window, so an open popup moves with it).
// A C++ singleton: the shell's QML files are loaded from their own folder,
// where a QML singleton of the module is not seen as one.
class TaskbarPlace : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QObject *primary READ primary WRITE setPrimary NOTIFY primaryChanged)

public:
    using QObject::QObject;

    QObject *primary() const;
    void setPrimary(QObject *bar);

Q_SIGNALS:
    void primaryChanged();

private:
    QPointer<QObject> m_primary;
};
