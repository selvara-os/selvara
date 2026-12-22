/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The Sound page of the Control Center (ADR-0946), beside the controls: where
// the sound goes (the outputs, the one in use marked), what is recorded
// (the microphones, with the level of the one in use) and the volume of each
// application (AppVolumeContent, ADR-0935). Reached from the Sound control.
ColumnLayout {
    id: content

    property bool open: false
    property real listHeight: 0

    readonly property string title: i18nc("@title:window", "Sound")
    readonly property bool switchVisible: false
    readonly property bool switchChecked: false
    readonly property bool switchEnabled: false
    readonly property string settingsText: i18nc("@action:inmenu", "Sound Settings…")
    function setSwitch(checked) {
    }
    function openSettings() {
        SessionControl.openSettings("kcm_pulseaudio");
    }

    // What is wrong with the output in use, when it cannot be heard:
    // "muted", "quiet" or nothing.
    readonly property string outputProblem: !AudioControl.available ? ""
        : AudioControl.muted ? "muted"
        : AudioControl.volume <= 15 ? "quiet"
        : ""

    spacing: Tokens.spacing.xs

    MenuSectionLabel {
        text: i18nc("@title:group where the sound goes", "Output")
    }
    AudioDeviceList {
        id: outputs
        objectName: "soundOutputs"
        Layout.fillWidth: true
        visible: AudioControl.outputs.length > 0
        devices: AudioControl.outputs
        accessibleName: i18nc("@info:whatsthis accessible name of the list of sound outputs", "Sound output")
        onChosen: id => AudioControl.setOutput(id)
    }
    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        Layout.rightMargin: Tokens.spacing.m
        visible: AudioControl.outputs.length === 0
        text: i18nc("@info:status", "No sound output was found.")
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }
    // Said once, for the output in use, with the way to mend it here (the
    // Sound slider is on the page before this one); it comes and goes
    // smoothly.
    ColumnLayout {
        id: outputNote
        objectName: "outputNote"
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        Layout.rightMargin: Tokens.spacing.m
        spacing: Tokens.spacing.xs
        readonly property bool wanted: content.outputProblem.length > 0
        // Kept while it fades out.
        property string shown: ""
        Component.onCompleted: shown = content.outputProblem
        Connections {
            target: content
            function onOutputProblemChanged() {
                if (content.outputProblem.length > 0)
                    outputNote.shown = content.outputProblem;
            }
        }
        property real room: wanted ? implicitHeight : 0
        visible: room > 0
        Layout.preferredHeight: room
        Behavior on room {
            enabled: Tokens.motion.enabled && !Motion.reduced
            NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
        }
        opacity: wanted ? 1 : 0
        Behavior on opacity {
            enabled: Tokens.motion.enabled && !Motion.reduced
            NumberAnimation { duration: Tokens.motion.normal }
        }
        clip: true

        Text {
            Layout.fillWidth: true
            text: outputNote.shown === "muted" ? i18nc("@info plain hint under the outputs: the one in use is muted", "The sound is off.")
                : outputNote.shown === "quiet" ? i18nc("@info plain hint under the outputs: the one in use is very quiet", "The sound is very quiet.")
                : ""
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.warning
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
            Accessible.role: Accessible.StaticText
            Accessible.name: text
            Accessible.ignored: !outputNote.wanted
        }
        QQC2.Button {
            objectName: "outputFix"
            Layout.alignment: Qt.AlignLeft
            // Not reachable while it is gone.
            enabled: outputNote.wanted
            text: outputNote.shown === "muted" ? i18nc("@action:button turn the sound of the output in use back on", "Turn On")
                : i18nc("@action:button raise the volume of the output in use", "Make Louder")
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
            Keys.onReturnPressed: clicked()
            // From a muted output at 6 percent, one press must be enough to
            // hear it: the level is raised too when it is very low.
            onClicked: {
                if (AudioControl.muted)
                    AudioControl.muted = false;
                if (AudioControl.volume <= 15)
                    AudioControl.volume = 50;
            }
        }
    }

    MenuSectionLabel {
        Layout.topMargin: Tokens.spacing.m
        text: i18nc("@title:group where the sound is recorded from", "Input")
    }
    AudioDeviceList {
        id: inputs
        objectName: "soundInputs"
        Layout.fillWidth: true
        visible: AudioControl.inputs.length > 0
        devices: AudioControl.inputs
        showLevel: true
        accessibleName: i18nc("@info:whatsthis accessible name of the list of microphones", "Microphone")
        onChosen: id => AudioControl.setInput(id)
    }
    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        Layout.rightMargin: Tokens.spacing.m
        visible: AudioControl.inputs.length === 0
        text: i18nc("@info:status", "No microphone was found.")
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }
    // The level of the microphone in use; its symbol mutes it.
    ControlSlider {
        objectName: "microphoneLevel"
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        Layout.rightMargin: Tokens.spacing.xs
        visible: AudioControl.inputAvailable
        title: i18nc("@label:slider the level of the microphone in use", "Microphone level")
        iconName: AudioControl.inputMuted || AudioControl.inputVolume === 0 ? "audio-input-microphone-muted-symbolic" : "audio-input-microphone-symbolic"
        value: AudioControl.inputVolume
        dimmed: AudioControl.inputMuted
        iconClickable: true
        onIconClicked: AudioControl.inputMuted = !AudioControl.inputMuted
        onMoved: value => AudioControl.inputVolume = value
    }

    MenuSectionLabel {
        Layout.topMargin: Tokens.spacing.m
        text: i18nc("@title:group the volume of each application", "Apps")
    }
    AppVolumeContent {
        Layout.fillWidth: true
        open: content.open
        listHeight: content.listHeight
    }
}
