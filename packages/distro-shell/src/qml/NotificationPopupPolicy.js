/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

.pragma library

// The notification server's inhibition flag covers application inhibitors.
// User-controlled Do Not Disturb is stored separately as a deadline.
function isInhibited(until, now, inhibitedByApplication, screensMirrored, inhibitWhenMirrored) {
    const deadline = Number(until);
    return (!isNaN(deadline) && deadline > now)
        || inhibitedByApplication
        || (screensMirrored && inhibitWhenMirrored);
}

function popupUrgencies(inhibited, criticalPopupsInDoNotDisturbMode, lowPriorityPopups,
                        lowUrgency, normalUrgency, criticalUrgency) {
    let urgencies = 0;
    if (!inhibited || criticalPopupsInDoNotDisturbMode) {
        urgencies |= criticalUrgency;
    }
    if (!inhibited) {
        urgencies |= normalUrgency;
        if (lowPriorityPopups) {
            urgencies |= lowUrgency;
        }
    }
    return urgencies;
}
