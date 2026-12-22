/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "showdesktop.h"

#include <KWindowSystem>

ShowDesktop::ShowDesktop(QObject *parent)
    : QObject(parent)
    , m_active(KWindowSystem::showingDesktop())
{
    connect(KWindowSystem::self(), &KWindowSystem::showingDesktopChanged, this, [this](bool showing) {
        if (showing != m_active) {
            m_active = showing;
            Q_EMIT activeChanged();
        }
    });
}

bool ShowDesktop::active() const
{
    return m_active;
}

void ShowDesktop::toggle()
{
    KWindowSystem::setShowingDesktop(!m_active);
}

void ShowDesktop::restore()
{
    if (m_active) {
        KWindowSystem::setShowingDesktop(false);
    }
}
