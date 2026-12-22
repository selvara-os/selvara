/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KSharedConfig>

#include <QColor>
#include <QDateTime>
#include <QObject>
#include <QTimer>

// Canopy light (docs/beta1-signature-features.md 17): a soft colour over the
// wallpaper and the glass that follows the hours of the day, warm at dawn and
// dusk, leaf green by day and deep blue at night. Off by default.
// Settings are in @DISTRO_ID@rc [Canopy]: Enabled, Intensity (0 to 100),
// Mode ("sun", the default, or "hours") and, for "hours", StartHour and
// EndHour. "sun" uses sunrise and sunset worked out on the computer from the
// time zone (SunClock, ADR-0365), never a location. The colours are worked out
// at most once a minute: no animation runs while nothing changes.
class CanopyLight : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ isActive NOTIFY changed)
    // Over the wallpaper, and over a glass surface; transparent when off.
    Q_PROPERTY(QColor wallpaperTint READ wallpaperTint NOTIFY changed)
    Q_PROPERTY(QColor glassTint READ glassTint NOTIFY changed)

public:
    explicit CanopyLight(QObject *parent = nullptr);

    bool isActive() const;
    QColor wallpaperTint() const;
    QColor glassTint() const;

    // The tint for a moment of the day. minutes is the minutes since local
    // midnight, rise and set the daylight limits in the same unit, intensity
    // 0 to 1. Public for the tests.
    static QColor tintAt(double minutes, double rise, double set, double intensity, double maxAlpha);

Q_SIGNALS:
    void changed();

private:
    void update();

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
    QTimer m_timer;
    bool m_active = false;
    QColor m_wallpaper = Qt::transparent;
    QColor m_glass = Qt::transparent;
};
