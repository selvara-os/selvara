// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "decoration.h"
#include "button.h"
#include "pointertracker.h"

#include <KDecoration3/DecoratedWindow>
#include <KDecoration3/DecorationSettings>
#include <KDecoration3/DecorationShadow>

#include <KPluginFactory>

#include <QFontMetricsF>
#include <QHoverEvent>
#include <QPainter>
#include <QPainterPath>

// KWin's window, the parent KWin gives every decoration, and its output's
// refresh rate (kwin-dev).
#include <core/output.h>
#include <effect/effecthandler.h>
#include <window.h>

#include <algorithm>
#include <chrono>
#include <cmath>

K_PLUGIN_FACTORY_WITH_JSON(SelvaraDecorationFactory, "metadata.json", registerPlugin<Selvara::Decoration>();)

namespace Selvara
{

namespace
{
// Repaints while the colour moves when the refresh rate is not known.
constexpr int s_defaultFrameMs = 16;
}

Decoration::Decoration(QObject *parent, const QVariantList &args)
    : KDecoration3::Decoration(parent, args)
    , m_theme(Theme::get())
    , m_window(qobject_cast<KWin::Window *>(parent))
    , m_spring(m_theme->springResponse(), m_theme->springDamping())
{
    m_frame.setTimerType(Qt::PreciseTimer);
    connect(&m_frame, &QTimer::timeout, this, &Decoration::tick);
}

Decoration::~Decoration() = default;

Theme &Decoration::theme() const
{
    return *m_theme;
}

bool Decoration::isDark() const
{
    // The window's own palette: the colour scheme of the system, or the one
    // an application asked for.
    return window()->palette().color(QPalette::Window).lightness() < 128;
}

const Colors &Decoration::colors() const
{
    return m_theme->colors(isDark());
}

qreal Decoration::scale() const
{
    const qreal s = window()->scale();
    return s > 0 ? s : 1.0;
}

qreal Decoration::lit() const
{
    return std::clamp(m_lit, 0.0, 1.0);
}

bool Decoration::isMaximized() const
{
    return window()->isMaximized();
}

bool Decoration::init()
{
    KDecoration3::DecoratedWindow *w = window();

    m_left = new KDecoration3::DecorationButtonGroup(KDecoration3::DecorationButtonGroup::Position::Left, this, &Button::create);
    m_right = new KDecoration3::DecorationButtonGroup(KDecoration3::DecorationButtonGroup::Position::Right, this, &Button::create);
    // Connected after the groups, which recreate their buttons on the same
    // signals: the new buttons get their places here.
    connect(settings().get(), &KDecoration3::DecorationSettings::decorationButtonsLeftChanged, this, &Decoration::updateButtonsGeometry);
    connect(settings().get(), &KDecoration3::DecorationSettings::decorationButtonsRightChanged, this, &Decoration::updateButtonsGeometry);
    connect(settings().get(), &KDecoration3::DecorationSettings::fontChanged, this, qOverload<>(&Decoration::update));
    // The application menu button comes and goes with the window's menus:
    // the group on the right keeps to the edge, and the title moves.
    connect(m_right, &KDecoration3::DecorationButtonGroup::geometryChanged, this, [this] {
        const QPointF pos(size().width() - m_theme->edgeMargin() - m_right->geometry().width(), 0);
        if (m_right->geometry().topLeft() != pos) {
            m_right->setPos(pos);
        }
        update();
    });
    connect(m_left, &KDecoration3::DecorationButtonGroup::geometryChanged, this, qOverload<>(&Decoration::update));

    connect(w, &KDecoration3::DecoratedWindow::activeChanged, this, [this] {
        updateShadow();
        updateBlur();
        update();
    });
    connect(m_theme.get(), &Theme::buttonStyleChanged, this, qOverload<>(&Decoration::update));
    connect(m_theme.get(), &Theme::reduceTransparencyChanged, this, [this] {
        updateBlur();
        update();
    });
    connect(w, &KDecoration3::DecoratedWindow::paletteChanged, this, [this] {
        updateShadow();
        update();
    });
    connect(w, &KDecoration3::DecoratedWindow::captionChanged, this, [this] {
        update(titleBar());
    });
    connect(w, &KDecoration3::DecoratedWindow::widthChanged, this, [this] {
        updateTitleBar();
        updateButtonsGeometry();
        updateBlur();
    });
    connect(w, &KDecoration3::DecoratedWindow::maximizedChanged, this, [this] {
        updateBorders();
        updateTitleBar();
        updateButtonsGeometry();
        updateBlur();
        update();
    });
    connect(w, &KDecoration3::DecoratedWindow::scaleChanged, this, qOverload<>(&Decoration::update));
    // New borders take effect when KWin applies the decoration's next
    // state; the sizes that depend on them follow then.
    connect(this, &KDecoration3::Decoration::bordersChanged, this, [this] {
        updateTitleBar();
        updateButtonsGeometry();
        updateBlur();
    });

    updateBorders();
    updateTitleBar();
    updateButtonsGeometry();
    updateShadow();
    updateBlur();
    setOpaque(false);

    m_clock.start();
    m_tracker = PointerTracker::get();
    if (m_tracker->isAvailable() && m_window) {
        connect(m_tracker.get(), &PointerTracker::hoveredChanged, this, [this](KWin::Window *previous, KWin::Window *current) {
            if (previous == m_window || current == m_window) {
                setHovered(current == m_window, m_onDecoration);
            }
        });
        setHovered(m_tracker->hovered() == m_window, false);
    }
    return true;
}

void Decoration::updateBorders()
{
    const qreal border = isMaximized() ? 0 : m_theme->border();
    setBorders(QMarginsF(border, m_theme->titleHeight(), border, border));
    const qreal resize = isMaximized() ? 0 : m_theme->resizeMargin();
    setResizeOnlyBorders(QMarginsF(resize, 0, resize, resize));
}

void Decoration::updateTitleBar()
{
    setTitleBar(QRectF(0, 0, size().width(), borderTop()));
}

void Decoration::updateButtonsGeometry()
{
    const QSizeF cell(m_theme->buttonWidth(), m_theme->titleHeight());
    for (KDecoration3::DecorationButtonGroup *group : {m_left, m_right}) {
        const auto buttons = group->buttons();
        for (KDecoration3::DecorationButton *button : buttons) {
            button->setGeometry(QRectF(QPointF(0, 0), cell));
        }
    }
    m_left->setPos(QPointF(m_theme->edgeMargin(), 0));
    m_right->setPos(QPointF(size().width() - m_theme->edgeMargin() - m_right->geometry().width(), 0));
    update();
}

void Decoration::updateShadow()
{
    auto shadow = std::make_shared<KDecoration3::DecorationShadow>();
    shadow->setShadow(m_theme->shadow(isDark(), window()->isActive()));
    shadow->setPadding(m_theme->shadowPadding());
    shadow->setInnerShadowRect(m_theme->shadowInnerRect());
    setShadow(shadow);
}

QPainterPath Decoration::titleBarPath(qreal inset) const
{
    // The window's outline with round top corners, inset by @p inset; the
    // bottom corners belong to the client and the rounded-corners effect.
    const QRectF r = rect().adjusted(inset, inset, -inset, -inset);
    const qreal radius = std::max(0.0, m_theme->radius() - inset);
    QPainterPath path;
    path.moveTo(r.left(), r.bottom());
    path.lineTo(r.left(), r.top() + radius);
    path.arcTo(QRectF(r.left(), r.top(), 2 * radius, 2 * radius), 180, -90);
    path.lineTo(r.right() - radius, r.top());
    path.arcTo(QRectF(r.right() - 2 * radius, r.top(), 2 * radius, 2 * radius), 90, -90);
    path.lineTo(r.right(), r.bottom());
    path.closeSubpath();
    return path;
}

bool Decoration::glassShown() const
{
    // KWin loads its blur only where it can draw it (not on a software
    // renderer); the effects handler exists while KWin composites.
    return !m_theme->reduceTransparency() && KWin::effects && KWin::effects->isEffectLoaded(QStringLiteral("blur"));
}

void Decoration::updateBlur()
{
    // KWin blurs what is behind the title bar (glass, docs/beta1-spec.md
    // 6.7); the client below draws its own content. An opaque title bar
    // needs no blur.
    if (!glassShown()) {
        setBlurRegion(QRegion());
        return;
    }
    QPainterPath area;
    area.addRect(QRectF(0, 0, size().width(), borderTop()));
    if (!isMaximized()) {
        area = area.intersected(titleBarPath(0));
    }
    setBlurRegion(QRegion(area.toFillPolygon().toPolygon()));
}

void Decoration::paint(QPainter *painter, const QRectF &repaintArea)
{
    Colors c = colors();
    const bool active = window()->isActive();
    if (!glassShown()) {
        c.header.setAlpha(255);
        c.headerInactive.setAlpha(255);
    }
    const QRectF title(0, 0, size().width(), borderTop());

    painter->save();
    painter->setRenderHint(QPainter::Antialiasing);
    painter->setPen(Qt::NoPen);
    if (isMaximized()) {
        painter->fillRect(title, active ? c.header : c.headerInactive);
    } else {
        QPainterPath header;
        header.addRect(title);
        if (KWin::effects && KWin::effects->isEffectLoaded(QStringLiteral("kwin4_effect_shapecorners"))) {
            // The rounded-corners effect draws the window's outline all
            // around, title bar included: a second one here would double
            // it along the top corners.
            painter->fillPath(titleBarPath(0).intersected(header), active ? c.header : c.headerInactive);
        } else {
            // The outline first, then the title bar inside it, so the two
            // translucent colours do not add up.
            const QPainterPath outer = titleBarPath(0);
            const QPainterPath inner = titleBarPath(m_theme->border());
            painter->fillPath(outer.subtracted(inner), active ? c.outline : c.outlineInactive);
            painter->fillPath(inner.intersected(header), active ? c.header : c.headerInactive);
        }
    }
    painter->restore();

    // The title in the middle of the window, or in the middle of the space
    // the buttons leave when it does not fit there.
    painter->save();
    const QFont font = settings()->font();
    painter->setFont(font);
    painter->setPen(active ? c.text : c.textInactive);
    const QFontMetricsF metrics(font);
    const qreal spacer = m_theme->titleSpacer();
    const qreal left = m_left->buttons().isEmpty() ? m_theme->edgeMargin() : m_left->geometry().right() + spacer;
    const qreal right = m_right->buttons().isEmpty() ? title.width() - m_theme->edgeMargin() : m_right->geometry().left() - spacer;
    const QString caption = window()->caption();
    const qreal captionWidth = metrics.horizontalAdvance(caption);
    QRectF captionRect(title.center().x() - captionWidth / 2, 0, captionWidth, title.height());
    if (captionRect.left() < left || captionRect.right() > right) {
        captionRect = QRectF(left, 0, std::max(0.0, right - left), title.height());
    }
    painter->drawText(captionRect, Qt::AlignCenter, metrics.elidedText(caption, Qt::ElideRight, captionRect.width()));
    painter->restore();

    m_left->paint(painter, repaintArea);
    m_right->paint(painter, repaintArea);
}

void Decoration::hoverEnterEvent(QHoverEvent *event)
{
    KDecoration3::Decoration::hoverEnterEvent(event);
    setHovered(m_onWindow, true);
}

void Decoration::hoverLeaveEvent(QHoverEvent *event)
{
    KDecoration3::Decoration::hoverLeaveEvent(event);
    setHovered(m_onWindow, false);
}

void Decoration::setHovered(bool onWindow, bool onDecoration)
{
    m_onWindow = onWindow;
    m_onDecoration = onDecoration;
    const qreal target = (onWindow || onDecoration) ? 1.0 : 0.0;
    if (target != m_target) {
        m_target = target;
        startFade();
    }
}

void Decoration::startFade()
{
    if (m_theme->reducedMotion()) {
        m_fadeFrom = m_lit;
        m_fadeStart = m_clock.elapsed();
    } else {
        m_spring.start(m_lit, m_spring.isSettled() ? 0.0 : m_spring.velocity(), m_target);
    }
    // One step per frame of the screen the window is on.
    int interval = s_defaultFrameMs;
    if (m_window && m_window->output() && m_window->output()->refreshRate() > 0) {
        interval = std::max(1, int(1000000 / m_window->output()->refreshRate()));
    }
    m_frame.start(interval);
}

void Decoration::tick()
{
    bool settled = false;
    if (m_theme->reducedMotion()) {
        const qreal t = std::min(1.0, qreal(m_clock.elapsed() - m_fadeStart) / std::max(1, m_theme->fadeDuration()));
        m_lit = m_fadeFrom + (m_target - m_fadeFrom) * t;
        settled = t >= 1.0;
    } else {
        m_lit = m_spring.update(std::chrono::milliseconds(m_clock.elapsed()));
        settled = m_spring.isSettled();
    }
    for (KDecoration3::DecorationButtonGroup *group : {m_left, m_right}) {
        const auto buttons = group->buttons();
        for (KDecoration3::DecorationButton *button : buttons) {
            button->update();
        }
    }
    if (settled) {
        m_frame.stop();
    }
}

} // namespace Selvara

#include "decoration.moc"
