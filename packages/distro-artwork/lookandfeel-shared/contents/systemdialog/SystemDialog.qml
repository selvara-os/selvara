/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The dialogs Plasma's workspace shows in a window of their own (the
// password prompt of the authentication agent, and others built on
// org.kde.plasma.workspace.dialogs), in the @DISTRO_NAME@ look (ADR-0350):
// the icon, the title and the explanation, the content, then the buttons.
// The properties are the ones the workspace sets.
ColumnLayout {
    id: root

    property alias mainItem: contents.contentItem
    property alias mainText: title.text
    property alias subtitle: explanation.text
    property alias iconName: icon.source
    property list<T.Action> actions
    readonly property alias dialogButtonBox: buttons

    property Window window
    readonly property int flags: Qt.Dialog | Qt.WindowCloseButtonHint | Qt.WindowTitleHint | Qt.WindowSystemMenuHint
    property alias standardButtons: buttons.standardButtons

    readonly property real minimumHeight: implicitHeight
    readonly property real minimumWidth: Math.min(Math.round(Screen.width / 3), implicitWidth)

    function present() {
        window.show();
    }

    spacing: Tokens.spacing.m

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.spacing.l
        Layout.leftMargin: Tokens.spacing.l
        Layout.rightMargin: Tokens.spacing.l
        spacing: Tokens.spacing.m

        Kirigami.Icon {
            id: icon
            visible: source !== ""
            Layout.alignment: Qt.AlignTop
            implicitWidth: 48
            implicitHeight: 48
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs

            Text {
                id: title
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                visible: text.length > 0
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.headline
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Text {
                id: explanation
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                visible: text.length > 0
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
        }
    }

    QQC2.Control {
        id: contents
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.leftMargin: Tokens.spacing.l
        Layout.rightMargin: Tokens.spacing.l
        leftPadding: icon.visible ? icon.width + Tokens.spacing.m : 0
        visible: contentItem !== null
    }

    QQC2.DialogButtonBox {
        id: buttons
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.l
        Layout.rightMargin: Tokens.spacing.l
        Layout.bottomMargin: Tokens.spacing.l
        leftPadding: 0
        rightPadding: 0
        background: null

        // Dialogs without a visible button (the screen sharing picker accepts on
        // a click on a card) accept and reject through the box's signals: the
        // window must follow them, as in Breeze's version of this file.
        onAccepted: root.window.accept()
        onRejected: root.window.reject()

        Repeater {
            model: root.actions
            delegate: QQC2.Button {
                required property T.Action modelData
                action: modelData
            }
        }
    }

    // The window's ground follows the theme.
    Binding {
        target: root.window
        property: "color"
        value: Tokens.color.background
        when: root.window !== null
    }
}
