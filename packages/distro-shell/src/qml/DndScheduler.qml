/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.notificationmanager as NotificationManager

import ShellPrivate

// Scheduled Do Not Disturb (Settings > Notifications): when a window of the
// schedule starts, Do Not Disturb is turned on until the window ends, the
// same inhibition the Control Center button sets (Plasma's own handling), so
// it behaves exactly like the manual one and can be turned off by hand. A
// window is applied once: turning Do Not Disturb off during it is respected.
QtObject {
    id: scheduler

    // The end of the window already applied, in milliseconds since the epoch.
    property double appliedEnd: 0

    function evaluate() {
        const now = new Date();
        const end = DndSchedule.activeEnd(now);
        if (isNaN(end.getTime())) {
            appliedEnd = 0;
        } else if (end.getTime() !== appliedEnd) {
            appliedEnd = end.getTime();
            const until = settings.notificationsInhibitedUntil;
            // A longer Do Not Disturb the user set stays.
            if (until === undefined || isNaN(until.getTime()) || until < end) {
                settings.notificationsInhibitedUntil = end;
                settings.save();
            }
        }
        const next = DndSchedule.nextChange(now);
        wake.interval = isNaN(next.getTime()) ? 60000 : Math.max(1000, Math.min(60000, next.getTime() - now.getTime() + 500));
    }

    property NotificationManager.Settings settings: NotificationManager.Settings {
        live: true
    }

    property Timer wake: Timer {
        running: DndSchedule.enabled
        repeat: true
        interval: 60000
        triggeredOnStart: true
        onTriggered: scheduler.evaluate()
    }

    property Connections changes: Connections {
        target: DndSchedule
        function onChanged() {
            // Turning the schedule off ends the Do Not Disturb it turned on.
            const until = scheduler.settings.notificationsInhibitedUntil;
            if (!DndSchedule.enabled && scheduler.appliedEnd !== 0 && until !== undefined && until.getTime() === scheduler.appliedEnd) {
                scheduler.settings.notificationsInhibitedUntil = undefined;
                scheduler.settings.save();
            }
            scheduler.appliedEnd = 0;
            scheduler.evaluate();
        }
    }
}
