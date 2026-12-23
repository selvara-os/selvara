/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

pragma Singleton

import QtQuick

// Design tokens of @DISTRO_NAME@ for content drawn over a picture or a dark
// backdrop: the login and lock screen, the installer's slides, the Island,
// the dimmed desktop behind the full-screen launcher, the start-up curtain.
// They are the same in the light and the dark theme and need no Kirigami,
// so the login manager can load them.
// Tokens.qml builds on them for the shell.
QtObject {
    // Text and icons over a picture.
    readonly property color text: "#F5F5F7"
    readonly property color textSecondary: Qt.rgba(1, 1, 1, 0.75)
    readonly property color textTertiary: Qt.rgba(1, 1, 1, 0.55)
    readonly property color textShadow: Qt.rgba(0, 0, 0, 0.25)
    // The light edge under dark text on a light picture (desktop names).
    readonly property color textShadowOnLight: Qt.rgba(1, 1, 1, 0.4)
    // Text over a light picture (the transparent top bar picks it when it
    // reads better there).
    readonly property color textOnLight: "#201E19"

    // Controls over a picture: fills by state, outlines.
    readonly property color fill: Qt.rgba(1, 1, 1, 0.16)
    readonly property color fillHover: Qt.rgba(1, 1, 1, 0.24)
    readonly property color fillPressed: Qt.rgba(1, 1, 1, 0.32)
    readonly property color stroke: Qt.rgba(1, 1, 1, 0.22)
    readonly property color strokeStrong: Qt.rgba(1, 1, 1, 0.80)

    // Dimming a picture behind content, light and strong.
    readonly property color scrim: Qt.rgba(0, 0, 0, 0.35)
    readonly property color scrimStrong: Qt.rgba(0, 0, 0, 0.55)

    // Solid grounds: the start-up curtain and the screen before the
    // wallpaper, the login backdrop before its picture, the installer.
    readonly property color black: "#000000"
    readonly property color backdrop: "#0E1112"
    readonly property color surface: "#201E19"

    // The system accent (ADR-0175): the user's on the lock screen, the
    // default one on the login screen, which runs before any user setting.
    readonly property color accent: Appearance.accentColor
    // Text on the accent over a picture (the login screen's buttons): dark
    // on a light accent, white on a dark one, at 4.5:1 as Tokens.textOn.
    readonly property color textOnAccent: {
        const linear = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        const luminance = c => 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
        const dark = Qt.color("#14261D");
        return (luminance(accent) + 0.05) / (luminance(dark) + 0.05) >= 4.5 ? dark : "#FFFFFF";
    }
    readonly property color success: "#30D158"
    readonly property color warning: "#FF9F0A"
    readonly property color destructive: "#FF453A"
    // The screen or a window is being shared (the Island, the top bar).
    readonly property color sharing: "#4C9AF0"
    // Menus and tooltips over a picture (the login and lock screens).
    readonly property color menu: Qt.rgba(0.11, 0.11, 0.12, 0.92)

    // The Island is always dark, like the hardware it sits under.
    readonly property color island: "#000000"
    readonly property color islandRim: Qt.rgba(1, 1, 1, 0.10)

    // Type over a picture, in logical pixels: Geist, and Geist Mono only
    // for the time and the date of the login and lock screens
    // (docs/beta1-spec.md 6.4, 10.5, ADR-0372).
    readonly property QtObject font: QtObject {
        readonly property string family: "Source Sans 3"
        readonly property string textFamily: "Source Sans 3"
        readonly property string displayFamily: "Source Sans 3"
        readonly property string clockFamily: "Source Sans 3"
        // Only the "mono" clock of the lock screen.
        readonly property string mono: "Geist Mono"
        readonly property var tabular: ({ "tnum": 1 })
        readonly property int caption: 14
        readonly property int body: 15
        // The password field of the login and lock screens.
        readonly property int field: 17
        readonly property int slideBody: 16
        readonly property int title: 22
        readonly property int slideTitle: 26
        readonly property int clock: 112

        readonly property int light: Font.Light
        readonly property int regular: Font.Normal
        readonly property int medium: Font.Medium
        readonly property int semibold: Font.DemiBold
    }
}
