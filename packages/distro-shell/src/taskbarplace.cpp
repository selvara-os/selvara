/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "taskbarplace.h"

QObject *TaskbarPlace::primary() const
{
    return m_primary;
}

void TaskbarPlace::setPrimary(QObject *bar)
{
    if (m_primary == bar) {
        return;
    }
    if (m_primary) {
        disconnect(m_primary, &QObject::destroyed, this, &TaskbarPlace::primaryChanged);
    }
    m_primary = bar;
    if (bar) {
        connect(bar, &QObject::destroyed, this, &TaskbarPlace::primaryChanged);
    }
    Q_EMIT primaryChanged();
}
