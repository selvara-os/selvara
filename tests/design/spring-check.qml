import QtQuick
import QtQuick.Window
import org.selvara.design

// A check of the motion library on a real display: a spring driven back
// and forth, with the steps of the animation clock and the frames
// presented each second, the overshoot and the settle time.
Window {
    id: win
    width: 720; height: 240; visible: true; color: Tokens.dark ? "#1C1C1E" : "#F2F2F4"

    property int frames: 0
    // Frames the window really presented, not steps of the clock.
    property int presented: 0
    onFrameSwapped: presented++
    property real peak: 0
    property real started: 0
    property real settledAfter: 0
    property bool on: false
    property real progress: on ? 1 : 0

    Spring on progress {
        id: spring
        preset: Motion.snappy
        onSettled: win.settledAfter = Date.now() - win.started
    }
    onProgressChanged: peak = Math.max(peak, progress)

    FrameAnimation { running: true; onTriggered: win.frames++ }
    Timer { interval: 700; repeat: true; running: true; onTriggered: { win.started = Date.now(); win.on = !win.on } }
    Timer {
        interval: 1000; repeat: true; running: true
        onTriggered: {
            console.log("steps " + win.frames + " presented " + win.presented + " peak " + win.peak.toFixed(4) + " settled after " + win.settledAfter + " ms");
            win.frames = 0;
            win.presented = 0;
        }
    }

    Rectangle {
        x: 24 + win.progress * (win.width - 48 - width)
        anchors.verticalCenter: parent.verticalCenter
        width: 72; height: 72; radius: 18
        color: Tokens.color.accent
    }
}
