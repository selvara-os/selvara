// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KSharedConfig>

// How one desktop gives way to the next, as KWin 6.3.6 keeps it in kwinrc.
// The desktops themselves (how many, their names) are KWin's to save: they
// are changed through org.kde.KWin.VirtualDesktopManager.
namespace DesktopsConfig
{
enum class Animation {
    Slide,
    Fade,
    None,
};

// The two KWin effects, [Plugins] <name>Enabled.
Animation animation(const KSharedConfig::Ptr &config);
void setAnimation(const KSharedConfig::Ptr &config, Animation animation);
// [Windows] RollOverDesktops: past the last desktop comes the first.
bool wraps(const KSharedConfig::Ptr &config);
void setWraps(const KSharedConfig::Ptr &config, bool wraps);
void reset(const KSharedConfig::Ptr &config);
}
