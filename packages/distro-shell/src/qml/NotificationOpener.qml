/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.notificationmanager as NotificationManager
import org.kde.taskmanager as TaskManager

import ShellPrivate

import "NotificationTarget.js" as Target

// Opens the application a notification came from, as Plasma does: the
// notification's default action when it has one (that is how chat apps
// open the right conversation), otherwise the application's window, or the
// application itself when it is not running.
//
// Two things bring the window to the front, so that it comes whether or not
// the application listens:
//  - every action is invoked with the surface that was clicked, so the
//    notification server hands the application an XDG activation token
//    (the ActivationToken signal, freedesktop notifications 1.3) that the
//    compositor honours when the application raises its own window;
//  - a moment after a default action, when no window of that application is
//    in front, the shell activates it itself. The compositor then also
//    unminimizes it and moves to its virtual desktop.
QtObject {
    id: opener

    // How long an application gets to raise itself before the shell does
    // it for it. The token takes a round trip to the compositor and the
    // action a second one to the application.
    property int settleDelay: 350

    property TaskManager.TasksModel tasks: TaskManager.TasksModel {
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortLastActivated
    }

    property string pendingEntry
    property string pendingName
    property Timer settle: Timer {
        interval: opener.settleDelay
        onTriggered: opener.activateApplication(opener.pendingEntry, opener.pendingName)
    }

    function canOpen(notification) {
        return notification.hasDefaultAction === true || (notification.desktopEntry || "") !== "";
    }

    // The windows as the matcher reads them, the last used first.
    function windows() {
        const list = [];
        for (let i = 0; i < tasks.count; ++i) {
            const taskIndex = tasks.index(i, 0);
            list.push({
                appId: tasks.data(taskIndex, TaskManager.AbstractTasksModel.AppId) || "",
                launcher: tasks.data(taskIndex, TaskManager.AbstractTasksModel.IsLauncher) === true,
                startup: tasks.data(taskIndex, TaskManager.AbstractTasksModel.IsStartup) === true,
                active: tasks.data(taskIndex, TaskManager.AbstractTasksModel.IsActive) === true,
                minimized: tasks.data(taskIndex, TaskManager.AbstractTasksModel.IsMinimized) === true
            });
        }
        return list;
    }

    // Brings the window of an application forward unless one is already
    // there. Returns whether the application has a window at all.
    function activateApplication(entry, name) {
        const list = windows();
        const position = Target.find(list, entry, name);
        const index = tasks.index(position, 0);
        if (position < 0)
            return false;
        // A window the application keeps minimized while it raises itself
        // (an application that ignores the activation token) is brought
        // forward by the compositor but stays minimized, so it is opened
        // again first: without this the window is activated and never seen.
        if (list[position].minimized && index >= 0)
            tasks.requestToggleMinimized(index);
        if (!Target.isInFront(list, entry, name))
            tasks.requestActivate(index);
        return true;
    }

    // The model gives the compositor the surface the request comes from.
    // It is one model shared by the banners, the history and the Island:
    // the surface set last is the one it keeps, and it forgets a surface
    // that has closed, so each click names its own.
    function bindWindow(model, window) {
        if (window && model.window !== window)
            model.window = window;
    }

    // Returns after the request is sent; the caller closes the card.
    function open(model, row, notification, window) {
        const index = model.index(row, 0);
        const entry = (notification.desktopEntry || "").replace(/\.desktop$/, "");
        const name = notification.applicationName || "";
        if (notification.hasDefaultAction === true && notification.expired !== true) {
            bindWindow(model, window);
            model.invokeDefaultAction(index, NotificationManager.Notifications.Close);
            pendingEntry = entry;
            pendingName = name;
            settle.restart();
            return;
        }
        if (entry !== "") {
            if (activateApplication(entry, name)) {
                model.close(index);
                return;
            }
            AppsModel.launch(entry + ".desktop");
        }
        model.close(index);
    }

    // An action button of a notification: the application gets the token
    // too, and the window stays where it is (the action may be "Mark as read").
    function invoke(model, row, action, window) {
        bindWindow(model, window);
        model.invokeAction(model.index(row, 0), action, NotificationManager.Notifications.Close);
    }
}
