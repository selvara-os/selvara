/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "spotlightanswer.h"

#include <QLocale>

// Unit conversions in the words people use, English and Italian
// ("10 km in miles", "2 ore in minuti", "quanti piedi in un miglio"). A
// quantity on its own gets its most useful conversions.
namespace SpotlightUnits
{
SpotlightAnswer answer(const QString &query, const QLocale &locale);
}
