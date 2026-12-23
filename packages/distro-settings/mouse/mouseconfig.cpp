// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "mouseconfig.h"

#include <KConfigGroup>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace MouseConfig
{
int doubleClickInterval(const KSharedConfig::Ptr &globals)
{
    return std::clamp(globals->group(u"KDE"_s).readEntry("DoubleClickInterval", defaultDoubleClick), shortestDoubleClick, longestDoubleClick);
}

void setDoubleClickInterval(const KSharedConfig::Ptr &globals, int milliseconds)
{
    globals->group(u"KDE"_s).writeEntry("DoubleClickInterval", std::clamp(milliseconds, shortestDoubleClick, longestDoubleClick), KConfig::Notify);
    globals->sync();
}

void resetDoubleClickInterval(const KSharedConfig::Ptr &globals)
{
    globals->group(u"KDE"_s).revertToDefault("DoubleClickInterval", KConfig::Notify);
    globals->sync();
}
}
