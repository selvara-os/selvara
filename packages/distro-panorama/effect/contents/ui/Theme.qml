/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.panorama

// The design tokens Panorama uses, with the values of the design module's
// Tokens and Motion (org.@DISTRO_ID@.design, packages/distro-design). That
// module is not loaded inside KWin (src/panoramasettings.h says why), so
// a change to those tokens has to be made here as well.
QtObject {
    readonly property bool dark: PanoramaSettings.dark
    readonly property color accent: PanoramaSettings.accent

    readonly property color text: dark ? "#F2F2F2" : "#1C1C1E"
    readonly property color textSecondary: dark ? Qt.alpha("#EBEBF5", 0.70) : Qt.alpha("#3C3C43", 0.77)
    readonly property color control: dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.05)
    readonly property color controlHover: dark ? Qt.rgba(1, 1, 1, 0.13) : Qt.rgba(0, 0, 0, 0.09)
    readonly property color controlPressed: dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.12)
    readonly property color border: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.10)
    readonly property color focusRing: dark ? accent : Qt.darker(accent, 1.38)
    readonly property color shadow: Qt.rgba(0, 0, 0, dark ? 0.30 : 0.18)
    // The glass surface, and the opaque ground where there is no blur.
    readonly property color glassSurface: dark ? "#28282A" : "#F6F6F8"
    readonly property real glassOpacity: dark ? 0.46 : 0.56
    readonly property color background: dark ? "#1C1C1E" : "#F2F2F4"
    // The veil over the blurred wallpaper, so the windows stand out.
    readonly property color veil: dark ? Qt.rgba(0, 0, 0, 0.28) : Qt.rgba(1, 1, 1, 0.16)

    readonly property int spacingXs: 4
    readonly property int spacingS: 8
    readonly property int spacingM: 12
    readonly property int spacingL: 16
    readonly property int spacingXl: 24
    readonly property int spacingXxl: 32
    readonly property int radiusWindow: 12
    readonly property int radiusTile: 8
    readonly property int radiusPill: 9999
    readonly property int fontBody: 13
    readonly property int fontCaption: 11

    // Motion: the glide spring (desktops, Panorama) and the micro one
    // (hover), seconds and damping ratio (docs/beta1-spec.md 7.1).
    readonly property real glideDamping: 0.90
    // Panorama's response: 0.29 s (0.40 s before Nightly 2.2, 27% faster);
    // the damping ratio is unchanged, so the motion has the same shape.
    readonly property real panoramaResponse: 0.29
    readonly property int microDuration: 180
    readonly property int fade: 150
    // Blur of the wallpaper behind the windows, logical pixels.
    readonly property int backdropBlur: 64
    // The room at the top that the strip leaves to the top bar and to the
    // Activity Island's pill, at least.
    readonly property int shellTopClearance: 36
    // The icon and title under a window.
    readonly property int windowLabelHeight: 20
    // From KWin's blur radius to MultiEffect's: its blur is far narrower for
    // the same number. At half the radius the wallpaper's edges stayed sharp
    // behind the bar while Panorama drew it (owner's recording, 3 December).
    readonly property real glassBlurScale: 2.0
    readonly property real glassSaturation: 1.6
    readonly property real glassMaskThreshold: 0.12
}
