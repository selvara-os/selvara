/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A clickable item of the taskbar: an icon, a text, or both.
Item {
    id: button

    property string iconName: ""
    // A name, a file or an image URL; the name by default.
    property var iconSource: iconName
    // Drawn in the bar's colour (symbols); off for an application's own
    // coloured icon.
    property bool iconMask: true
    // An item drawn before the icon and the text, in place of the icon
    // (the battery draws its own); it gets the bar's colour as `color`.
    property Component leading: null
    property string text: ""
    // The widest text a changing figure shows ("CPU 100%"): its room is
    // kept, so nothing beside the item moves when the figure changes.
    property string widestText: ""
    property string accessibleName: text
    property string accessibleDescription: ""
    // Shown as held down, for a title whose menu is open.
    property bool checked: false
    property color contentColor: Tokens.color.text
    // The metrics of the taskbar's status items by default
    // (docs/design/taskbar-layout).
    property int itemPadding: Tokens.size.taskbarStatusPadding
    property int iconSize: Tokens.size.taskbarStatusIcon
    property int textSize: Tokens.font.label
    property int backgroundRadius: Tokens.radius.s
    property int backgroundInset: Tokens.spacing.xs
    property real hoverAlpha: 0.14
    // The fill the item has at rest (a capsule), under hover and press.
    property real restAlpha: 0
    property int minimumWidth: 0
    // What the icon and text take, for an item that is as tall as they are
    // (the upright taskbar's).
    readonly property real contentHeight: content.implicitHeight
    signal activated()
    // A right click, and a middle click.
    signal contextRequested()
    signal middleClicked()

    implicitWidth: Math.max(minimumWidth, content.implicitWidth + itemPadding * 2)
    implicitHeight: parent ? parent.height : Tokens.size.taskbarStatusHeight

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.description: accessibleDescription
    Accessible.onPressAction: activated()
    Keys.onReturnPressed: activated()
    Keys.onEnterPressed: activated()
    Keys.onSpacePressed: activated()

    HoverHandler {
        id: hoverHandler
    }

    // The picture gives way under a press and the symbol lifts under the
    // pointer; the item and its hit area stay.
    Give {
        id: give
        pressed: tapHandler.pressed
    }
    Give {
        id: lift
        hovered: hoverHandler.hovered
        lift: Motion.iconLift
    }

    TapHandler {
        id: tapHandler
        onTapped: button.activated()
    }
    TapHandler {
        acceptedButtons: Qt.RightButton | Qt.MiddleButton
        onTapped: (eventPoint, pressedButton) => pressedButton === Qt.RightButton ? button.contextRequested() : button.middleClicked()
    }

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: button.backgroundInset
        anchors.bottomMargin: button.backgroundInset
        radius: button.backgroundRadius
        color: tapHandler.pressed || button.checked ? Qt.alpha(button.contentColor, 0.22)
               : hoverHandler.hovered ? Qt.alpha(button.contentColor, Math.max(button.hoverAlpha, button.restAlpha + 0.06))
               : button.restAlpha > 0 ? Qt.alpha(button.contentColor, button.restAlpha) : "transparent"
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation { duration: Tokens.motion.fast }
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: Math.max(0, button.backgroundInset - Tokens.spacing.xxs)
        anchors.bottomMargin: Math.max(0, button.backgroundInset - Tokens.spacing.xxs)
        radius: button.backgroundRadius
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: button.activeFocus
    }

    Row {
        id: content
        anchors.centerIn: parent
        spacing: Tokens.size.taskbarSpaceXs
        scale: give.value

        Loader {
            anchors.verticalCenter: parent.verticalCenter
            active: button.leading !== null
            visible: active
            sourceComponent: button.leading
        }

        Kirigami.Icon {
            anchors.verticalCenter: parent.verticalCenter
            width: button.iconSize
            height: width
            visible: !!button.iconSource && String(button.iconSource).length > 0
            source: button.iconSource
            isMask: button.iconMask
            color: button.contentColor
            scale: lift.value
        }

        Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            visible: button.text.length > 0
            width: Math.max(implicitWidth, widest.implicitWidth)
            horizontalAlignment: Text.AlignHCenter
            text: button.text
            textFormat: Text.PlainText
            color: button.contentColor
            // The interface's face, 500 (8.1). Monospace is for code and the
            // terminal
            // only (Nightly 4, item 29).
            font.family: Tokens.font.family
            font.pixelSize: button.textSize
            font.weight: Tokens.font.medium
            // Figures of the same width.
            font.features: Tokens.font.tabular

            Text {
                id: widest
                visible: false
                text: button.widestText
                textFormat: Text.PlainText
                font: label.font
            }
        }
    }
}
