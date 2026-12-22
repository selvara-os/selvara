/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QString>

namespace Selvara::Calculator {

struct Evaluation
{
    bool ok = false;
    QString value;
    QString error;
};

class Engine
{
public:
    static Evaluation evaluateScientific(const QString &expression, bool degrees);
    static Evaluation evaluateProgrammer(const QString &expression, int base);
    static QString formatInteger(const QString &value, int inputBase, int outputBase, QString *error = nullptr);
    static bool bitIsSet(const QString &value, int base, unsigned int bit);
    static QString toggleBit(const QString &value, int base, unsigned int bit, QString *error = nullptr);
};

}
