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

// The sound menu under its icon in the top bar (ADR-0214): the volume and
// the output device, through PulseAudioQt as in the control center.
StatusMenu {
    id: menu

    title: i18nc("@title:window", "Sound")
    settingsText: i18nc("@action:inmenu", "Sound Settings…")
    onSettingsRequested: SessionControl.openSettings("kcm_pulseaudio")

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.s
        Layout.rightMargin: Tokens.spacing.s
        Layout.bottomMargin: Tokens.spacing.s
        spacing: Tokens.spacing.s

        PanelSlider {
            Layout.fillWidth: true
            iconName: AudioControl.muted || AudioControl.volume === 0 ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
            from: 0
            to: 100
            stepSize: 1
            value: AudioControl.volume
            enabled: AudioControl.available
            dimmed: AudioControl.muted
            iconClickable: true
            onIconClicked: AudioControl.muted = !AudioControl.muted
            Accessible.name: i18nc("@label:slider", "Volume")
            onMoved: AudioControl.volume = value
        }
    }

    MenuSectionLabel {
        visible: AudioControl.outputs.length > 0
        text: i18nc("@title:group sound devices", "Output")
    }
    // The same list as the Control Center's Sound page (ADR-0946).
    AudioDeviceList {
        Layout.fillWidth: true
        visible: AudioControl.outputs.length > 0
        devices: AudioControl.outputs
        accessibleName: i18nc("@info:whatsthis accessible name of the list of sound outputs", "Sound output")
        onChosen: id => AudioControl.setOutput(id)
    }
    QQC2.Label {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        Layout.rightMargin: Tokens.spacing.m
        visible: !AudioControl.available
        text: i18nc("@info:status", "No sound output was found.")
        wrapMode: Text.Wrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.footnote
    }
}
