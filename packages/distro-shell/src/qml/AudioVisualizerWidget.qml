/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

import org.@DISTRO_ID@.design

import ShellPrivate

// Bars in the accent colour that follow the sound the computer plays. The
// sound only becomes the heights of the bars: it is never kept or sent. It is
// listened to only while this widget can be seen and something plays
// (SpectrumSource); the size is the only setting.
Item {
    id: root

    // Set by WidgetLayer.qml; do not rename.
    property string widgetId: ""
    property var settings: ({})
    signal settingChanged(string key, string value)

    function settingsRows() { return []; }

    // Where the card is on the screens. Its window is the wallpaper, which
    // covers its whole screen.
    readonly property real sceneX: Kirigami.ScenePosition.x
    readonly property real sceneY: Kirigami.ScenePosition.y
    readonly property rect area: Qt.rect(Screen.virtualX + sceneX, Screen.virtualY + sceneY, width, height)
    onAreaChanged: recheck()

    // Windows hide all of the card.
    property bool hidden: false
    // The widgets are on every virtual desktop: what hides them there are the
    // windows of the current one. While the desktop is shown the windows keep
    // their places in the list but are not on the screen.
    readonly property bool seen: visible && Window.window !== null && Window.window.visible
        && !LockState.locked && (ShowDesktop.active || !hidden)

    function recheck() {
        Qt.callLater(root.check);
    }
    function check() {
        const frames = [];
        for (let i = 0; i < windowRows.count; ++i) {
            const row = windowRows.objectAt(i);
            if (row && row.isWindow && row.frame.width > 0 && row.frame.height > 0)
                frames.push(row.frame);
        }
        hidden = bars.covered(area, frames);
    }

    TaskManager.VirtualDesktopInfo {
        id: desktops
    }
    TaskManager.ActivityInfo {
        id: activities
    }
    // The windows on the screens now: this desktop and activity, not
    // minimized.
    TaskManager.TasksModel {
        id: openWindows
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByScreen: false
        filterByVirtualDesktop: true
        filterByActivity: true
        filterMinimized: true
        filterHidden: true
        virtualDesktop: desktops.currentDesktop
        activity: activities.currentActivity
    }
    Instantiator {
        id: windowRows
        model: openWindows
        delegate: QtObject {
            readonly property bool isWindow: model.IsWindow === true
            readonly property rect frame: model.Geometry ?? Qt.rect(0, 0, 0, 0)
            onIsWindowChanged: root.recheck()
            onFrameChanged: root.recheck()
        }
        onObjectAdded: root.recheck()
        onObjectRemoved: root.recheck()
    }

    // A player that starts or changes track: listen again at once.
    readonly property string playerState: (MediaPlayer.playing ? "1" : "0") + MediaPlayer.title
    onPlayerStateChanged: bars.soundChanged()

    Accessible.role: Accessible.Graphic
    Accessible.name: i18nc("@title widget name", "Audio Visualizer")
    Accessible.description: i18nc("@info:whatsthis accessible description", "Bars that move with the sound this computer plays.")

    SpectrumBars {
        id: bars
        anchors.fill: parent
        // The same room around the bars at every size.
        anchors.margins: Tokens.spacing.m
        color: Tokens.color.accent
        live: root.seen

        // Only with Qt's software renderer.
        Repeater {
            model: bars.softwareGraphics ? bars.barCount : 0

            delegate: Rectangle {
                required property int index

                x: bars.barX(index)
                y: bars.height - height
                width: bars.barWidth
                height: bars.revision >= 0 && bars.height > 0 ? bars.barHeight(index) : 0
                radius: width / 2
                color: bars.color
            }
        }
    }
}
