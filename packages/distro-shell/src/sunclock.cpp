/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "sunclock.h"

#include <KConfigGroup>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QFile>
#include <QTimeZone>

#include <algorithm>
#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
constexpr double unixEpochJulian = 2440587.5;
constexpr double j2000 = 2451545.0;

double radians(double degrees)
{
    return degrees * M_PI / 180.0;
}

double degrees(double radians)
{
    return radians * 180.0 / M_PI;
}

QDateTime fromJulian(double julian)
{
    return QDateTime::fromMSecsSinceEpoch(qint64(std::llround((julian - unixEpochJulian) * 86400000.0)), QTimeZone::UTC);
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
}

SunClock::SunClock(QObject *parent)
    : QObject(parent)
{
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &SunClock::update);
    // Timers stand still while the computer sleeps: look again on waking.
    QDBusConnection::systemBus().connect(u"org.freedesktop.login1"_s, u"/org/freedesktop/login1"_s, u"org.freedesktop.login1.Manager"_s,
                                         u"PrepareForSleep"_s, this, SLOT(prepareForSleep(bool)));
    update();
}

void SunClock::prepareForSleep(bool sleeping)
{
    if (!sleeping) {
        update();
    }
}

bool SunClock::isNight() const
{
    return m_night;
}

SunClock::Times SunClock::times(QDate day, double latitude, double longitude)
{
    // The sunrise equation, from the Julian day of the date's midnight
    // (UTC).
    const double julian = QDateTime(day, QTime(0, 0), QTimeZone::UTC).toMSecsSinceEpoch() / 86400000.0 + unixEpochJulian;
    const double n = std::ceil(julian - j2000 + 0.0008);
    const double meanSolarTime = n - longitude / 360.0;
    const double anomaly = std::fmod(357.5291 + 0.98560028 * meanSolarTime, 360.0);
    const double centre = 1.9148 * std::sin(radians(anomaly)) + 0.02 * std::sin(radians(2 * anomaly)) + 0.0003 * std::sin(radians(3 * anomaly));
    const double eclipticLongitude = std::fmod(anomaly + centre + 180.0 + 102.9372, 360.0);
    const double transit = j2000 + meanSolarTime + 0.0053 * std::sin(radians(anomaly)) - 0.0069 * std::sin(radians(2 * eclipticLongitude));
    const double sinDeclination = std::sin(radians(eclipticLongitude)) * std::sin(radians(23.4397));
    const double cosDeclination = std::cos(std::asin(sinDeclination));
    const double cosHourAngle = (std::sin(radians(-0.833)) - std::sin(radians(latitude)) * sinDeclination) / (std::cos(radians(latitude)) * cosDeclination);
    Times result;
    if (cosHourAngle < -1) {
        result.alwaysUp = true;
        return result;
    }
    if (cosHourAngle > 1) {
        result.alwaysDown = true;
        return result;
    }
    const double hourAngle = degrees(std::acos(cosHourAngle));
    result.sunrise = fromJulian(transit - hourAngle / 360.0);
    result.sunset = fromJulian(transit + hourAngle / 360.0);
    return result;
}

bool SunClock::zoneCoordinates(const QByteArray &zone, double *latitude, double *longitude)
{
    for (const char *path : {"/usr/share/zoneinfo/zone1970.tab", "/usr/share/zoneinfo/zone.tab"}) {
        QFile table(QString::fromLatin1(path));
        if (!table.open(QIODevice::ReadOnly)) {
            continue;
        }
        while (!table.atEnd()) {
            const QByteArray line = table.readLine().trimmed();
            if (line.startsWith('#')) {
                continue;
            }
            const QList<QByteArray> fields = line.split('\t');
            if (fields.size() < 3 || fields.at(2) != zone) {
                continue;
            }
            // +DDMM+DDDMM or +DDMMSS+DDDMMSS: the second sign starts the
            // longitude.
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

void SunClock::updateNightLight(double latitude, double longitude)
{
    auto config = KSharedConfig::openConfig(u"kwinrc"_s);
    KConfigGroup group = config->group(u"NightColor"_s);
    // Coordinates the user typed in stay; ours follow the time zone.
    const bool ours = !group.hasKey("LatitudeFixed")
        || (group.readEntry("LatitudeFixed", 0.0) == group.readEntry("@DISTRO_ID@Latitude", 1000.0)
            && group.readEntry("LongitudeFixed", 0.0) == group.readEntry("@DISTRO_ID@Longitude", 1000.0));
    const double lat = std::round(latitude * 100.0) / 100.0;
    const double lon = std::round(longitude * 100.0) / 100.0;
    if (!ours || (group.readEntry("LatitudeFixed", 0.0) == lat && group.readEntry("LongitudeFixed", 0.0) == lon)) {
        return;
    }
    group.writeEntry("LatitudeFixed", lat);
    group.writeEntry("LongitudeFixed", lon);
    group.writeEntry("@DISTRO_ID@Latitude", lat);
    group.writeEntry("@DISTRO_ID@Longitude", lon);
    config->sync();
    QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));
}

void SunClock::update()
{
    double latitude = 0;
    double longitude = 0;
    const QDateTime now = QDateTime::currentDateTimeUtc();
    bool night = false;
    QDateTime next = now.addSecs(6 * 3600);
    if (zoneCoordinates(QTimeZone::systemTimeZoneId(), &latitude, &longitude)) {
        updateNightLight(latitude, longitude);
        const QDate today = now.date();
        const Times t = times(today, latitude, longitude);
        if (t.alwaysUp || t.alwaysDown) {
            night = t.alwaysDown;
        } else {
            night = now < t.sunrise || now >= t.sunset;
            if (now < t.sunrise) {
                next = t.sunrise;
            } else if (now < t.sunset) {
                next = t.sunset;
            } else {
                const Times tomorrow = times(today.addDays(1), latitude, longitude);
                if (tomorrow.sunrise.isValid()) {
                    next = tomorrow.sunrise;
                }
            }
        }
    } else {
        // No coordinates for the zone: the clock decides, 7:00 to 19:00.
        const QTime local = QDateTime::currentDateTime().time();
        night = local < QTime(7, 0) || local >= QTime(19, 0);
    }
    // At the next change, and at least every six hours (time zone changes,
    // a computer woken from sleep).
    const qint64 wait = std::clamp<qint64>(now.msecsTo(next) + 1000, 60 * 1000, 6 * 3600 * 1000);
    m_timer.start(std::chrono::milliseconds(wait));
    if (night != m_night) {
        m_night = night;
        Q_EMIT nightChanged();
    }
}
