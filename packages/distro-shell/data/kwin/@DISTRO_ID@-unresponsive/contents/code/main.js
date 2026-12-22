// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
// Relays Window::unresponsive of every window to the shell, which shows
// "Not responding" in the memory window. Nothing else is read or changed.
const service = "org.@DISTRO_ID@.Shell";
const path = "/Unresponsive";
const iface = "org.@DISTRO_ID@.Shell.Unresponsive";

function relay(window) {
    callDBus(service, path, iface, "set", String(window.internalId), window.pid, window.unresponsive === true);
}

function watch(window) {
    if (window.unresponsiveChanged === undefined) {
        return;
    }
    window.unresponsiveChanged.connect(function () {
        relay(window);
    });
    if (window.unresponsive === true) {
        relay(window);
    }
}

workspace.windowAdded.connect(watch);
workspace.windowRemoved.connect(function (window) {
    callDBus(service, path, iface, "set", String(window.internalId), window.pid, false);
});
workspace.windowList().forEach(watch);
