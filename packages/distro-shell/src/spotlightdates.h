/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "spotlightanswer.h"

#include <QDateTime>
#include <QLocale>

// Dates and clocks: "days until 25 dec", "today + 45 days", "time in tokyo",
// "15:00 london in new york". Only the system's time zone database is read.
namespace SpotlightDates
{
SpotlightAnswer answer(const QString &query, const QLocale &locale, const QDateTime &now);
}
