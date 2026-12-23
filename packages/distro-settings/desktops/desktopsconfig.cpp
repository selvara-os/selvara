// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "desktopsconfig.h"

#include <KConfigGroup>

using namespace Qt::StringLiterals;

namespace DesktopsConfig
{
Animation animation(const KSharedConfig::Ptr &config)
{
    const KConfigGroup plugins = config->group(u"Plugins"_s);
    if (plugins.readEntry("fadedesktopEnabled", false)) {
        return Animation::Fade;
    }
    return plugins.readEntry("slideEnabled", true) ? Animation::Slide : Animation::None;
}

void setAnimation(const KSharedConfig::Ptr &config, Animation animation)
{
    KConfigGroup plugins = config->group(u"Plugins"_s);
    plugins.writeEntry("slideEnabled", animation == Animation::Slide, KConfig::Notify);
    plugins.writeEntry("fadedesktopEnabled", animation == Animation::Fade, KConfig::Notify);
    config->sync();
}

bool wraps(const KSharedConfig::Ptr &config)
{
    return config->group(u"Windows"_s).readEntry("RollOverDesktops", false);
}

void setWraps(const KSharedConfig::Ptr &config, bool wraps)
{
    config->group(u"Windows"_s).writeEntry("RollOverDesktops", wraps, KConfig::Notify);
    config->sync();
}

void reset(const KSharedConfig::Ptr &config)
{
    KConfigGroup plugins = config->group(u"Plugins"_s);
    plugins.revertToDefault("slideEnabled", KConfig::Notify);
    plugins.revertToDefault("fadedesktopEnabled", KConfig::Notify);
    config->group(u"Windows"_s).revertToDefault("RollOverDesktops", KConfig::Notify);
    config->sync();
}
}
