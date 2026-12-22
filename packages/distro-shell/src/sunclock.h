/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDateTime>
#include <QObject>
#include <QTimer>

// Day and night where the computer is, worked out on the computer: the
// coordinates of the time zone's main city (zone1970.tab of tzdata) and the
// sunrise equation. Nothing is looked up online (docs/beta1-spec.md 11).
class SunClock : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool night READ isNight NOTIFY nightChanged)

public:
    explicit SunClock(QObject *parent = nullptr);

    bool isNight() const;

    struct Times {
        QDateTime sunrise;
        QDateTime sunset;
        // Polar day or night: the sun neither rises nor sets that day.
        bool alwaysUp = false;
        bool alwaysDown = false;
    };
    // Sunrise and sunset of a day at a place (degrees, east and north
    // positive).
    static Times times(QDate day, double latitude, double longitude);
    // The coordinates of a time zone in tzdata, or false.
    static bool zoneCoordinates(const QByteArray &zone, double *latitude, double *longitude);

Q_SIGNALS:
    void nightChanged();

private Q_SLOTS:
    void prepareForSleep(bool sleeping);

private:
    void update();
    // KWin's Night Light in its Location mode gets the time zone's
    // coordinates, so it follows the sun with no location service.
    void updateNightLight(double latitude, double longitude);

    bool m_night = false;
    QTimer m_timer;
};
