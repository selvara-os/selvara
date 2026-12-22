// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The end (ADR-0257): a large "Restart now", a small "Continue trying",
// and a reminder to take out the USB stick.
import QtQuick
import QtQuick.Layouts
import io.calamares.ui 1.0
import "ui"

Rectangle {
    color: Style.window

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Style.spacingXXL, 560)
        spacing: Style.spacingL

        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            width: 72
            height: 72
            radius: 36
            color: Style.accent
            Text {
                anchors.centerIn: parent
                text: "✓"
                color: Style.textOnAccent
                font.pixelSize: Style.largeTitle + 8
                font.weight: Font.Bold
            }
            scale: 0.6
            Component.onCompleted: scale = 1
            Behavior on scale { NumberAnimation { duration: Style.slow; easing.type: Style.easingEmphasized } }
        }
        Text {
            Layout.fillWidth: true
            text: Style.tr("done") + qsTr("")
            color: Style.text
            font.family: Style.font
            font.pixelSize: Style.largeTitle
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }
        Text {
            Layout.fillWidth: true
            text: Style.tr("doneHint") + qsTr("")
            color: Style.textSecondary
            font.family: Style.font
            font.pixelSize: Style.headline
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }
        ActionButton {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Style.spacingL
            primary: true
            large: true
            text: Style.tr("restartNow") + qsTr("")
            onClicked: config.doRestart(true)
        }
        ActionButton {
            Layout.alignment: Qt.AlignHCenter
            text: Style.tr("keepTrying") + qsTr("")
            onClicked: ViewManager.quit()
        }
    }
}
