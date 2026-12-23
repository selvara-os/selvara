// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Back, Continue (Install on the summary) and Quit (ADR-0257), hidden
// while the system is being installed.
import QtQuick
import QtQuick.Layouts
import io.calamares.ui 1.0
import "ui"

Rectangle {
    id: navigation
    color: Style.window
    implicitHeight: 72

    // The summary is the ninth step in settings.conf' sequence.
    readonly property int summaryIndex: 8

    // The line above the buttons is there only when they are.
    Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: 1
        color: Style.border
        visible: buttons.visible
    }

    RowLayout {
        id: buttons
        anchors.fill: parent
        // In line with the pages: their own margin and the 12 Calamares
        // puts around a QML page.
        anchors.leftMargin: Style.spacingXXL + 12
        anchors.rightMargin: Style.spacingXXL + 12
        spacing: Style.spacingM
        // Nothing on the last page, which has its own buttons
        // (docs/beta1-spec.md 10.3).
        visible: ViewManager.backAndNextVisible && ViewManager.currentStepIndex < ViewManager.rowCount() - 1

        ActionButton {
            text: Style.tr("quit") + qsTr("")
            visible: ViewManager.quitVisible
            enabled: ViewManager.quitEnabled
            onClicked: ViewManager.quit()
        }
        Item { Layout.fillWidth: true }
        ActionButton {
            text: Style.tr("back") + qsTr("")
            // The first page has nowhere to go back to.
            visible: ViewManager.currentStepIndex > 0
            enabled: ViewManager.backEnabled
            onClicked: ViewManager.back()
        }
        ActionButton {
            primary: true
            text: (ViewManager.currentStepIndex === navigation.summaryIndex ? Style.tr("install") : Style.tr("next")) + qsTr("")
            enabled: ViewManager.nextEnabled
            onClicked: ViewManager.next()
        }
    }
}
