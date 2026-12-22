/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

.pragma library

// Which window belongs to the application a notification came from.
//
// `tasks` is a list of { appId, launcher, startup, active }, the most
// recently used window first. Launchers and windows still starting are
// never a target. The notification names its application by desktop entry
// (the desktop-entry hint) and by name; windows by their app id, and the
// two do not always agree in case (Discord and discord) or in form
// (org.mozilla.Thunderbird and thunderbird), so the match goes from the
// strict to the loose and the first window of the strictest kind wins.

function plain(id) {
    return String(id || "").replace(/\.desktop$/, "");
}

function lastPart(id) {
    const parts = plain(id).toLowerCase().split(".");
    return parts[parts.length - 1];
}

// The position in `tasks` of the window to bring forward, or -1.
function find(tasks, desktopEntry, appName) {
    const entry = plain(desktopEntry);
    const name = String(appName || "").trim().toLowerCase();
    if (entry === "" && name === "")
        return -1;

    const tests = [];
    if (entry !== "") {
        tests.push(id => plain(id) === entry);
        tests.push(id => plain(id).toLowerCase() === entry.toLowerCase());
        tests.push(id => lastPart(id) === lastPart(entry) && lastPart(entry) !== "");
    } else {
        tests.push(id => plain(id).toLowerCase() === name);
    }
    for (const test of tests) {
        for (let i = 0; i < tasks.length; ++i) {
            const task = tasks[i];
            if (task.launcher || task.startup || !task.appId)
                continue;
            if (test(task.appId))
                return i;
        }
    }
    return -1;
}

// True when a window of that application is already the active one.
function isInFront(tasks, desktopEntry, appName) {
    const first = find(tasks, desktopEntry, appName);
    if (first < 0)
        return false;
    for (const task of tasks) {
        if (task.active && find([task], desktopEntry, appName) === 0)
            return true;
    }
    return false;
}
