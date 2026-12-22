/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects
import QtQml
import QtQuick.Window

import org.kde.layershell as LayerShell
import org.kde.notificationmanager as NotificationManager

import org.@DISTRO_ID@.design

import ShellPrivate
import "NotificationPopupPolicy.js" as NotificationPopupPolicy

// Notification popups at the top right (docs/brief.md 3.4). The compositor
// keeps them clear of a taskbar along the top or the right; one that hides
// itself reserves nothing, so the popups leave its room free themselves.
// Hosting the Notifications model makes this process the notification server
// (main.cpp marks it as the D-Bus master, like plasmashell).
QtObject {
    id: popups

    readonly property int defaultTimeout: 5000
    readonly property int gap: Tokens.size.panelGap

    // The model's own count did not always announce the first notification
    // (0 to 1), so popups stayed hidden until the next change: count the
    // rows from the model's signals instead (ADR-0148). The surface exists
    // only while there are popups, and is shown once its layer-shell
    // properties are set.
    property int popupCount: 0
    function refreshPopupCount() {
        popupCount = popupModel.rowCount();
    }
    // The same notification twice on screen (same app, title and text):
    // the newer replaces the older. Apps in a sandbox notify through the
    // portal, and xdg-desktop-portal-kde 6.3 shows a notification added
    // again under the same id as a second one instead of replacing it;
    // when the app then withdraws it, only the newer goes, so two cards
    // showed and one stayed in the history (P1-1).
    property var supersededIds: []
    function dropDuplicates() {
        const roles = NotificationManager.Notifications;
        const newest = {};
        const older = [];
        for (let row = 0; row < popupModel.rowCount(); ++row) {
            const index = popupModel.index(row, 0);
            const key = [popupModel.data(index, roles.DesktopEntryRole) || popupModel.data(index, roles.ApplicationNameRole),
                         popupModel.data(index, roles.SummaryRole), popupModel.data(index, roles.BodyRole)].join("\u0001");
            const entry = { id: popupModel.data(index, roles.IdRole), created: popupModel.data(index, roles.CreatedRole) };
            const kept = newest[key];
            if (!kept) {
                newest[key] = entry;
            } else if (entry.created > kept.created) {
                older.push(kept.id);
                newest[key] = entry;
            } else {
                older.push(entry.id);
            }
        }
        // Closed through the cards, as a dismissal is: each older card
        // slides out and then closes its own row.
        if (older.length > 0) {
            supersededIds = supersededIds.concat(older);
        }
    }
    // While the shell records the screen, the program that writes the video
    // announces its own steps. The pill shows them and stops the recording,
    // and the shell says itself where the video was saved.
    function dropRecorderNotices() {
        if (!ScreenRecorder.busy)
            return;
        for (let row = popupModel.rowCount() - 1; row >= 0; --row) {
            const index = popupModel.index(row, 0);
            if (popupModel.data(index, NotificationManager.Notifications.DesktopEntryRole) === "org.kde.spectacle")
                popupModel.close(index);
        }
    }
    property Connections popupCountWatcher: Connections {
        target: popupModel
        function onRowsInserted() {
            popups.refreshPopupCount();
            Qt.callLater(popups.dropRecorderNotices);
            Qt.callLater(popups.dropDuplicates);
        }
        function onRowsRemoved() { popups.refreshPopupCount(); }
        function onModelReset() { popups.refreshPopupCount(); }
        function onLayoutChanged() { popups.refreshPopupCount(); }
        function onCountChanged() { popups.refreshPopupCount(); }
    }

    property NotificationOpener opener: NotificationOpener {}

    property Instantiator surface: Instantiator {
        active: popups.popupCount > 0
        // The surface identifies the activation request (xdg-activation).
        onObjectAdded: (i, object) => popupModel.window = object
        delegate: Window {
            id: window

            LayerShell.Window.scope: "notification"
            // Above full-screen windows too, as banners are on macOS; Do Not
            // Disturb holds them back (ADR-0306).
            LayerShell.Window.layer: LayerShell.Window.LayerOverlay
            LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorRight
            LayerShell.Window.exclusionZone: 0
            LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone

            title: i18nc("@title:window", "Notifications")
            color: "transparent"
            // A banner follows the screen of this surface, as every popup
            // does (ShellPopup.screenScale): the same proportions wherever
            // the shell puts it.
            readonly property real bannerScale: Math.round(Math.min(1.3, Math.max(0.85,
                Math.min(Screen.width / 1920, Screen.height / 1080))) * 100) / 100
            readonly property int bannerWidth: Math.round(Tokens.size.notificationWidth * bannerScale)
            readonly property real hiddenBar: Settings.dockAutoHide ? Tokens.size.taskbarHeight + Tokens.size.taskbarEdgeGap : 0
            readonly property real clearTop: Settings.taskbarPosition === "top" ? hiddenBar : 0
            readonly property real clearRight: Settings.taskbarPosition === "right" ? hiddenBar : 0
            onClearTopChanged: ShellSurface.setLayerMargins(window, 0, clearTop, clearRight, 0)
            onClearRightChanged: ShellSurface.setLayerMargins(window, 0, clearTop, clearRight, 0)
            width: bannerWidth + popups.gap
            height: Math.max(1, column.implicitHeight + popups.gap)
            // Shown once the layer-shell properties above are in place:
            // shown at creation it was not painted until the next change.
            visible: false
            Component.onCompleted: {
                ShellSurface.setLayerMargins(window, 0, clearTop, clearRight, 0);
                visible = true;
                ScreenGuard.keepRole(window);
            }

            Column {
                id: column
                x: 0
                y: popups.gap
                width: window.bannerWidth
                spacing: Tokens.spacing.s

                Repeater {
                    model: popupModel

                    delegate: NotificationCard {
                        id: popupCard

                        required property var model
                        required property int index

                        notification: model
                        width: column.width
                        // A window created while the model announces its first
                        // row gets one delegate too many (the same insertion
                        // seen twice): a card without a row stays hidden.
                        visible: index >= 0 && index < popups.popupCount

                        function modelIndex() {
                            return popupModel.index(index, 0);
                        }

                        // An identical newer card replaced this one.
                        readonly property bool superseded: popups.supersededIds.indexOf(popupModel.data(popupModel.index(index, 0), NotificationManager.Notifications.IdRole)) >= 0
                        onSupersededChanged: if (superseded) leave(() => popupModel.close(modelIndex()))

                        // Motion (docs/beta1-spec.md 7.3): a card enters from
                        // the right, from blurred to sharp; it leaves sliding
                        // right and fading, and only then is it closed, so
                        // the cards below move up with the spring as it goes.
                        property real born: 0
                        Spring on born {
                            preset: Motion.snappy
                            reduced: Spring.Fade
                        }
                        property bool leaving: false
                        property var afterLeaving: null
                        function finishLeaving() {
                            if (leaving && born <= 0.02 && afterLeaving) {
                                const then = afterLeaving;
                                afterLeaving = null;
                                then();
                            }
                        }
                        function leave(then) {
                            if (leaving)
                                return;
                            leaving = true;
                            afterLeaving = then;
                            born = 0;
                            // A card that never entered has no motion to wait for.
                            Qt.callLater(finishLeaving);
                        }
                        onBornChanged: finishLeaving()
                        // The card enters once its surface is on screen: started
                        // at creation, the first frames of the motion happen
                        // before the compositor shows the new surface.
                        Connections {
                            target: popupCard.Window.window
                            enabled: popupCard.born === 0 && !popupCard.leaving
                            function onFrameSwapped() {
                                popupCard.born = 1;
                            }
                        }
                        // The entry normally starts on the first frame of the
                        // surface. When a card is added and its surface does not
                        // change size (an identical card replaced the older one
                        // at once) no frame follows, the card stayed at zero
                        // opacity and its row was never closed.
                        Timer {
                            interval: 150
                            running: popupCard.born === 0 && !popupCard.leaving
                            onTriggered: popupCard.born = 1
                        }
                        readonly property real haze: Motion.reduced || leaving ? 0 : Motion.bornBlur * Math.max(0, 1 - born)
                        opacity: leaving || Motion.reduced ? Math.max(0, Math.min(1, born)) : Math.min(1, Math.max(0, born) / Motion.bornOpaqueAt)
                        transform: Translate {
                            x: Motion.reduced ? 0 : (1 - popupCard.born) * (popupCard.leaving ? popupCard.width * 0.5 : Tokens.spacing.xxl * 2)
                        }
                        layer.enabled: haze > 0.05
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blurMax: 32
                            blur: popupCard.haze / 32
                            autoPaddingEnabled: true
                        }
                        // The column moves the cards up and down; the spring
                        // carries them there.
                        Spring on y {
                            preset: Motion.snappy
                        }

                        onDefaultActionRequested: leave(() => opener.open(popupModel, index, model, popupCard.Window.window))
                        onActionRequested: action => leave(() => opener.invoke(popupModel, modelIndex().row, action, popupCard.Window.window))
                        onCloseRequested: leave(() => popupModel.close(modelIndex()))

                        // Timeout from the notification (0: never, -1: default);
                        // critical notifications stay. Paused while hovered.
                        Timer {
                            readonly property int timeout: popupCard.model.timeout > 0 ? popupCard.model.timeout
                                : popupCard.model.timeout === 0 ? 0 : popups.defaultTimeout
                            interval: Math.max(1, timeout)
                            running: popupCard.visible && timeout > 0 && !popupCard.hovered
                                && popupCard.model.urgency !== NotificationManager.Notifications.CriticalUrgency
                            onTriggered: popupCard.leave(() => popupModel.expire(popupCard.modelIndex()))
                        }
                    }
                }
            }
        }
    }

    property NotificationManager.Settings settings: NotificationManager.Settings {
        id: notificationSettings
        live: true
    }

    // KDE refreshes its inhibition state as the minute changes. Refresh this
    // model's deadline binding too, so a timed DND period ends without another
    // settings change.
    property int inhibitionClock: 0
    property Timer inhibitionClockTimer: Timer {
        interval: 60000
        repeat: true
        running: true
        onTriggered: popups.inhibitionClock += 1
    }

    // Same rules as Plasma's popups: no expired or dismissed ones, nothing
    // added during Do Not Disturb, critical ones even then if configured.
    property NotificationManager.Notifications model: NotificationManager.Notifications {
        id: popupModel

        readonly property bool inhibited: {
            popups.inhibitionClock;
            return NotificationPopupPolicy.isInhibited(
                notificationSettings.notificationsInhibitedUntil
                    ? notificationSettings.notificationsInhibitedUntil.getTime() : NaN,
                Date.now(),
                notificationSettings.notificationsInhibitedByApplication,
                notificationSettings.screensMirrored,
                notificationSettings.inhibitNotificationsWhenScreensMirrored);
        }

        // Roughly the cards of a typical height that fit on the screen.
        limit: Math.max(1, Math.floor((ScreenGuard.primary ? ScreenGuard.primary.height : 1080) / (Tokens.size.tileHeight * 2)))
        showExpired: false
        showDismissed: false
        // Incoming notifications still enter the model so NotificationLog
        // records them. The model below only filters the popup presentation.
        showAddedDuringInhibition: false
        showJobs: false
        // Applications set to Silent or Blocked have no banner; while the screen
        // is locked, neither have those set to stay off the lock screen.
        blacklistedDesktopEntries: LockState.locked ? notificationSettings.popupBlacklistedApplications.concat(Settings.notificationsHiddenOnLockScreen)
                                                    : notificationSettings.popupBlacklistedApplications
        blacklistedNotifyRcNames: notificationSettings.popupBlacklistedServices
        whitelistedDesktopEntries: inhibited ? notificationSettings.doNotDisturbPopupWhitelistedApplications : []
        whitelistedNotifyRcNames: inhibited ? notificationSettings.doNotDisturbPopupWhitelistedServices : []
        sortMode: NotificationManager.Notifications.SortByTypeAndUrgency
        sortOrder: Qt.AscendingOrder
        groupMode: NotificationManager.Notifications.GroupDisabled
        urgencies: NotificationPopupPolicy.popupUrgencies(inhibited,
            notificationSettings.criticalPopupsInDoNotDisturbMode,
            notificationSettings.lowPriorityPopups,
            NotificationManager.Notifications.LowUrgency,
            NotificationManager.Notifications.NormalUrgency,
            NotificationManager.Notifications.CriticalUrgency)
    }
}
