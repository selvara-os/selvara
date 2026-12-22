// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Summary (ADR-0257): every choice, one card per step, before anything is
// changed.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import "ui"

PageLayout {
    id: page
    title: Style.tr("summary") + qsTr("")
    subtitle: Style.tr("summaryHint") + qsTr("")

    ListView {
        anchors.fill: parent
        model: config.summaryModel
        spacing: Style.spacingS
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }
        delegate: Rectangle {
            required property var model
            width: ListView.view.width - 12
            implicitHeight: entry.implicitHeight + 24
            radius: Style.radiusM
            color: Style.surface
            border.color: Style.border
            ColumnLayout {
                id: entry
                anchors.fill: parent
                anchors.margins: 12
                spacing: 4
                Text {
                    Layout.fillWidth: true
                    text: model.title
                    color: Style.text
                    font.family: Style.font
                    font.pixelSize: Style.headline
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }
                Text {
                    Layout.fillWidth: true
                    text: model.message
                    textFormat: Text.StyledText
                    color: Style.textSecondary
                    font.family: Style.font
                    font.pixelSize: Style.body
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
