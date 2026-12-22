// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "wheelscroll.h"

#include "appearance.h"

#include <QEasingCurve>
#include <QFontMetrics>
#include <QGuiApplication>
#include <QPropertyAnimation>
#include <QQuickItem>
#include <QQuickWindow>
#include <QStyleHints>
#include <QWheelEvent>

#include <algorithm>
#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
// The animation of one flickable; a child of it, so it goes with it.
QPropertyAnimation *animationOf(QQuickItem *flickable)
{
    const QString name = u"wheelScroll"_s;
    auto *animation = flickable->findChild<QPropertyAnimation *>(name, Qt::FindDirectChildrenOnly);
    if (!animation) {
        animation = new QPropertyAnimation(flickable, "contentY", flickable);
        animation->setObjectName(name);
        animation->setEasingCurve(QEasingCurve::OutCubic);
    }
    return animation;
}

constexpr int fullDuration = 200;
}

void WheelScroll::install(Appearance *appearance)
{
    static WheelScroll *filter = nullptr;
    if (filter || !qApp) {
        return;
    }
    filter = new WheelScroll(appearance);
    filter->setParent(qApp);
    qApp->installEventFilter(filter);
}

WheelScroll::WheelScroll(Appearance *appearance)
    : QObject(nullptr)
    , m_appearance(appearance)
{
}

qreal WheelScroll::step()
{
    // Files (Dolphin) moves wheelScrollLines rows of wheelScrollLines lines
    // per notch, and its rows are about one and a half text lines tall
    // (measured in the VM: 153 px per notch with the default font, against
    // 103 px for lines * lines * font height). The same distance here.
    const int lines = std::max(1, QGuiApplication::styleHints()->wheelScrollLines());
    return qreal(lines) * lines * std::round(QFontMetrics(QGuiApplication::font()).height() * 1.5);
}

bool WheelScroll::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() != QEvent::Wheel) {
        return false;
    }
    auto *item = qobject_cast<QQuickItem *>(watched);
    if (!item || !item->inherits("QQuickFlickable")) {
        return false;
    }
    return scroll(item, static_cast<QWheelEvent *>(event));
}

bool WheelScroll::scroll(QQuickItem *flickable, QWheelEvent *event)
{
    // A touchpad has pixel deltas and its own momentum; a zoom or a
    // sideways scroll is not ours; a list can opt out.
    if (event->source() != Qt::MouseEventNotSynthesized || event->phase() != Qt::NoScrollPhase || !event->pixelDelta().isNull()
        || event->angleDelta().y() == 0 || event->modifiers() != Qt::NoModifier) {
        return false;
    }
    const QVariant optOut = flickable->property("systemWheelScroll");
    if (optOut.isValid() && !optOut.toBool()) {
        return false;
    }
    if (!flickable->isEnabled() || !flickable->property("interactive").toBool()) {
        return false;
    }

    const qreal height = flickable->height();
    const qreal contentHeight = flickable->property("contentHeight").toReal();
    const qreal topMargin = flickable->property("topMargin").toReal();
    const qreal bottomMargin = flickable->property("bottomMargin").toReal();
    const qreal originY = flickable->property("originY").toReal();
    if (contentHeight + topMargin + bottomMargin <= height) {
        return false;
    }
    const qreal minY = originY - topMargin;
    const qreal maxY = originY + contentHeight + bottomMargin - height;

    QPropertyAnimation *animation = animationOf(flickable);

    const bool running = animation->state() == QAbstractAnimation::Running;
    const qreal contentY = flickable->property("contentY").toReal();
    const qreal from = running ? animation->endValue().toReal() : contentY;
    qreal target = std::clamp(from - event->angleDelta().y() / 120.0 * step(), minY, maxY);
    const qreal ratio = flickable->window() ? flickable->window()->effectiveDevicePixelRatio() : 1.0;
    target = std::round(target * ratio) / ratio;
    if (qFuzzyCompare(target + 1, from + 1)) {
        // At the end of the list: the page or list around it may scroll,
        // unless this list is still moving there.
        if (running) {
            event->accept();
        }
        return running;
    }

    animation->stop();
    const int duration = std::lround(fullDuration * (m_appearance ? m_appearance->animationScale() : 1.0));
    if (duration == 0) {
        flickable->setProperty("contentY", target);
    } else {
        animation->setDuration(duration);
        animation->setStartValue(contentY);
        animation->setEndValue(target);
        animation->start();
    }
    event->accept();
    return true;
}
