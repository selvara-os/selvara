// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "nightlightconfig.h"

#include <KConfigGroup>

#include <QFile>

#include <algorithm>
#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
KConfigGroup night(const KSharedConfig::Ptr &config)
{
    return config->group(u"NightColor"_s);
}

QTime readTime(const KConfigGroup &group, const char *key, const QTime &fallback)
{
    const QTime time = QTime::fromString(group.readEntry(key, QString()), u"HHmm"_s);
    return time.isValid() ? time : fallback;
}

void write(KConfigGroup group, const char *key, const QVariant &value)
{
    group.writeEntry(key, value, KConfig::Notify);
}

// ±DDMM or ±DDDMM, with optional SS, as in zone1970.tab.
double coordinate(const QByteArray &text, int degreeDigits)
{
    if (text.size() < 1 + degreeDigits + 2) {
        return 0;
    }
    const double sign = text.at(0) == '-' ? -1 : 1;
    const double deg = text.mid(1, degreeDigits).toDouble();
    const double min = text.mid(1 + degreeDigits, 2).toDouble();
    const double sec = text.size() >= 1 + degreeDigits + 4 ? text.mid(1 + degreeDigits + 2, 2).toDouble() : 0;
    return sign * (deg + min / 60.0 + sec / 3600.0);
}

double rounded(double value)
{
    return std::round(value * 100.0) / 100.0;
}
}

namespace NightLightConfig
{
State read(const KSharedConfig::Ptr &config)
{
    const KConfigGroup group = night(config);
    State state;
    state.active = group.readEntry("Active", false);
    const QString mode = group.readEntry("Mode", u"Automatic"_s);
    state.schedule = mode == u"Times"_s ? Schedule::Hours : mode == u"Constant"_s ? Schedule::Always : Schedule::Sun;
    state.temperature = group.readEntry("NightTemperature", 4500);
    state.evening = readTime(group, "EveningBeginFixed", state.evening);
    state.morning = readTime(group, "MorningBeginFixed", state.morning);
    state.transition = group.readEntry("TransitionTime", 30);
    state.latitude = group.readEntry("LatitudeFixed", 0.0);
    state.longitude = group.readEntry("LongitudeFixed", 0.0);
    // The shell's own test (sunclock.cpp): coordinates it did not mark as
    // its own were typed in.
    state.ownPlace = group.hasKey("LatitudeFixed")
        && (state.latitude != group.readEntry("@DISTRO_ID@Latitude", 1000.0) || state.longitude != group.readEntry("@DISTRO_ID@Longitude", 1000.0));
    return state;
}

void setActive(const KSharedConfig::Ptr &config, bool active)
{
    write(night(config), "Active", active);
    config->sync();
}

void setSchedule(const KSharedConfig::Ptr &config, Schedule schedule)
{
    write(night(config), "Mode", schedule == Schedule::Hours ? u"Times"_s : schedule == Schedule::Always ? u"Constant"_s : u"Location"_s);
    config->sync();
}

void setTemperature(const KSharedConfig::Ptr &config, int kelvin)
{
    write(night(config), "NightTemperature", std::clamp(kelvin, 1000, 6500));
    config->sync();
}

bool setHours(const KSharedConfig::Ptr &config, const QTime &evening, const QTime &morning)
{
    if (!evening.isValid() || !morning.isValid()) {
        return false;
    }
    const int day = 24 * 60;
    const int apart = (evening.msecsSinceStartOfDay() - morning.msecsSinceStartOfDay()) / 60000;
    const int gap = std::min((apart + day) % day, (day - apart) % day);
    if (gap <= night(config).readEntry("TransitionTime", 30)) {
        return false;
    }
    write(night(config), "EveningBeginFixed", evening.toString(u"HHmm"_s));
    write(night(config), "MorningBeginFixed", morning.toString(u"HHmm"_s));
    config->sync();
    return true;
}

bool setOwnPlace(const KSharedConfig::Ptr &config, double latitude, double longitude)
{
    if (!(std::abs(latitude) <= 90) || !(std::abs(longitude) <= 180)) {
        return false;
    }
    KConfigGroup group = night(config);
    group.deleteEntry("@DISTRO_ID@Latitude");
    group.deleteEntry("@DISTRO_ID@Longitude");
    write(group, "LatitudeFixed", latitude);
    write(group, "LongitudeFixed", longitude);
    config->sync();
    return true;
}

void setZonePlace(const KSharedConfig::Ptr &config, double latitude, double longitude)
{
    KConfigGroup group = night(config);
    for (const char *key : {"LatitudeFixed", "@DISTRO_ID@Latitude"}) {
        write(group, key, rounded(latitude));
    }
    for (const char *key : {"LongitudeFixed", "@DISTRO_ID@Longitude"}) {
        write(group, key, rounded(longitude));
    }
    config->sync();
}

void reset(const KSharedConfig::Ptr &config)
{
    KConfigGroup group = night(config);
    for (const char *key : {"Active", "Mode", "NightTemperature", "EveningBeginFixed", "MorningBeginFixed", "LatitudeFixed", "LongitudeFixed",
                            "@DISTRO_ID@Latitude", "@DISTRO_ID@Longitude"}) {
        group.revertToDefault(key, KConfig::Notify);
    }
    config->sync();
}

int temperatureForWarmth(int warmth)
{
    return 6500 - std::clamp(warmth, 0, 100) * 35;
}

int warmthForTemperature(int kelvin)
{
    return qRound((6500 - std::clamp(kelvin, 3000, 6500)) / 35.0);
}

bool zoneCoordinates(const QByteArray &zone, double *latitude, double *longitude)
{
    for (const char *path : {"/usr/share/zoneinfo/zone1970.tab", "/usr/share/zoneinfo/zone.tab"}) {
        QFile table(QString::fromLatin1(path));
        if (!table.open(QIODevice::ReadOnly)) {
            continue;
        }
        while (!table.atEnd()) {
            const QByteArray line = table.readLine().trimmed();
            const QList<QByteArray> fields = line.split('\t');
            if (line.startsWith('#') || fields.size() < 3 || fields.at(2) != zone) {
                continue;
            }
            const QByteArray position = fields.at(1);
            const qsizetype split = std::max(position.indexOf('+', 1), position.indexOf('-', 1));
            if (split < 0) {
                return false;
            }
            *latitude = coordinate(position.left(split), 2);
            *longitude = coordinate(position.mid(split), 3);
            return true;
        }
    }
    return false;
}
}
