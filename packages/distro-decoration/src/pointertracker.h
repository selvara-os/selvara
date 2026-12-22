// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QPointer>

#include <memory>

namespace KWin
{
class Window;
}

namespace Selvara
{

/**
 * Which window is under the pointer, for the whole process.
 *
 * KDecoration only tells a decoration about the pointer over the
 * decoration itself. Inside KWin this asks KWin's input redirection which
 * window is at the pointer position (InputRedirection::findToplevel, the
 * call KWin makes for its own pointer focus) whenever the pointer moves or
 * the stacking order changes, and announces only the changes. Outside KWin
 * (no input redirection) it is not available and never announces anything.
 */
class PointerTracker : public QObject
{
    Q_OBJECT
public:
    static std::shared_ptr<PointerTracker> get();
    ~PointerTracker() override;

    bool isAvailable() const;
    KWin::Window *hovered() const;

Q_SIGNALS:
    void hoveredChanged(KWin::Window *previous, KWin::Window *current);

private:
    PointerTracker();
    void update();

    QPointer<KWin::Window> m_hovered;
    bool m_available = false;
};

} // namespace Selvara
