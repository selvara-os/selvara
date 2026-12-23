/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>

// The warnings of the computer's own battery (ADR-0985). At the low level
// the power service posts its notice and the taskbar shows it; this adds the
// sound. A worn battery can fall from a quarter to nothing in a moment, so
// below a certain health it is told earlier, with a notice that says why.
class BatteryAlert : public QObject
{
    Q_OBJECT

public:
    enum Warning {
        None,
        Early,
        Low,
    };

    // Health under which the charge shown can no longer be trusted, and the
    // charge at which such a battery is warned about.
    static constexpr int wornHealth = 60;
    static constexpr int earlyPercent = 30;
    // A warning comes again only once the charge is this much above it, or
    // after the charger was plugged in.
    static constexpr int rearm = 5;

    explicit BatteryAlert(QObject *parent = nullptr);

    // The state now; health 0 is unknown. Returns the warning due, once.
    Warning step(int percent, bool discharging, int health, int lowLevel);
    // The same, and tells the user.
    void update(int percent, bool discharging, int health, int lowLevel);

private:
    // The charger came: the notice has done its work.
    void withdraw();

    uint m_notice = 0;
    bool m_early = false;
    bool m_low = false;
};
