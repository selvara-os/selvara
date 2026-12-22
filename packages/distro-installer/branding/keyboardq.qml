// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Keyboard (ADR-0257): layout and variant side by side and a field to
// try them; the keyboard model stays Calamares' detected default.
import QtQuick
import QtQuick.Layouts
import "ui"

PageLayout {
    id: page
    title: Style.tr("keyboard") + qsTr("")
    subtitle: Style.tr("keyboardHint") + qsTr("")

    ColumnLayout {
        anchors.fill: parent
        spacing: Style.spacingL

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Style.spacingL

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 3
                spacing: 6
                Text { text: Style.tr("layout") + qsTr(""); color: Style.textSecondary; font.family: Style.font; font.pixelSize: Style.body - 1; font.weight: Font.Medium }
                ChoiceList {
                    id: layouts
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: config.keyboardLayoutsModel
                    currentIndex: config.keyboardLayoutsModel.currentIndex
                    accessibleName: Style.tr("layout") + qsTr("")
                    onActivated: function(index) { config.keyboardLayoutsModel.currentIndex = index; }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 2
                spacing: 6
                Text { text: Style.tr("variant") + qsTr(""); color: Style.textSecondary; font.family: Style.font; font.pixelSize: Style.body - 1; font.weight: Font.Medium }
                ChoiceList {
                    id: variants
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: config.keyboardVariantsModel
                    currentIndex: config.keyboardVariantsModel.currentIndex
                    accessibleName: Style.tr("variant") + qsTr("")
                    onActivated: function(index) { config.keyboardVariantsModel.currentIndex = index; }
                }
            }
        }
        Field {
            Layout.fillWidth: true
            label: Style.tr("tryKeyboard") + qsTr("")
        }
    }
}
