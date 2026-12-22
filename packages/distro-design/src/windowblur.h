// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QRectF>
#include <QWindow>
#include <QtQmlIntegration>

// Asks the compositor to blur what is behind a part of a window: the
// glass sidebar and title bar of an application (docs/beta1-spec.md 6.7).
// The window has to be see-through there for the blur to show.
class WindowBlur : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QWindow *window READ window WRITE setWindow NOTIFY windowChanged)
    // The part to blur, in the window's coordinates.
    Q_PROPERTY(QRectF area READ area WRITE setArea NOTIFY areaChanged)
    // More parts, for an L-shaped glass (a title bar and a sidebar).
    Q_PROPERTY(QList<QRectF> areas READ areas WRITE setAreas NOTIFY areasChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
    using QObject::QObject;

    QWindow *window() const;
    void setWindow(QWindow *window);
    QRectF area() const;
    void setArea(const QRectF &area);
    QList<QRectF> areas() const;
    void setAreas(const QList<QRectF> &areas);
    bool active() const;
    void setActive(bool active);

Q_SIGNALS:
    void windowChanged();
    void areaChanged();
    void areasChanged();
    void activeChanged();

private:
    void apply();

    QWindow *m_window = nullptr;
    QRectF m_area;
    QList<QRectF> m_areas;
    bool m_active = true;
};
