/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.plasma.private.battery as Battery
import org.@DISTRO_ID@.design

// Wi-Fi and battery for the top right corner of the login and lock screens
// (docs/brief.md section 5.8). Plasma's network and battery models, which
// Plasma's own login screen uses too; they only read NetworkManager and
// UPower. The screens load this file by URL through a Loader (it is not in
// the qmldir), so a missing module hides the corner instead of breaking
// the screen.
Row {
    id: corner

    property color textColor: ImageTokens.text
    property string networkName
    property string batteryName
    // The words after the percentage for the screen reader.
    property string chargingName: "charging"
    property string pluggedName: "plugged in"

    spacing: 18

    PlasmaNM.ConnectionIcon {
        id: connection
    }

    Battery.BatteryControlModel {
        id: battery
    }

    // Solid::Battery::Charging.
    readonly property bool charging: battery.state === 1

    // Plasma's icon name, mapped to our glyphs.
    readonly property string networkGlyph: {
        const name = connection.connectionIcon;
        if (name.startsWith("network-wired") && name.includes("activated"))
            return "wired";
        const strength = name.match(/^network-wireless-(?:connected-)?(\d+)/);
        if (strength) {
            const value = parseInt(strength[1]);
            return value >= 70 ? "wifi-3" : value >= 30 ? "wifi-2" : "wifi-1";
        }
        return "wifi-off";
    }

    Image {
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        height: 22
        sourceSize: Qt.size(44, 44)
        source: Qt.resolvedUrl("icons/" + corner.networkGlyph + ".svg")
        Accessible.role: Accessible.Indicator
        Accessible.name: corner.networkName
    }

    // The battery, drawn: an outline filled to the charge, the percentage
    // beside it.
    Row {
        anchors.verticalCenter: parent.verticalCenter
        visible: battery.hasInternalBatteries
        spacing: 8
        Accessible.role: Accessible.Indicator
        Accessible.name: corner.batteryName + " " + battery.percent + "%"
            + (corner.charging ? ", " + corner.chargingName : battery.pluggedIn ? ", " + corner.pluggedName : "")

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: battery.percent + "%"
            color: corner.textColor
            font.family: ImageTokens.font.family
            font.pixelSize: ImageTokens.font.body
            font.weight: Font.Normal
        }
        // The bolt of the mains power, as the shell's top bar has it: it
        // comes and goes with the cable (a fade and a small give at Full,
        // a fade at Reduced, at once at Minimal).
        Item {
            id: boltBox
            anchors.verticalCenter: parent.verticalCenter
            property real amount: battery.pluggedIn ? 1 : 0
            Behavior on amount {
                enabled: Appearance.animationLevel !== Appearance.Minimal
                NumberAnimation {
                    duration: Appearance.animationLevel === Appearance.Full ? 200 : 120
                    easing.type: Easing.OutCubic
                }
            }
            width: 9 * amount
            height: 16
            visible: amount > 0.01
            Canvas {
                id: bolt
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                width: 9
                height: 16
                opacity: boltBox.amount
                scale: Appearance.animationLevel === Appearance.Full ? 0.7 + 0.3 * boltBox.amount : 1
                visible: boltBox.amount > 0.01
                property color fill: ImageTokens.success
                onFillChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d");
                    c.reset();
                    c.fillStyle = fill;
                    c.strokeStyle = fill;
                    c.lineWidth = 0.8;
                    c.lineJoin = "round";
                    c.beginPath();
                    c.moveTo(5.6, 0.8);
                    c.lineTo(0.9, 8.6);
                    c.lineTo(4.2, 8.6);
                    c.lineTo(3.4, 15.2);
                    c.lineTo(8.1, 7.4);
                    c.lineTo(4.8, 7.4);
                    c.closePath();
                    c.fill();
                    c.stroke();
                }
            }
        }

        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 30
            height: 14
            Rectangle {
                id: body
                width: 27
                height: parent.height
                radius: 4
                color: "transparent"
                border.width: 1.5
                border.color: ImageTokens.textTertiary
                Rectangle {
                    x: 2.5
                    y: 2.5
                    height: parent.height - 5
                    width: Math.max(2, (parent.width - 5) * battery.percent / 100)
                    radius: 2
                    // Green while charging, red when nearly empty.
                    color: battery.pluggedIn ? ImageTokens.success : battery.percent <= 10 ? ImageTokens.destructive : corner.textColor
                }
            }
            Rectangle {
                anchors.left: body.right
                anchors.leftMargin: 1
                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: 5
                radius: 1
                color: ImageTokens.textTertiary
            }
        }
    }
}
