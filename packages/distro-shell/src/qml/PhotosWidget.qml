/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Effects

import org.@DISTRO_ID@.design

import ShellPrivate

// A photograph on the desktop (Nightly 3, Block 3, item 5): the pictures of
// one folder, one at a time, the next one fading in over the one it
// replaces every ten, thirty or sixty seconds while the widget is on the
// screen. The folder is the user's choice from the right-click menu; the
// pictures folder of the session stands in until then. Each picture is
// decoded at the size of the card, so a camera picture costs no more memory
// than it shows.
Item {
    id: root

    // Set by WidgetLayer.qml; do not rename.
    property string widgetId: ""
    property var settings: ({})            // plain object of strings, possibly empty
    signal settingChanged(string key, string value)

    // The folder the user chose, empty while the pictures folder of the
    // session stands in.
    readonly property string chosenFolder: setting("folder", "")
    readonly property string folder: chosenFolder !== "" ? chosenFolder : DesktopWidgets.picturesPath()
    readonly property int seconds: {
        const value = setting("seconds", "30");
        return value === "10" ? 10 : value === "60" ? 60 : 30;
    }
    // The pictures of that folder, oldest changed first, read when the
    // widget is made and when the folder changes, never in between.
    property var pictures: []
    property int index: 0
    readonly property string picturePath: pictures.length > 0 ? pictures[Math.min(index, pictures.length - 1)] : ""
    // A bare path would be looked up beside this file, inside the program.
    readonly property string pictureUrl: picturePath.length > 0
        ? "file://" + picturePath.split("/").map(encodeURIComponent).join("/") : ""
    readonly property string pictureName: nameOf(picturePath)

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }

    // The rows of this widget's right-click menu: [{ text, checkable, checked, enabled, children: [rows], run: function }]
    function settingsRows() {
        const folders = [{ text: i18nc("@action:inmenu the folder of the pictures of the session", "Pictures Folder"),
            checkable: true, checked: chosenFolder === "",
            run: () => settingChanged("folder", "") }];
        for (const entry of DesktopWidgets.folders(DesktopWidgets.picturesPath()).slice(0, 12)) {
            folders.push({ text: entry.name, checkable: true, checked: chosenFolder === entry.path,
                run: () => settingChanged("folder", entry.path) });
        }
        const every = [];
        for (const period of [10, 30, 60]) {
            every.push({ text: i18ncp("@action:inmenu how often the picture changes, %1 number of seconds", "%1 Second", "%1 Seconds", period),
                checkable: true, checked: seconds === period,
                run: () => settingChanged("seconds", String(period)) });
        }
        return [
            { text: i18nc("@action:inmenu", "Folder"), children: folders },
            { text: i18nc("@action:inmenu how often the picture changes", "Change Every"), children: every }
        ];
    }

    // The name of a picture without its folder and without its extension.
    function nameOf(path) {
        if (!path)
            return "";
        const file = path.slice(path.lastIndexOf("/") + 1);
        const dot = file.lastIndexOf(".");
        return dot > 0 ? file.slice(0, dot) : file;
    }
    function reload() {
        pictures = DesktopWidgets.pictures(folder);
        index = 0;
        leaving.source = "";
    }
    // The next picture, with the one it replaces kept under it while it
    // fades in. A picture that cannot be loaded stays unseen and the timer
    // moves on to the next one at the next turn.
    function advance() {
        if (pictures.length < 1)
            return;
        if (shown.status === Image.Ready)
            leaving.source = shown.source;
        index = (index + 1) % pictures.length;
    }

    // The folder is read once, when the widget is made and the settings it
    // was given are in place, and again only when the folder changes.
    property bool ready: false

    Component.onCompleted: {
        ready = true;
        reload();
    }
    onFolderChanged: if (ready) reload()

    // Nothing runs while the widget is hidden, and nothing runs for a
    // folder that has only one picture to show.
    Timer {
        id: tick
        interval: root.seconds * 1000
        repeat: true
        running: root.visible && root.pictures.length > 1
        onTriggered: root.advance()
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: root.pictures.length === 0
        ? i18nc("@info:whatsthis accessible name", "Photos, no pictures in this folder")
        : i18nc("@info:whatsthis accessible name, %1 file name", "Photo, %1", root.pictureName)

    HoverHandler {
        id: pointer
    }

    // A machine that draws with its processor cannot run the effect that
    // rounds the corners: there the picture is drawn plainly, the corners
    // square, and everything else stays as it is.
    readonly property bool softGraphics: GraphicsInfo.api === GraphicsInfo.Software || !Appearance.hardwareGraphics

    Item {
        id: view
        anchors.fill: parent
        anchors.margins: Tokens.spacing.xs

        // Both pictures live in this item, which is only ever drawn through
        // the effect below, so its corners are round.
        Item {
            id: stack
            anchors.fill: parent
            visible: root.softGraphics
            clip: true

            Image {
                id: leaving
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                sourceSize.width: Math.round(root.width)
            }
            Image {
                id: shown
                anchors.fill: parent
                source: root.pictureUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                sourceSize.width: Math.round(root.width)
                // In over the picture it replaces; with reduced motion it is
                // simply there.
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity {
                    enabled: Tokens.motion.enabled
                    NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
                }
            }
        }

        Rectangle {
            id: shape
            anchors.fill: parent
            radius: Tokens.radius.tile
            visible: false
            layer.enabled: !root.softGraphics
        }

        MultiEffect {
            anchors.fill: parent
            visible: !root.softGraphics
            source: stack
            maskEnabled: true
            maskSource: shape
        }
    }

    // The name of the picture, while the pointer is on the card.
    Item {
        id: caption

        anchors.left: view.left
        anchors.bottom: view.bottom
        anchors.margins: Tokens.spacing.s
        width: Math.min(root.width - Tokens.spacing.m * 2, label.implicitWidth + Tokens.spacing.s * 2)
        height: label.implicitHeight + Tokens.spacing.xs * 2
        visible: pointer.hovered && label.text.length > 0

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Tokens.color.scrim
        }
        Text {
            id: label
            anchors.fill: parent
            anchors.margins: Tokens.spacing.xs
            text: root.pictureName
            textFormat: Text.PlainText
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            color: Tokens.color.text
            font.family: Tokens.font.data
            font.features: Tokens.font.tabular
            font.pixelSize: Tokens.font.caption
        }
    }

    // No pictures here: what that means and where to choose another folder.
    WidgetState {
        anchors.fill: parent
        visible: root.pictures.length === 0
        iconName: "image-x-generic-symbolic"
        title: i18nc("@info:status", "No pictures in this folder")
        hint: i18nc("@info", "Choose another folder from the right-click menu")
    }
}
