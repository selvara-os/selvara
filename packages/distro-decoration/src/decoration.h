// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "spring.h"
#include "theme.h"

#include <KDecoration3/Decoration>
#include <KDecoration3/DecorationButtonGroup>

#include <QElapsedTimer>
#include <QPointer>
#include <QTimer>

#include <memory>

namespace KWin
{
class Window;
}

namespace Selvara
{

class PointerTracker;

/**
 * The @DISTRO_NAME@ window decoration: a glass title bar with the title in
 * the middle and the dot-matrix close, minimise and maximise buttons, which
 * light up in their colours while the pointer is anywhere over the window
 * (docs/features/window-controls.md).
 */
class Decoration : public KDecoration3::Decoration
{
    Q_OBJECT
public:
    explicit Decoration(QObject *parent, const QVariantList &args);
    ~Decoration() override;

    bool init() override;
    void paint(QPainter *painter, const QRectF &repaintArea) override;

    Theme &theme() const;
    bool isDark() const;
    const Colors &colors() const;
    /** The scale the window is drawn at (device pixels per logical one). */
    qreal scale() const;
    /** How far the buttons have moved to their colours: 0 at rest, 1 lit. */
    qreal lit() const;

protected:
    void hoverEnterEvent(QHoverEvent *event) override;
    void hoverLeaveEvent(QHoverEvent *event) override;

private:
    void updateBorders();
    void updateTitleBar();
    void updateButtonsGeometry();
    void updateShadow();
    void updateBlur();
    // The title bar is glass: KWin blurs behind it and the user has not
    // reduced transparency. Otherwise it is drawn opaque, never as clear
    // glass without the blur (Nightly 2, P1-4).
    bool glassShown() const;
    void setHovered(bool onWindow, bool onDecoration);
    void startFade();
    void tick();
    QRectF buttonsArea() const;
    QPainterPath titleBarPath(qreal inset) const;
    bool isMaximized() const;

    std::shared_ptr<Theme> m_theme;
    std::shared_ptr<PointerTracker> m_tracker;
    QPointer<KWin::Window> m_window;
    KDecoration3::DecorationButtonGroup *m_left = nullptr;
    KDecoration3::DecorationButtonGroup *m_right = nullptr;

    bool m_onWindow = false;
    bool m_onDecoration = false;
    qreal m_target = 0;
    Spring m_spring;
    // Minimal animation level: a plain cross-fade from m_fadeFrom.
    qreal m_fadeFrom = 0;
    qint64 m_fadeStart = 0;
    QElapsedTimer m_clock;
    QTimer m_frame;
    qreal m_lit = 0;
};

} // namespace Selvara
