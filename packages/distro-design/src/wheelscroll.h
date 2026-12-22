// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QPointer>

class Appearance;
class QQuickItem;
class QWheelEvent;

// One distance per notch of a mouse wheel, in every list and page of our
// applications.
//
// Qt Quick's Flickable turns a notch into a flick: the distance depends on
// the time since the previous wheel event and on the last three velocity
// samples, which stay in the buffer between scrolls, so the same notch
// moves the content a different distance each time, and a notch that
// arrives while the content is still moving can move it almost nothing
// (QQuickFlickable::wheelEvent, classic branch). Kirigami's pages use a
// fixed 20 pixels per line instead, which is not what the file manager
// scrolls. This filter takes the wheel events of a mouse (not a touchpad,
// whose pixel deltas and momentum Flickable already handles) before the
// Flickable sees them and scrolls its content by the distance the file
// manager scrolls per notch: wheelScrollLines lines of wheelScrollLines
// text lines (QAbstractSlider with Dolphin's single step). Notches that
// arrive during the movement add to its target, so N notches always move
// N steps. The movement is eased, over the time of the animation level.
class WheelScroll : public QObject
{
    Q_OBJECT

public:
    // Installs the filter on the application, once; the animation level
    // comes from appearance.
    static void install(Appearance *appearance);

    // The distance of one notch, in pixels.
    static qreal step();

    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    explicit WheelScroll(Appearance *appearance);

    bool scroll(QQuickItem *flickable, QWheelEvent *event);

    QPointer<Appearance> m_appearance;
};
