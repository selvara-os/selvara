/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The calendar widget: the days of a month from the locale's first day of
// the week, today in the accent colour, and under it what is coming from the
// local calendar (iCalendar files on this computer, read only when the
// widget opens and when the day changes).
Item {
    id: calendar

    property string widgetId: ""
    property var settings: ({})
    signal settingChanged(string key, string value)

    property date today: new Date()
    property date shown: new Date()
    // The events of the next days, oldest first: { title, time, allDay, day }.
    property var upcoming: []

    readonly property int weekStart: Qt.locale().firstDayOfWeek % 7
    readonly property date firstCell: {
        const first = new Date(shown.getFullYear(), shown.getMonth(), 1);
        return new Date(first.getFullYear(), first.getMonth(), 1 - ((first.getDay() - weekStart + 7) % 7));
    }
    readonly property int agendaDays: setting("days", "7") === "14" ? 14 : 7
    readonly property bool showAgenda: setting("upcoming", "1") === "1"
    // The six weeks take the room the card has, between these two heights;
    // what is left below them lists what is coming.
    readonly property int dayHeight: Math.max(18, Math.min(34, Math.floor((height - Tokens.spacing.m * 2 - 52 - (showAgenda && height >= 300 ? 72 : 0)) / 6) - 2))
    readonly property int agendaRows: Math.max(0, Math.min(5, Math.floor((height - Tokens.spacing.m * 2 - 60 - 6 * (dayHeight + 2)) / 20)))
    function timeLabel(entry) {
        return entry.time ? entry.time : i18nc("@info:calendar an event of the whole day", "All Day");
    }
    readonly property real timeWidth: Math.ceil(upcoming.slice(0, agendaRows).reduce((widest, entry) => Math.max(widest, timeMetrics.advanceWidth(timeLabel(entry))), 0)) + 1
    FontMetrics {
        id: timeMetrics
        font.family: Tokens.font.data
        font.pixelSize: Tokens.font.caption
        font.features: Tokens.font.tabular
    }
    readonly property bool thisMonth: shown.getFullYear() === today.getFullYear() && shown.getMonth() === today.getMonth()

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }
    function sameDay(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }
    function moveMonth(step) {
        shown = new Date(shown.getFullYear(), shown.getMonth() + step, 1);
    }
    function refresh() {
        today = new Date();
        if (showAgenda) {
            const from = new Date();
            const to = new Date(from.getFullYear(), from.getMonth(), from.getDate() + agendaDays);
            upcoming = Calendar.eventsBetween(from, to);
        } else {
            upcoming = [];
        }
    }
    // "Today", "Tomorrow", or the day and the date.
    function dayLabel(iso) {
        const parts = iso.split("-");
        const day = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
        const offset = Math.round((day - new Date(today.getFullYear(), today.getMonth(), today.getDate())) / 86400000);
        if (offset === 0)
            return i18nc("@info:calendar a day", "Today");
        if (offset === 1)
            return i18nc("@info:calendar a day", "Tomorrow");
        // Within the week the name of the day is enough, and leaves room for
        // the event's own.
        return day.toLocaleDateString(Qt.locale(), offset > 1 && offset < 7 ? "ddd" : "ddd d MMM");
    }

    Component.onCompleted: refresh()
    onVisibleChanged: if (visible) refresh()
    onSettingsChanged: refresh()
    // The date changes at midnight: look again once a minute while shown.
    Timer {
        interval: 60000
        running: calendar.visible
        repeat: true
        onTriggered: if (!calendar.sameDay(calendar.today, new Date())) calendar.refresh()
    }

    function settingsRows() {
        return [
            { text: i18nc("@action:inmenu", "Show What Is Coming"), checkable: true, checked: showAgenda, run: () => calendar.settingChanged("upcoming", showAgenda ? "0" : "1") },
            { text: i18nc("@action:inmenu how far ahead the list of events looks", "Days Ahead"), children: [
                { text: i18nc("@action:inmenu a number of days", "7 Days"), checkable: true, checked: agendaDays === 7, run: () => calendar.settingChanged("days", "7") },
                { text: i18nc("@action:inmenu a number of days", "14 Days"), checkable: true, checked: agendaDays === 14, run: () => calendar.settingChanged("days", "14") }
            ] }
        ];
    }

    Accessible.role: Accessible.Table
    Accessible.name: i18nc("@info:whatsthis accessible name", "Calendar, %1", calendar.shown.toLocaleDateString(Qt.locale(), "MMMM yyyy"))

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.xs

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs
            Text {
                Layout.fillWidth: true
                text: calendar.shown.toLocaleDateString(Qt.locale(), "MMMM yyyy")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.headline
                font.weight: Tokens.font.semibold
            }
            ShellButton {
                visible: !calendar.thisMonth
                implicitHeight: Tokens.spacing.xl
                text: i18nc("@action:button show the month of today", "Today")
                onClicked: calendar.shown = new Date()
            }
            ShellButton {
                implicitHeight: Tokens.spacing.xl
                implicitWidth: implicitHeight
                iconName: "go-previous-symbolic"
                label: i18nc("@action:button", "Previous Month")
                onClicked: calendar.moveMonth(-1)
            }
            ShellButton {
                implicitHeight: Tokens.spacing.xl
                implicitWidth: implicitHeight
                iconName: "go-next-symbolic"
                label: i18nc("@action:button", "Next Month")
                onClicked: calendar.moveMonth(1)
            }
        }

        Grid {
            Layout.fillWidth: true
            columns: 7
            Repeater {
                model: 7
                delegate: Text {
                    required property int index
                    width: parent.width / 7
                    horizontalAlignment: Text.AlignHCenter
                    text: Qt.locale().dayName((calendar.weekStart + index) % 7, Locale.NarrowFormat)
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    font.weight: Tokens.font.medium
                }
            }
        }

        Grid {
            Layout.fillWidth: true
            columns: 7
            rowSpacing: 2
            Repeater {
                model: 42
                delegate: Item {
                    id: cell
                    required property int index
                    readonly property date day: new Date(calendar.firstCell.getFullYear(), calendar.firstCell.getMonth(), calendar.firstCell.getDate() + index)
                    readonly property bool isToday: calendar.sameDay(day, calendar.today)
                    readonly property bool inMonth: day.getMonth() === calendar.shown.getMonth()
                    width: parent.width / 7
                    height: calendar.dayHeight
                    Accessible.role: Accessible.StaticText
                    Accessible.name: day.toLocaleDateString(Qt.locale(), Locale.LongFormat) + (isToday ? ", " + i18nc("@info:whatsthis accessible name", "today") : "")

                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(26, calendar.dayHeight, cell.width)
                        height: width
                        radius: width / 2
                        visible: cell.isToday
                        color: Tokens.color.accent
                    }
                    Text {
                        anchors.centerIn: parent
                        text: cell.day.getDate()
                        textFormat: Text.PlainText
                        color: cell.isToday ? Tokens.color.textOnAccent : cell.inMonth ? Tokens.color.text : Tokens.color.textSecondary
                        opacity: cell.inMonth || cell.isToday ? 1 : 0.55
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: cell.isToday ? Tokens.font.semibold : Tokens.font.regular
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.xs
            visible: calendar.agendaRows > 0 && calendar.showAgenda
            implicitHeight: 1
            color: Tokens.color.separator
        }

        // What is coming: the next three events of the local calendar.
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.spacing.xs
            visible: calendar.showAgenda && calendar.agendaRows > 0

            Repeater {
                model: calendar.upcoming.slice(0, calendar.agendaRows)
                delegate: RowLayout {
                    id: event
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.s
                    Rectangle {
                        Layout.preferredWidth: 6
                        Layout.preferredHeight: 6
                        radius: 3
                        color: Tokens.color.accent
                    }
                    Text {
                        Layout.fillWidth: true
                        text: event.modelData.title
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.footnote
                    }
                    Text {
                        text: calendar.dayLabel(event.modelData.day)
                        textFormat: Text.PlainText
                        color: Tokens.color.textTertiary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.caption
                    }
                    // The times stand in one column, by their right edges.
                    Text {
                        Layout.preferredWidth: calendar.timeWidth
                        horizontalAlignment: Text.AlignRight
                        text: calendar.timeLabel(event.modelData)
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.data
                        font.pixelSize: Tokens.font.caption
                        font.features: Tokens.font.tabular
                    }
                }
            }
            // Nothing coming: one quiet line instead of an empty space.
            Text {
                Layout.fillWidth: true
                visible: calendar.upcoming.length === 0
                text: i18nc("@info:calendar no events", "Nothing coming up")
                textFormat: Text.PlainText
                color: Tokens.color.textTertiary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.caption
            }
            Item {
                Layout.fillHeight: true
            }
        }
        // Without the list the days stay at the top.
        Item {
            Layout.fillHeight: true
            visible: !calendar.showAgenda || calendar.agendaRows === 0
        }
    }
}
