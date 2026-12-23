/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import org.@DISTRO_ID@.design

// The user's round picture and name, a pill password field with a show/hide
// eye, and a message line below. Shared by the login and lock screens
// (docs/brief.md section 5.8): each screen passes its strings and handles
// `submitted`. With `passwordless`, a pill Unlock button replaces the field.
// Inside the field, before the eye, the active keyboard layout ("FR"): a
// password typed with another layout than the one it was set with is
// refused, so the layout is always in sight where the password is typed,
// and a click on it chooses another one (ADR-0521).
Column {
    id: prompt

    property url avatar
    property string displayName
    property color textColor: ImageTokens.text
    property color accent: ImageTokens.accent
    property string placeholderText
    property string fieldName
    property string showPasswordText
    property string hidePasswordText
    property string unlockText
    property string message
    // The user's password hint, shown below the message once set.
    property string hint
    property bool passwordless: false
    property bool capsLockOn: false
    property string capsLockText
    // While the system checks a password the field takes no input.
    property bool busy: false
    // A password was sent and the answer has not come: rings leave the
    // picture, like those of a tree.
    property bool checking: false
    // How far the prompt has come in, 0 to 1 and a little over (a spring):
    // the picture grows into its place with it.
    property real arrival: 1
    // The keyboard layouts, each with shortName, longName and optionally
    // displayName (SDDM's and KWin's layout lists both have them), the
    // index of the active one, and the accessible name of the layout
    // button ("Keyboard layout"). No layouts: no button.
    property var layouts: []
    property int currentLayout: -1
    property string layoutText

    signal layoutChosen(int index)

    // The active layout's names, empty when unknown.
    readonly property var activeLayout: currentLayout >= 0 && currentLayout < layouts.length ? layouts[currentLayout] : null
    readonly property string layoutCode: activeLayout
        ? ((activeLayout.displayName || activeLayout.shortName || "").toUpperCase())
        : ""
    readonly property string layoutName: activeLayout ? (activeLayout.longName || layoutCode) : ""

    signal submitted(string password)

    function clear() {
        password.text = "";
        eye.checked = false;
    }
    function focusField() {
        if (passwordless)
            unlock.forceActiveFocus();
        else
            password.forceActiveFocus();
    }
    // A wrong password: shake the field at once, empty it, show the
    // message.
    function reject(text) {
        shake.restart();
        clear();
        message = text;
        focusField();
    }

    spacing: 16
    onBusyChanged: if (!busy) focusField()

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 96
        height: 96
        scale: Tokens.motion.enabled ? 0.8 + 0.2 * prompt.arrival : 1

        Repeater {
            model: Tokens.motion.enabled ? 2 : 0
            delegate: Rectangle {
                id: ring
                required property int index
                property real spread: 0
                anchors.centerIn: parent
                width: 96 + spread * 72
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 1.5
                border.color: prompt.accent
                opacity: spread > 0 ? 0.8 * (1 - spread) : 0
                // A ring always finishes its way, also after a quick answer.
                SequentialAnimation {
                    id: spreading
                    running: false
                    PauseAnimation { duration: ring.index * 260 }
                    NumberAnimation { target: ring; property: "spread"; from: 0; to: 1; duration: 900; easing.type: Easing.OutCubic }
                    onFinished: if (prompt.checking) start()
                }
                Connections {
                    target: prompt
                    function onCheckingChanged() {
                        if (prompt.checking && !spreading.running)
                            spreading.start();
                    }
                }
            }
        }
        Image {
            id: picture
            anchors.fill: parent
            source: prompt.avatar
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(192, 192)
            visible: false
        }
        Rectangle {
            id: pictureMask
            anchors.fill: parent
            radius: width / 2
            visible: false
            layer.enabled: true
        }
        MultiEffect {
            anchors.fill: parent
            source: picture
            maskEnabled: true
            maskSource: pictureMask
        }
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: prompt.displayName
        color: prompt.textColor
        font.family: ImageTokens.font.displayFamily
        font.pixelSize: ImageTokens.font.title
        font.weight: ImageTokens.font.semibold
    }
    Item {
        id: field
        anchors.horizontalCenter: parent.horizontalCenter
        // Large enough to read comfortably under the large clock.
        width: 340
        height: 50
        // Greyed out while the password is checked or the screen waits.
        opacity: prompt.busy ? 0.5 : 1
        Behavior on opacity {
            NumberAnimation {
                duration: 120
            }
        }

        TextField {
            id: password
            anchors.fill: parent
            visible: !prompt.passwordless
            // Read-only rather than disabled, so the field keeps the focus.
            readOnly: prompt.busy
            echoMode: eye.checked ? TextInput.Normal : TextInput.Password
            placeholderText: prompt.placeholderText
            placeholderTextColor: ImageTokens.textTertiary
            color: prompt.textColor
            // Our colours, not the login manager's default palette.
            selectionColor: prompt.accent
            selectedTextColor: ImageTokens.text
            font.family: ImageTokens.font.textFamily
            font.pixelSize: ImageTokens.font.field
            leftPadding: 22
            rightPadding: layoutButton.visible ? 50 + layoutButton.width + 4 : 50
            focus: !prompt.passwordless
            background: Rectangle {
                radius: height / 2
                color: ImageTokens.fill
                border.width: password.activeFocus ? 2 : 1
                border.color: password.activeFocus ? prompt.accent : ImageTokens.stroke
            }
            Accessible.name: prompt.fieldName
            onTextEdited: prompt.message = ""
            onAccepted: if (text.length > 0 && !prompt.busy) prompt.submitted(text)
        }
        Button {
            id: layoutButton
            anchors.right: eye.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            height: 28
            width: Math.max(40, layoutLabel.implicitWidth + 18)
            visible: !prompt.passwordless && prompt.layoutCode.length > 0
            // Several layouts: a click lists them; one: only its name.
            enabled: prompt.layouts.length > 1
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            text: prompt.layoutText.length > 0 ? prompt.layoutText + ": " + prompt.layoutName : prompt.layoutName
            Accessible.name: text
            contentItem: Text {
                id: layoutLabel
                text: prompt.layoutCode
                color: ImageTokens.textSecondary
                font.family: ImageTokens.font.family
                font.pixelSize: ImageTokens.font.caption
                font.weight: ImageTokens.font.semibold
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: height / 2
                color: layoutButton.down ? ImageTokens.fillPressed : layoutButton.hovered ? ImageTokens.fillHover : "transparent"
                border.width: layoutButton.visualFocus ? 2 : 1
                border.color: layoutButton.visualFocus ? ImageTokens.strokeStrong : ImageTokens.stroke
            }
            GreeterToolTip {
                visible: layoutButton.hovered && !layoutMenu.visible && layoutButton.text.length > 0
                text: layoutButton.text
            }
            onClicked: layoutMenu.open()
            GreeterMenu {
                id: layoutMenu
                y: layoutButton.height + 8
                onClosed: prompt.focusField()
                Repeater {
                    model: prompt.layouts
                    delegate: GreeterMenuItem {
                        required property var modelData
                        required property int index
                        text: modelData.longName || modelData.shortName
                        checkable: true
                        checked: index === prompt.currentLayout
                        onTriggered: {
                            // The last failure named the old layout; a
                            // wait for too many failures stays.
                            if (!prompt.busy)
                                prompt.message = "";
                            prompt.layoutChosen(index);
                        }
                    }
                }
            }
        }
        Button {
            id: eye
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            height: 36
            visible: !prompt.passwordless
            checkable: true
            flat: true
            focusPolicy: Qt.TabFocus
            contentItem: Item {
                Image {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    sourceSize: Qt.size(40, 40)
                    source: Qt.resolvedUrl(eye.checked ? "icons/eye-off.svg" : "icons/eye.svg")
                }
            }
            background: null
            text: checked ? prompt.hidePasswordText : prompt.showPasswordText
            Accessible.name: text
        }
        Button {
            id: unlock
            anchors.fill: parent
            visible: prompt.passwordless
            text: prompt.unlockText
            font.family: ImageTokens.font.family
            font.pixelSize: ImageTokens.font.field
            font.weight: ImageTokens.font.medium
            contentItem: Text {
                text: unlock.text
                font: unlock.font
                color: prompt.textColor
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: height / 2
                color: unlock.down ? ImageTokens.fillPressed : unlock.hovered ? ImageTokens.fillHover : ImageTokens.fill
                border.width: unlock.activeFocus ? 2 : 1
                border.color: unlock.activeFocus ? prompt.accent : ImageTokens.stroke
            }
            onClicked: prompt.submitted("")
            Keys.onReturnPressed: clicked()
            Keys.onEnterPressed: clicked()
        }
        SequentialAnimation {
            id: shake
            // Wide first, then smaller until it rests, as a head says no.
            NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: -12; duration: 60; easing.type: Easing.OutQuad }
            NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 10; duration: 85; easing.type: Easing.InOutQuad }
            NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: -6; duration: 80; easing.type: Easing.InOutQuad }
            NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 3; duration: 75; easing.type: Easing.InOutQuad }
            NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 0; duration: 90; easing.type: Easing.OutQuad }
        }
    }
    Item {
        id: capsLockIndicator
        width: field.width
        height: prompt.capsLockOn || opacity > 0.001 ? label.implicitHeight + 10 : 0
        visible: prompt.capsLockOn || opacity > 0.001
        opacity: prompt.capsLockOn ? 1 : 0
        Accessible.role: Accessible.StaticText
        Accessible.name: prompt.capsLockText
        Behavior on opacity {
            enabled: Tokens.motion.enabled
            NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
        }
        Behavior on height {
            enabled: Tokens.motion.enabled
            NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
        }
        Rectangle {
            width: label.implicitWidth + 20
            height: parent.height
            anchors.horizontalCenter: parent.horizontalCenter
            radius: height / 2
            color: ImageTokens.menu
            border.width: 1
            border.color: ImageTokens.stroke
        }
        Text {
            id: label
            anchors.centerIn: parent
            text: prompt.capsLockText
            color: prompt.textColor
            font.family: ImageTokens.font.textFamily
            font.pixelSize: ImageTokens.font.caption
            font.weight: ImageTokens.font.medium
        }
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 360
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: prompt.message
        opacity: prompt.message.length > 0 ? 1 : 0
        Behavior on opacity {
            enabled: Tokens.motion.enabled
            NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
        }
        color: ImageTokens.warning
        font.family: ImageTokens.font.textFamily
        font.pixelSize: ImageTokens.font.caption
        Accessible.role: Accessible.AlertMessage
        Accessible.name: text
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 360
        visible: prompt.hint.length > 0
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: prompt.hint
        color: ImageTokens.textSecondary
        font.family: ImageTokens.font.textFamily
        font.pixelSize: ImageTokens.font.caption
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }
}
