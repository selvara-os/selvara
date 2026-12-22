/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spectrumbars.h"

#include "spectrumsource.h"

#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGRendererInterface>
#include <QSGVertexColorMaterial>

#include <algorithm>
#include <cmath>
#include <numbers>

namespace
{
// The outline of a bar: two half circles of this many segments each.
constexpr int capSegments = 6;
constexpr int outlinePoints = 2 * (capSegments + 1);
// An inner and an outer ring, with half a device pixel each way, so the
// edges are smooth without multisampling.
constexpr int barVertices = 2 * outlinePoints;
constexpr int barIndices = (outlinePoints - 2) * 3 + outlinePoints * 6;
static_assert(Visualizer::maxBars * barVertices <= 0xffff);

void writeIndices(quint16 *index, int bars)
{
    for (int bar = 0; bar < bars; ++bar) {
        const int base = bar * barVertices;
        // The inside: a fan over the inner ring.
        for (int i = 1; i < outlinePoints - 1; ++i) {
            *index++ = quint16(base);
            *index++ = quint16(base + i);
            *index++ = quint16(base + i + 1);
        }
        // The fading edge between the rings.
        for (int i = 0; i < outlinePoints; ++i) {
            const int next = (i + 1) % outlinePoints;
            *index++ = quint16(base + i);
            *index++ = quint16(base + outlinePoints + i);
            *index++ = quint16(base + outlinePoints + next);
            *index++ = quint16(base + i);
            *index++ = quint16(base + outlinePoints + next);
            *index++ = quint16(base + next);
        }
    }
}
}

SpectrumBars::SpectrumBars(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
}

SpectrumBars::~SpectrumBars()
{
    if (m_source) {
        m_source->removeView(this);
    }
}

void SpectrumBars::componentComplete()
{
    QQuickItem::componentComplete();
    m_source = SpectrumSource::instance();
    m_source->addView(this);
}

QColor SpectrumBars::color() const
{
    return m_color;
}

void SpectrumBars::setColor(const QColor &color)
{
    if (color != m_color) {
        m_color = color;
        update();
        Q_EMIT colorChanged();
    }
}

bool SpectrumBars::live() const
{
    return m_live;
}

void SpectrumBars::setLive(bool live)
{
    if (live == m_live) {
        return;
    }
    m_live = live;
    if (!live) {
        m_levels.fill(0);
        redraw();
    }
    Q_EMIT liveChanged();
    if (m_source) {
        m_source->viewChanged();
    }
}

int SpectrumBars::barCount() const
{
    return m_layout.count;
}

qreal SpectrumBars::barWidth() const
{
    return m_layout.width;
}

bool SpectrumBars::softwareGraphics() const
{
    return QQuickWindow::graphicsApi() == QSGRendererInterface::Software;
}

int SpectrumBars::revision() const
{
    return m_revision;
}

qreal SpectrumBars::barX(int bar) const
{
    return m_layout.left + bar * (m_layout.width + m_layout.gap);
}

// A resting bar is a dot, as high as it is wide.
qreal SpectrumBars::barHeight(int bar) const
{
    if (bar < 0 || bar >= m_layout.count) {
        return 0;
    }
    const qreal rest = std::min(m_layout.width, height());
    return rest + (height() - rest) * m_levels[bar];
}

bool SpectrumBars::covered(const QRectF &area, const QVariantList &windows) const
{
    QList<QRect> rects;
    rects.reserve(windows.size());
    for (const QVariant &window : windows) {
        rects.append(window.toRectF().toAlignedRect());
    }
    return Visualizer::covered(area.toAlignedRect(), rects);
}

void SpectrumBars::soundChanged()
{
    if (m_source) {
        m_source->soundChanged();
    }
}

