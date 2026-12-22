/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// How full the drives of this computer are: a line each, the system drive
// first and called System, with a thin bar, the room left and, if the user
// wants them, the percentages. Read when the card appears, again every
// minute, and again whenever it comes back into sight. Nothing is written
// and nothing leaves this computer.
Item {
    id: root

    // Set by WidgetLayer.qml; do not rename.
    property string widgetId: ""
    property var settings: ({})            // plain object of strings, possibly empty
    signal settingChanged(string key, string value)

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }

    // The drives, as DesktopWidgets.disks() gives them: name, path, size,
    // used, available and percent, with the sizes in bytes.
    property var drives: []
    // Whether the percentages are shown, kept between sessions.
    readonly property bool percentages: setting("percent", "1") === "1"
    readonly property int most: 4
    readonly property int shownCount: {
        // Under the header, 37 for a drive and 23 for the line of the rest.
        const room = height - Tokens.spacing.m * 2 - 16;
        let fit = Math.min(most, drives.length, Math.floor(room / 37));
        if (fit < drives.length)
            fit = Math.min(fit, Math.floor((room - 23) / 37));
        return Math.max(1, fit);
    }
    // On the narrowest card the name and the percentage come first.
    readonly property bool roomy: root.width >= 200

    function reread() {
        root.drives = DesktopWidgets.disks();
    }
    // "System" for the drive the system lives on, its own name otherwise.
    function driveName(drive) {
        return drive.path === "/" ? i18nc("@info the drive the system is on", "System") : drive.name;
    }
    // Bytes as GB or MB, one decimal, as this language writes numbers.
    function sizeText(bytes) {
        const gb = 1024 * 1024 * 1024;
        const mb = 1024 * 1024;
        if (bytes >= gb)
            return (bytes / gb).toLocaleString(Qt.locale(), "f", 1) + " GB";
        return (bytes / mb).toLocaleString(Qt.locale(), "f", 1) + " MB";
    }
    function freeText(drive) {
        return i18nc("@info room left on a drive, %1 a size such as 41 GB", "%1 free", root.sizeText(drive.available));
    }

    // The rows of this widget's right-click menu: [{ text, checkable, checked, enabled, children: [rows], run: function }]
    function settingsRows() {
        return [
            { text: i18nc("@action:inmenu how full the drives are", "Show percentages"), checkable: true, checked: root.percentages,
              run: () => root.settingChanged("percent", root.percentages ? "0" : "1") }
        ];
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: i18nc("@info:whatsthis accessible name of a widget", "Storage")

    Component.onCompleted: root.reread()
    onVisibleChanged: if (root.visible)
        root.reread()

    // The free room moves slowly: once a minute is enough, and only while
    // the card is on screen.
    Timer {
        interval: 60000
        repeat: true
        running: root.visible
        onTriggered: root.reread()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s
        visible: root.drives.length > 0

        WidgetHeader {
            Layout.fillWidth: true
            iconName: "drive-harddisk-symbolic"
            title: i18nc("@title widget name", "Disk Space")
        }

        // As many drives as the card has room for, four at most.
        Repeater {
            model: root.drives.slice(0, root.shownCount)

            delegate: ColumnLayout {
                id: row

                required property var modelData

                Layout.fillWidth: true
                spacing: Tokens.spacing.xs
                Accessible.role: Accessible.StaticText
                Accessible.name: row.modelData.path === "/"
                    ? i18nc("@info:whatsthis accessible name of a drive, %1 percent full, %2 room left",
                            "System drive, %1% full, %2 free", row.modelData.percent, root.freeText(row.modelData))
                    : i18nc("@info:whatsthis accessible name of a drive, %1 its name, %2 percent full, %3 room left",
                            "%1, %2% full, %3 free", root.driveName(row.modelData), row.modelData.percent, root.freeText(row.modelData))

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.s

                    Text {
                        Layout.fillWidth: true
                        text: root.driveName(row.modelData)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                    }
                    Text {
                        visible: root.roomy
                        text: root.freeText(row.modelData)
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.data
                        font.pixelSize: Tokens.font.caption
                        font.features: Tokens.font.tabular
                    }
                    Text {
                        visible: root.percentages
                        text: i18nc("@info how full a drive is, %1 a whole number of percent", "%1%", row.modelData.percent)
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.data
                        font.pixelSize: Tokens.font.caption
                        font.features: Tokens.font.tabular
                    }
                }

                // How full it is: the accent, and red once it is nearly full.
                Rectangle {
                    id: track

                    Layout.fillWidth: true
                    Layout.preferredHeight: Tokens.spacing.s
                    radius: Tokens.radius.pill
                    color: Tokens.color.control

                    Rectangle {
                        width: track.width * Math.max(0, Math.min(1, row.modelData.percent / 100))
                        height: parent.height
                        radius: Tokens.radius.pill
                        color: row.modelData.percent >= 90 ? Tokens.color.destructive : Tokens.color.accent

                        Behavior on width {
                            enabled: Tokens.motion.enabled
                            NumberAnimation {
                                duration: Tokens.motion.normal
                                easing.type: Tokens.motion.easing
                            }
                        }
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            visible: root.drives.length > root.shownCount
            text: i18nc("@info drives not shown, %1 how many", "+%1 more", root.drives.length - root.shownCount)
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
        }
        Item {
            Layout.fillHeight: true
        }
    }

    // Nothing to show, or nothing that can be read.
    WidgetState {
        anchors.fill: parent
        visible: root.drives.length === 0
        iconName: "drive-harddisk-symbolic"
        title: i18nc("@info no drives could be read", "No disks found")
    }
}
