/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

pragma Singleton

import QtQml

// The motion system of @DISTRO_NAME@ (docs/beta1-spec.md, section 7): the
// only springs components use, and the numbers of the shared choreography.
// A Spring takes one of the presets:
//
//     Spring on progress { preset: Motion.snappy }
QtObject {
    // Menus, popovers, the Control Center, top-bar menus, dialogs.
    readonly property SpringPreset snappy: SpringPreset { response: 0.25; damping: 0.86 }
    // Page changes in Settings, Welcome and the installer.
    readonly property SpringPreset page: SpringPreset { response: 0.25; damping: 1.0 }
    // Windows opening, closing, minimising and coming back.
    readonly property SpringPreset window: SpringPreset { response: 0.32; damping: 0.88 }
    // The Activity Island's morph, the most elastic.
    readonly property SpringPreset island: SpringPreset { response: 0.32; damping: 0.75 }
    // Desktops sliding, the Overview, the launcher.
    readonly property SpringPreset glide: SpringPreset { response: 0.40; damping: 0.90 }
    // The taskbar layout's App menu (320 ms) and the popovers of its live
    // activities (300 ms), on cubic-bezier(.22, 1.2, .36, 1) in the design.
    readonly property SpringPreset appMenu: SpringPreset { response: 0.32; damping: 0.8 }
    readonly property SpringPreset popover: SpringPreset { response: 0.30; damping: 0.8 }
    // A bar or a dock changing its size or its place (the layout switch,
    // joining the edge, hiding): critically damped, so its edges move one
    // way only and never pass the end.
    readonly property SpringPreset morph: SpringPreset { response: 0.28; damping: 1.0 }
    // Hover, a button pressed, a switch.
    readonly property SpringPreset micro: SpringPreset { response: 0.18; damping: 0.80 }

    // Reduce motion: springs become cross-fades of this length, with no
    // scale and no blur transition.
    readonly property bool reduced: Appearance.animationLevel === Appearance.Minimal
    readonly property int fade: 150

    // A panel is born at its trigger: it starts at this scale and this
    // blur (logical pixels) and reaches full opacity at this share of the
    // way.
    readonly property real bornScale: 0.6
    // No blur without a graphics card: the panel still grows and fades
    // (ADR-0370).
    readonly property real bornBlur: Appearance.hardwareGraphics ? 16 : 0
    readonly property real bornOpaqueAt: 0.4
    // A window opens from this scale and closes to that one.
    readonly property real windowOpenScale: 0.92
    readonly property real windowCloseScale: 0.94
    // The desktop behind the full-screen launcher.
    readonly property real recedeScale: 0.96
    // The blur of everything but the focused element (launcher, important
    // dialogs), in logical pixels.
    readonly property real focusBlur: 32
    // Rows of a grid entering one after the other, in milliseconds.
    readonly property int cascade: 18

    // The shared choreography of the Activity pill and Search (Give,
    // Entrance, SlidingHighlight). What is pressed gives way, more for a
    // bare icon than for a tile; the icon under the pointer lifts.
    readonly property real pressGive: 0.95
    readonly property real iconPressGive: 0.9
    readonly property real iconLift: 1.08
    // Content arrives one piece after the other: this far below its
    // place, this long after the one before, in this time, a little past
    // its place at the Full level. No more than arriveSteps pieces wait.
    readonly property int arriveShift: 12
    readonly property int arriveStagger: 18
    readonly property int arriveDuration: 260
    readonly property int arriveSteps: 12
    readonly property real arriveOvershoot: 1.1
    // A delegate moves only after it has existed this long: a model that
    // is rebuilt at every keystroke or refresh must not flash.
    readonly property int settle: 250
}
