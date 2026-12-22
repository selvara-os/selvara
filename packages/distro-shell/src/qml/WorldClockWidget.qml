/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The time in the cities the user chose, up to six, read again on the
// minute that passes (on the second, when seconds are shown). Each line is
// what the zone keeps and changes for itself: "zones", the names of the
// zones in order.
Item {
    id: clock

    property string widgetId: ""
    property var settings: ({})
    signal settingChanged(string key, string value)

    readonly property int maxCities: 6
    // This computer's own zone. The engine has no name for it (Qt's
    // JavaScript has no Intl), and the helpers read the empty name as "this
    // computer": the local time here, no distance to travel, no short name.
    readonly property string localZone: ""
    readonly property bool showSeconds: setting("seconds", "0") === "1"

    // "Europe/Rome,Asia/Tokyo", in the order the user chose them; a clock
    // nobody has chosen a city for keeps none.
    readonly property var zones: {
        const list = setting("zones", "").split(",").map(name => name.trim()).filter(name => name !== "");
        return list.slice(0, clock.maxCities);
    }
    // Two lines under each name need room; on a short card a city is one
    // line and the day and the distance stand beside its name.
    readonly property bool detailed: {
        const line = Math.round(Tokens.font.title * 1.35);
        const second = Math.round(Tokens.font.small * 1.35) + Tokens.spacing.xxs;
        const count = rows.length;
        const needed = count * (line + second) + Math.max(0, count - 1) * (Tokens.spacing.xs * 2 + 1);
        return needed <= height - Tokens.spacing.m * 2;
    }
    // The figures of Geist Mono: how wide a digit is for every pixel of the
    // A reference size to measure with, never drawn: the width of a digit as
    // a share of the font's size, so the time can be as large as the card
    // allows.
    readonly property int measureSize: Tokens.font.largeTitle
    FontMetrics {
        id: figures
        font.family: Tokens.font.data
        font.pixelSize: clock.measureSize
    }
    readonly property real figureShare: Math.max(0.3, figures.advanceWidth("0") / measureSize)
    // The room a city's name needs beside the time, so that it never comes
    // down to a letter or two.
    readonly property real nameRoom: Tokens.spacing.xxxl + Tokens.spacing.l
    readonly property int timeSize: {
        const digits = rows.reduce((most, row) => Math.max(most, row.time.length), Math.max(5, ownTime.length));
        const room = Math.max(Tokens.font.label, width - Tokens.spacing.m * 2 - Tokens.spacing.s - nameRoom);
        const largest = detailed ? (showSeconds ? Tokens.font.headline : Tokens.font.title) : Tokens.font.headline;
        return Math.max(Tokens.font.footnote, Math.min(largest, Math.floor(room / (digits * figureShare))));
    }

    // One line per city, read from the zones when the minute turns:
    // { city, time, day, offset, abbreviation, name }.
    property var rows: []
    property string ownTime: ""

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }
    // The last part of a zone's name: "America/New_York" is New York.
    function cityName(zone) {
        const parts = zone.split("/");
        return parts[parts.length - 1].replace(/_/g, " ");
    }
    // "+9 h", "−5 h", "+5:30 h".
    function offsetText(minutes) {
        const rest = Math.abs(minutes) % 60;
        const hours = Math.floor(Math.abs(minutes) / 60);
        const value = rest === 0 ? (minutes < 0 ? "−" : "+") + hours
                                 : (minutes < 0 ? "−" : "+") + hours + ":" + (rest < 10 ? "0" + rest : rest);
        return i18nc("@item:intext how far a city's time is from this computer's, %1 for example +9", "%1 h", value);
    }
    // The same, in words, for screen readers.
    function spokenOffset(minutes) {
        const rest = Math.abs(minutes) % 60;
        const hours = Math.floor(Math.abs(minutes) / 60);
        if (minutes >= 0) {
            return rest === 0 ? i18nc("@info:accessible a city is this many hours ahead", "plus %1 hours", hours)
                              : i18nc("@info:accessible a city is this far ahead, hours and minutes", "plus %1 hours %2 minutes", hours, rest);
        }
        return rest === 0 ? i18nc("@info:accessible a city is this many hours behind", "minus %1 hours", hours)
                          : i18nc("@info:accessible a city is this far behind, hours and minutes", "minus %1 hours %2 minutes", hours, rest);
    }
    function dayLabel(difference) {
        if (difference > 0)
            return i18nc("@info:world clock the city is a day ahead", "Tomorrow");
        if (difference < 0)
            return i18nc("@info:world clock the city is a day behind", "Yesterday");
        return "";
    }
    function refresh() {
        const list = zones;
        const lines = [];
        for (let i = 0; i < list.length; ++i) {
            const zone = list[i];
            const minutes = DesktopWidgets.offsetMinutesInZone(zone);
            const city = cityName(zone);
            const time = DesktopWidgets.timeInZone(zone, showSeconds);
            const day = dayLabel(DesktopWidgets.dayOffsetInZone(zone));
            const spoken = spokenOffset(minutes);
            lines.push({
                city: city,
                time: time,
                day: day,
                offset: offsetText(minutes),
                abbreviation: DesktopWidgets.zoneAbbreviation(zone),
                name: day === ""
                    ? i18nc("@info:whatsthis accessible name of a city, %1 city, %2 time, %3 how far its time is from here", "%1, %2, %3", city, time, spoken)
                    : i18nc("@info:whatsthis accessible name of a city, %1 city, %2 time, %3 the day there, %4 how far its time is from here", "%1, %2, %3, %4", city, time, day, spoken)
            });
        }
        rows = lines;
        ownTime = DesktopWidgets.timeInZone(localZone, showSeconds);
    }
    // A city is taken into the clock, or the last one is taken out: an
    // empty list means the computer's own zone again, so that one city is
    // never lost entirely.
    function addZone(zone) {
        const list = zones.slice();
        if (list.indexOf(zone) >= 0 || list.length >= maxCities)
            return;
        list.push(zone);
        settingChanged("zones", list.join(","));
    }
    function removeZone(zone) {
        settingChanged("zones", zones.filter(name => name !== zone).join(","));
    }

    Component.onCompleted: refresh()
    onVisibleChanged: if (visible) refresh()
    onZonesChanged: refresh()
    onShowSecondsChanged: refresh()

    // A clock of hours and minutes has nothing new on the second; with
    // seconds shown it does.
    Timer {
        interval: clock.showSeconds ? 1000 : 60000
        running: clock.visible
        repeat: true
        onTriggered: clock.refresh()
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: i18nc("@info:whatsthis accessible name", "World Clock")
    Accessible.description: i18nc("@info:whatsthis accessible description", "Right-click to add a city or to take one out.")

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.xs
        visible: clock.rows.length > 0

        Repeater {
            model: clock.rows

            delegate: ColumnLayout {
                id: cityLine
                required property var modelData
                Layout.fillWidth: true
                spacing: 0
                Accessible.role: Accessible.StaticText
                Accessible.name: cityLine.modelData.name

                FontMetrics {
                    id: dayFigures
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.small
                }
                FontMetrics {
                    id: besideFigures
                    font.family: Tokens.font.data
                    font.pixelSize: Tokens.font.small
                }
                FontMetrics {
                    id: timeFigures
                    font.family: Tokens.font.data
                    font.pixelSize: clock.timeSize
                }
                // On a card with one line for a city, the day and the
                // distance from here stand beside its name only where they
                // leave the name room to read; otherwise the name has the
                // room and the rest is in what a screen reader says.
                readonly property bool dayBeside: {
                    if (clock.detailed || cityLine.modelData.day === "")
                        return false;
                    const room = clock.width - Tokens.spacing.m * 2 - timeFigures.advanceWidth(cityLine.modelData.time)
                        - dayFigures.advanceWidth(cityLine.modelData.day) - Tokens.spacing.s * 2;
                    return room >= clock.nameRoom;
                }
                readonly property bool offsetBeside: {
                    if (clock.detailed)
                        return false;
                    let room = clock.width - Tokens.spacing.m * 2 - timeFigures.advanceWidth(cityLine.modelData.time)
                        - besideFigures.advanceWidth(cityLine.modelData.offset) - Tokens.spacing.s * 2;
                    if (cityLine.dayBeside)
                        room -= dayFigures.advanceWidth(cityLine.modelData.day) + Tokens.spacing.s;
                    return room >= clock.nameRoom;
                }

                // A line between two cities, where there is room for two
                // lines each.
                Rectangle {
                    Layout.fillWidth: true
                    Layout.bottomMargin: Tokens.spacing.xs
                    visible: clock.detailed && cityLine.y > 0
                    implicitHeight: 1
                    color: Tokens.color.separator
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.s

                    Text {
                        Layout.fillWidth: true
                        text: cityLine.modelData.city
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.text
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                    }
                    Text {
                        visible: cityLine.dayBeside
                        text: cityLine.modelData.day
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.small
                    }
                    Text {
                        // The distance from here, small beside the time
                        // when there is no second line for it.
                        visible: cityLine.offsetBeside
                        text: cityLine.modelData.offset
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.data
                        font.features: Tokens.font.tabular
                        font.pixelSize: Tokens.font.small
                    }
                    Text {
                        text: cityLine.modelData.time
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.data
                        font.features: Tokens.font.tabular
                        font.pixelSize: clock.timeSize
                        font.weight: Tokens.font.medium
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: clock.detailed
                    spacing: Tokens.spacing.s

                    Text {
                        Layout.fillWidth: true
                        text: cityLine.modelData.abbreviation !== ""
                            ? i18nc("@item:intext a city's time and how far it is from here, %1 for example CET, %2 for example +9 h", "%1 · %2", cityLine.modelData.abbreviation, cityLine.modelData.offset)
                            : cityLine.modelData.offset
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.small
                    }
                    Text {
                        visible: cityLine.modelData.day !== ""
                        text: cityLine.modelData.day
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.small
                    }
                }
            }
        }
        Item {
            Layout.fillHeight: true
        }
    }

    // No city at all: the time here, large, and what to do about it.
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.xxs
        visible: clock.rows.length === 0

        WidgetHeader {
            Layout.fillWidth: true
            iconName: "preferences-system-time-symbolic"
            // The engine does not always know the name of this computer's
            // zone: the time is still the right one.
            title: i18nc("@info where this computer is", "Here")
        }
        Text {
            Layout.fillWidth: true
            Layout.fillHeight: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: clock.ownTime
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.data
            font.features: Tokens.font.tabular
            font.pixelSize: Tokens.font.display
            fontSizeMode: Text.Fit
            minimumPixelSize: Tokens.font.headline
            font.weight: Tokens.font.light
        }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: i18nc("@info no city is chosen for the world clock", "Right-click to add a city.")
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
        }
    }

    // The cities the menu offers, on every continent.
    readonly property var offered: [
        { name: i18nc("@item:inmenu the name of a city", "Rome"), zone: "Europe/Rome" },
        { name: i18nc("@item:inmenu the name of a city", "London"), zone: "Europe/London" },
        { name: i18nc("@item:inmenu the name of a city", "Paris"), zone: "Europe/Paris" },
        { name: i18nc("@item:inmenu the name of a city", "Berlin"), zone: "Europe/Berlin" },
        { name: i18nc("@item:inmenu the name of a city", "Madrid"), zone: "Europe/Madrid" },
        { name: i18nc("@item:inmenu the name of a city", "Amsterdam"), zone: "Europe/Amsterdam" },
        { name: i18nc("@item:inmenu the name of a city", "Lisbon"), zone: "Europe/Lisbon" },
        { name: i18nc("@item:inmenu the name of a city", "Stockholm"), zone: "Europe/Stockholm" },
        { name: i18nc("@item:inmenu the name of a city", "Athens"), zone: "Europe/Athens" },
        { name: i18nc("@item:inmenu the name of a city", "Istanbul"), zone: "Europe/Istanbul" },
        { name: i18nc("@item:inmenu the name of a city", "Moscow"), zone: "Europe/Moscow" },
        { name: i18nc("@item:inmenu the name of a city", "Zurich"), zone: "Europe/Zurich" },
        { name: i18nc("@item:inmenu the name of a city", "New York"), zone: "America/New_York" },
        { name: i18nc("@item:inmenu the name of a city", "Los Angeles"), zone: "America/Los_Angeles" },
        { name: i18nc("@item:inmenu the name of a city", "Chicago"), zone: "America/Chicago" },
        { name: i18nc("@item:inmenu the name of a city", "Toronto"), zone: "America/Toronto" },
        { name: i18nc("@item:inmenu the name of a city", "Mexico City"), zone: "America/Mexico_City" },
        { name: i18nc("@item:inmenu the name of a city", "Honolulu"), zone: "Pacific/Honolulu" },
        { name: i18nc("@item:inmenu the name of a city", "São Paulo"), zone: "America/Sao_Paulo" },
        { name: i18nc("@item:inmenu the name of a city", "Buenos Aires"), zone: "America/Argentina/Buenos_Aires" },
        { name: i18nc("@item:inmenu the name of a city", "Bogotá"), zone: "America/Bogota" },
        { name: i18nc("@item:inmenu the name of a city", "Lima"), zone: "America/Lima" },
        { name: i18nc("@item:inmenu the name of a city", "Cairo"), zone: "Africa/Cairo" },
        { name: i18nc("@item:inmenu the name of a city", "Lagos"), zone: "Africa/Lagos" },
        { name: i18nc("@item:inmenu the name of a city", "Nairobi"), zone: "Africa/Nairobi" },
        { name: i18nc("@item:inmenu the name of a city", "Johannesburg"), zone: "Africa/Johannesburg" },
        { name: i18nc("@item:inmenu the name of a city", "Dubai"), zone: "Asia/Dubai" },
        { name: i18nc("@item:inmenu the name of a city", "Riyadh"), zone: "Asia/Riyadh" },
        { name: i18nc("@item:inmenu the name of a city", "Tehran"), zone: "Asia/Tehran" },
        { name: i18nc("@item:inmenu the name of a city", "Mumbai"), zone: "Asia/Kolkata" },
        { name: i18nc("@item:inmenu the name of a city", "Karachi"), zone: "Asia/Karachi" },
        { name: i18nc("@item:inmenu the name of a city", "Bangkok"), zone: "Asia/Bangkok" },
        { name: i18nc("@item:inmenu the name of a city", "Jakarta"), zone: "Asia/Jakarta" },
        { name: i18nc("@item:inmenu the name of a city", "Singapore"), zone: "Asia/Singapore" },
        { name: i18nc("@item:inmenu the name of a city", "Hong Kong"), zone: "Asia/Hong_Kong" },
        { name: i18nc("@item:inmenu the name of a city", "Seoul"), zone: "Asia/Seoul" },
        { name: i18nc("@item:inmenu the name of a city", "Tokyo"), zone: "Asia/Tokyo" },
        { name: i18nc("@item:inmenu the name of a city", "Sydney"), zone: "Australia/Sydney" },
        { name: i18nc("@item:inmenu the name of a city", "Melbourne"), zone: "Australia/Melbourne" },
        { name: i18nc("@item:inmenu the name of a city", "Auckland"), zone: "Pacific/Auckland" }
    ]

    function settingsRows() {
        const chosen = zones;
        const cities = [];
        for (let i = 0; i < clock.offered.length; ++i) {
            const city = clock.offered[i];
            if (chosen.indexOf(city.zone) >= 0 || chosen.length + cities.length >= maxCities)
                continue;
            cities.push({
                text: city.name,
                run: () => clock.addZone(city.zone)
            });
        }
        const menu = [{ text: i18nc("@action:inmenu put a city on the clock", "Add City"), enabled: cities.length > 0, children: cities }];
        for (let i = 0; i < chosen.length; ++i) {
            const zone = chosen[i];
            menu.push({
                text: i18nc("@action:inmenu take a city off the clock, %1 is its name", "Remove %1", clock.cityName(zone)),
                run: () => clock.removeZone(zone)
            });
        }
        menu.push({
            text: i18nc("@action:inmenu show the seconds of every city", "Show Seconds"),
            checkable: true,
            checked: showSeconds,
            run: () => clock.settingChanged("seconds", clock.showSeconds ? "0" : "1")
        });
        return menu;
    }
}
