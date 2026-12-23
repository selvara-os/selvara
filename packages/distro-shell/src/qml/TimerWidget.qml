/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate
// This module, by name: its singleton (FocusSession).
import ShellQml

// A countdown: the time left, a line that fills as it goes, and no sound at
// the end, only "Time is up" on the card. The length is kept between
// sessions; a countdown that is running is not, and the next start begins
// again from the chosen length. The time comes from the clock, so it stays
// right when the card is hidden for a while.
Item {
    id: root

    // Set by WidgetLayer.qml; do not rename.
    property string widgetId: ""
    property var settings: ({})            // plain object of strings, possibly empty
    signal settingChanged(string key, string value)

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }

    // The chosen length, in minutes, kept between sessions.
    readonly property int minutes: {
        const chosen = parseInt(setting("minutes", "5"), 10);
        return isNaN(chosen) ? 5 : Math.max(1, Math.min(240, chosen));
    }

    // Focus (Pomodoro) mode: off unless the user turns it on. Its settings
    // are kept between sessions like the length: "mode", and the minutes of
    // each phase. Four focus sessions are followed by a long break.
    readonly property bool focusOn: setting("mode", "timer") === "focus"
    readonly property var focusDefaults: [25, 5, 15]
    readonly property var focusKeys: ["workMinutes", "breakMinutes", "longBreakMinutes"]
    readonly property int focusSessionsPerCycle: 4
    // 0 is focus, 1 a short break, 2 a long break. Memory only, like the countdown.
    property int phase: 0
    // Focus sessions finished since Focus was switched on. Memory only.
    property int sessions: 0

    function phaseMinutes(index) {
        const chosen = parseInt(setting(root.focusKeys[index], String(root.focusDefaults[index])), 10);
        return isNaN(chosen) ? root.focusDefaults[index] : Math.max(1, Math.min(240, chosen));
    }

    readonly property int length: focusOn ? phaseMinutes(phase) * 60 : minutes * 60
    // A Focus session is under way: running, paused part way, or waiting for
    // the next phase. The taskbar's live activity shows it (FocusSession).
    readonly property bool engaged: focusOn && (running || finished || remaining < length - 0.5)
    onEngagedChanged: engaged ? FocusSession.publish(root) : FocusSession.release(root)
    onRunningChanged: if (running && focusOn) FocusSession.publish(root)
    Component.onDestruction: FocusSession.release(root)
    // Whether a line under the digits says when the time will be up.
    readonly property bool showEnd: setting("clock", "0") === "1"

    // The seconds left: memory only, worked out from the clock.
    property real remaining: length
    property bool running: false
    property bool finished: false
    // The moment it reaches zero, while it runs.
    property double ends: 0

    // How much of the countdown has gone, from 0 to 1.
    readonly property real progress: length > 0 ? Math.max(0, Math.min(1, 1 - remaining / length)) : 0

    // The chosen length is read once the card is made, so the change of the
    // setting at that moment must not touch what is left.
    property bool primed: false
    Component.onCompleted: root.primed = true
    // A focus phase that has ended keeps "Time is up" while the next phase
    // waits, so its length may still follow a change of the setting.
    onLengthChanged: {
        if (root.primed && !root.running && (!root.finished || root.focusOn))
            root.remaining = root.length;
    }

    // H:MM:SS, or MM:SS under an hour.
    function timeText(seconds) {
        const total = Math.max(0, Math.ceil(seconds));
        const pad = value => (value < 10 ? "0" : "") + value;
        const hours = Math.floor(total / 3600);
        const minutes = Math.floor((total % 3600) / 60);
        const rest = total % 60;
        return hours > 0 ? hours + ":" + pad(minutes) + ":" + pad(rest) : pad(minutes) + ":" + pad(rest);
    }
    // The same, in words, for a screen reader.
    function spoken(seconds) {
        const total = Math.max(0, Math.ceil(seconds));
        const hours = Math.floor(total / 3600);
        const minutes = Math.floor((total % 3600) / 60);
        const rest = total % 60;
        if (hours > 0) {
            return i18ncp("@info:whatsthis accessible name of a countdown, %1 hours, %2 minutes",
                "Time left, %1 hour %2 minutes", "Time left, %1 hours %2 minutes", hours, minutes);
        }
        return i18ncp("@info:whatsthis accessible name of a countdown, %1 minutes, %2 seconds",
            "Time left, %1 minute %2 seconds", "Time left, %1 minutes %2 seconds", minutes, rest);
    }
    // The time of day the countdown will be up, while it runs.
    function endTime() {
        const at = new Date(Date.now() + root.remaining * 1000);
        return at.toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
    }

    function start() {
        if (root.finished || root.remaining <= 0) {
            root.remaining = root.length;
            root.finished = false;
        }
        root.ends = Date.now() + root.remaining * 1000;
        root.running = true;
    }
    function pause() {
        root.remaining = Math.max(0, (root.ends - Date.now()) / 1000);
        root.running = false;
    }
    function toggle() {
        if (root.running)
            root.pause();
        else
            root.start();
    }
    function reset() {
        root.running = false;
        root.finished = false;
        root.remaining = root.length;
    }
    // Reading the clock again: the only place the time left changes.
    function refresh() {
        if (!root.running)
            return;
        const seconds = (root.ends - Date.now()) / 1000;
        if (seconds <= 0) {
            if (root.focusOn) {
                root.endPhase();
                return;
            }
            root.remaining = 0;
            root.running = false;
            root.finished = true;
            return;
        }
        root.remaining = seconds;
    }

    // A focus phase has ended: the next one is ready and waits for Start,
    // and the desktop is told through the timer's own notification.
    function endPhase() {
        const ended = root.phase;
        root.running = false;
        root.finished = true;
        if (ended === 0) {
            root.sessions += 1;
            root.phase = root.sessions % root.focusSessionsPerCycle === 0 ? 2 : 1;
        } else {
            root.phase = 0;
        }
        root.remaining = root.length;
        const minutes = root.phaseMinutes(root.phase);
        if (ended === 0) {
            root.announce(i18nc("@title notification, a focus session has ended", "Focus complete"),
                root.phase === 2 ? i18nc("@info notification, %1 minutes of a long break", "Time for a long break of %1 minutes.", minutes)
                                 : i18nc("@info notification, %1 minutes of a short break", "Time for a break of %1 minutes.", minutes));
        } else {
            root.announce(i18nc("@title notification, a break has ended", "Break is over"),
                i18nc("@info notification, %1 minutes of focus", "Time to focus for %1 minutes.", minutes));
        }
    }
    function announce(title, body) {
        IslandTimer.announce(title, body);
    }

    // Ends the session under way: back to the first one, waiting.
    function setFocusEnded() {
        root.running = false;
        root.phase = 0;
        root.sessions = 0;
        root.finished = false;
        root.remaining = root.length;
    }

    // Focus on or off. Switching starts again from the first focus session.
    function setFocus(on) {
        if (root.running)
            return;
        root.phase = 0;
        root.sessions = 0;
        root.finished = false;
        root.settingChanged("mode", on ? "focus" : "timer");
        root.remaining = root.length;
    }
    // What the phase line says: the focus session, or the kind of break.
    function phaseText() {
        if (root.phase === 1)
            return i18nc("@info focus mode, a short break", "Short break");
        if (root.phase === 2)
            return i18nc("@info focus mode, a long break", "Long break");
        return i18nc("@info focus mode, %1 the session, %2 the sessions in a cycle", "Focus, session %1 of %2",
            (root.sessions % root.focusSessionsPerCycle) + 1, root.focusSessionsPerCycle);
    }

    // Longer or shorter by a minute; only while it is still. In Focus mode
    // it is the length of the phase that is on.
    function addMinutes(step) {
        if (root.running)
            return;
        if (root.focusOn) {
            const current = root.phaseMinutes(root.phase);
            const next = Math.max(1, Math.min(240, current + step));
            if (next !== current)
                root.settingChanged(root.focusKeys[root.phase], String(next));
            return;
        }
        const next = Math.max(1, Math.min(240, root.minutes + step));
        if (next !== root.minutes)
            root.settingChanged("minutes", String(next));
    }

    // The rows of this widget's right-click menu: [{ text, checkable, checked, enabled, children: [rows], run: function }]
    function settingsRows() {
        return [
            { text: i18nc("@action:inmenu a countdown timer", "Show the end time"), checkable: true, checked: root.showEnd,
              run: () => root.settingChanged("clock", root.showEnd ? "0" : "1") },
            { text: i18nc("@action:inmenu switch the timer to focus sessions and breaks", "Focus and breaks"),
              checkable: true, checked: root.focusOn, enabled: !root.running,
              run: () => root.setFocus(!root.focusOn) }
        ];
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: i18nc("@info:whatsthis accessible name of a widget", "Timer")

    // A repaint, not a count: the time comes from the clock, and nothing at
    // all runs while the card is out of sight.
    Timer {
        interval: 250
        repeat: true
        running: root.visible && root.running
        onTriggered: root.refresh()
    }
    onVisibleChanged: if (root.visible)
        root.refresh()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s

        // What it is, or in Focus mode which session or which break.
        WidgetHeader {
            id: phaseLabel
            Layout.fillWidth: true
            visible: root.focusOn || root.height >= 150
            iconName: "timer-symbolic"
            title: root.focusOn ? root.phaseText() : i18nc("@info:whatsthis accessible name of a widget", "Timer")
            Accessible.role: Accessible.StaticText
            Accessible.name: title
        }

        // The time left, as large as the card allows.
        Text {
            id: digits
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: Tokens.font.title
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: root.timeText(root.remaining)
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.data
            font.pixelSize: Tokens.font.clock
            font.weight: Tokens.font.light
            font.features: Tokens.font.tabular
            fontSizeMode: Text.Fit
            minimumPixelSize: Tokens.font.title
            Accessible.role: Accessible.StaticText
            Accessible.name: root.finished ? i18nc("@info:whatsthis accessible name, the countdown is over", "Time is up")
                                           : root.spoken(root.remaining)
        }

        // The line that fills as the time goes.
        Rectangle {
            id: track
            Layout.fillWidth: true
            Layout.preferredHeight: 4
            radius: Tokens.radius.pill
            color: Tokens.color.control

            Rectangle {
                width: track.width * root.progress
                height: parent.height
                radius: Tokens.radius.pill
                color: Tokens.color.accent

                Behavior on width {
                    enabled: Tokens.motion.enabled
                    NumberAnimation {
                        duration: Tokens.motion.normal
                        easing.type: Tokens.motion.easing
                    }
                }
            }
        }

        // When it is up, or when it will be: one line, in the middle.
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs
            visible: root.finished || (root.showEnd && root.running)

            Item {
                Layout.fillWidth: true
            }
            Kirigami.Icon {
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: Tokens.size.iconSmall
                Layout.preferredHeight: Tokens.size.iconSmall
                source: "alarm-symbolic"
                isMask: true
                color: Tokens.color.accent
                // An icon theme without a bell leaves this out.
                visible: root.finished && valid
            }
            Text {
                visible: root.finished
                text: i18nc("@info the countdown has reached zero", "Time is up")
                textFormat: Text.PlainText
                color: Tokens.color.accent
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
                font.weight: Tokens.font.medium
            }
            Text {
                visible: !root.finished && root.running
                text: i18nc("@info the time of day the countdown ends, %1 a time such as 19:42", "Ends at %1", root.endTime())
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.data
                font.pixelSize: Tokens.font.caption
                font.features: Tokens.font.tabular
            }
            Item {
                Layout.fillWidth: true
            }
        }

        // The length, a minute at a time while it is still, and the
        // countdown's own buttons.
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs

            ShellButton {
                // Three alike; with the reset between them, as wide as their words.
                Layout.fillWidth: true
                Layout.preferredWidth: resetButton.visible ? implicitWidth : 1
                visible: !root.running
                text: i18nc("@action:button a countdown one minute shorter", "−1 min")
                onClicked: root.addMinutes(-1)
            }
            ShellButton {
                Layout.fillWidth: true
                Layout.preferredWidth: resetButton.visible && !root.running ? implicitWidth : 1
                primary: !root.running
                text: root.running ? i18nc("@action:button stop a countdown for now", "Pause")
                                   : i18nc("@action:button start a countdown", "Start")
                onClicked: root.toggle()
            }
            ShellButton {
                id: resetButton
                Layout.fillWidth: root.running
                Layout.preferredWidth: root.running ? 1 : implicitWidth
                visible: root.running || root.finished || root.remaining < root.length - 0.5
                implicitWidth: root.running ? 0 : implicitHeight
                iconName: root.running ? "" : "edit-undo-symbolic"
                text: root.running ? i18nc("@action:button put a countdown back to its length", "Reset") : ""
                label: i18nc("@action:button put a countdown back to its length", "Reset")
                onClicked: root.reset()
            }
            ShellButton {
                Layout.fillWidth: true
                Layout.preferredWidth: resetButton.visible ? implicitWidth : 1
                visible: !root.running
                text: i18nc("@action:button a countdown one minute longer", "+1 min")
                onClicked: root.addMinutes(1)
            }
        }
    }
}
