/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The app volume page of the Control Center (ADR-0935): every application
// that has sound now, each with its own volume. The list is read from the
// sound server only while this page shows (AppMixer.active); an application
// whose sound stops stays a few seconds, and a short notification sound
// never makes a row.
ColumnLayout {
    id: content

    property bool open: false
    property real listHeight: 0

    readonly property string title: i18nc("@title:window the volume of each application", "App Volume")
    readonly property bool switchVisible: false
    readonly property bool switchChecked: false
    readonly property bool switchEnabled: false
    readonly property string settingsText: i18nc("@action:inmenu", "Sound Settings…")
    function setSwitch(checked) {
    }
    function openSettings() {
        SessionControl.openSettings("kcm_pulseaudio");
    }

    spacing: Tokens.spacing.s

    onOpenChanged: AppMixer.active = open
    Component.onCompleted: AppMixer.active = open
    Component.onDestruction: AppMixer.active = false

    ListModel {
        id: rows
    }

    // The model follows the rows by their id: a row that stays keeps its
    // slider (and its drag), one that comes or goes is animated.
    function sync() {
        const wanted = AppMixer.rows;
        for (let i = rows.count - 1; i >= 0; --i) {
            if (!wanted.some(r => r.appId === rows.get(i).appId))
                rows.remove(i);
        }
        wanted.forEach((r, index) => {
            let at = -1;
            for (let i = 0; i < rows.count; ++i) {
                if (rows.get(i).appId === r.appId) {
                    at = i;
                    break;
                }
            }
            if (at < 0) {
                rows.insert(index, r);
                return;
            }
            if (at !== index)
                rows.move(at, index, 1);
            rows.set(index, r);
        });
    }
    Connections {
        target: AppMixer
        function onRowsChanged() {
            content.sync();
        }
    }

    ListView {
        id: list
        objectName: "appVolumeList"
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, Math.max(content.listHeight, Tokens.size.tileHeight * 3))
        visible: rows.count > 0
        model: rows
        spacing: Tokens.spacing.m
        clip: true
        interactive: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: false
        delegate: AppVolumeRow {}

        add: Transition {
            enabled: Tokens.motion.enabled && !Motion.reduced
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tokens.motion.normal }
                NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
            }
        }
        remove: Transition {
            enabled: Tokens.motion.enabled && !Motion.reduced
            NumberAnimation { property: "opacity"; to: 0; duration: Tokens.motion.fast }
        }
        displaced: Transition {
            enabled: Tokens.motion.enabled && !Motion.reduced
            NumberAnimation { properties: "y"; duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
        }
    }

    // Nothing has sound.
    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        Layout.rightMargin: Tokens.spacing.xs
        Layout.topMargin: Tokens.spacing.m
        Layout.bottomMargin: Tokens.spacing.m
        visible: rows.count === 0
        text: i18nc("@info:status no application has sound", "No app is playing sound. When one does, it appears here.")
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        horizontalAlignment: Text.AlignHCenter
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }
}
