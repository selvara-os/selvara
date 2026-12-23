// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KSharedConfig>

#include <QByteArray>
#include <QTime>

// Night Light as KWin 6.3.6 keeps it: kwinrc [NightColor]
// (nightlightsettings.kcfg). Automatic, KWin's own default, asks a location
// service on the network; this system follows the sun with coordinates kept
// on the computer (ADR-0365): the time zone's, which the shell keeps up to
// date and marks as its own, or ones typed in.
namespace NightLightConfig
{
enum class Schedule {
    Sun,
    Hours,
    Always,
};

struct State {
    bool active = false;
    Schedule schedule = Schedule::Sun;
    int temperature = 4500;
    QTime evening = QTime(18, 0);
    QTime morning = QTime(6, 0);
    int transition = 30;
    // False: the time zone's place.
    bool ownPlace = false;
    double latitude = 0;
    double longitude = 0;
};

State read(const KSharedConfig::Ptr &config);
void setActive(const KSharedConfig::Ptr &config, bool active);
void setSchedule(const KSharedConfig::Ptr &config, Schedule schedule);
void setTemperature(const KSharedConfig::Ptr &config, int kelvin);
// False when the two are closer than the change from one to the other
// takes, which KWin would not accept.
bool setHours(const KSharedConfig::Ptr &config, const QTime &evening, const QTime &morning);
bool setOwnPlace(const KSharedConfig::Ptr &config, double latitude, double longitude);
void setZonePlace(const KSharedConfig::Ptr &config, double latitude, double longitude);
void reset(const KSharedConfig::Ptr &config);

// 0 (barely warm, 6500 K) to 100 (3000 K), as on the Displays page.
int temperatureForWarmth(int warmth);
int warmthForTemperature(int kelvin);

// The coordinates of a time zone in tzdata, or false.
bool zoneCoordinates(const QByteArray &zone, double *latitude, double *longitude);
}
