/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

pragma Singleton

import QtQml

// The Focus session under way on a desktop Timer widget (TimerWidget.qml in
// its Focus mode), so that the taskbar's live activity shows it and can
// start and pause it. The widget publishes itself while a session is under
// way; the state stays in the widget.
QtObject {
    id: session

    property QtObject source: null
    readonly property bool active: source !== null

    function publish(widget) {
        source = widget;
    }
    function release(widget) {
        if (source === widget)
            source = null;
    }
}
