/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.networkmanagement as PlasmaNM

import org.@DISTRO_ID@.design

import ShellPrivate

// The networks: the wired connection, the known networks in range, the
// other networks in range listed directly with their signal and a lock when
// they have a password (a password is asked for in place) (ADR-0186,
// ADR-0214). The networks come from Plasma's network model and handler;
// Wi-Fi is scanned only while this shows. Used by the menu of the top bar
// by the Control Center's network page (ControlSubPage).
ColumnLayout {
    id: menu

    // Showing: networks and devices are searched for only then.
    property bool open: false
    property real listHeight: Tokens.size.statusMenuListHeight
    spacing: 0


    // The network the password field belongs to, by its unique name.
    property string joining: ""
    property string errorText: ""
    // Wi-Fi is usable: a Wi-Fi device exists and its radio is on.
    readonly property bool wifiOn: NetworkStatus.wirelessAvailable && NetworkStatus.wirelessEnabled
    // How many wired and known Wi-Fi rows show, for the section titles.
    property int wiredCount: 0
    property int knownCount: 0
    // The rows that show: one per network name (several Wi-Fi devices,
    // or several access points of one network, give several items), and
    // in Other Networks none that is already a known network.
    property var knownShown: []
    property var otherShown: []

    function recount() {
        wiredCount = pick(wired, []).length;
        const known = pick(knownList, []);
        knownShown = known;
        knownCount = known.length;
        const knownNames = known.map(i => knownList.itemAt(i).name);
        otherShown = pick(otherList, knownNames);
    }

    // Indexes of the eligible rows of a repeater, the first of each name.
    function pick(repeater, excludedNames) {
        const names = excludedNames.slice();
        const picked = [];
        for (let i = 0; i < repeater.count; ++i) {
            const item = repeater.itemAt(i);
            if (item && item.eligible && names.indexOf(item.name) < 0) {
                names.push(item.name);
                picked.push(i);
            }
        }
        return picked;
    }

    // The same icons as the top bar: zero to three arcs.
    function signalIcon(strength) {
        const arcs = strength >= 67 ? 3 : strength >= 40 ? 2 : strength >= 15 ? 1 : 0;
        return "@DISTRO_ID@-wifi-signal-" + arcs + "-symbolic";
    }

    // Join or leave a network. A saved connection activates as it is; a new
    // network with a password shows the password field first.
    function activate(row) {
        errorText = "";
        if (row.connected) {
            handler.deactivateConnection(row.connectionPath, row.devicePath);
            return;
        }
        if (row.uuid.length > 0) {
            handler.activateConnection(row.connectionPath, row.devicePath, row.specificPath);
        } else if (row.secured) {
            joining = joining === row.uniqueName ? "" : row.uniqueName;
        } else {
            handler.addAndActivateConnection(row.devicePath, row.specificPath);
        }
    }

    function join(row, password) {
        handler.addAndActivateConnection(row.devicePath, row.specificPath, password);
        joining = "";
    }

    onOpenChanged: {
        if (open) {
            joining = "";
            errorText = "";
            list.contentY = 0;
            if (wifiOn) {
                handler.requestScan();
            }
        }
    }

    Component.onCompleted: if (open && wifiOn) handler.requestScan()

    readonly property bool switchEnabled: true
    readonly property string title: NetworkStatus.wirelessAvailable ? i18nc("@title:window", "Wi-Fi") : i18nc("@title:window", "Network")
    readonly property bool switchVisible: NetworkStatus.wirelessAvailable
    readonly property bool switchChecked: NetworkStatus.wirelessEnabled
    function setSwitch(checked) {
        handler.enableWireless(checked);
        if (checked) {
            handler.requestScan();
        }
    }
    readonly property string settingsText: NetworkStatus.wirelessAvailable ? i18nc("@action:inmenu", "Wi-Fi Settings…") : i18nc("@action:inmenu", "Network Settings…")
    function openSettings() {
        SessionControl.openSettings("kcm_networkmanagement");
    }

    PlasmaNM.Handler {
        id: handler
        onConnectionActivationFailed: (connectionPath, message) => menu.errorText = message
    }

    PlasmaNM.NetworkModel {
        id: networkModel
    }

    PlasmaNM.AppletProxyModel {
        id: networks
        sourceModel: networkModel
    }

    // New access points appear only after a scan; Plasma's applet scans
    // about every ten seconds while it is open, and so does this menu.
    Timer {
        interval: 10000
        repeat: true
        running: menu.open && menu.wifiOn
        onTriggered: handler.requestScan()
    }

    // The networks scroll when there are many.
    Flickable {
        id: list

        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(networkRows.implicitHeight, menu.listHeight)
        contentWidth: width
        contentHeight: networkRows.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        QQC2.ScrollBar.vertical: QQC2.ScrollBar {
            policy: list.contentHeight > list.height ? QQC2.ScrollBar.AsNeeded : QQC2.ScrollBar.AlwaysOff
        }

        ColumnLayout {
            id: networkRows
            width: list.width
            spacing: 0

            // The wired connections in use or ready.
            MenuSectionLabel {
                visible: menu.wiredCount > 0
                text: i18nc("@title:group", "Ethernet")
            }
            Repeater {
                id: wired
                model: networks
                onCountChanged: Qt.callLater(menu.recount)
                delegate: NetworkRow {
                    eligible: model.Type === PlasmaNM.Enums.Wired
                    visible: eligible
                    uniqueName: model.ItemUniqueName
                    onEligibleChanged: Qt.callLater(menu.recount)
                }
            }

            // Plasma identifies saved connections by their UUID; ItemType is
            // an internal model value, not a public QML enum.
            // Known networks: saved Wi-Fi connections in range, the
            // connected one first.
            MenuSectionLabel {
                visible: menu.wifiOn && menu.knownCount > 0
                text: i18ncp("@title:group", "Known Network", "Known Networks", menu.knownCount)
            }
            Repeater {
                id: knownList
                model: menu.wifiOn ? networks : null
                onCountChanged: Qt.callLater(menu.recount)
                delegate: NetworkRow {
                    required property int index
                    eligible: model.Type === PlasmaNM.Enums.Wireless && !!model.Uuid
                    visible: menu.knownShown.indexOf(index) >= 0
                    uniqueName: model.ItemUniqueName
                    onEligibleChanged: Qt.callLater(menu.recount)
                    onNameChanged: Qt.callLater(menu.recount)
                }
            }

            // Other networks in range, listed directly.
            MenuSectionLabel {
                visible: menu.wifiOn
                text: i18nc("@title:group", "Other Networks")
            }
            Repeater {
                id: otherList
                model: menu.wifiOn ? networks : null
                onCountChanged: Qt.callLater(menu.recount)
                delegate: NetworkRow {
                    required property int index
                    eligible: model.Type === PlasmaNM.Enums.Wireless && !model.Uuid
                    visible: menu.otherShown.indexOf(index) >= 0
                    uniqueName: model.ItemUniqueName
                    onEligibleChanged: Qt.callLater(menu.recount)
                    onNameChanged: Qt.callLater(menu.recount)
                }
            }
            QQC2.Label {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.m
                Layout.rightMargin: Tokens.spacing.m
                Layout.topMargin: Tokens.spacing.xs
                Layout.bottomMargin: Tokens.spacing.xs
                visible: menu.wifiOn && menu.otherShown.length === 0
                text: handler.scanning ? i18nc("@info:status", "Looking for networks…") : i18nc("@info:status", "No other networks found")
                wrapMode: Text.Wrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.footnote
            }
            QQC2.Label {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.m
                Layout.rightMargin: Tokens.spacing.m
                Layout.topMargin: Tokens.spacing.xs
                Layout.bottomMargin: Tokens.spacing.xs
                visible: NetworkStatus.wirelessAvailable && !NetworkStatus.wirelessEnabled
                text: i18nc("@info:status", "Wi-Fi is off.")
                wrapMode: Text.Wrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.footnote
            }
        }
    }

    QQC2.Label {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        Layout.rightMargin: Tokens.spacing.m
        Layout.topMargin: Tokens.spacing.xs
        visible: menu.errorText.length > 0
        text: i18nc("@info:status %1 is the system's reason", "Could not connect: %1", menu.errorText)
        wrapMode: Text.Wrap
        color: Tokens.color.destructive
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.footnote
    }

    // One network: a round icon (in the accent while connected), the name,
    // a lock when it has a password; the password field below when joining.
    component NetworkRow: ColumnLayout {
        id: row

        required property var model
        required property string uniqueName
        property bool eligible: false
        readonly property string name: model.Name || ""
        readonly property bool wired: model.Type === PlasmaNM.Enums.Wired
        readonly property bool connected: model.ConnectionState === PlasmaNM.Enums.Activated
        readonly property bool connecting: model.ConnectionState === PlasmaNM.Enums.Activating
        readonly property bool secured: !wired && model.SecurityType !== PlasmaNM.Enums.NoneSecurity
                                        && model.SecurityType !== PlasmaNM.Enums.UnknownSecurity
        readonly property string uuid: model.Uuid || ""
        readonly property string connectionPath: model.ConnectionPath || ""
        readonly property string devicePath: model.DevicePath || ""
        readonly property string specificPath: model.SpecificPath || ""

        Layout.fillWidth: true
        spacing: 0

        MenuItemRow {
            text: row.name
            iconName: row.wired ? "@DISTRO_ID@-wired-symbolic" : menu.signalIcon(row.model.Signal)
            active: row.connected
            subtitle: row.connecting ? i18nc("@info:status", "Connecting…") : row.connected ? i18nc("@info:status", "Connected") : ""
            trailingIcon: row.secured ? "object-locked-symbolic" : ""
            Accessible.description: row.connected ? i18nc("@info:status", "Connected")
                : row.connecting ? i18nc("@info:status", "Connecting")
                : row.secured ? i18nc("@info:status", "Secured with a password") : ""
            onClicked: menu.activate(row)
        }

        // The password row drops in under its network.
        Entrance {
            id: joinEntrance
            shift: -Tokens.spacing.s
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.m
            Layout.rightMargin: Tokens.spacing.s
            Layout.bottomMargin: Tokens.spacing.s
            visible: menu.joining === row.uniqueName
            onVisibleChanged: if (visible) joinEntrance.play()
            opacity: joinEntrance.opacity
            transform: Translate {
                y: joinEntrance.offset
            }
            spacing: Tokens.spacing.s

            QQC2.TextField {
                id: password
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.size.fieldHeight
                echoMode: TextInput.Password
                placeholderText: i18nc("@info:placeholder", "Password")
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
                Accessible.name: i18nc("@label:textbox %1 is a network name", "Password for %1", row.name)
                onVisibleChanged: if (visible) {
                    text = "";
                    forceActiveFocus();
                }
                onAccepted: if (text.length > 0) {
                    menu.join(row, text);
                }
                Keys.onEscapePressed: menu.joining = ""
            }
            QQC2.Button {
                text: i18nc("@action:button", "Join")
                enabled: password.text.length > 0
                onClicked: menu.join(row, password.text)
            }
        }
    }
}
