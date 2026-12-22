// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQml

// The words for the rings' data: why a ring was made, its date.
QtObject {
    function kind(kind) {
        switch (kind) {
        case "update":
            return i18nc("@info why a ring was made", "Before an update");
        case "apps":
            return i18nc("@info why a ring was made", "Before installing or removing apps");
        case "driver":
            return i18nc("@info why a ring was made", "Before installing a driver");
        case "way-back":
            return i18nc("@info why a ring was made", "Before going back");
        default:
            return i18nc("@info why a ring was made", "Made by you");
        }
    }
    function day(time) {
        return time ? time.toLocaleDateString(Qt.locale(), Locale.LongFormat) : "";
    }
    function clock(time) {
        return time ? time.toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : "";
    }
    // "15 November 2026, 14:02"-like, in the user's language.
    function when(time) {
        return time ? i18nc("@info %1 is a date, %2 a time of day", "%1, %2", time.toLocaleDateString(Qt.locale(), Locale.ShortFormat), clock(time)) : "";
    }
    function describe(ring) {
        if (!ring)
            return "";
        return i18nc("@info accessible: %1 why the ring was made, %2 its date and time", "%1, %2", kind(ring.kind), when(ring.time));
    }
    function list(names) {
        return names.join(i18nc("@info separator between the names of apps", ", "));
    }
}
