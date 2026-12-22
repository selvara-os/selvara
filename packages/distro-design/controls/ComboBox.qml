/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A choice among a few values: a pill with the value and a small double
// arrow; the values open in a rounded menu born at the pill.
T.ComboBox {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, implicitContentHeight + topPadding + bottomPadding, implicitIndicatorHeight + topPadding + bottomPadding)
    leftPadding: Tokens.spacing.m
    rightPadding: Tokens.spacing.s + Tokens.size.iconSmall + Tokens.spacing.xs
    topPadding: Tokens.spacing.xs
    bottomPadding: Tokens.spacing.xs
    hoverEnabled: true
    // Wide enough for its longest value, measured in the font it is
    // drawn in, so a value is never cut (the policy of the templates only
    // measures a TextInput, not the Text drawn here).
    readonly property real widestText: {
        let widest = measure.advanceWidth(displayText);
        for (let i = 0; i < count; ++i)
            widest = Math.max(widest, measure.advanceWidth(textAt(i)));
        return Math.ceil(widest);
    }
    FontMetrics {
        id: measure
        font: control.font
    }
    font.family: Tokens.font.family
    font.pixelSize: Tokens.font.label
    font.weight: Tokens.font.medium

    delegate: T.ItemDelegate {
        id: option
        required property var model
        required property int index
        width: ListView.view.width
        implicitHeight: 30
        leftPadding: Tokens.spacing.m
        rightPadding: Tokens.spacing.m
        hoverEnabled: true
        highlighted: control.highlightedIndex === index
        text: model[control.textRole] ?? (control.model[index]?.[control.textRole] ?? control.model[index] ?? "")
        contentItem: Row {
            spacing: Tokens.spacing.xs
            Kirigami.Icon {
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.size.iconSmall
                height: width
                source: "checkmark-symbolic"
                isMask: true
                color: Tokens.color.text
                opacity: control.currentIndex === option.index ? 1 : 0
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: option.text
                textFormat: Text.PlainText
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
        }
        background: Rectangle {
            radius: Tokens.radius.row
            color: option.highlighted || option.hovered ? Tokens.color.selectionTint : "transparent"
        }
    }

    indicator: Kirigami.Icon {
        x: control.mirrored ? control.padding : control.width - width - Tokens.spacing.s
        y: control.topPadding + (control.availableHeight - height) / 2
        width: Tokens.size.iconSmall
        height: width
        source: "pan-down-symbolic"
        fallback: "go-down-symbolic"
        isMask: true
        color: Tokens.color.textSecondary
    }

    contentItem: Item {
        implicitWidth: control.widestText
        implicitHeight: value.implicitHeight
        Text {
            id: value
            anchors.fill: parent
            text: control.displayText
            textFormat: Text.PlainText
            color: Tokens.color.text
            opacity: control.enabled ? 1 : 0.4
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            font: control.font
        }
    }

    background: Rectangle {
        // Also here: a page that sets implicitContentWidthPolicy makes the
        // templates measure the content themselves, and they only measure a
        // TextInput.
        implicitWidth: Math.max(96, control.widestText + control.leftPadding + control.rightPadding)
        implicitHeight: 30
        radius: height / 2
        opacity: control.enabled ? 1 : 0.4
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation { duration: Tokens.motion.fast }
        }
        color: control.down ? Tokens.color.controlPressed : control.hovered ? Tokens.color.controlHover : Tokens.color.control
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: height / 2
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: control.visualFocus
        }
    }

    popup: T.Popup {
        id: menu
        y: control.height + Tokens.spacing.xs
        width: Math.max(control.width, list.contentWidthHint + Tokens.spacing.xs * 2)
        implicitHeight: Math.min(contentItem.implicitHeight + topPadding + bottomPadding, control.Window.height - topMargin - bottomMargin)
        topMargin: Tokens.spacing.s
        bottomMargin: Tokens.spacing.s
        padding: Tokens.spacing.xs

        // Born at the pill: from small and clear to its size.
        property real progress: visible ? 1 : 0
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tokens.motion.fast }
                NumberAnimation { property: "scale"; from: 0.9; to: 1; duration: Tokens.motion.normal; easing.type: Easing.OutBack; easing.overshoot: 0.8 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; to: 0; duration: Tokens.motion.fast }
                NumberAnimation { property: "scale"; to: 0.94; duration: Tokens.motion.fast }
            }
        }
        transformOrigin: T.Popup.Top

        contentItem: ListView {
            id: list
            // Wide enough for the longest value.
            readonly property real contentWidthHint: {
                let widest = 0;
                for (let i = 0; i < count; ++i) {
                    const item = itemAtIndex(i);
                    if (item)
                        widest = Math.max(widest, item.implicitContentWidth + item.leftPadding + item.rightPadding);
                }
                return widest;
            }
            clip: true
            implicitHeight: contentHeight
            model: control.delegateModel
            currentIndex: control.highlightedIndex
            highlightMoveDuration: 0
            T.ScrollIndicator.vertical: T.ScrollIndicator {}
        }

        background: Item {
            Shadow {
                radius: Tokens.radius.menu
            }
            Rectangle {
                anchors.fill: parent
                radius: Tokens.radius.menu
                color: Tokens.color.surface2
                border.width: 1
                border.color: Tokens.color.border
            }
        }
    }
}
