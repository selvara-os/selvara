// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Sets the side of the window buttons the way the Welcome and Settings >
// Appearance do (Appearance.buttonsOnLeft), for the tests:
//   qml6 set-side.qml -- left|right
import QtQuick
import org.selvara.design

QtObject {
    Component.onCompleted: {
        const args = Qt.application.arguments;
        Appearance.buttonsOnLeft = args[args.length - 1] === "left";
        // gsettings is started detached; a moment for it to run.
        quitTimer.start();
    }
    property Timer quitTimer: Timer {
        interval: 1000
        onTriggered: Qt.quit()
    }
}
