// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Runs the installed installer slideshow outside Calamares: one window
// with show.qml in it, stopped on the slide given as the first argument
// (1 is the first), or on the first one. With "list" as the argument it
// prints the id of every slide the slideshow builds and quits.
import QtQuick
import QtQuick.Window

Window {
    id: window
    width: 840
    height: 440
    visible: true
    color: "#1C1C1E"

    Loader {
        id: loader
        anchors.fill: parent
        source: "file:///usr/share/calamares/branding/selvara/show.qml"
        onLoaded: {
            // No change of slide by itself: the test picks the slide.
            item.slideSeconds = 3600;
            const argument = Qt.application.arguments[Qt.application.arguments.length - 1];
            if (argument === "list") {
                for (let i = 0; i < item.slides.length; ++i)
                    console.log("SLIDE " + item.slides[i].id);
                Qt.quit();
                return;
            }
            const index = parseInt(argument);
            if (index >= 1)
                item.current = index - 1;
        }
    }
}
