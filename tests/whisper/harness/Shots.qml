// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Window

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The scenes of tests/whisper/shots.sh: the level above an icon, the mark
// on icons, and the dock menu with the sound rows, made of the shell's own
// files (WhisperLevel, WhisperMark, WhisperRows, DockMenuRows, MenuRow).
// What the compositor adds (the blur behind the glass) is not drawn: the
// panels are the glass fill over a plain wallpaper.
Window {
    id: win

    property string scene: "level"
    visible: true
    width: scene === "level" ? 560 : scene === "wheel" ? 200 : 420
    height: scene === "level" ? 250 : scene === "wheel" ? 200 : 470
    color: "transparent"

    // A wallpaper stand-in, the same in both themes.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#35506B" }
            GradientStop { position: 1; color: "#1D2C3A" }
        }
    }

    component Pill: Rectangle {
        color: Tokens.color.tooltip
        border.width: 1
        border.color: Tokens.color.border
        radius: Tokens.radius.pill
    }

    // The icons of an application and its mark, sized like the dock's.
    component DockIcon: Item {
        property string icon: "application-x-executable"
        property bool playing: false
        property bool muted: false
        property int percent: 70
        property bool pill: false
        property string appName: ""
        width: 64
        height: 64
        Item {
            id: slot
            anchors.fill: parent
            Kirigami.Icon {
                anchors.fill: parent
                source: parent.parent.icon
            }
            WhisperMark {
                iconWidth: slot.width
                shown: parent.parent.playing
                muted: parent.parent.muted
            }
        }
        Pill {
            visible: parent.pill
            width: levelContent.implicitWidth + Tokens.spacing.m * 2
            height: levelContent.implicitHeight + Tokens.spacing.s * 2
            x: Math.round((parent.width - width) / 2)
            y: -height - Tokens.size.dockPadding - Tokens.spacing.s
            WhisperLevel {
                id: levelContent
                anchors.centerIn: parent
                appName: parent.parent.appName
                percent: parent.parent.percent
                muted: parent.parent.muted
            }
        }
    }

    Rectangle {
        visible: win.scene === "level"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        width: row.width + Tokens.size.dockPadding * 2
        height: row.height + Tokens.size.dockPadding * 2
        radius: Tokens.radius.dock
        color: Tokens.color.dock
        border.width: 1
        border.color: Tokens.color.border
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 14
            // The wheel is over the first: its level shows.
            DockIcon { icon: "firefox"; playing: true; pill: true; percent: 62; appName: "Firefox" }
            // Sound is playing, nothing is changing.
            DockIcon { icon: "vlc"; playing: true }
            // Muted while playing.
            DockIcon { icon: "audio-headphones"; playing: true; muted: true }
            // No sound.
            DockIcon { icon: "system-file-manager" }
            // The level of a muted application, shown.
            DockIcon { icon: "telegram"; playing: true; muted: true; pill: true; percent: 40; appName: "Telegram" }
        }
    }

    // The menu of an application with sound.
    property bool menuMuted: scene === "menu-muted"
    property int lastVolume: -1
    property int muteRuns: 0
    property bool muteOn: false
    property var sound: ({ volume: 62, muted: menuMuted, automatic: true, outputs: [
        { id: 1, name: "Built-in Audio", current: false },
        { id: 2, name: "Headphones", current: false },
        { id: 3, name: "HDMI / DisplayPort", current: false } ] })

    WhisperRows {
        id: whisperRows
    }
    readonly property var menuEntries: {
        const rows = [
            { text: i18nc("@action:inmenu", "New Window"), run: () => {} },
            { kind: "separator" },
            { text: i18nc("@action:inmenu submenu of a dock icon", "Options"), children: [
                { text: i18nc("@action:inmenu", "Keep in Dock"), run: () => {} } ] },
        ];
        for (const row of whisperRows.build(sound, {
            setVolume: v => { win.lastVolume = v; },
            toggleMute: () => { win.muteRuns += 1; win.muteOn = !win.muteOn; },
            useAutomatic: () => {},
            setOutput: id => {},
        }))
            rows.push(row);
        rows.push({ kind: "separator" });
        rows.push({ text: i18nc("@action:inmenu", "Quit"), run: () => {} });
        return rows;
    }

    Rectangle {
        visible: win.scene.indexOf("menu") === 0 || win.scene === "keys"
        anchors.centerIn: parent
        width: menu.implicitWidth + Tokens.spacing.s * 2
        height: menu.implicitHeight + Tokens.spacing.s * 2
        radius: Tokens.radius.menu
        color: Tokens.color.panel
        border.width: 1
        border.color: Tokens.color.border
        DockMenuRows {
            id: menu
            anchors.fill: parent
            anchors.margins: Tokens.spacing.s
            entries: win.menuEntries
            // Output open, as after choosing it.
            expandedIndex: 6
            title: "Dock Menu"
            onGroupToggled: position => expandedIndex = expandedIndex === position ? -1 : position
        }
    }

    // For the wheel test: what the handler reported.
    property var wheelLog: []
    WhisperWheel {
        enabled: win.scene === "wheel"
        onScrolled: (touchpad, delta) => win.wheelLog.push((touchpad ? "touchpad " : "wheel ") + delta)
    }
    function wheelReport() {
        return wheelLog.join("; ");
    }

    // For the keyboard test: the volume slider takes the focus.
    function focusSlider() {
        let item = menu.firstRow();
        for (let i = 0; i < 8 && item; ++i) {
            if (item.stepSize !== undefined)
                break;
            item = item.nextItemInFocusChain(true);
        }
        if (item)
            item.forceActiveFocus();
    }
    function report() {
        const focused = win.activeFocusItem;
        let name = "none";
        if (focused)
            name = focused.stepSize !== undefined ? "slider(" + focused.value + ")" : focused.text !== undefined ? focused.text : "?";
        return "focus=" + name + " lastVolume=" + lastVolume + " muteRuns=" + muteRuns;
    }
}
