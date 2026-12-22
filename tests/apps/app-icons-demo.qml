// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Window
import org.selvara.design

// The icons of the Store side by side: our own app, apps whose icon is a
// file of the theme, a name no theme has, no name, a path that is not there.
Window {
    visible: true
    width: 620
    height: 140
    color: Tokens.color.background
    Row {
        anchors.centerIn: parent
        spacing: 24
        Repeater {
            model: ["selvara-store", "vlc", "spectacle", "no-such-app", "", "/nonexistent/icon.png"]
            delegate: AppIcon {
                required property string modelData
                width: 72
                name: modelData
            }
        }
    }
}
