/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The battery in the control center: the glyph with its bolt on mains
// power, the state and the time in plain words. A computer with no battery
// of its own (a desktop) shows the device that runs out first: a mouse, a
// keyboard, a headset. When devices report a level, a button opens the page
// that lists them (ADR-0937).
Rectangle {
    id: card

    // Two columns wide: the state gives way to the percentage.
    property bool narrow: false
    // The devices that report a level (DeviceLevels.list), the lowest first.
    property var devices: []
    readonly property bool ownBattery: BatteryStatus.present
    readonly property var first: devices.length > 0 ? devices[0] : null
    readonly property int shownPercent: ownBattery ? BatteryStatus.percent : (first ? first.percent : 0)

    signal detailsRequested()

    implicitHeight: Tokens.size.tileHeight
    radius: Tokens.radius.tile
    color: Tokens.color.control

    Accessible.role: Accessible.StaticText
    Accessible.name: ownBattery ? BatteryStatus.description
        : first ? (first.coarse ? i18nc("@info:whatsthis accessible name, %1 device name, %2 percent reported in steps", "%1, about %2 percent", first.name, first.percent)
            : i18nc("@info:whatsthis accessible name, %1 device name, %2 percent", "%1, %2 percent", first.name, first.percent))
        : ""

    Row {
        id: level
        anchors.left: parent.left
        anchors.leftMargin: Tokens.spacing.l
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.spacing.s

        BatteryGlyph {
            visible: card.ownBattery
            anchors.verticalCenter: parent.verticalCenter
            percent: BatteryStatus.percent
            charging: BatteryStatus.charging
            pluggedIn: BatteryStatus.pluggedIn
            color: Tokens.color.text
        }
        // No battery of its own: the symbol of the device.
        Kirigami.Icon {
            visible: !card.ownBattery
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.size.iconSmall + Tokens.spacing.xs
            height: width
            source: card.first ? card.first.icon : "preferences-desktop-peripherals"
            fallback: "preferences-desktop-peripherals"
            Accessible.ignored: true
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: card.first && !card.ownBattery && card.first.coarse
                ? i18nc("@info:status battery percentage, a level the device reports in steps", "~%1%", card.shownPercent)
                : i18nc("@info:status battery percentage", "%1%", card.shownPercent)
            textFormat: Text.PlainText
            color: !card.ownBattery && card.first && card.first.low ? Tokens.color.destructiveText : Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
    }
    QQC2.ToolButton {
        id: details
        objectName: "batteryDetails"
        visible: card.devices.length > 0
        anchors.right: parent.right
        anchors.rightMargin: Tokens.spacing.s
        anchors.verticalCenter: parent.verticalCenter
        icon.name: "go-next-symbolic"
        display: QQC2.AbstractButton.IconOnly
        Accessible.name: i18nc("@action:button", "Show battery levels of devices")
        onClicked: card.detailsRequested()
    }
    Text {
        anchors.right: details.visible ? details.left : parent.right
        anchors.rightMargin: details.visible ? Tokens.spacing.xs : Tokens.spacing.l
        anchors.left: level.right
        anchors.leftMargin: Tokens.spacing.s
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        text: card.ownBattery ? (BatteryStatus.charging ? i18nc("@info:status battery", "Charging")
            : BatteryStatus.pluggedIn ? i18nc("@info:status battery", "Plugged in")
            : i18nc("@info:status battery", "On battery"))
            : card.first ? (card.first.charging ? i18nc("@info:status battery", "Charging") : card.first.name) : ""
        textFormat: Text.PlainText
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
        // No room for a cut word.
        visible: !card.narrow || !truncated
    }
}
