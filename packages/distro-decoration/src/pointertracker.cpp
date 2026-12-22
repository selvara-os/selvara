// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "pointertracker.h"

// KWin's own interfaces (kwin-dev): the plugin runs inside KWin and is
// built against exactly the KWin it runs with.
#include <input.h>
#include <window.h>
#include <workspace.h>

namespace Selvara
{

namespace
{
std::weak_ptr<PointerTracker> s_tracker;
}

std::shared_ptr<PointerTracker> PointerTracker::get()
{
    std::shared_ptr<PointerTracker> tracker = s_tracker.lock();
    if (!tracker) {
        tracker.reset(new PointerTracker());
        s_tracker = tracker;
    }
    return tracker;
}

PointerTracker::PointerTracker()
{
    KWin::InputRedirection *input = KWin::input();
    KWin::Workspace *workspace = KWin::Workspace::self();
    if (!input || !workspace) {
        return;
    }
    m_available = true;
    connect(input, &KWin::InputRedirection::globalPointerChanged, this, &PointerTracker::update);
    // A window that opens, closes, rises or moves under a pointer at rest.
    connect(workspace, &KWin::Workspace::stackingOrderChanged, this, &PointerTracker::update);
    update();
}

PointerTracker::~PointerTracker() = default;

bool PointerTracker::isAvailable() const
{
    return m_available;
}

KWin::Window *PointerTracker::hovered() const
{
    return m_hovered.data();
}

void PointerTracker::update()
{
    KWin::InputRedirection *input = KWin::input();
    KWin::Window *window = input ? input->findToplevel(input->globalPointer()) : nullptr;
    if (window == m_hovered.data()) {
        return;
    }
    KWin::Window *previous = m_hovered.data();
    m_hovered = window;
    Q_EMIT hoveredChanged(previous, window);
}

} // namespace Selvara
