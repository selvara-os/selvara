/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The weather of the city the user chose, from Open-Meteo, only after the
// user agreed (the layer asks first). Fetched when the widget appears and
// every half hour, and tried again sooner after a failure.
Item {
    id: weather

    property string widgetId: ""
    property var settings: ({})
    signal settingChanged(string key, string value)
    signal changeCityRequested()

    // The city and the units are the desktop's (one Open-Meteo question at
    // a time), chosen from this widget's menu.
    function settingsRows() {
        const units = DesktopWidgets.weatherUnits;
        return [
            { text: i18nc("@action:inmenu", "Change City"), run: () => weather.changeCityRequested() },
            { text: i18nc("@action:inmenu", "Units"), children: [
                { text: i18nc("@action:inmenu weather units follow the region", "Automatic"), checkable: true, checked: units === "auto", run: () => DesktopWidgets.setWeatherUnits("auto") },
                { text: i18nc("@action:inmenu", "Celsius (°C)"), checkable: true, checked: units === "celsius", run: () => DesktopWidgets.setWeatherUnits("celsius") },
                { text: i18nc("@action:inmenu", "Fahrenheit (°F)"), checkable: true, checked: units === "fahrenheit", run: () => DesktopWidgets.setWeatherUnits("fahrenheit") }
            ] }
        ];
    }

    readonly property string state: DesktopWidgets.weatherState
    // The region's unit by default, with the manual override of the
    // widget's menu (item 22).
    readonly property bool imperial: DesktopWidgets.weatherFahrenheit
    readonly property int degrees: imperial ? Math.round(DesktopWidgets.weatherTemperature * 9 / 5 + 32) : DesktopWidgets.weatherTemperature

    readonly property WeatherSky sky: WeatherSky {}
    function describe(code) {
        return sky.describe(code);
    }
    readonly property var current: describe(DesktopWidgets.weatherCode)

    Component.onCompleted: DesktopWidgets.refreshWeather()
    // Nothing is fetched while no weather widget is on a desktop, and
    // nothing at all while the weather is off.
    Timer {
        interval: weather.state === "offline" ? 5 * 60000 : 30 * 60000
        running: weather.visible && DesktopWidgets.weatherEnabled
        repeat: true
        onTriggered: DesktopWidgets.refreshWeather()
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: state === "ready"
        ? i18nc("@info:whatsthis accessible name, %1 place, %2 degrees, %3 description", "Weather in %1: %2 degrees, %3", DesktopWidgets.weatherPlace, degrees, current.text)
        : i18nc("@info:whatsthis accessible name", "Weather")

    // Ready: the place, the temperature large with its picture, the sky.
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.xxs
        visible: weather.state === "ready"

        WidgetHeader {
            Layout.fillWidth: true
            iconName: "mark-location-symbolic"
            title: DesktopWidgets.weatherPlace
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.spacing.m
            Text {
                Layout.fillHeight: true
                verticalAlignment: Text.AlignVCenter
                text: weather.degrees + "°"
                textFormat: Text.PlainText
                color: Tokens.color.text
                font.family: Tokens.font.data
                font.features: Tokens.font.tabular
                font.pixelSize: Math.max(Tokens.font.largeTitle, Math.min(Tokens.font.display, Math.round(weather.height * 0.34)))
                font.weight: Tokens.font.light
            }
            Item {
                Layout.fillWidth: true
            }
            Kirigami.Icon {
                readonly property int side: Math.max(Tokens.size.iconLarge, Math.min(112, Math.round(Math.min(weather.height * 0.45, weather.width * 0.32))))
                Layout.preferredWidth: side
                Layout.preferredHeight: side
                Layout.alignment: Qt.AlignVCenter
                source: weather.current.icon
            }
        }
        Text {
            Layout.fillWidth: true
            text: weather.current.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
    }

    WidgetState {
        anchors.fill: parent
        visible: weather.state !== "ready"
        trouble: weather.state === "notfound" || weather.state === "offline"
        iconName: weather.state === "notfound" ? "mark-location-symbolic" : weather.state === "offline" ? "network-offline-symbolic" : "weather-few-clouds-symbolic"
        title: weather.state === "notfound" ? i18nc("@info:status", "City not found")
            : weather.state === "offline" ? i18nc("@info:status", "Weather not loaded")
            : i18nc("@info", "Loading the weather")
        hint: weather.state === "notfound" ? i18nc("@info", "Check the name and try again.")
            : weather.state === "offline" ? i18nc("@info", "Check the internet connection.")
            : ""
        actionText: weather.state === "notfound" ? i18nc("@action:button", "Change City")
            : weather.state === "offline" ? i18nc("@action:button load the weather again", "Try Again") : ""
        onActivated: weather.state === "notfound" ? weather.changeCityRequested() : DesktopWidgets.refreshWeather()
    }
}
