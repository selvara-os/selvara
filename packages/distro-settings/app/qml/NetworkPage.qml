// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.plasma.networkmanagement as PlasmaNM
import org.@DISTRO_ID@.design
import SettingsPrivate
import "NetworkSecurityPolicy.js" as NetworkSecurityPolicy

QQC2.ScrollView {
    id: page
    contentWidth: availableWidth
    property string errorText: ""
    property int wifiCount: 0
    property int wiredCount: 0

    function recountNetworks() {
        let count = 0;
        for (let index = 0; index < networkRows.count; ++index) {
            const row = networkRows.itemAt(index);
            if (row && row.wireless)
                ++count;
        }
        wifiCount = count;
    }

    function recountWired() {
        let count = 0;
        for (let index = 0; index < wiredRows.count; ++index) {
            const row = wiredRows.itemAt(index);
            if (row && row.wired)
                ++count;
        }
        wiredCount = count;
    }

    PlasmaNM.AvailableDevices { id: devices }
    PlasmaNM.EnabledConnections { id: enabledConnections }
    PlasmaNM.NetworkModel { id: networkModel }
    PlasmaNM.AppletProxyModel {
        id: networks
        sourceModel: networkModel
    }
    PlasmaNM.Handler {
        id: handler
        onConnectionActivationFailed: (path, message) => page.errorText = message
    }
    Timer {
        interval: 10000
        repeat: true
        running: page.visible && devices.wirelessDeviceAvailable && enabledConnections.wirelessEnabled
        triggeredOnStart: true
        onTriggered: handler.requestScan()
    }

    SettingsColumn {
        width: page.availableWidth

        SettingsGroup {
            SettingsRow {
                text: i18nc("@label", "Wi-Fi")
                description: !devices.wirelessDeviceAvailable
                    ? i18nc("@info", "No Wi-Fi adapter found. Check the system drivers if your computer has one.")
                    : !enabledConnections.wirelessHwEnabled
                    ? i18nc("@info", "Wi-Fi is disabled by a hardware switch.")
                    : ""
                QQC2.Switch {
                    // Without an adapter there is nothing to switch: the
                    // control is hidden, not shown as an on or disabled switch.
                    visible: devices.wirelessDeviceAvailable
                    enabled: devices.wirelessDeviceAvailable && enabledConnections.wirelessHwEnabled
                    checked: enabledConnections.wirelessEnabled
                    Accessible.name: i18nc("@label", "Wi-Fi")
                    onToggled: {
                        handler.enableWireless(checked);
                        if (checked)
                            handler.requestScan();
                    }
                }
            }
        }

        SettingsGroup {
            visible: devices.wirelessDeviceAvailable && enabledConnections.wirelessEnabled
            title: i18nc("@title:group", "Wi-Fi networks")
            Repeater {
                id: networkRows
                model: networks
                onCountChanged: Qt.callLater(page.recountNetworks)
                delegate: ColumnLayout {
                    id: row
                    required property var model
                    readonly property bool wireless: model.Type === PlasmaNM.Enums.Wireless
                    readonly property bool connected: model.ConnectionState === PlasmaNM.Enums.Activated
                    readonly property bool connecting: model.ConnectionState === PlasmaNM.Enums.Activating
                    readonly property string authenticationKind: NetworkSecurityPolicy.authenticationKind(model.SecurityType, PlasmaNM.Enums)
                    readonly property bool needsAdvancedSetup: !model.Uuid && NetworkSecurityPolicy.requiresProfileEditor(authenticationKind)
                    onWirelessChanged: Qt.callLater(page.recountNetworks)
                    Component.onCompleted: Qt.callLater(page.recountNetworks)
                    visible: wireless
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.s

                    SettingsRow {
                        Layout.fillWidth: true
                        text: row.model.Name || ""
                        description: row.connecting ? i18nc("@info:status", "Connecting…")
                            : row.connected ? i18nc("@info:status", "Connected")
                            : row.authenticationKind === "personal" ? i18nc("@info:status", "Secured with a password")
                            : row.authenticationKind === "enterprise" ? i18nc("@info:status", "Enterprise network")
                            : row.authenticationKind === "enhanced-open" ? i18nc("@info:status", "Enhanced open network")
                            : row.authenticationKind === "unsupported" ? i18nc("@info:status", "Additional setup required")
                            : i18nc("@info:status", "Open network")
                        QQC2.Button {
                            text: row.connected ? i18nc("@action:button", "Disconnect")
                                : row.needsAdvancedSetup
                                ? i18nc("@action:button", "Advanced network settings…")
                                : i18nc("@action:button", "Connect")
                            enabled: !row.connecting
                            Accessible.name: text + " " + (row.model.Name || "")
                            onClicked: {
                                page.errorText = "";
                                if (row.connected)
                                    handler.deactivateConnection(row.model.ConnectionPath, row.model.DevicePath);
                                else if (row.model.Uuid)
                                    handler.activateConnection(row.model.ConnectionPath, row.model.DevicePath, row.model.SpecificPath);
                                else if (row.needsAdvancedSetup)
                                    Backend.openWidgetPage("kcm_networkmanagement");
                                else
                                    handler.addAndActivateConnection(row.model.DevicePath, row.model.SpecificPath);
                            }
                        }
                    }
                }
            }
            QQC2.Label {
                Layout.fillWidth: true
                visible: page.wifiCount === 0
                text: handler.scanning ? i18nc("@info:status", "Looking for networks…")
                    : i18nc("@info:status", "No networks found.")
                wrapMode: Text.Wrap
                color: Tokens.color.textSecondary
            }
        }

        SettingsGroup {
            visible: devices.wiredDeviceAvailable
            title: i18nc("@title:group", "Wired network")
            Repeater {
                id: wiredRows
                model: networks
                onCountChanged: Qt.callLater(page.recountWired)
                delegate: ColumnLayout {
                    id: wiredRow
                    required property var model
                    readonly property bool wired: model.Type === PlasmaNM.Enums.Wired
                    readonly property bool connected: model.ConnectionState === PlasmaNM.Enums.Activated
                    readonly property bool connecting: model.ConnectionState === PlasmaNM.Enums.Activating
                    // Label and value in turn, as the network service gives them.
                    readonly property var details: connected && model.ConnectionDetails ? model.ConnectionDetails : []
                    property bool showDetails: false
                    onWiredChanged: Qt.callLater(page.recountWired)
                    Component.onCompleted: Qt.callLater(page.recountWired)
                    visible: wired
                    Layout.fillWidth: true
                    spacing: 0

                    SettingsRow {
                        Layout.fillWidth: true
                        text: wiredRow.model.Name || ""
                        description: wiredRow.connecting ? i18nc("@info:status", "Connecting…")
                            : wiredRow.connected ? i18nc("@info:status", "Connected")
                            : i18nc("@info:status", "Not connected")
                        QQC2.Button {
                            visible: wiredRow.details.length > 1
                            text: wiredRow.showDetails ? i18nc("@action:button", "Hide Details") : i18nc("@action:button", "Details")
                            Accessible.name: text + " " + (wiredRow.model.Name || "")
                            onClicked: wiredRow.showDetails = !wiredRow.showDetails
                        }
                    }
                    Repeater {
                        model: wiredRow.showDetails ? Math.floor(wiredRow.details.length / 2) : 0
                        delegate: SettingsRow {
                            required property int index
                            Layout.fillWidth: true
                            text: wiredRow.details[index * 2]
                            QQC2.Label {
                                text: wiredRow.details[index * 2 + 1]
                                textFormat: Text.PlainText
                                color: Tokens.color.textSecondary
                            }
                        }
                    }
                }
            }
            SettingsRow {
                visible: page.wiredCount === 0
                description: i18nc("@info:status", "Not connected")
            }
        }

        QQC2.Label {
            Layout.fillWidth: true
            visible: page.errorText.length > 0
            text: i18nc("@info:status %1 is the system's reason", "Could not connect: %1", page.errorText)
            wrapMode: Text.Wrap
            color: Tokens.color.destructive
        }

        // The technical editor, for who needs it: said as such, so nobody
        // takes it for the normal way.
        SettingsGroup {
            SettingsRow {
                text: i18nc("@label", "For experts")
                description: i18nc("@info", "Manual addresses, 802.1X and other technical options. Most people never need these.")
                QQC2.Button {
                    text: i18nc("@action:button", "Open…")
                    Accessible.name: i18nc("@action:button accessible name", "Open the expert network settings")
                    onClicked: Backend.openWidgetPage("kcm_networkmanagement")
                }
            }
        }
    }
}
