/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// A labelled slider of the control center (0 to 100): the name above a
// thick track that carries its symbol.
ColumnLayout {
    id: control

    property string title: ""
    property string iconName: ""
    property int value: 0
    property bool dimmed: false
    property bool iconClickable: false
    // Room beside the name, for the corner of the editor.
    property int titleInset: 0

    // A page of its own beside the slider (the volume of each app): the
    // name of the way to it, empty for none.
    property string detailsLabel: ""

    signal detailsRequested()
    signal moved(int value)
    signal iconClicked()

    spacing: Tokens.spacing.xs

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs + control.titleInset
        Layout.topMargin: Tokens.spacing.xs

        Text {
            Layout.fillWidth: true
            text: control.title
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
            font.weight: Tokens.font.medium
        }
        QQC2.ToolButton {
            objectName: "sliderDetails"
            visible: control.detailsLabel.length > 0
            Layout.topMargin: -Tokens.spacing.xxs
            Layout.bottomMargin: -Tokens.spacing.xxs
            text: control.detailsLabel
            leftPadding: Tokens.spacing.xs
            rightPadding: Tokens.spacing.xxs
            implicitWidth: detailsRow.implicitWidth + leftPadding + rightPadding
            background: Rectangle {
                radius: Tokens.radius.row
                color: parent.down ? Tokens.color.controlPressed : parent.hovered ? Tokens.color.controlHover : "transparent"
                border.width: parent.visualFocus ? 2 : 0
                border.color: Tokens.color.focusRing
            }
            // The arrow after the name.
            contentItem: RowLayout {
                id: detailsRow
                spacing: Tokens.spacing.xxs
                Text {
                    text: control.detailsLabel
                    textFormat: Text.PlainText
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    font.weight: Tokens.font.medium
                }
                Kirigami.Icon {
                    Layout.preferredWidth: Tokens.size.iconSmall - Tokens.spacing.xs
                    Layout.preferredHeight: Tokens.size.iconSmall - Tokens.spacing.xs
                    source: "go-next-symbolic"
                    isMask: true
                    color: Tokens.color.textSecondary
                }
            }
            Accessible.name: control.detailsLabel
            onClicked: control.detailsRequested()
        }
        Text {
            text: i18nc("@info:status a level in percent", "%1%", Math.round(slider.value))
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
            font.features: Tokens.font.tabular
            Accessible.ignored: true
        }
    }

    PanelSlider {
        id: slider

        Layout.fillWidth: true
        from: 0
        to: 100
        stepSize: 1
        value: control.value
        iconName: control.iconName
        dimmed: control.dimmed
        iconClickable: control.iconClickable
        onIconClicked: control.iconClicked()
        Accessible.name: control.title
        onMoved: control.moved(Math.round(value))
        // Back to the real value after a drag (the system may clamp
        // or refuse it).
        onPressedChanged: {
            if (!pressed) {
                value = Qt.binding(() => control.value);
            }
        }
    }
}
