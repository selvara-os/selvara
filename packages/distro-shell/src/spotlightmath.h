/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QLocale>
#include <QString>

#include <optional>

// The calculator of Search's instant answers: expressions typed the way
// people write them, in English or Italian, with either decimal separator.
namespace SpotlightMath
{
struct Value {
    double number = 0;
    // The text did something: an operator, a function or a percentage, not
    // only a number on its own.
    bool computed = false;
    // Something unfinished at the end ("2+3*", "(4+1") was left out.
    bool partial = false;
};

// A number as typed ("1.234,5", "1,5", "0xff"). With one separator followed
// by three digits the locale says whether it groups or marks decimals.
std::optional<double> parseNumber(const QString &text, const QLocale &locale);

// Nothing when any part of the text is not understood: a search for an
// application never reads as a sum.
std::optional<Value> evaluate(const QString &text, const QLocale &locale);

// For reading (grouped digits) and for the clipboard (no grouping), in the
// locale's notation.
QString format(double number, const QLocale &locale, int significant = 12);
QString plain(double number, const QLocale &locale, int significant = 12);
}
