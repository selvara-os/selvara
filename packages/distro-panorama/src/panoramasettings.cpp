// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "panoramasettings.h"

#include <KConfigGroup>

#include <algorithm>
#include <cmath>
#include <iterator>

using namespace Qt::StringLiterals;

PanoramaSettings::PanoramaSettings(QObject *parent)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s, KConfig::NoGlobals))
    , m_globals(KSharedConfig::openConfig(u"kdeglobals"_s, KConfig::NoGlobals))
    , m_watcher(KConfigWatcher::create(m_config))
    , m_globalsWatcher(KConfigWatcher::create(m_globals))
    , m_kwin(KSharedConfig::openConfig(u"kwinrc"_s, KConfig::NoGlobals))
{
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, &PanoramaSettings::read);
    connect(m_globalsWatcher.data(), &KConfigWatcher::configChanged, this, &PanoramaSettings::read);
    read();
}

int PanoramaSettings::hotCorner() const
{
    m_kwin->reparseConfiguration();
    return m_kwin->group(u"Effect-@DISTRO_ID@_panorama"_s).readEntry("BorderActivate", 7);
}

qreal PanoramaSettings::glassBlurRadius() const
{
    return m_glassBlurRadius;
}

void PanoramaSettings::refresh()
{
    read();
}

PanoramaSettings::Level PanoramaSettings::level() const
{
    return m_level;
}

bool PanoramaSettings::reduceTransparency() const
{
    return m_reduceTransparency;
}

bool PanoramaSettings::dark() const
{
    return m_dark;
}

QColor PanoramaSettings::accent() const
{
    return m_accent;
}

// The level of the system, lowered by KWin's own animation speed the way
// the window motion reads it (ADR-0137): 0 is Minimal, below 1 Reduced.
void PanoramaSettings::read()
{
    m_config->reparseConfiguration();
    m_globals->reparseConfiguration();
    m_kwin->reparseConfiguration();

    const KConfigGroup appearance = m_config->group(u"Appearance"_s);
    const QString name = appearance.readEntry("AnimationLevel", u"Full"_s);
    Level system = Full;
    if (name.compare(u"Minimal"_s, Qt::CaseInsensitive) == 0) {
        system = Minimal;
    } else if (name.compare(u"Reduced"_s, Qt::CaseInsensitive) == 0) {
        system = Reduced;
    }
    const double factor = m_globals->group(u"KDE"_s).readEntry("AnimationDurationFactor", 1.0);
    Level speed = Full;
    if (factor <= 0) {
        speed = Minimal;
    } else if (factor < 1) {
        speed = Reduced;
    }
    m_level = std::max(system, speed);

    m_reduceTransparency = appearance.readEntry("ReduceTransparency", false);
    // The accent of the design tokens when none is chosen.
    m_accent = appearance.readEntry("AccentColor", QColor(u"@DISTRO_COLOR_ACCENT@"_s));
    m_dark = m_globals->group(u"General"_s).readEntry("ColorScheme", u"@DISTRO_NAME@Dark"_s).endsWith(u"Dark"_s);

    // KWin's table: per downsampling pass {first offset, last offset}, the
    // fifteen strengths spread over the passes by the width of their range.
    struct Pass {
        double minOffset;
        double maxOffset;
    };
    static constexpr Pass passes[] = {{1.0, 2.0}, {2.0, 3.0}, {2.0, 5.0}, {3.0, 8.0}};
    constexpr int steps = 15;
    double total = 0;
    for (const Pass &pass : passes) {
        total += pass.maxOffset - pass.minOffset;
    }
    const int strength = std::clamp(m_kwin->group(u"Effect-blur"_s).readEntry("BlurStrength", 15), 1, steps);
    int remaining = steps;
    int index = 0;
    for (int i = 0; i < int(std::size(passes)); ++i) {
        int count = int(std::ceil((passes[i].maxOffset - passes[i].minOffset) / total * steps));
        remaining -= count;
        if (remaining < 0) {
            count += remaining;
        }
        for (int j = 1; j <= count; ++j, ++index) {
            if (index == strength - 1) {
                const double offset = passes[i].minOffset + (passes[i].maxOffset - passes[i].minOffset) / count * j;
                m_glassBlurRadius = offset * std::pow(2.0, i + 1);
            }
        }
    }

    Q_EMIT changed();
}