bool SpectrumBars::advance(std::span<const float, Visualizer::binCount> magnitudes, int sampleRate)
{
    if (!m_live) {
        return true;
    }
    if (m_bands.bars() != m_layout.count || m_bands.sampleRate() != sampleRate) {
        m_bands.build(m_layout.count, sampleRate);
    }
    bool changed = false;
    bool atRest = true;
    for (int i = 0; i < m_layout.count; ++i) {
        const float next = Visualizer::decayed(m_levels[i], m_bands.level(i, magnitudes));
        changed = changed || next != m_levels[i];
        atRest = atRest && next == 0;
        m_levels[i] = next;
    }
    if (changed) {
        redraw();
    }
    return atRest;
}

void SpectrumBars::redraw()
{
    if (softwareGraphics()) {
        ++m_revision;
        Q_EMIT revisionChanged();
    } else {
        update();
    }
}

void SpectrumBars::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() == oldGeometry.size()) {
        return;
    }
    // Only the drawing follows the size: the capture is not touched.
    m_layout = Visualizer::barLayout(newGeometry.width());
    std::fill(m_levels.begin() + m_layout.count, m_levels.end(), 0.0f);
    Q_EMIT layoutChanged();
    redraw();
}

void SpectrumBars::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickItem::itemChange(change, value);
    if (change == ItemDevicePixelRatioHasChanged) {
        update();
    }
}

QSGNode *SpectrumBars::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    if (softwareGraphics() || m_layout.count == 0 || height() <= 0) {
        delete oldNode;
        return nullptr;
    }
    const int vertexCount = m_layout.count * barVertices;
    const int indexCount = m_layout.count * barIndices;
    auto *node = static_cast<QSGGeometryNode *>(oldNode);
    if (!node) {
        node = new QSGGeometryNode;
        auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0, 0);
        geometry->setDrawingMode(QSGGeometry::DrawTriangles);
        node->setGeometry(geometry);
        node->setMaterial(new QSGVertexColorMaterial);
        node->setFlags(QSGNode::OwnsGeometry | QSGNode::OwnsMaterial);
    }
    QSGGeometry *geometry = node->geometry();
    if (geometry->vertexCount() != vertexCount) {
        geometry->allocate(vertexCount, indexCount);
        writeIndices(geometry->indexDataAsUShort(), m_layout.count);
    }

    // The vertex colour material takes premultiplied colours.
    const float alpha = m_color.alphaF();
    const auto red = uchar(std::lround(m_color.redF() * alpha * 255));
    const auto green = uchar(std::lround(m_color.greenF() * alpha * 255));
    const auto blue = uchar(std::lround(m_color.blueF() * alpha * 255));
    const auto opaque = uchar(std::lround(alpha * 255));
    const qreal half = 0.5 / (window() ? window()->effectiveDevicePixelRatio() : 1.0);

    QSGGeometry::ColoredPoint2D *vertices = geometry->vertexDataAsColoredPoint2D();
    for (int bar = 0; bar < m_layout.count; ++bar) {
        const qreal tall = barHeight(bar);
        const qreal radius = std::min(m_layout.width, tall) / 2;
        const qreal centreX = barX(bar) + m_layout.width / 2;
        const qreal top = height() - tall;
        QSGGeometry::ColoredPoint2D *ring = vertices + bar * barVertices;
        for (int i = 0; i < outlinePoints; ++i) {
            // The top cap from left to right, then the bottom one back.
            const bool upper = i <= capSegments;
            const int step = upper ? i : i - capSegments - 1;
            const qreal angle = (upper ? std::numbers::pi : 0.0) + std::numbers::pi * step / capSegments;
            const qreal dx = std::cos(angle);
            const qreal dy = std::sin(angle);
            const qreal centreY = upper ? top + radius : height() - radius;
            const qreal inner = std::max(0.0, radius - half);
            const qreal outer = radius + half;
            ring[i].set(float(centreX + dx * inner), float(centreY + dy * inner), red, green, blue, opaque);
            ring[outlinePoints + i].set(float(centreX + dx * outer), float(centreY + dy * outer), 0, 0, 0, 0);
        }
    }
    geometry->markVertexDataDirty();
    geometry->markIndexDataDirty();
    node->markDirty(QSGNode::DirtyGeometry);
    return node;
}
