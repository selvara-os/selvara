/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "activewindow.h"

#include <QDBusConnection>

using namespace Qt::StringLiterals;

void ActiveWindow::exportOnBus()
{
    QDBusConnection::sessionBus().registerObject(u"/ActiveWindow"_s, this, QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableInvokables);
}

void ActiveWindow::setGeometry(const QRect &geometry)
{
    if (m_geometry != geometry) {
        m_geometry = geometry;
        Q_EMIT geometryChanged();
    }
}

void ActiveWindow::setPid(int pid)
{
    if (m_pid != pid) {
        m_pid = pid;
        Q_EMIT geometryChanged();
    }
}
