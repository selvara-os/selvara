// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Every installer page: a large title, an optional one-line explanation
// and the page's content, with the same margins everywhere.
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: page
    property string title
    property string subtitle
    default property alias content: body.data

    color: Style.window

    // Each page arrives with a short fade and rise (ADR-0257); Calamares
    // itself switches pages without a transition.
    onVisibleChanged: if (visible) entrance.restart()
    Component.onCompleted: entrance.restart()
    ParallelAnimation {
        id: entrance
        NumberAnimation { target: column; property: "opacity"; from: 0; to: 1; duration: Style.normal; easing.type: Style.easing }
        NumberAnimation { target: column; property: "anchors.topMargin"; from: Style.spacingXXL + 18; to: Style.spacingXXL; duration: Style.normal + 80; easing.type: Style.easing }
    }

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: Style.spacingXXL
        spacing: Style.spacingL

        Text {
            Layout.fillWidth: true
            text: page.title
            color: Style.text
            font.family: Style.font
            font.pixelSize: Style.title
            font.weight: Font.DemiBold
            wrapMode: Text.WordWrap
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }
        Text {
            Layout.fillWidth: true
            visible: page.subtitle.length > 0
            text: page.subtitle
            color: Style.textSecondary
            font.family: Style.font
            font.pixelSize: Style.body
            wrapMode: Text.WordWrap
            lineHeight: 1.2
        }
        Item {
            id: body
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: Style.spacingS
        }
    }
}
