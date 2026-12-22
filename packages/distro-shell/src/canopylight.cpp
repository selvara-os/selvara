/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "canopylight.h"

#include "sunclock.h"

#include <QTimeZone>

#include <algorithm>
#include <cmath>
#include <chrono>

using namespace Qt::StringLiterals;

namespace
{
constexpr double twilight = 45.0;
const QColor dawn(255, 168, 92);
const QColor leaf(196, 228, 150);
const QColor night(36, 58, 120);

QColor mix(const QColor &a, const QColor &b, double t)
{
    t = std::clamp(t, 0.0, 1.0);
    return QColor::fromRgbF(a.redF() + (b.redF() - a.redF()) * t,
                            a.greenF() + (b.greenF() - a.greenF()) * t,
                            a.blueF() + (b.blueF() - a.blueF()) * t);
}

double smooth(double t)
{
    t = std::clamp(t, 0.0, 1.0);
    return t * t * (3 - 2 * t);
}
}

CanopyLight::CanopyLight(QObject *parent)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_watcher(KConfigWatcher::create(m_config))
{
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Canopy"_s) {
            update();
        }
    });
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &CanopyLight::update);
    update();
}

bool CanopyLight::isActive() const
{
    return m_active;
}

QColor CanopyLight::wallpaperTint() const
{
    return m_wallpaper;
}

QColor CanopyLight::glassTint() const
{
    return m_glass;
}

QColor CanopyLight::tintAt(double minutes, double rise, double set, double intensity, double maxAlpha)
{
    QColor color;
    double strength;
    if (minutes >= rise && minutes <= set) {
        // Daylight: warm at the edges, leaf green around noon.
        const double p = (minutes - rise) / std::max(1.0, set - rise);
        const double s = std::sin(M_PI * p);
        color = mix(dawn, leaf, smooth(s * 1.6));
        strength = 0.55 + 0.45 * (1 - s);
    } else {
        // Outside daylight: warm for a short twilight, then night blue.
        const double away = minutes < rise ? rise - minutes : minutes - set;
        const double wrapped = away;
        color = mix(dawn, night, smooth(wrapped / twilight));
        strength = 0.55 + 0.45 * smooth(wrapped / twilight);
    }
    color.setAlphaF(std::clamp(intensity * maxAlpha * strength, 0.0, 1.0));
    return color;
}

void CanopyLight::update()
{
    const KConfigGroup group(m_config, u"Canopy"_s);
    const bool active = group.readEntry("Enabled", false);
    const double intensity = std::clamp(group.readEntry("Intensity", 50), 0, 100) / 100.0;
    QColor wallpaper = Qt::transparent;
    QColor glass = Qt::transparent;
    if (active && intensity > 0) {
        double rise = 7 * 60;
        double set = 19 * 60;
        if (group.readEntry("Mode", u"sun"_s) == u"hours"_s) {
            rise = std::clamp(group.readEntry("StartHour", 7), 0, 23) * 60;
            set = std::clamp(group.readEntry("EndHour", 19), 1, 24) * 60;
            if (set <= rise) {
                set = rise + 60;
            }
        } else {
            double latitude = 0;
            double longitude = 0;
            if (SunClock::zoneCoordinates(QTimeZone::systemTimeZoneId(), &latitude, &longitude)) {
                const SunClock::Times t = SunClock::times(QDate::currentDate(), latitude, longitude);
                if (!t.alwaysUp && !t.alwaysDown && t.sunrise.isValid() && t.sunset.isValid()) {
                    const QDateTime r = t.sunrise.toLocalTime();
                    const QDateTime s = t.sunset.toLocalTime();
                    rise = r.time().hour() * 60 + r.time().minute();
                    set = s.time().hour() * 60 + s.time().minute();
                    if (set <= rise) {
                        rise = 7 * 60;
                        set = 19 * 60;
                    }
                } else if (t.alwaysUp) {
                    rise = 0;
                    set = 24 * 60;
                }
            }
        }
        const QTime now = QTime::currentTime();
        const double minutes = now.hour() * 60 + now.minute();
        wallpaper = tintAt(minutes, rise, set, intensity, 0.22);
        glass = tintAt(minutes, rise, set, intensity, 0.14);
    }
    // At most once a minute, and not at all while it is off.
    if (active) {
        m_timer.start(std::chrono::seconds(60));
    } else {
        m_timer.stop();
    }
    if (active != m_active || wallpaper != m_wallpaper || glass != m_glass) {
        m_active = active;
        m_wallpaper = wallpaper;
        m_glass = glass;
        Q_EMIT changed();
    }
}
