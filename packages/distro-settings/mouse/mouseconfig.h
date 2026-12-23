// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KSharedConfig>

// How long two clicks may be apart and still count as a double-click:
// kdeglobals [KDE] DoubleClickInterval, which the applications read.
namespace MouseConfig
{
constexpr int defaultDoubleClick = 400;
constexpr int shortestDoubleClick = 150;
constexpr int longestDoubleClick = 1000;

int doubleClickInterval(const KSharedConfig::Ptr &globals);
void setDoubleClickInterval(const KSharedConfig::Ptr &globals, int milliseconds);
void resetDoubleClickInterval(const KSharedConfig::Ptr &globals);
}
