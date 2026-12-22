// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

// The system menu's session actions, doing nothing (pictures only).
QtObject {
    readonly property string sessionType: "wayland"
    function recentDocuments(limit) { return []; }
    function openSettings(page) {}
    function launch(id) {}
    function openUrl(url) {}
    function sleep() {}
    function restart() {}
    function shutDown() {}
    function lockScreen() {}
    function logOut() {}
}
