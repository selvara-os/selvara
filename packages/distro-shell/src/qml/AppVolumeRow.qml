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

// The volume of one application in the app volume page of the Control Center
// (ADR-0935): its symbol and name, a slider from 0 to 200 percent, a button
// that mutes it and, when the computer has more than one place for sound,
// a button that lists them. Writes go through AppAudio.setVolumePaced.
Item {
    id: row

    required property string appId
    required property string name
    required property string icon
    // False while the row stays for a moment after its sound has ended.
    required property bool available

    readonly property int maxPercent: 200
    // Whether a place for sound can be chosen for this application.
    readonly property var devices: row.available && AppAudio.revision >= 0 ? AppAudio.outputs(row.appId) : []
    readonly property bool choosable: devices.length > 1
    property bool choosing: false
    // The level, kept when the sound has gone so that the slider does not
    // fall to zero while the row leaves.
    property int kept: 100
    property bool keptMuted: false
    readonly property int level: row.available && AppAudio.levelRevision >= 0 ? AppAudio.volume(row.appId) : row.kept
    readonly property bool muted: row.available && AppAudio.levelRevision >= 0 ? AppAudio.muted(row.appId) : row.keptMuted
    onLevelChanged: if (row.available) row.kept = row.level
    onMutedChanged: if (row.available) row.keptMuted = row.muted
    Component.onCompleted: {
        kept = level;
        keptMuted = muted;
    }

    width: ListView.view ? ListView.view.width : 300
    height: column.implicitHeight
    opacity: row.available ? 1 : 0.5
    Behavior on opacity {
        enabled: Tokens.motion.enabled
        NumberAnimation { duration: Tokens.motion.normal }
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: row.name

    function setLevel(percent) {
        if (!row.available)
            return;
        // A drag lifts a mute, as the main volume does.
        if (row.muted && percent > 0)
            AppAudio.toggleMute(row.appId);
        AppAudio.setVolumePaced(row.appId, percent);
    }

    ColumnLayout {
        id: column
        width: parent.width
        spacing: Tokens.spacing.xs

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.xs
            Layout.rightMargin: Tokens.spacing.xs
            spacing: Tokens.spacing.s

            Kirigami.Icon {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Tokens.size.iconMedium
                implicitHeight: Tokens.size.iconMedium
                source: row.icon
                fallback: "applications-multimedia"
                Accessible.ignored: true
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.xxs

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: row.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                        Accessible.ignored: true
                    }
                    Text {
                        text: row.muted ? i18nc("@info:status", "Muted") : i18nc("@info:status a level in percent", "%1%", Math.round(slider.value))
                        textFormat: Text.PlainText
                        color: !row.muted && slider.above ? Tokens.color.warning : Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.caption
                        font.features: Tokens.font.tabular
                        Accessible.ignored: true
                    }
                }
                MixerSlider {
                    id: slider
                    objectName: "appVolumeSlider"
                    Layout.fillWidth: true
                    enabled: row.available
                    value: row.level
                    dimmed: row.muted
                    Accessible.name: i18nc("@info:whatsthis accessible name of the volume of one application", "Volume of %1", row.name)
                    Accessible.description: row.muted ? i18nc("@info:status", "Muted") : i18nc("@info:whatsthis percent of the volume", "%1 percent", Math.round(value))
                    onMoved: row.setLevel(Math.round(value))
                    // Back to the real level after a drag (the sound may
                    // take another, or refuse it).
                    onPressedChanged: if (!pressed) value = Qt.binding(() => row.level)
                }
            }
            QQC2.ToolButton {
                objectName: "appMuteButton"
                Layout.alignment: Qt.AlignVCenter
                enabled: row.available
                icon.name: row.muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                display: QQC2.AbstractButton.IconOnly
                Accessible.name: row.muted ? i18nc("@action:button turn the sound of one application back on", "Unmute %1", row.name)
                    : i18nc("@action:button silence one application", "Mute %1", row.name)
                onClicked: AppAudio.toggleMute(row.appId)
            }
            QQC2.ToolButton {
                objectName: "appOutputButton"
                Layout.alignment: Qt.AlignVCenter
                visible: row.choosable
                enabled: row.available
                checkable: true
                checked: row.choosing
                icon.name: "audio-card-symbolic"
                display: QQC2.AbstractButton.IconOnly
                Accessible.name: i18nc("@action:button choose where one application plays its sound", "Where %1 plays sound", row.name)
                onClicked: row.choosing = !row.choosing
            }
        }

        // Above the normal volume the sound can distort.
        Text {
            id: hint
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.xs + Tokens.size.iconMedium + Tokens.spacing.s
            Layout.rightMargin: Tokens.spacing.xs
            readonly property bool wanted: slider.above && !row.muted
            property real room: wanted ? implicitHeight : 0
            visible: room > 0
            Layout.preferredHeight: room
            Behavior on room {
                enabled: Tokens.motion.enabled
                NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
            }
            opacity: wanted ? 1 : 0
            Behavior on opacity {
                enabled: Tokens.motion.enabled
                NumberAnimation { duration: Tokens.motion.normal }
            }
            text: i18nc("@info plain hint under a volume above the normal level", "Above 100 the sound can distort")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.warning
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
            clip: true
        }

        // Where this application's sound goes.
        Column {
            id: outputs
            Layout.fillWidth: true
            property real room: row.choosing && row.choosable ? implicitHeight : 0
            Layout.preferredHeight: room
            Behavior on room {
                enabled: Tokens.motion.enabled
                NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
            }
            // Shown from the start of the opening: a hidden item is not laid
            // out, and its height would never be known.
            visible: row.choosing || room > 0
            clip: true

            MenuRow {
                width: parent.width
                text: i18nc("@item:inmenu the application's sound follows the main output", "Automatic")
                checkable: true
                checked: row.available && AppAudio.revision >= 0 && AppAudio.automaticOutput(row.appId)
                onClicked: {
                    AppAudio.useAutomaticOutput(row.appId);
                    row.choosing = false;
                }
            }
            Repeater {
                model: row.choosing ? row.devices : []
                delegate: MenuRow {
                    required property var modelData
                    width: outputs.width
                    text: modelData.name
                    checkable: true
                    checked: modelData.current
                    onClicked: {
                        AppAudio.setOutput(row.appId, modelData.id);
                        row.choosing = false;
                    }
                }
            }
        }
    }
}
