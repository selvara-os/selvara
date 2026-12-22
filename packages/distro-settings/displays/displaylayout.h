/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QRect>
#include <QSize>
#include <QString>

// The decisions of the Displays page that are plain arithmetic, apart from
// the screen library and the module: which sizes a display offers, how the
// refresh rates of one size are ordered, a scale as a percentage, and where
// a display lands when it is dragged next to the others.
namespace DisplayLayout
{
// One resolution a display can run, with its refresh rate.
struct ModeEntry {
    QString id;
    QSize size;
    float refresh = 0;

    bool operator==(const ModeEntry &other) const
    {
        return id == other.id;
    }
};

// The scales the page offers, in percent.
inline const QList<int> scalePercents{100, 125, 150, 200};

// Every size the display offers, largest first, each once.
QList<QSize> sizesDescending(const QList<ModeEntry> &modes);

// The modes of one size, fastest refresh first.
QList<ModeEntry> modesOfSize(const QList<ModeEntry> &modes, const QSize &size);

int indexOfSize(const QList<QSize> &sizes, const QSize &size);

double scaleForPercent(int percent);
// The percentage of a scale, or the first one when the scale is not one of
// the offered ones.
int percentForScale(double scale);

// "1920 × 1080" (multiplication sign, not the letter x).
QString resolutionText(const QSize &size);
// "60 Hz", "59.94 Hz".
QString refreshText(float refresh);

// KScreen numbers a rotation with a bit (None 1, Left 2, Inverted 4,
// Right 8); the page numbers them 0 to 3 in the same order.
int rotationIndex(int rotationFlag);
int rotationFlag(int index);

// A warmth from 0 (barely warm) to 100 (warmest) as Kelvin, and back.
// The screen keeps at most 6500 K by day and is never warmer than 3000 K.
int temperatureForWarmth(int warmth);
int warmthForTemperature(int kelvin);
QString temperatureText(int kelvin);

// A display dragged to `wanted` sits exactly beside or above the others
// when it is within `tolerance` pixels of one of their edges. Returns the
// position it takes.
QPoint snappedPosition(const QRect &wanted, const QList<QRect> &others, int tolerance = 24);

// Where a display lands after one arrow-key step from `current`: snapped as
// above, unless snapping would put it back where it was (a step smaller
// than the tolerance would then never leave an edge), in which case it
// takes the step as it is.
QPoint steppedPosition(const QRect &current, int dx, int dy, const QList<QRect> &others, int tolerance = 24);

// Where a display dropped at `wanted` by the pointer lands: snapped to the
// edges of the others as above and, when it was let go over another one,
// pushed out of it the shortest way, so it ends up beside it. Callers check
// `overlaps` on the result: with displays all around, it may still overlap.
QPoint placedPosition(const QRect &wanted, const QList<QRect> &others, int tolerance = 24);

// Whether two screens would show the same pixels.
bool overlaps(const QRect &rect, const QList<QRect> &others);

// The rectangle that holds every display.
QRect bounds(const QList<QRect> &rects);
}
