/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The capture bar of Meta+Shift+S: a screenshot or a screen recording, and
// its shape. The bar closes first, then the picture is taken or the
// recording starts. Every time it opens it takes a screenshot, with the
// sound switches off: sound is recorded only when asked for each time.
ShellPopup {
    id: bar

    property bool recordMode: false
    property bool systemSound: false
    property bool microphoneSound: false
    // Looked up when the bar opens.
    property bool hasMicrophone: false

    function choose(mode) {
        close();
        if (recordMode)
            ScreenRecorder.start(mode, systemSound, microphoneSound && hasMicrophone);
        else
            Screenshot.capture(mode);
    }

    onOpenedChanged: {
        if (!opened)
            return;
        recordMode = false;
        systemSound = false;
        microphoneSound = false;
        hasMicrophone = ScreenRecorder.microphoneAvailable();
        Qt.callLater(() => areaButton.forceActiveFocus());
    }

    title: recordMode ? i18nc("@title:window", "Screen Recording") : i18nc("@title:window", "Screenshot")
    panelWidth: Math.max(row.implicitWidth, modeChoice.implicitWidth, soundRow.implicitWidth) + Tokens.spacing.l * 2
    panelHeight: column.implicitHeight + Tokens.spacing.l * 2
    // The surface keeps one size in both modes.
    reservedHeight: panelHeight + (recordMode ? 0 : soundRow.implicitHeight + microphoneNote.implicitHeight + Tokens.spacing.m * 2)
    panelX: (screenWidth - panelWidth) / 2
    panelY: screenHeight * 0.3

    component ShapeButton: QQC2.AbstractButton {
        id: shape

        required property string mode
        property string iconName

        Layout.fillWidth: true
        Layout.preferredWidth: 96
        Layout.preferredHeight: 84
        padding: Tokens.spacing.s
        activeFocusOnTab: true
        // Not while the last recording is still being saved.
        enabled: !bar.recordMode || !ScreenRecorder.busy
        opacity: enabled ? 1 : 0.4
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        KeyNavigation.up: modeChoice
        onClicked: bar.choose(mode)
        Accessible.name: bar.recordMode ? i18nc("@info:accessibility %1 what is recorded: area, window or full screen", "Record: %1", text) : text

        background: Rectangle {
            radius: Tokens.radius.tile
            color: shape.down ? Tokens.color.controlPressed : shape.hovered || shape.activeFocus ? Tokens.color.controlHover : Tokens.color.control
            border.width: shape.activeFocus ? 2 : 0
            border.color: Tokens.color.focusRing

            // The record dot.
            Rectangle {
                visible: bar.recordMode
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Tokens.spacing.s
                width: Tokens.spacing.s
                height: width
                radius: width / 2
                color: Tokens.color.destructiveText
            }
        }
        contentItem: ColumnLayout {
            spacing: Tokens.spacing.xs
            Kirigami.Icon {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: Tokens.size.icon * 1.5
                Layout.preferredHeight: Tokens.size.icon * 1.5
                source: shape.iconName
                color: Tokens.color.text
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: shape.text
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
            }
        }
    }

    ColumnLayout {
        id: column

        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        spacing: Tokens.spacing.m

        Accessible.role: Accessible.Dialog
        Accessible.name: bar.title

        SegmentedControl {
            id: modeChoice
            // Without the program that records sound there is still the
            // picture: the choice is always offered.
            Layout.alignment: Qt.AlignHCenter
            model: [i18nc("@option:radio what the capture bar does", "Screenshot"), i18nc("@option:radio what the capture bar does", "Record")]
            accessibleName: i18nc("@info:accessibility", "Screenshot or recording")
            currentIndex: bar.recordMode ? 1 : 0
            onActivated: index => bar.recordMode = index === 1
            KeyNavigation.down: areaButton
        }

        RowLayout {
            id: row
            Layout.fillWidth: true
            spacing: Tokens.spacing.s

            ShapeButton {
                id: areaButton
                mode: "area"
                text: i18nc("@action:button", "Area")
                iconName: "select-rectangular"
                KeyNavigation.right: windowButton
                KeyNavigation.down: systemSoundSwitch.visible ? systemSoundSwitch : null
            }
            ShapeButton {
                id: windowButton
                mode: "window"
                text: i18nc("@action:button", "Window")
                iconName: "window"
                KeyNavigation.left: areaButton
                KeyNavigation.right: screenButton
                KeyNavigation.down: systemSoundSwitch.visible ? systemSoundSwitch : null
            }
            ShapeButton {
                id: screenButton
                mode: "screen"
                text: i18nc("@action:button", "Full Screen")
                iconName: "view-fullscreen"
                KeyNavigation.left: windowButton
                KeyNavigation.down: microphoneSwitch.visible && microphoneSwitch.enabled ? microphoneSwitch : null
            }
        }

        RowLayout {
            id: soundRow
            visible: bar.recordMode && ScreenRecorder.soundAvailable
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.l

            QQC2.Switch {
                id: systemSoundSwitch
                text: i18nc("@option:check record what the computer plays", "System audio")
                checked: bar.systemSound
                onToggled: bar.systemSound = checked
                Keys.onReturnPressed: { toggle(); bar.systemSound = checked; }
                Keys.onEnterPressed: { toggle(); bar.systemSound = checked; }
                KeyNavigation.up: areaButton
                KeyNavigation.right: microphoneSwitch.enabled ? microphoneSwitch : null
                Accessible.name: text
            }
            QQC2.Switch {
                id: microphoneSwitch
                text: i18nc("@option:check record the microphone", "Microphone")
                enabled: bar.hasMicrophone
                checked: bar.microphoneSound
                onToggled: bar.microphoneSound = checked
                Keys.onReturnPressed: { toggle(); bar.microphoneSound = checked; }
                Keys.onEnterPressed: { toggle(); bar.microphoneSound = checked; }
                KeyNavigation.up: screenButton
                KeyNavigation.left: systemSoundSwitch
                Accessible.name: text
            }
        }

        // Why the microphone cannot be chosen, or would record silence.
        Text {
            id: microphoneNote
            visible: soundRow.visible && (!bar.hasMicrophone || (bar.microphoneSound && IslandService.microphoneMuted))
            Layout.fillWidth: true
            Layout.preferredWidth: row.implicitWidth
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: !bar.hasMicrophone ? i18nc("@info", "No microphone was found.") : i18nc("@info", "Your microphone is muted.")
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
        }
    }
}
