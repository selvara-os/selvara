/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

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
        Layout.rightMargin: Tokens.spacing.xs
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
            icon.name: "go-next-symbolic"
            // The arrow after the name.
            LayoutMirroring.enabled: true
            LayoutMirroring.childrenInherit: true
            display: QQC2.AbstractButton.TextBesideIcon
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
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
