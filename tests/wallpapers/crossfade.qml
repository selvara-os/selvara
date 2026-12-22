// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop picture's cross-fade (CrossFadeImage.qml of the shell): shows
// the light picture of a wallpaper package, switches to the dark one and
// saves the window at three moments (SHOTS/cf-light.png, cf-middle.png,
// cf-dark.png) for crossfade.py to judge. Argument: the package name.
import QtQuick
import QtQuick.Window

Window {
    id: window
    width: 640
    height: 360
    visible: true
    color: "#ff00ff"

    readonly property string base: "file:///usr/share/wallpapers/" + Qt.application.arguments[Qt.application.arguments.length - 1] + "/contents/"
    readonly property string out: Qt.application.arguments[Qt.application.arguments.length - 2]

    CrossFadeImage {
        id: fade
        anchors.fill: parent
        sourceSize: Qt.size(window.width, window.height)
        source: window.base + "images/3840x2160.jpg"
    }

    function save(name, next) {
        window.contentItem.grabToImage(function(result) {
            result.saveToFile(window.out + "/cf-" + name + ".png");
            console.log("crossfade: " + name + " shown=" + fade.shown + " fading=" + fade.fading);
            next();
        });
    }

    property int stage: 0
    Timer {
        interval: 1500
        repeat: true
        running: true
        onTriggered: {
            if (window.stage === 0) {
                window.save("light", () => {
                    fade.source = window.base + "images_dark/3840x2160.jpg";
                    interval = 150;
                });
            } else if (window.stage === 1) {
                // The first tick after the new picture has started to fade in.
                if (!fade.fading) {
                    return;
                }
                window.save("middle", () => interval = 2500);
            } else {
                window.save("dark", () => Qt.exit(0));
            }
            window.stage++;
        }
    }
}
