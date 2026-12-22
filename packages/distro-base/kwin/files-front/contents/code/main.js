// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// "Show in folder" (ADR-0943). A browser, a chat or a download list asks Files
// to show a file (org.freedesktop.FileManager1 ShowItems, directly or through
// the portal's OpenDirectory) and the person expects to see it. KWin only
// raises a window of a program that is not the active one when the request
// comes with an activation token of the active program (KWin 6.3.6
// xdgactivationv1.cpp, activateSurface). Firefox's Downloads panel sends none,
// so KWin marks the Files window as asking for attention and leaves it
// behind. The person did ask for it, so a Files window that asks for
// attention is brought to the front here. Nothing else is touched: only
// windows of Files, only when KWin has refused them.
const filesClass = "org.kde.dolphin";

function front(window) {
    if (window.resourceClass === filesClass && window.demandsAttention && !window.active) {
        workspace.activeWindow = window;
    }
}

function watch(window) {
    if (window.resourceClass !== filesClass) {
        return;
    }
    window.demandsAttentionChanged.connect(function () {
        front(window);
    });
    front(window);
}

workspace.windowAdded.connect(watch);
workspace.windowList().forEach(watch);
