// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2

import org.@DISTRO_ID@.design

// The pages of a section, as words beside each other under its title
// (ADR-0982): the one on show in the full text colour with a line in the
// accent under it, the way SegmentedControl draws a choice. More words than
// the window is wide go on a second line. Left and Right change the page.
Flow {
    id: tabs

    // [{ id, tab, name }]
    property var pages: []
    property string currentId: ""
    signal chosen(string id)

    spacing: Tokens.spacing.l
    Accessible.role: Accessible.PageTabList

    function step(by) {
        const at = pages.findIndex(page => page.id === currentId);
        const next = pages[at + by];
        if (at >= 0 && next) {
            chosen(next.id);
            buttons.itemAt(at + by).forceActiveFocus(Qt.TabFocusReason);
        }
    }

    Repeater {
        id: buttons
        model: tabs.pages
        delegate: QQC2.AbstractButton {
            id: tab
            required property var modelData
            readonly property bool current: modelData.id === tabs.currentId

            text: modelData.tab
            // Room for the heavier word, so that nothing moves on a choice.
            width: Math.ceil(heavy.advanceWidth)
            height: 32
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.role: Accessible.PageTab
            Accessible.name: modelData.name
            Accessible.selected: current
            onClicked: tabs.chosen(modelData.id)
            Keys.onLeftPressed: tabs.step(-1)
            Keys.onRightPressed: tabs.step(1)

            TextMetrics {
                id: heavy
                text: tab.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
                font.weight: Tokens.font.semibold
            }
            background: Item {
                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -Tokens.spacing.xs
                    anchors.rightMargin: -Tokens.spacing.xs
                    radius: Tokens.radius.row
                    color: "transparent"
                    border.width: tab.visualFocus ? 2 : 0
                    border.color: Tokens.color.focusRing
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    width: tab.current ? parent.width : 0
                    height: 2
                    radius: 1
                    color: Tokens.color.accent
                    Behavior on width {
                        enabled: Tokens.motion.enabled
                        NumberAnimation {
                            duration: Tokens.motion.fast
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }
            contentItem: Text {
                text: tab.text
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                color: tab.current || tab.hovered ? Tokens.color.text : Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
                font.weight: tab.current ? Tokens.font.semibold : Tokens.font.regular
                Behavior on color {
                    ColorAnimation { duration: Tokens.motion.fast }
                }
            }
        }
    }
}
