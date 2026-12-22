// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import org.@DISTRO_ID@.design
import org.@DISTRO_ID@.controls as Controls

// A question over the window. Cancel has the keyboard unless a field asks
// for it, so Enter alone never confirms something that cannot be undone.
T.Popup {
    id: sheet

    property string title: ""
    property string body: ""
    property string acceptText: ""
    property bool destructive: false
    property bool hasField: false
    property alias fieldText: field.text
    property string problem: ""
    // Returns true when the sheet may close.
    property var onAccept: () => true

    function accept() {
        if (onAccept()) {
            close();
        }
    }

    parent: T.Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)
    width: Math.min(440, parent.width - 2 * Tokens.spacing.xl)
    implicitHeight: contentItem.implicitHeight + 2 * Tokens.spacing.xl
    padding: Tokens.spacing.xl
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape
    onOpened: (hasField ? field : cancel).forceActiveFocus(Qt.TabFocusReason)

    T.Overlay.modal: Rectangle { color: Tokens.color.scrim }
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tokens.motion.fast }
        NumberAnimation { property: "scale"; from: Motion.reduced ? 1 : Motion.windowOpenScale; to: 1; duration: Tokens.motion.fast; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: Tokens.motion.fast }
    }
    background: Rectangle {
        color: Tokens.color.surface1
        radius: Tokens.radius.panel
        border.width: 1
        border.color: Tokens.color.border
    }
    contentItem: ColumnLayout {
        spacing: Tokens.spacing.m
        Accessible.role: Accessible.Dialog
        Accessible.name: sheet.title
        Text {
            Layout.fillWidth: true
            text: sheet.title
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
        }
        Text {
            Layout.fillWidth: true
            text: sheet.body
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.body
        }
        Controls.TextField {
            id: field
            Layout.fillWidth: true
            visible: sheet.hasField
            Accessible.name: sheet.title
            onAccepted: sheet.accept()
            onTextEdited: sheet.problem = ""
        }
        Text {
            Layout.fillWidth: true
            visible: sheet.problem !== ""
            text: sheet.problem
            wrapMode: Text.Wrap
            color: Tokens.color.destructiveText
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.s
            Controls.Button {
                id: cancel
                text: sheet.acceptText ? i18nc("@action:button", "Cancel") : i18nc("@action:button", "Close")
                onClicked: sheet.close()
                Keys.onReturnPressed: sheet.close()
            }
            Controls.Button {
                id: confirm
                visible: sheet.acceptText !== ""
                text: sheet.acceptText
                highlighted: true
                onClicked: sheet.accept()
                Keys.onReturnPressed: sheet.accept()
            }
        }
    }
}
