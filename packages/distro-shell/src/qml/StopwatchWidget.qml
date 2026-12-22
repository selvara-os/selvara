/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// A stopwatch: counts up from the moment it was started, with hundredths if
// the user wants them. The time comes from the clock, so a fast repaint
// only refreshes what is shown; nothing runs while it is stopped or while
// the card is out of sight. The last three laps stay on the card.
Item {
    id: root

    // Set by WidgetLayer.qml; do not rename.
    property string widgetId: ""
    property var settings: ({})            // plain object of strings, possibly empty
    signal settingChanged(string key, string value)

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }

    // Whether the hundredths are shown, kept between sessions.
    readonly property bool hundredths: setting("hundredths", "1") === "1"

    // What it counted before the last start, in milliseconds.
    property real counted: 0
    // The moment of the last start, and the last reading of the clock.
    property double startedAt: 0
    property double now: 0
    property bool running: false
    readonly property real elapsed: Math.max(0, counted + (running ? Math.max(0, now - startedAt) : 0))
    // At most three, the newest last; a lap keeps its number when the oldest goes.
    property var laps: []

    // MM:SS,cc, or H:MM:SS,cc after an hour.
    function timeText(milliseconds) {
        const total = Math.max(0, Math.floor(milliseconds));
        const pad = value => (value < 10 ? "0" : "") + value;
        const hours = Math.floor(total / 3600000);
        const minutes = Math.floor(total / 60000) % 60;
        const seconds = Math.floor(total / 1000) % 60;
        const rest = root.hundredths ? Qt.locale().decimalPoint + pad(Math.floor(total / 10) % 100) : "";
        return hours > 0 ? hours + ":" + pad(minutes) + ":" + pad(seconds) + rest
                         : pad(minutes) + ":" + pad(seconds) + rest;
    }
    // The same, in words, for a screen reader.
    function spoken(milliseconds) {
        const total = Math.floor(Math.max(0, milliseconds) / 1000);
        const hours = Math.floor(total / 3600);
        const minutes = Math.floor((total % 3600) / 60);
        const seconds = total % 60;
        if (hours > 0) {
            return i18ncp("@info:whatsthis accessible name of a stopwatch, %1 hours, %2 minutes",
                "Stopwatch, %1 hour %2 minutes", "Stopwatch, %1 hours %2 minutes", hours, minutes);
        }
        return i18ncp("@info:whatsthis accessible name of a stopwatch, %1 minutes, %2 seconds",
            "Stopwatch, %1 minute %2 seconds", "Stopwatch, %1 minutes %2 seconds", minutes, seconds);
    }

    function toggle() {
        if (root.running) {
            root.counted = root.elapsed;
            root.running = false;
            return;
        }
        root.startedAt = Date.now();
        root.now = root.startedAt;
        root.running = true;
    }
    function lap() {
        if (!root.running)
            return;
        const last = root.laps.length > 0 ? root.laps[root.laps.length - 1].number : 0;
        const next = root.laps.slice();
        next.push({ number: last + 1, time: root.elapsed });
        root.laps = next.slice(Math.max(0, next.length - 3));
    }
    function reset() {
        root.running = false;
        root.counted = 0;
        root.laps = [];
    }

    // The rows of this widget's right-click menu: [{ text, checkable, checked, enabled, children: [rows], run: function }]
    function settingsRows() {
        return [
            { text: i18nc("@action:inmenu a stopwatch", "Show hundredths"), checkable: true, checked: root.hundredths,
              run: () => root.settingChanged("hundredths", root.hundredths ? "0" : "1") }
        ];
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: i18nc("@info:whatsthis accessible name of a widget", "Stopwatch")

    // A repaint, not a count: the time comes from the clock, so a late tick
    // never loses a millisecond. Nothing runs while it is stopped.
    Timer {
        interval: 50
        repeat: true
        running: root.visible && root.running
        onTriggered: root.now = Date.now()
    }
    onVisibleChanged: {
        if (root.visible && root.running)
            root.now = Date.now();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s

        WidgetHeader {
            Layout.fillWidth: true
            visible: root.height >= 150
            iconName: "stopwatch-symbolic"
            title: i18nc("@info:whatsthis accessible name of a widget", "Stopwatch")
            detail: !root.running && root.elapsed > 0 ? i18nc("@info:status the stopwatch", "Paused") : ""
        }

        // The time, as large as the card allows.
        Text {
            id: digits
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: Tokens.font.title
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: root.timeText(root.elapsed)
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.data
            font.pixelSize: Tokens.font.clock
            font.weight: Tokens.font.light
            font.features: Tokens.font.tabular
            fontSizeMode: Text.Fit
            minimumPixelSize: Tokens.font.title
            Accessible.role: Accessible.StaticText
            Accessible.name: root.spoken(root.elapsed)
        }

        // The last laps, the newest at the bottom; kept out of the way
        // rather than over the buttons when the card is small.
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: lapColumn.implicitHeight
            Layout.maximumHeight: lapColumn.implicitHeight
            visible: root.laps.length > 0
            clip: true

            ColumnLayout {
                id: lapColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: 0

                Repeater {
                    model: root.laps
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.s
                        Text {
                            text: i18nc("@info the number of a lap of the stopwatch, %1 a number", "Lap %1", modelData.number)
                            textFormat: Text.PlainText
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.caption
                        }
                        Item {
                            Layout.fillWidth: true
                        }
                        Text {
                            text: root.timeText(modelData.time)
                            textFormat: Text.PlainText
                            color: Tokens.color.text
                            font.family: Tokens.font.data
                            font.pixelSize: Tokens.font.caption
                            font.features: Tokens.font.tabular
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s

            ShellButton {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                primary: !root.running
                text: root.running ? i18nc("@action:button stop a stopwatch", "Stop")
                                   : i18nc("@action:button start a stopwatch", "Start")
                onClicked: root.toggle()
            }
            ShellButton {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                enabled: root.running
                text: i18nc("@action:button note the time a stopwatch shows now", "Lap")
                onClicked: root.lap()
            }
            ShellButton {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                enabled: root.elapsed > 0 || root.laps.length > 0
                text: i18nc("@action:button put a stopwatch back to zero", "Reset")
                onClicked: root.reset()
            }
        }
    }
}
