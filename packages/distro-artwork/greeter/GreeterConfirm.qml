/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T
import org.@DISTRO_ID@.design

// A question of the login screen before an action that cannot wait for
// the user to change their mind (ADR-0481: restarting into another
// system): a title, a line of explanation, Cancel and the action, in the
// glass of GreeterMenu. Escape cancels; the action button has the focus.
T.Popup {
    id: confirm

    property string title
    property string body
    property string cancelText
    property string actionText
    // While true the action button is disabled (the request is running).
    property bool busy: false
    // The button it opens from: the question stands centred above it,
    // inside the screen.
    property Item origin: null

    signal accepted()

    x: origin && parent ? Math.min(parent.width - width - 24, Math.max(24, origin.mapToItem(parent, 0, 0).x + origin.width / 2 - width / 2)) : 0
    y: origin && parent ? origin.mapToItem(parent, 0, 0).y - height - 16 : 0
    modal: true
    dim: false
    padding: 20
    width: 380
    implicitHeight: implicitContentHeight + topPadding + bottomPadding
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

    onOpened: actionButton.forceActiveFocus()

    contentItem: Column {
        spacing: 12

        Accessible.role: Accessible.Dialog
        Accessible.name: confirm.title
        Accessible.description: confirm.body

        Text {
            width: parent.width
            text: confirm.title
            wrapMode: Text.WordWrap
            color: ImageTokens.text
            font.family: ImageTokens.font.family
            font.pixelSize: ImageTokens.font.body
            font.weight: ImageTokens.font.semibold
        }
        Text {
            width: parent.width
            text: confirm.body
            wrapMode: Text.WordWrap
            color: ImageTokens.textSecondary
            font.family: ImageTokens.font.family
            font.pixelSize: ImageTokens.font.caption
            font.weight: ImageTokens.font.medium
        }
        Row {
            anchors.right: parent.right
            spacing: 8
            ConfirmButton {
                text: confirm.cancelText
                onClicked: confirm.close()
            }
            ConfirmButton {
                id: actionButton
                visible: confirm.actionText.length > 0
                text: confirm.actionText
                strong: true
                enabled: !confirm.busy
                onClicked: confirm.accepted()
            }
        }
    }

    background: Rectangle {
        radius: 14
        color: ImageTokens.menu
        border.width: 1
        border.color: ImageTokens.islandRim
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 180; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: 100; easing.type: Easing.InCubic }
    }

    component ConfirmButton: T.Button {
        id: button

        property bool strong: false

        implicitWidth: Math.max(88, label.implicitWidth + 32)
        implicitHeight: 34
        Accessible.name: text
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()

        contentItem: Text {
            id: label
            text: button.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: button.strong ? ImageTokens.textOnAccent : ImageTokens.text
            opacity: button.enabled ? 1 : 0.5
            font.family: ImageTokens.font.family
            font.pixelSize: ImageTokens.font.caption
            font.weight: ImageTokens.font.semibold
        }
        background: Rectangle {
            radius: height / 2
            color: button.strong ? ImageTokens.accent : button.down ? ImageTokens.fillPressed : button.hovered ? ImageTokens.fillHover : ImageTokens.fill
            border.width: button.visualFocus ? 2 : 0
            border.color: ImageTokens.strokeStrong
        }
    }
}
