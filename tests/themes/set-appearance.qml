// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Switches the appearance the way Settings, the Control Center and the
// Welcome app do (Appearance.setDarkTheme), for the tests:
//   qml6 set-appearance.qml -- dark|light
import QtQuick
import org.selvara.design

QtObject {
    Component.onCompleted: {
        const args = Qt.application.arguments;
        Appearance.setDarkTheme(args[args.length - 1] !== "light");
        // setDarkTheme starts its tools detached and sends its signals at
        // once; a moment for the session bus to deliver them.
        quitTimer.start();
    }
    property Timer quitTimer: Timer {
        interval: 1500
        onTriggered: Qt.quit()
    }
}
