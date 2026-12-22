import QtQml
import QtQuick
import QtQuick.Window

// Opens, resizes and closes many animated windows without pause, and
// prints a beat every second from the GUI thread. A render loop that
// hangs shows as beats that stop, or as beats with no frames.
QtObject {
    id: root

    // "--no-resize" after "--" keeps the windows at one size.
    property bool resize: Qt.application.arguments.indexOf("--no-resize") < 0
    property int cycles: 0
    property int frames: 0
    property var windows: []

    property Component windowComponent: Component {
        Window {
            id: win
            visible: true
            width: 320
            height: 240
            color: "#1C1C1E"

            FrameAnimation { running: true; onTriggered: root.frames++ }
            // The resize the old freeze was about: the size changes on
            // every frame while the window draws.
            SequentialAnimation on width {
                running: root.resize
                loops: Animation.Infinite
                NumberAnimation { from: 320; to: 760; duration: 350 }
                NumberAnimation { from: 760; to: 320; duration: 350 }
            }
            SequentialAnimation on height {
                running: root.resize
                loops: Animation.Infinite
                NumberAnimation { from: 240; to: 520; duration: 270 }
                NumberAnimation { from: 520; to: 240; duration: 270 }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 96; height: 96; radius: 20; color: "#2FAE85"
                RotationAnimation on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite }
            }
        }
    }

    property Timer churn: Timer {
        interval: 90; repeat: true; running: true
        onTriggered: {
            if (root.windows.length < 8 && Math.random() < 0.6) {
                root.windows.push(root.windowComponent.createObject(null));
            } else if (root.windows.length > 0) {
                root.windows.shift().destroy();
            }
            root.cycles++;
        }
    }

    property Timer beat: Timer {
        interval: 1000; repeat: true; running: true
        onTriggered: {
            console.log("beat cycles " + root.cycles + " frames " + root.frames + " windows " + root.windows.length);
            root.frames = 0;
        }
    }
}
