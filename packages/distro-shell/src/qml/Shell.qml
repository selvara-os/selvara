/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQml.Models
import QtQuick
import QtQuick.Window

import org.kde.taskmanager as TaskManager

import org.@DISTRO_ID@.design

import ShellPrivate

// Root of the shell: owns every surface.
QtObject {
    id: shell

    // Instantiate less frequently used panels on first request and keep
    // them thereafter. This avoids startup work without changing repeated
    // opening, retained state or ScreenGuard's window lifetime.
    component DeferredSurface: QtObject {
        required property Component factory
        property Window surface: null

        function get() {
            if (!surface)
                surface = factory.createObject(this);
            return surface;
        }
    }

    // A panel opens on the screen of the bar it was opened from (ADR-0225),
    // beside the button that asked for it.
    function show(popup, source) {
        if (!popup)
            return;
        popup.moveTo(source);
        popup.setTrigger(source);
        popup.toggle();
    }

    // The logo opens the App menu, or the launcher or Spotlight as chosen in
    // Settings > Taskbar.
    function openFromLogo(source) {
        if (Settings.taskbarLogoOpens === "launcher") {
            Settings.launcherStyle === "search" ? spotlight.toggle() : launcher.toggle();
        } else if (Settings.taskbarLogoOpens === "spotlight") {
            spotlight.toggle();
        } else {
            show(appMenu, source);
        }
    }
    readonly property bool logoOpen: Settings.taskbarLogoOpens === "launcher" ? (launcher.opened || (Settings.launcherStyle === "search" && spotlight.opened))
        : Settings.taskbarLogoOpens === "spotlight" ? spotlight.opened : appMenu.opened
    function connectTaskbar(bar) {
        bar.logoRequested.connect(source => shell.openFromLogo(source));
        bar.activityRequested.connect(source => shell.activityPopover.openFor(source));
        bar.clipboardRequested.connect(source => shell.show(shell.clipboardPanel.get(), source));
        // The Bluetooth icon of the status capsule opens the Control Center
        // on its Bluetooth page (the same panel as Network and Sound), and a
        // second click on it closes the panel again.
        bar.bluetoothRequested.connect(source => {
            const center = shell.controlCenter;
            if (!center)
                return;
            if (center.opened && center.page === "bluetooth") {
                shell.show(center, source);
                return;
            }
            if (!center.opened)
                shell.show(center, source);
            Qt.callLater(() => center.openPage("bluetooth"));
        });
        bar.controlCenterRequested.connect(source => shell.show(shell.controlCenter, source));
        bar.taskbarMenuRequested.connect((dockWindow, x, y) => shell.taskbarMenu.get()?.openAt(dockWindow, x, y));
        bar.trayRequested.connect(source => shell.trayGrid.get()?.openFor(source));
        bar.widgetRequested.connect((source, widgetId) => shell.widgetPopover.get()?.openFor(source, widgetId));
        bar.widgetOverflowRequested.connect((source, widgetIds) => shell.widgetPopover.get()?.openOverflow(source, widgetIds));
        bar.notificationsRequested.connect(source => shell.show(shell.notificationHistory, source));
    }

    property TaskbarAppMenu appMenu: TaskbarAppMenu {
        onSearchRequested: text => shell.spotlight.openWith(text)
        onAllAppsRequested: Settings.launcherStyle === "search" ? shell.spotlight.toggle() : shell.launcher.toggle()
        onPowerRequested: source => shell.powerMenu.openFrom(source)
    }
    property TaskbarActivityPopover activityPopover: TaskbarActivityPopover {
        tasksModel: shell.dock.tasksModel
        onMixerRequested: source => shell.show(shell.soundPanel, source)
    }
    property DeferredSurface widgetPopover: DeferredSurface {
        factory: TaskbarWidgetPopover {
            limits: shell.activityPopover
        }
    }
    property DeferredSurface taskbarMenu: DeferredSurface {
        factory: TaskbarMenu {}
    }
    property DeferredSurface trayGrid: DeferredSurface {
        factory: TaskbarTrayGrid {}
    }
    // Meta+Alt+I: the controls of the live activities, when there are any.
    property Connections activitiesShortcut: Connections {
        target: IslandService
        function onIslandToggleRequested() {
            if (shell.activityPopover.opened)
                shell.activityPopover.close();
            else if (shell.dock.activityPill.hasActivities)
                shell.activityPopover.openFor(shell.dock.activityPill);
        }
    }

    // Scheduled Do Not Disturb (Settings > Notifications).
    property DndScheduler dndScheduler: DndScheduler {}

    // One wallpaper surface per screen.
    property Instantiator wallpapers: Instantiator {
        model: ScreenGuard.screens
        delegate: Wallpaper {
            required property var modelData
            targetScreen: modelData
            onActiveChanged: shell.updateDesktopActive()
        }
    }
    // The desktop itself has the keyboard (a click on the wallpaper).
    property bool desktopActive: false
    function updateDesktopActive() {
        let active = false;
        for (let i = 0; i < wallpapers.count; ++i)
            active = active || wallpapers.objectAt(i).active;
        desktopActive = active;
        if (active)
            dock.actionTask = null;
    }

    // On the other screens, when the taskbar goes on every screen
    // (ADR-0225): the same bar, opening the same panels.
    property Instantiator otherTaskbars: Instantiator {
        model: Settings.panelsOnAllScreens ? ScreenGuard.screens.slice(1) : []
        delegate: Dock {
            required property var modelData
            targetScreen: modelData
            logoOpen: shell.logoOpen
            onLauncherRequested: Settings.launcherStyle === "search" ? shell.spotlight.toggle() : shell.launcher.toggle()
            Component.onCompleted: shell.connectTaskbar(this)
        }
    }

    // With one screen and a full-screen application in front, the numbers of
    // the bar and of the widgets are behind it: they are not read.
    readonly property bool coveredByFullScreen: Qt.application.screens.length === 1 && shell.dock !== null && shell.dock.fullScreenFront
    onCoveredByFullScreenChanged: SystemStats.setCovered(coveredByFullScreen)

    // The power button of the App menu: Sleep, Restart, Shut Down, Lock
    // Screen and Log Out, by the button.
    property PowerMenu powerMenu: PowerMenu {
        onConfirmRequested: kind => shell.sessionDialog.ask(kind)
        onOtherSystemRequested: (systemId, name) => shell.confirmDialog.askOtherSystem(systemId, name)
    }
    // The power menu stands over the App menu: whichever way it closes (an
    // item, a click outside, Escape) the App menu closes with it.
    property Connections powerMenuClosing: Connections {
        target: shell.powerMenu
        function onOpenedChanged() {
            if (!shell.powerMenu.opened)
                shell.appMenu.close();
        }
    }
    // One panel at a time: whichever way one of these opens (a click, a key,
    // a gesture), the others close, so they never stand over one another.
    readonly property var mainPanels: [appMenu, launcher, spotlight, actionsMenu, controlCenter, notificationHistory]
    function closeOtherPanels(opening) {
        for (const panel of mainPanels.concat([powerMenu, clipboardPanel.surface, emojiPanel.surface])) {
            if (panel && panel !== opening && panel.opened)
                panel.close();
        }
    }
    property Instantiator onePanel: Instantiator {
        model: shell.mainPanels
        delegate: Connections {
            required property var modelData
            target: modelData
            function onOpenedChanged() {
                if (modelData.opened)
                    shell.closeOtherPanels(modelData);
            }
        }
    }
    // Search and the Actions menu ask for the same confirmation.
    property Connections otherSystemRequests: Connections {
        target: OtherSystems
        function onRestartRequested(systemId, name) {
            shell.confirmDialog.askOtherSystem(systemId, name);
        }
    }

    // The Actions menu, opened with Super+A (ADR-0461).
    property ActionsMenu actionsMenu: ActionsMenu {}
    // What the actions act on (the focused window and its application),
    // taken before the menu or a shortcut takes the keyboard.
    function refreshActionTarget() {
        const task = dock.actionTask;
        const valid = !desktopActive && task !== null && task.valid;
        const appId = valid ? String(dock.tasksModel.data(task, TaskManager.AbstractTasksModel.AppId) || "") : "";
        Actions.setWindowTarget(valid ? String(dock.tasksModel.data(task, Qt.DisplayRole) || "") : "",
                                valid ? AppsModel.appName(appId, dock.tasksModel.data(task, TaskManager.AbstractTasksModel.AppName) || "") : "",
                                appId);
    }
    // A shortcut of the actions asks what is in front before it acts.
    property Connections actionsTarget: Connections {
        target: Actions
        function onTargetNeeded() {
            shell.refreshActionTarget();
        }
    }

    // Restart, Shut Down and Log Out ask with a minute to change one's
    // mind; restarting into another system with the plain question.
    property SessionDialog sessionDialog: SessionDialog {}
    property ConfirmDialog confirmDialog: ConfirmDialog {}

    property ForceQuitPanel forceQuit: ForceQuitPanel {}
    // Ctrl+Alt+Esc, and by itself when memory runs low.
    property Connections forceQuitRequests: Connections {
        target: MemoryGuard
        function onForceQuitRequested() {
            if (shell.forceQuit.opened) {
                shell.forceQuit.close();
            } else {
                shell.forceQuit.open();
            }
        }
        function onLowMemoryWarning() {
            shell.forceQuit.openAutomatically();
        }
    }

    property DeferredSurface bluetoothPanel: DeferredSurface {
        factory: BluetoothPanel {}
    }

    property SoundPanel soundPanel: SoundPanel {}

    property DeferredSurface clipboardPanel: DeferredSurface {
        factory: ClipboardPanel {}
    }
    property DeferredSurface emojiPanel: DeferredSurface {
        factory: EmojiPanel {}
    }
    // Super+. runs the system's emoji command, which asks for ours.
    property Connections emojiRequests: Connections {
        target: EmojiModel
        function onToggleRequested() {
            shell.emojiPanel.get()?.toggle();
        }
    }

    // The lock screen shows the desktop's picture (ADR-0148).
    readonly property url lockScreenWallpaper: Settings.wallpaper.length > 0 && Settings.wallpaperMatchTheme !== undefined && Settings.wallpaperDarkVariant !== undefined
                                               ? Settings.wallpaperImage(3840, 2160, Tokens.dark) : ""
    onLockScreenWallpaperChanged: Settings.setLockScreenWallpaper(lockScreenWallpaper, Settings.wallpaperFillMode)
    Component.onCompleted: Settings.setLockScreenWallpaper(lockScreenWallpaper, Settings.wallpaperFillMode)
    property Connections lockScreenFillMode: Connections {
        target: Settings
        function onWallpaperChanged() {
            Settings.setLockScreenWallpaper(shell.lockScreenWallpaper, Settings.wallpaperFillMode);
        }
    }

    // The clipboard history skips excluded applications while they are active.
    property Binding clipboardActiveApp: Binding {
        target: ClipboardHistory
        property: "activeApp"
        value: shell.dock.activeAppId
    }

    property NotificationPopups notificationPopups: NotificationPopups {}

    property NotificationHistory notificationHistory: NotificationHistory {}

    property ControlCenter controlCenter: ControlCenter {}

    property Launcher launcher: Launcher {
        dockIconX: shell.dock.launcherIconX
        dockIconY: shell.dock.launcherIconY
        dockEdge: shell.dock.edge
        dockSpace: shell.dock.footprint
        onPinRequested: (desktopId, screenX, screenY) => shell.dock.pinAt(desktopId, screenX, screenY)
    }

    property Spotlight spotlight: Spotlight {}

    // Meta+Shift+S: the shape of a screenshot, then the thumbnail.
    property DeferredSurface screenshotBar: DeferredSurface {
        factory: ScreenshotBar {}
    }
    property DeferredSurface screenshotPreview: DeferredSurface {
        factory: ScreenshotPreview {}
    }
    property Connections screenshots: Connections {
        target: Screenshot
        function onBarRequested() {
            shell.screenshotBar.get()?.toggle();
        }
        function onCaptured(file) {
            ClipboardHistory.copyImageFile(file);
            shell.screenshotPreview.get()?.show(file);
        }
    }

    property Connections spotlightShortcut: Connections {
        target: SpotlightEngine
        function onToggleRequested() {
            shell.spotlight.toggle();
        }
    }

    // The Super key pressed and released on its own does what the user
    // chose in Settings > Keyboard (KWin calls SuperKey.activate()).
    // Where the active window is: apps cannot know it on Wayland, and Quick
    // Look grows out of the icon selected in Files (activewindow.h).
    property TaskManager.TasksModel activeWindowTasks: TaskManager.TasksModel {
        groupMode: TaskManager.TasksModel.GroupDisabled
        function publish() {
            const index = activeTask;
            if (!index.valid) {
                ActiveWindow.pid = 0;
                return;
            }
            ActiveWindow.geometry = data(index, TaskManager.AbstractTasksModel.Geometry);
            ActiveWindow.pid = data(index, TaskManager.AbstractTasksModel.AppPid) || 0;
        }
        onActiveTaskChanged: publish()
        onDataChanged: (topLeft, bottomRight) => {
            if (activeTask.valid && topLeft.row <= activeTask.row && bottomRight.row >= activeTask.row) {
                publish();
            }
        }
    }

    property Connections superKey: Connections {
        target: SuperKey
        function onSearchRequested() {
            shell.spotlight.toggle();
        }
        // The App menu is the Start menu. It has no button to open from
        // here, so it opens at the top of the main screen. Nothing opens
        // from the Super key while the screen is locked.
        function onStartMenuRequested() {
            if (!LockState.locked)
                shell.appMenu.toggle();
        }
        function onApplicationsRequested() {
            Settings.launcherStyle === "search" ? shell.spotlight.toggle() : shell.launcher.toggle();
        }
        function onAppRequested(desktopId) {
            SessionControl.launch(desktopId);
        }
    }

    // Super+1 to Super+9 open or raise the application at that place in
    // the taskbar.
    property Connections dockShortcuts: Connections {
        target: DockShortcuts
        function onActivated(position) {
            shell.dock.openOrRaiseAt(position);
        }
        // Super+V: the clipboard history, from the top centre of the panel
        // as no button was clicked.
        function onClipboardRequested() {
            shell.clipboardPanel.get()?.toggle();
        }
    }

    // Selvara Glass keeps text readable over the wallpaper behind it.
    property Binding glassBackdrop: Binding {
        target: Appearance
        property: "backdropLuminance"
        value: Settings.wallpaper.length > 0 && Settings.wallpaperMatchTheme !== undefined && Settings.wallpaperDarkVariant !== undefined
               ? Settings.imageLuminance(Settings.wallpaperImage(1920, 1080, Tokens.dark)) : 0.1
    }

    // The taskbar layout follows the Size slider: its default size is the
    // slider's default of 60, a bigger or smaller one scales the bar, its
    // icons and its status items together. Every step of the slider (24 to
    // 128) changes something: 24 is 0.6 of the default, 128 is 1.5.
    property Binding taskbarScale: Binding {
        target: Tokens
        property: "taskbarScale"
        value: Settings.dockIconSize <= 60 ? 0.6 + 0.4 * (Math.max(24, Settings.dockIconSize) - 24) / 36
                                           : 1 + 0.5 * (Math.min(128, Settings.dockIconSize) - 60) / 68
    }

    // Do Not Disturb, the radios and the theme announce their changes.
    property SystemEvents systemEvents: SystemEvents {}

    property Dock dock: Dock {
        primary: true
        logoOpen: shell.logoOpen
        Component.onCompleted: shell.connectTaskbar(this)
        // The launcher style "search" opens the application grid under the
        // search field (ADR-0220).
        onLauncherRequested: Settings.launcherStyle === "search" ? shell.spotlight.toggle() : shell.launcher.toggle()
        // Under the full-screen launcher the bar shows the same blurred
        // wallpaper, so the picture continues behind it (ADR-0176).
        launcherBackdrop: shell.launcher.fullScreen && shell.launcher.opened
        launcherProgress: shell.launcher.fullScreen ? shell.launcher.progress : 0
        // The launcher dims its picture behind an open folder; the bar's
        // part of the picture dims with it.
        launcherDimmed: shell.launcher.fullScreen && shell.launcher.opened && shell.launcher.openFolder >= 0
    }
}
