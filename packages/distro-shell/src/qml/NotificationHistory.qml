/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.notificationmanager as NotificationManager

import org.@DISTRO_ID@.design

import ShellPrivate

// Notification history, opened from the clock in the top bar.
ShellPopup {
    id: history


    title: i18nc("@title:window", "Notification History")
    easesHeight: true
    panelWidth: Math.min(sized(Tokens.size.notificationHistoryWidth), maxPanelWidth)
    panelHeight: Math.min(sized(Tokens.size.notificationHistoryHeight), besideHeight,
                          header.implicitHeight + list.contentHeight + Tokens.spacing.l * 3 + (empty.visible ? empty.implicitHeight : 0))
    besideBar: true
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    // The model's own count did not always announce the first notification
    // (0 to 1), so the list stayed empty until the next change: count the
    // rows from the model's signals instead (ADR-0148).
    property int historyCount: 0
    // The list is the shell's own log (NotificationLog, Nightly 4 item 9):
    // every notification received, with or without a desktop entry. The
    // library's model below only feeds it.
    function refreshHistoryCount() {
        historyCount = NotificationLog.count;
    }
    Connections {
        target: NotificationLog
        function onCountChanged() { history.refreshHistoryCount(); }
    }
    Component.onCompleted: {
        NotificationLog.attach(historyModel);
        refreshHistoryCount();
    }

    // Clear All (ADR-0343 springs): the cards slide out and fade one after
    // the other, then the history is emptied and the empty state shows. On
    // the Minimal level the history is emptied at once.
    property bool clearing: false
    readonly property int clearStagger: 45
    readonly property int clearCards: Math.min(historyCount, 7)
    function clearAll() {
        if (clearing || historyCount === 0)
            return;
        if (Motion.reduced) {
            NotificationLog.clear();
            return;
        }
        clearing = true;
        clearTimer.restart();
    }
    Timer {
        id: clearTimer
        // The last card starts after its delay; the spring needs about a
        // fifth of a second more to carry it away.
        interval: Math.max(0, history.clearCards - 1) * history.clearStagger + 260
        onTriggered: {
            NotificationLog.clear();
            history.clearing = false;
        }
    }

    // The per-application choices of Settings > Notifications: an application
    // set to Blocked has no place in the history.
    NotificationManager.Settings {
        id: historySettings
        live: true
    }

    NotificationManager.Notifications {
        id: historyModel
        window: history
        // Plasma's default "@other" entry hides every notification without
        // a desktop entry from the history (/etc/xdg/plasmanotifyrc). The
        // log keeps those too; the per-application choices still apply.
        blacklistedDesktopEntries: historySettings.historyBlacklistedApplications.filter(entry => entry !== "@other")
        blacklistedNotifyRcNames: historySettings.historyBlacklistedServices
        showExpired: true
        showDismissed: true
        showAddedDuringInhibition: true
        showJobs: false
        sortMode: NotificationManager.Notifications.SortByDate
        sortOrder: Qt.DescendingOrder
        groupMode: NotificationManager.Notifications.GroupDisabled
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        spacing: Tokens.spacing.l

        RowLayout {
            id: header
            Layout.fillWidth: true

            Text {
                Layout.fillWidth: true
                text: i18nc("@title", "Notifications")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.headline
                font.weight: Tokens.font.semibold
            }
            QQC2.Button {
                text: i18nc("@action:button", "Clear All")
                enabled: history.historyCount > 0 && !history.clearing
                onClicked: history.clearAll()
            }
        }

        Text {
            id: empty
            Layout.fillWidth: true
            visible: history.historyCount === 0
            // Comes up as the panel closes in on it.
            opacity: visible ? 1 : 0
            Behavior on opacity {
                enabled: history.opened && Tokens.motion.enabled
                NumberAnimation { duration: Tokens.motion.slow }
            }
            horizontalAlignment: Text.AlignHCenter
            text: i18nc("@info", "No notifications")
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.body
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: history.historyCount > 0
            clip: true
            spacing: Tokens.spacing.s + nudge
            model: NotificationLog

            // A card whose height changes while the cards are moving (the
            // words of a new one wrapping, a replaced notification) is left
            // out of the list's layout, and cards stay on top of each
            // other. Once they are still, a changed spacing makes the list
            // place them all again.
            property int nudge: 0
            Timer {
                id: settle
                interval: Tokens.motion.fast
                onTriggered: {
                    if (shift.running) {
                        return;
                    }
                    list.nudge = 1;
                    list.forceLayout();
                    list.nudge = 0;
                    list.forceLayout();
                }
            }
            Accessible.role: Accessible.List
            Accessible.name: i18nc("@title", "Notifications")

            // While the history is open: a new card grows in, a removed one
            // slides away and the others move up.
            readonly property bool moves: history.opened && Tokens.motion.enabled && !Motion.reduced
            add: Transition {
                enabled: list.moves
                NumberAnimation { property: "scale"; from: Motion.pressGive; to: 1; duration: Motion.arriveDuration; easing.type: Tokens.motion.easingEmphasized; easing.overshoot: Motion.arriveOvershoot }
            }
            remove: Transition {
                enabled: list.moves
                ParallelAnimation {
                    NumberAnimation { property: "x"; to: list.width * 0.5; duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
                    NumberAnimation { property: "opacity"; to: 0; duration: Tokens.motion.normal }
                }
            }
            displaced: Transition {
                id: shift
                enabled: list.moves
                onRunningChanged: if (!running)
                    settle.restart()
                NumberAnimation { properties: "x,y"; duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
                NumberAnimation { property: "scale"; to: 1; duration: Tokens.motion.fast }
            }

            delegate: NotificationCard {
                id: card

                required property var model
                required property int index

                notification: model
                embedded: true
                width: list.width
                onHeightChanged: settle.restart()

                // Clear All: slides to the right and fades, a few
                // milliseconds after the card above it.
                property real gone: 0
                Spring on gone {
                    preset: Motion.snappy
                    reduced: Spring.Fade
                }
                Timer {
                    interval: Math.max(0, Math.min(index, history.clearCards)) * history.clearStagger
                    running: history.clearing
                    onTriggered: card.gone = 1
                }
                // The cards arrive one after another as the history opens.
                Entrance {
                    id: entrance
                    trigger: history.openings
                    order: card.index + 1
                }
                opacity: (1 - Math.min(1, gone)) * entrance.opacity
                transform: Translate {
                    x: Motion.reduced ? 0 : card.gone * list.width * 0.5
                    y: entrance.offset
                }
                // A stored notification can only open its application.
                onDefaultActionRequested: {
                    const entry = NotificationLog.desktopEntryAt(index);
                    if (entry.length > 0) {
                        AppsModel.launch(entry + ".desktop");
                        history.close();
                    }
                }
                onCloseRequested: NotificationLog.remove(index)
            }
        }
    }
}
