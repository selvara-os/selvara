/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// How busy the computer is (Nightly 3, Block 3, item 5): the processor, the
// memory and the temperature, each as a name, a thin bar and a number, and
// under the processor a strip of its last thirty readings. The numbers come
// from SystemStats, which reads them only while something shows them: this
// widget asks it to watch while it is on the screen, and lets go when a
// fullscreen window hides the desktop or when it is removed.
Item {
    id: root

    // Set by WidgetLayer.qml; do not rename.
    property string widgetId: ""
    property var settings: ({})            // plain object of strings, possibly empty
    signal settingChanged(string key, string value)

    readonly property bool showHistory: setting("history", "1") === "1"
    readonly property bool showTemperature: setting("temperature", "1") === "1"

    // Whether this widget is one of the ones SystemStats counts. Every true
    // must be matched by exactly one false, so both go through watch() and
    // never twice in a row.
    property bool watching: false
    // The last readings of the processor, oldest first, thirty at most.
    property var history: []

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }

    // The rows of this widget's right-click menu: [{ text, checkable, checked, enabled, children: [rows], run: function }]
    function settingsRows() {
        return [
            { text: i18nc("@action:inmenu", "Show History"), checkable: true, checked: showHistory,
                run: () => settingChanged("history", showHistory ? "0" : "1") },
            { text: i18nc("@action:inmenu", "Show Temperature"), checkable: true, checked: showTemperature,
                run: () => settingChanged("temperature", showTemperature ? "0" : "1") }
        ];
    }

    function watch(on) {
        if (watching === on)
            return;
        watching = on;
        SystemStats.setWidgetWatching(on);
    }
    // One more reading at the end of the strip, the oldest dropped.
    function addReading() {
        const value = SystemStats.cpuPercent;
        if (value < 0)
            return;
        const next = history.slice(Math.max(0, history.length - 29));
        next.push(value);
        history = next;
    }
    // A number in percent, or a dash while the computer has not reported it.
    function percentText(value) {
        return value < 0 ? "—" : value + "%";
    }
    function temperatureText(value) {
        return value < 0 ? "—" : i18nc("@info temperature in degrees Celsius", "%1 °C", Number(value).toLocaleString(Qt.locale(), 'f', 0));
    }
    function share(value) {
        return Math.max(0, Math.min(1, value / 100));
    }

    Component.onCompleted: watch(visible)
    onVisibleChanged: {
        watch(visible);
        // Nothing is read while the widget is away, so the strip starts
        // again from nothing when it comes back.
        if (!visible)
            history = [];
    }
    Component.onDestruction: watch(false)

    Connections {
        target: SystemStats
        function onUpdated() {
            if (root.visible)
                root.addReading();
        }
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: i18nc("@info:whatsthis accessible name", "System Monitor")

    // One measure: its name and its number on a line, its bar under them.
    component Meter: ColumnLayout {
        id: meter

        property string label: ""
        property string reading: "—"
        property real share: 0
        property color barColor: Tokens.color.accent
        property string spoken: ""

        spacing: Tokens.spacing.xxs

        Accessible.role: Accessible.StaticText
        Accessible.name: meter.spoken

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s

            Text {
                Layout.fillWidth: true
                text: meter.label
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.caption
                font.weight: Tokens.font.medium
            }
            Text {
                text: meter.reading
                textFormat: Text.PlainText
                color: Tokens.color.text
                horizontalAlignment: Text.AlignRight
                font.family: Tokens.font.data
                font.features: Tokens.font.tabular
                font.pixelSize: Tokens.font.headline
                font.weight: Tokens.font.medium
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 6
            radius: 3
            color: Tokens.color.control

            Rectangle {
                width: parent.width * meter.share
                height: parent.height
                radius: parent.radius
                color: meter.barColor
                Behavior on width {
                    enabled: Tokens.motion.enabled
                    NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s

        WidgetHeader {
            Layout.fillWidth: true
            visible: root.height >= 170
            iconName: "utilities-system-monitor-symbolic"
            title: i18nc("@title widget name", "System Monitor")
            // Until the first reading there is nothing to show.
            detail: SystemStats.cpuPercent < 0 ? i18nc("@info:status", "Reading…") : ""
        }

        Meter {
            Layout.fillWidth: true
            label: i18nc("@info a measure of the computer", "Processor")
            reading: root.percentText(SystemStats.cpuPercent)
            share: root.share(SystemStats.cpuPercent)
            barColor: SystemStats.cpuPercent >= 85 ? Tokens.color.destructive : Tokens.color.accent
            spoken: SystemStats.cpuPercent < 0
                ? i18nc("@info:whatsthis accessible name", "Processor, not measured")
                : i18nc("@info:whatsthis accessible name, %1 percent of use", "Processor, %1 percent", SystemStats.cpuPercent)
        }

        // The last thirty readings, oldest on the left. It takes what room
        // is left between the measures, and folds away to nothing where
        // there is none.
        Item {
            id: strip

            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 18
            Layout.minimumHeight: 0
            Layout.maximumHeight: 64
            visible: root.showHistory && root.history.length > 1
            clip: true

            Repeater {
                // Keep the existing bars when a new reading replaces the
                // oldest one. A JavaScript array model rebuilds every delegate
                // on each assignment, including after the strip is full.
                model: root.history.length

                delegate: Rectangle {
                    required property int index

                    readonly property real slot: strip.width / 30
                    readonly property real reading: root.history[index] ?? 0

                    x: index * slot
                    y: strip.height - height
                    width: Math.max(1, slot - Tokens.spacing.hair)
                    height: Math.max(2, strip.height * Math.max(0.08, Math.min(1, reading / 100)))
                    radius: 1
                    color: reading >= 85 ? Tokens.color.destructive : Tokens.color.accent
                    opacity: 0.55
                }
            }
        }

        Meter {
            Layout.fillWidth: true
            label: i18nc("@info a measure of the computer", "Memory")
            reading: root.percentText(SystemStats.memoryPercent)
            share: root.share(SystemStats.memoryPercent)
            barColor: SystemStats.memoryPercent >= 85 ? Tokens.color.destructive : Tokens.color.accent
            spoken: SystemStats.memoryPercent < 0
                ? i18nc("@info:whatsthis accessible name", "Memory, not measured")
                : i18nc("@info:whatsthis accessible name, %1 percent of use", "Memory, %1 percent", SystemStats.memoryPercent)
        }

        Meter {
            Layout.fillWidth: true
            // Not every computer has a sensor: no row without a reading.
            visible: root.showTemperature && SystemStats.temperature >= 0
            label: i18nc("@info a measure of the computer", "Temperature")
            reading: root.temperatureText(SystemStats.temperature)
            share: SystemStats.temperature < 0 ? 0 : root.share(SystemStats.temperature)
            barColor: SystemStats.temperature >= 80 ? Tokens.color.warning : Tokens.color.accent
            spoken: SystemStats.temperature < 0
                ? i18nc("@info:whatsthis accessible name, a measure the computer does not report", "Temperature, not measured")
                : i18nc("@info:whatsthis accessible name, %1 is a temperature", "Temperature, %1", root.temperatureText(SystemStats.temperature))
        }
        // The measures stay together at the top of a tall card.
        Item {
            Layout.fillHeight: true
            Layout.preferredHeight: 0
            visible: !strip.visible
        }
    }
}
