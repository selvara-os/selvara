/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QVariantList>

#include <KSharedConfig>

#include <memory>

class QNetworkAccessManager;
class BluetoothBattery;

// What the desktop widgets keep and fetch (Nightly 2.2, Nightly 3 Block 3
// item 5):
//
// - The layout: the widgets of each screen, by the screen's name, as
//   [{ id, type, column, row, columns, rows, settings }], in the shell's own
//   KConfig file ([Widgets]). A kind can be there several times; every
//   instance keeps its own size in cells and its own settings, so several
//   Notes or several World Clocks differ from each other.
// - A note per instance: ~/.local/share/@DISTRO_ID@/widgets/notes/<id>.txt
//   (the single notes.txt of Nightly 2.2 moves to the first Notes widget
//   that asks for its text).
// - The weather, which is off until the user agrees. Then, and only then,
//   the shell contacts Open-Meteo (https://open-meteo.com): once to find the
//   coordinates of the city the user typed (geocoding-api.open-meteo.com,
//   which receives the city name) and then now and then for the weather at
//   those coordinates (api.open-meteo.com, which receives the coordinates of
//   that city). No other data leaves the computer. The weather is switched
//   off again when its last widget is removed. It is the only widget that
//   uses the network.
// - Nothing else here talks to anything: the disks, the pictures, the clock
//   zones and the Bluetooth levels are read on this computer only, and only
//   when a widget asks.
class DesktopWidgets : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool weatherEnabled READ weatherEnabled NOTIFY weatherChanged)
    // "off", "loading", "ready", "notfound" or "offline".
    Q_PROPERTY(QString weatherState READ weatherState NOTIFY weatherChanged)
    // The city as the user typed it, and as the service names it.
    Q_PROPERTY(QString weatherCity READ weatherCity NOTIFY weatherChanged)
    Q_PROPERTY(QString weatherPlace READ weatherPlace NOTIFY weatherChanged)
    // In degrees Celsius, rounded, and the WMO weather code.
    Q_PROPERTY(int weatherTemperature READ weatherTemperature NOTIFY weatherChanged)
    Q_PROPERTY(int weatherCode READ weatherCode NOTIFY weatherChanged)
    // "auto" (the region's own unit), "celsius" or "fahrenheit": the
    // weather widget's manual override (item 22).
    Q_PROPERTY(QString weatherUnits READ weatherUnits NOTIFY weatherChanged)
    // Whether the temperature is shown in Fahrenheit: the manual choice, or
    // the region's measurement system for "auto" (only the United States
    // still reports weather in Fahrenheit by region).
    Q_PROPERTY(bool weatherFahrenheit READ weatherFahrenheit NOTIFY weatherChanged)

public:
    explicit DesktopWidgets(QObject *parent = nullptr);
    // In the source file, where the Bluetooth listener is complete: the
    // widgets that do not ask for Bluetooth levels never make one.
    ~DesktopWidgets() override;

    bool weatherEnabled() const;
    QString weatherState() const;
    QString weatherCity() const;
    QString weatherPlace() const;
    int weatherTemperature() const;
    int weatherCode() const;
    QString weatherUnits() const;
    bool weatherFahrenheit() const;
    // "auto", "celsius" or "fahrenheit"; anything else is kept as "auto".
    Q_INVOKABLE void setWeatherUnits(const QString &units);

    // The widgets of a screen, and saving them. Saving also switches the
    // weather off when no screen has a weather widget any more. Each entry
    // is { id, type, column, row, columns, rows, settings }, with the size
    // in grid cells and the settings as plain strings.
    Q_INVOKABLE QVariantList layout(const QString &screen) const;
    Q_INVOKABLE void saveLayout(const QString &screen, const QVariantList &widgets);

    // A note per instance. The first Notes widget after the update takes
    // the single note of Nightly 2.2.
    Q_INVOKABLE QString loadNote(const QString &id);
    Q_INVOKABLE void saveNote(const QString &id, const QString &text);

    // Disk Space: the mounted disks and drives with their usage, read from
    // this computer. Nothing is written or changed.
    Q_INVOKABLE QVariantList disks() const;

    // Photos: where the pictures are, the folders under a path (for the
    // chooser) and the pictures in one folder.
    Q_INVOKABLE QString picturesPath() const;
    Q_INVOKABLE QVariantList folders(const QString &path) const;
    Q_INVOKABLE QStringList pictures(const QString &path) const;

    // World Clock: the time in a time zone (an IANA name such as
    // "Europe/Rome"), from this computer's clock and its zone database.
    Q_INVOKABLE QString timeInZone(const QString &zone, bool withSeconds) const;
    Q_INVOKABLE int dayOffsetInZone(const QString &zone) const;
    Q_INVOKABLE int offsetMinutesInZone(const QString &zone) const;
    Q_INVOKABLE QString zoneAbbreviation(const QString &zone) const;

    // Batteries: the Bluetooth devices that report a level, through BlueZ.
    // A level reported in steps is rounded down and marked coarse, so the
    // widget can show "~70%" (directive item 23). The Bluetooth listener is
    // made when a widget first asks for it.
    Q_INVOKABLE QVariantList bluetoothBatteries();

    // After the user agreed: remember the city and fetch its weather.
    Q_INVOKABLE void enableWeather(const QString &city);
    Q_INVOKABLE void disableWeather();
    // Fetch again; does nothing while the weather is off.
    Q_INVOKABLE void refreshWeather();
    // Switches the weather off when neither a desktop nor the taskbar has a
    // weather widget any more.
    Q_INVOKABLE void pruneWeather();

Q_SIGNALS:
    void weatherChanged();

private:
    void fetchForecast();
    void setState(const QString &state);
    QNetworkAccessManager *network();
    static QString notesPath();
    static QString notePath(const QString &id);

    KSharedConfig::Ptr m_config;
    QNetworkAccessManager *m_network = nullptr;
    QPointer<QObject> m_reply;
    std::unique_ptr<BluetoothBattery> m_bluez;
    QString m_state = QStringLiteral("off");
    QString m_place;
    int m_temperature = 0;
    int m_code = 0;
};
