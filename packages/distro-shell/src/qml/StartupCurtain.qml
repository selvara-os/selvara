/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

import org.kde.layershell as LayerShell

import org.@DISTRO_ID@.design

import ShellPrivate

// The opening of the session (ADR-0164, ADR-0496, ADR-0502). The boot
// splash and the login screen hand over to black, so the curtain starts
// black, above everything, never taking input, one per screen. At the Full
// animation level the logo's three rings draw one after the other on it,
// the centre dot appears, and once the desktop under it has drawn its first
// frame a circle opens from the centre and uncovers it, all in about 1.6 s.
// At Reduced the curtain only fades, as before; at Minimal there is no
// curtain. It plays once per login, autologin included: not when the shell
// starts again inside the session (ShellSurface.loginStart), and never at
// unlock, which is the lock screen's and not the shell's.
Window {
    id: curtain

    required property var targetScreen
    // The opening has ended (or the curtain was never shown).
    property bool lifted: false
    // The rings and the reveal, or the plain fade.
    readonly property bool ringMotion: Appearance.animationLevel === Appearance.Full

    // main.cpp tells the curtains apart from the shell's surfaces.
    objectName: "startupCurtain"

    // The type KWin gives the surface (ADR-0181).

    LayerShell.Window.scope: "on-screen-display"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.screenConfiguration: LayerShell.Window.ScreenFromQWindow

    flags: Qt.WindowTransparentForInput
    screen: targetScreen
    width: targetScreen.width
    height: targetScreen.height
    color: "transparent"
    visible: false
    Component.onCompleted: {
        visible = Tokens.motion.enabled && ShellSurface.loginStart;
        if (!visible) {
            lifted = true;
        } else if (ringMotion) {
            hole.requestPaint();
            wave.requestPaint();
            drawing.start();
        }
    }

    // The times of the opening, in milliseconds (ADR-0502): the rings
    // start 140 apart and take 420 each, the dot 200, the reveal 700, the
    // logo fades in the reveal's first 300.
    readonly property int ringTime: 420
    readonly property int ringStagger: 140
    readonly property int dotTime: 200
    readonly property int revealTime: 700
    readonly property int logoFadeTime: 300
    readonly property int waveTime: 440

    // The black with a round hole that grows from the centre: a picture of
    // a black square with a clear circle, drawn once and scaled, and black
    // bands around it, so a frame of the reveal costs no more than one
    // scaled picture on any renderer (ADR-0172).
    Item {
        id: veil
        anchors.fill: parent
        // Only for the reveal: the plain fade uncovers the desktop itself.
        visible: curtain.ringMotion

        // The hole's radius, 0 to past the screen's corners.
        property real opening: 0
        readonly property real reach: Math.sqrt(width * width + height * height) / 2 + Tokens.spacing.s
        // The picture: a hole of this radius in a square of twice that
        // and this margin.
        readonly property int holeRadius: 200
        readonly property int halfSide: 256
        readonly property real zoom: opening / holeRadius
        readonly property real half: halfSide * zoom
        readonly property real cx: width / 2
        readonly property real cy: height / 2

        Canvas {
            id: hole
            width: veil.halfSide * 2
            height: width
            x: veil.cx - width / 2
            y: veil.cy - height / 2
            scale: veil.zoom
            smooth: true
            renderTarget: Canvas.Image
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.fillStyle = ImageTokens.black;
                ctx.fillRect(0, 0, width, height);
                ctx.globalCompositeOperation = "destination-out";
                ctx.beginPath();
                ctx.arc(width / 2, height / 2, veil.holeRadius, 0, 2 * Math.PI, false);
                ctx.fill();
            }
        }
        Rectangle {
            color: ImageTokens.black
            x: 0
            y: 0
            width: veil.width
            height: Math.max(0, Math.ceil(veil.cy - veil.half))
        }
        Rectangle {
            color: ImageTokens.black
            x: 0
            y: Math.floor(veil.cy + veil.half)
            width: veil.width
            height: Math.max(0, veil.height - y)
        }
        Rectangle {
            color: ImageTokens.black
            x: 0
            y: Math.floor(veil.cy - veil.half)
            width: Math.max(0, Math.ceil(veil.cx - veil.half))
            height: Math.ceil(veil.half * 2) + 1
        }
        Rectangle {
            color: ImageTokens.black
            x: Math.floor(veil.cx + veil.half)
            y: Math.floor(veil.cy - veil.half)
            width: Math.max(0, veil.width - x)
            height: Math.ceil(veil.half * 2) + 1
        }
    }

    // Black, until the reveal opens it; above the veil, whose picture is
    // drawn while the rings are.
    Rectangle {
        id: black
        anchors.fill: parent
        color: ImageTokens.black
        visible: veil.opening <= 0
    }

    // The wave that runs out ahead of the reveal: a thin ring, drawn once
    // and scaled.
    Canvas {
        id: wave
        width: logo.width / 2
        height: width
        anchors.centerIn: parent
        renderTarget: Canvas.Image
        smooth: true
        opacity: 0
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.strokeStyle = ImageTokens.text;
            ctx.globalAlpha = 0.6;
            ctx.lineWidth = 2;
            ctx.beginPath();
            ctx.arc(width / 2, height / 2, width / 2 - 2, 0, 2 * Math.PI, false);
            ctx.stroke();
        }
    }

    // The logo, the size of the boot splash's (120 at scale 1), where the
    // boot splash has it.
    LoginRings {
        id: logo
        width: 120
        height: width
        anchors.centerIn: parent
        visible: curtain.ringMotion
    }

    // main.cpp lifts the curtain once every surface of the desktop has put
    // its first frame on screen; the timer lifts it anyway if that never
    // comes.
    property bool liftAsked: false
    function lift() {
        if (liftAsked)
            return;
        liftAsked = true;
        if (!ringMotion) {
            fade.start();
        } else if (!drawing.running) {
            reveal.start();
        }
    }

    Timer {
        running: curtain.visible
        interval: 5000
        onTriggered: curtain.lift()
    }

    // The rings in turn, then the dot. The reveal follows as soon as the
    // desktop is ready, and not before the logo is complete.
    ParallelAnimation {
        id: drawing
        NumberAnimation {
            target: logo; property: "first"; from: 0; to: 1
            duration: curtain.ringTime; easing.type: Easing.OutCubic
        }
        SequentialAnimation {
            PauseAnimation { duration: curtain.ringStagger }
            NumberAnimation {
                target: logo; property: "second"; from: 0; to: 1
                duration: curtain.ringTime; easing.type: Easing.OutCubic
            }
        }
        SequentialAnimation {
            PauseAnimation { duration: curtain.ringStagger * 2 }
            NumberAnimation {
                target: logo; property: "third"; from: 0; to: 1
                duration: curtain.ringTime; easing.type: Easing.OutCubic
            }
        }
        SequentialAnimation {
            PauseAnimation { duration: curtain.ringStagger * 2 + curtain.ringTime - curtain.dotTime / 3 }
            NumberAnimation {
                target: logo; property: "dot"; from: 0; to: 1
                duration: curtain.dotTime; easing.type: Easing.OutBack; easing.overshoot: 2.2
            }
        }
        onFinished: if (curtain.liftAsked) reveal.start()
    }

    ParallelAnimation {
        id: reveal
        NumberAnimation {
            target: veil; property: "opening"; from: 0; to: veil.reach
            duration: curtain.revealTime; easing.type: Easing.InOutCubic
        }
        NumberAnimation {
            target: logo; property: "opacity"; to: 0
            duration: curtain.logoFadeTime; easing.type: Easing.OutCubic
        }
        SequentialAnimation {
            ScriptAction { script: wave.opacity = 0.8 }
            ParallelAnimation {
                NumberAnimation {
                    target: wave; property: "scale"; from: 1; to: 28
                    duration: curtain.waveTime; easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: wave; property: "opacity"; to: 0
                    duration: curtain.waveTime; easing.type: Easing.OutCubic
                }
            }
        }
        onFinished: curtain.finish()
    }

    // Reduced: the fade out of black of ADR-0164.
    SequentialAnimation {
        id: fade
        // Icons and the wallpaper finish loading under the curtain.
        PauseAnimation {
            duration: 150
        }
        NumberAnimation {
            target: black
            property: "opacity"
            to: 0
            duration: Tokens.duration(700)
            easing.type: Easing.OutCubic
        }
        ScriptAction {
            script: curtain.finish()
        }
    }

    function finish() {
        curtain.visible = false;
        curtain.lifted = true;
    }
}
