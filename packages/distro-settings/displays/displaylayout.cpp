/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "displaylayout.h"

#include <algorithm>

using namespace Qt::StringLiterals;

namespace DisplayLayout
{
QList<QSize> sizesDescending(const QList<ModeEntry> &modes)
{
    QList<QSize> sizes;
    for (const ModeEntry &mode : modes) {
        if (!sizes.contains(mode.size)) {
            sizes.append(mode.size);
        }
    }
    std::sort(sizes.begin(), sizes.end(), [](const QSize &a, const QSize &b) {
        const qint64 areaA = qint64(a.width()) * a.height();
        const qint64 areaB = qint64(b.width()) * b.height();
        if (areaA != areaB) {
            return areaA > areaB;
        }
        if (a.width() != b.width()) {
            return a.width() > b.width();
        }
        return a.height() > b.height();
    });
    return sizes;
}

QList<ModeEntry> modesOfSize(const QList<ModeEntry> &modes, const QSize &size)
{
    QList<ModeEntry> found;
    QList<int> refreshHundredths;
    for (const ModeEntry &mode : modes) {
        if (mode.size != size) {
            continue;
        }
        // The same refresh rate twice (two modes that differ only in their
        // id) is offered once: the choice is the refresh rate, not the id.
        const int hundredths = qRound(mode.refresh * 100);
        if (refreshHundredths.contains(hundredths)) {
            continue;
        }
        refreshHundredths.append(hundredths);
        found.append(mode);
    }
    std::sort(found.begin(), found.end(), [](const ModeEntry &a, const ModeEntry &b) {
        return a.refresh > b.refresh;
    });
    return found;
}

int indexOfSize(const QList<QSize> &sizes, const QSize &size)
{
    const int index = sizes.indexOf(size);
    return index < 0 ? 0 : index;
}

double scaleForPercent(int percent)
{
    return percent / 100.0;
}

int percentForScale(double scale)
{
    int best = scalePercents.first();
    double bestDistance = -1;
    for (const int percent : scalePercents) {
        const double distance = qAbs(scaleForPercent(percent) - scale);
        if (bestDistance < 0 || distance < bestDistance) {
            best = percent;
            bestDistance = distance;
        }
    }
    return best;
}

QString resolutionText(const QSize &size)
{
    return u"%1 × %2"_s.arg(size.width()).arg(size.height());
}

QString refreshText(float refresh)
{
    // Whole rates without decimals, everything else with two: "60 Hz",
    // "59.94 Hz".
    const double value = qRound(refresh * 100) / 100.0;
    const QString number = qAbs(value - qRound(value)) < 0.005 ? QString::number(qRound(value)) : QString::number(value, 'f', 2);
    return u"%1 Hz"_s.arg(number);
}

int rotationIndex(int rotationFlag)
{
    switch (rotationFlag) {
    case 2: // Left
        return 1;
    case 4: // Inverted
        return 2;
    case 8: // Right
        return 3;
    default:
        return 0;
    }
}

int rotationFlag(int index)
{
    switch (index) {
    case 1:
        return 2;
    case 2:
        return 4;
    case 3:
        return 8;
    default:
        return 1;
    }
}

int temperatureForWarmth(int warmth)
{
    const int clamped = std::clamp(warmth, 0, 100);
    // 6500 K (barely warm) down to 3000 K (warmest).
    return 6500 - clamped * 35;
}

int warmthForTemperature(int kelvin)
{
    const int clamped = std::clamp(kelvin, 3000, 6500);
    return qRound((6500 - clamped) / 35.0);
}

QString temperatureText(int kelvin)
{
    return u"%1 K"_s.arg(kelvin);
}

namespace
{
// The positions an edge of the dragged screen can take to sit exactly on
// an edge of another screen.
QList<int> verticalAnchors(const QRect &rect)
{
    return {rect.left(), rect.right() + 1};
}

QList<int> horizontalAnchors(const QRect &rect)
{
    return {rect.top(), rect.bottom() + 1};
}
}

QPoint snappedPosition(const QRect &wanted, const QList<QRect> &others, int tolerance)
{
    QList<int> xAnchors{0};
    QList<int> yAnchors{0};
    for (const QRect &other : others) {
        xAnchors += verticalAnchors(other);
        yAnchors += horizontalAnchors(other);
    }

    int x = wanted.x();
    int y = wanted.y();
    int bestX = tolerance + 1;
    int bestY = tolerance + 1;
    for (const int anchor : xAnchors) {
        const int distance = qAbs(wanted.left() - anchor);
        if (distance <= tolerance && distance < bestX) {
            bestX = distance;
            x = anchor;
        }
        const int rightDistance = qAbs(wanted.right() + 1 - anchor);
        if (rightDistance <= tolerance && rightDistance < bestX) {
            bestX = rightDistance;
            x = anchor - wanted.width();
        }
    }
    for (const int anchor : yAnchors) {
        const int distance = qAbs(wanted.top() - anchor);
        if (distance <= tolerance && distance < bestY) {
            bestY = distance;
            y = anchor;
        }
        const int bottomDistance = qAbs(wanted.bottom() + 1 - anchor);
        if (bottomDistance <= tolerance && bottomDistance < bestY) {
            bestY = bottomDistance;
            y = anchor - wanted.height();
        }
    }
    return QPoint(x, y);
}

QPoint steppedPosition(const QRect &current, int dx, int dy, const QList<QRect> &others, int tolerance)
{
    const QRect wanted = current.translated(dx, dy);
    const QPoint snapped = snappedPosition(wanted, others, tolerance);
    return snapped == current.topLeft() ? wanted.topLeft() : snapped;
}

QPoint placedPosition(const QRect &wanted, const QList<QRect> &others, int tolerance)
{
    QRect rect = wanted;
    rect.moveTo(snappedPosition(rect, others, tolerance));
    // A few rounds: leaving one display may land on another.
    for (int round = 0; round < 4 && overlaps(rect, others); ++round) {
        for (const QRect &other : others) {
            if (!rect.intersects(other)) {
                continue;
            }
            const int left = rect.right() + 1 - other.left();
            const int right = other.right() + 1 - rect.left();
            const int up = rect.bottom() + 1 - other.top();
            const int down = other.bottom() + 1 - rect.top();
            const int least = std::min({left, right, up, down});
            if (least == left) {
                rect.translate(-left, 0);
            } else if (least == right) {
                rect.translate(right, 0);
            } else if (least == up) {
                rect.translate(0, -up);
            } else {
                rect.translate(0, down);
            }
        }
    }
    return rect.topLeft();
}

bool overlaps(const QRect &rect, const QList<QRect> &others)
{
    for (const QRect &other : others) {
        if (rect.intersects(other)) {
            return true;
        }
    }
    return false;
}

QRect bounds(const QList<QRect> &rects)
{
    if (rects.isEmpty()) {
        return QRect();
    }
    QRect total = rects.first();
    for (const QRect &rect : rects) {
        total = total.united(rect);
    }
    return total;
}
}
