// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QString>
#include <QVariantMap>

// How well the battery still holds its charge, in plain words (ADR-0486).
// The numbers come from UPower (org.freedesktop.UPower.Device: Capacity,
// EnergyFull, EnergyFullDesign, ChargeCycles) on the system bus.
class BatteryHealth : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    // How much of the original charge the battery holds, 0 to 100.
    Q_PROPERTY(int percent READ percent NOTIFY changed)
    // "excellent", "good", "fair" or "weak".
    Q_PROPERTY(QString rating READ rating NOTIFY changed)
    Q_PROPERTY(QString summary READ summary NOTIFY changed)
    Q_PROPERTY(QString ratingTitle READ ratingTitle NOTIFY changed)
    Q_PROPERTY(QString ratingNote READ ratingNote NOTIFY changed)
    // "" when the battery does not count its charges.
    Q_PROPERTY(QString cycles READ cyclesLine NOTIFY changed)

public:
    enum class Rating {
        Excellent,
        Good,
        Fair,
        Weak,
    };
    Q_ENUM(Rating)

    explicit BatteryHealth(QObject *parent = nullptr);

    bool available() const;
    int percent() const;
    QString rating() const;
    QString summary() const;
    QString ratingTitle() const;
    QString ratingNote() const;
    QString cyclesLine() const;

    // Asks UPower again.
    void refresh();

    // The share of the original charge, 0 to 100, or -1 when the battery
    // does not say. UPower's Capacity is used when it is set; otherwise the
    // full charge divided by the design charge. A new battery often says a
    // little more than 100.
    static int percentFrom(double capacity, double energyFull, double energyFullDesign);
    static Rating ratingFor(int percent);
    static QString ratingKey(Rating rating);
    static QString summaryText(int percent);
    static QString ratingTitleText(Rating rating);
    static QString ratingNoteText(Rating rating);
    // One line about the use so far, "" below one charge or when unknown
    // (UPower says -1).
    static QString cyclesText(int cycles);

Q_SIGNALS:
    void changed();

private:
    void devicesReceived(const QStringList &paths);
    void deviceReceived(const QVariantMap &properties);
    void finish();

    int m_pending = 0;
    int m_percent = -1;
    int m_cycles = -1;
};
