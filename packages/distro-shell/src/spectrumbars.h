/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "visualizercore.h"

#include <QColor>
#include <QPointer>
#include <QQuickItem>
#include <QVariantList>

#include <array>
#include <span>

class SpectrumSource;

// The bars of one Audio Visualizer widget: as many as the width takes, as
// tall as the height at most, drawn as one scene graph node whose memory only
// changes when the number of bars does. With Qt's software renderer, which
// draws no such node, the widget draws rectangles from barX(), barHeight()
// and revision instead.
class SpectrumBars : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged)
    // The widget can be seen: set by the QML, which knows the windows, the
    // lock screen and the desktop being shown.
    Q_PROPERTY(bool live READ live WRITE setLive NOTIFY liveChanged)
    Q_PROPERTY(int barCount READ barCount NOTIFY layoutChanged)
    Q_PROPERTY(qreal barWidth READ barWidth NOTIFY layoutChanged)
    Q_PROPERTY(bool softwareGraphics READ softwareGraphics CONSTANT)
    // Changes with the heights, with the software renderer only.
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    explicit SpectrumBars(QQuickItem *parent = nullptr);
    ~SpectrumBars() override;

    QColor color() const;
    void setColor(const QColor &color);
    bool live() const;
    void setLive(bool live);
    int barCount() const;
    qreal barWidth() const;
    bool softwareGraphics() const;
    int revision() const;

    Q_INVOKABLE qreal barX(int bar) const;
    Q_INVOKABLE qreal barHeight(int bar) const;
    // Whether the windows (rects in the screens' coordinates) hide all of
    // area.
    Q_INVOKABLE bool covered(const QRectF &area, const QVariantList &windows) const;
    // The player changed: listen again at once.
    Q_INVOKABLE void soundChanged();

    // One update of the heights; true when every bar rests.
    bool advance(std::span<const float, Visualizer::binCount> magnitudes, int sampleRate);

Q_SIGNALS:
    void colorChanged();
    void liveChanged();
    void layoutChanged();
    void revisionChanged();

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;

private:
    void redraw();

    QPointer<SpectrumSource> m_source;
    Visualizer::BarLayout m_layout;
    Visualizer::BandMap m_bands;
    std::array<float, Visualizer::maxBars> m_levels{};
    QColor m_color;
    bool m_live = false;
    int m_revision = 0;
};
