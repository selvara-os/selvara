// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The user (ADR-0257): full name; username and computer name made from it
// (editable); profile picture (@DISTRO_NAME@ avatars or a file); password
// twice and an optional hint. The picture and the hint, which Calamares'
// users module does not know, go to /tmp/@DISTRO_ID@-installer/user.json,
// read by the @DISTRO_ID@-user job.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Effects
import QtQuick.Layouts
import io.calamares.ui 1.0
import "ui"

PageLayout {
    id: page
    title: Style.tr("user") + qsTr("")

    // The photographs of @DISTRO_ID@-artwork.
    readonly property string avatarDir: "/usr/share/@DISTRO_ID@/avatars/photos/"
    readonly property var avatars: ["Mountains", "Autumn", "Labrador", "Forest Lane", "Sunflower Bloom", "Butterfly"]
    property string picture: avatarDir + "Mountains.jpg"
    property bool loginEdited: false
    property bool hostEdited: false
    property string chassis: "pc"

    // Laptop or desktop, for the computer name (SMBIOS chassis type).
    function readChassis() {
        var request = new XMLHttpRequest();
        request.open("GET", "file:///sys/class/dmi/id/chassis_type", false);
        request.send();
        var type = parseInt(request.responseText);
        chassis = [8, 9, 10, 14, 31, 32].indexOf(type) >= 0 ? "laptop" : "pc";
    }
    // Writes are asynchronous and one at a time: a synchronous PUT to a local
    // file leaves it empty (Qt 6.8), and two overlapping writes mix their text.
    property bool saving: false
    property bool saveAgain: false
    function save() {
        if (saving) {
            saveAgain = true;
            return;
        }
        saving = true;
        var request = new XMLHttpRequest();
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE)
                return;
            page.saving = false;
            if (page.saveAgain) {
                page.saveAgain = false;
                page.save();
            }
        };
        request.open("PUT", "file:///tmp/@DISTRO_ID@-installer/user.json", true);
        request.send(JSON.stringify({ picture: page.picture, hint: hint.text }));
    }
    function suggestNames() {
        if (!loginEdited)
            login.text = config.loginName;
        if (!hostEdited && config.loginName.length > 0) {
            config.setHostName(config.loginName + "-" + chassis);
            host.text = config.hostname;
        }
    }

    Component.onCompleted: {
        readChassis();
        // The picture already shown as chosen is the one installed, also
        // when the user never clicks on it.
        save();
    }
    // Calamares calls this when the page is left (Continue or Back).
    function onLeave() {
        save();
    }

    Flickable {
        anchors.fill: parent
        contentHeight: form.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }

        RowLayout {
            id: form
            width: parent.width
            spacing: Style.spacingXXL

            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                spacing: Style.spacingM
                Text { text: Style.tr("picture") + qsTr(""); color: Style.textSecondary; font.family: Style.font; font.pixelSize: Style.body - 1; font.weight: Font.Medium }
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    width: 112
                    height: 112
                    Accessible.role: Accessible.Graphic
                    Accessible.name: Style.tr("picture") + qsTr("")
                    Image {
                        id: face
                        anchors.fill: parent
                        source: "file://" + page.picture
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 224
                        visible: false
                    }
                    Rectangle {
                        id: faceMask
                        anchors.fill: parent
                        radius: width / 2
                        visible: false
                        layer.enabled: true
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: face
                        maskEnabled: true
                        maskSource: faceMask
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        border.color: Style.border
                    }
                }
                GridLayout {
                    columns: 3
                    rowSpacing: Style.spacingS
                    columnSpacing: Style.spacingS
                    Repeater {
                        model: page.avatars
                        delegate: QQC2.AbstractButton {
                            required property string modelData
                            readonly property string path: page.avatarDir + modelData + ".jpg"
                            width: 44
                            height: 44
                            Accessible.name: modelData
                            onClicked: { page.picture = path; page.save(); }
                            background: Rectangle {
                                radius: width / 2
                                color: "transparent"
                                border.width: page.picture === parent.path ? 3 : 0
                                border.color: Style.accent
                            }
                            contentItem: Item {
                                Image {
                                    id: thumb
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    source: "file://" + parent.parent.path
                                    sourceSize.width: 88
                                    fillMode: Image.PreserveAspectCrop
                                    visible: false
                                }
                                Rectangle {
                                    id: thumbMask
                                    anchors.fill: thumb
                                    radius: width / 2
                                    visible: false
                                    layer.enabled: true
                                }
                                MultiEffect {
                                    anchors.fill: thumb
                                    source: thumb
                                    maskEnabled: true
                                    maskSource: thumbMask
                                }
                            }
                        }
                    }
                }
                ActionButton {
                    Layout.fillWidth: true
                    text: Style.tr("chooseFile") + qsTr("")
                    onClicked: pictureDialog.open()
                }
                FileDialog {
                    id: pictureDialog
                    nameFilters: ["Images (*.png *.jpg *.jpeg *.webp)"]
                    onAccepted: {
                        page.picture = decodeURIComponent(selectedFile.toString().replace("file://", ""));
                        page.save();
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Style.spacingL

                Field {
                    id: fullName
                    Layout.fillWidth: true
                    label: Style.tr("fullName") + qsTr("")
                    text: config.fullName
                    input.focus: true
                    onEdited: { config.setFullName(text); page.suggestNames(); }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.spacingL
                    Field {
                        id: login
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        label: Style.tr("loginName") + qsTr("")
                        text: config.loginName
                        message: config.loginNameStatus
                        error: config.loginNameStatus.length > 0
                        onEdited: { page.loginEdited = true; config.setLoginName(text); page.suggestNames(); }
                    }
                    Field {
                        id: host
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        label: Style.tr("computerName") + qsTr("")
                        text: config.hostname
                        message: config.hostnameStatus
                        error: config.hostnameStatus.length > 0
                        onEdited: { page.hostEdited = true; config.setHostName(text); }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.spacingL
                    Field {
                        id: password
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        label: Style.tr("password") + qsTr("")
                        echoMode: TextInput.Password
                        onEdited: config.setUserPassword(text)
                    }
                    Field {
                        id: repeat
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        label: Style.tr("repeatPassword") + qsTr("")
                        echoMode: TextInput.Password
                        onEdited: config.setUserPasswordSecondary(text)
                    }
                }
                // Always takes its line, so nothing below moves while typing.
                Text {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(implicitHeight, Style.body + 6)
                    // Calamares: 0 valid, 1 weak, 2 cannot be used. A valid
                    // password needs no message.
                    opacity: config.userPasswordValidity !== 0 && config.userPasswordMessage.length > 0 && password.text.length > 0 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Style.fast } }
                    text: config.userPasswordMessage
                    color: config.userPasswordValidity === 2 ? Style.destructive : Style.warning
                    font.family: Style.font
                    font.pixelSize: Style.body - 1
                    wrapMode: Text.WordWrap
                }
                Field {
                    id: hint
                    Layout.fillWidth: true
                    label: Style.tr("hint") + qsTr("")
                    message: Style.tr("hintHelp") + qsTr("")
                    error: text.length > 0 && text === password.text
                    onEdited: page.save()
                }
            }
        }
    }
}
