/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects
import "SoundMarkPolicy.js" as SoundMarkPolicy

import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

import org.@DISTRO_ID@.design

import ShellPrivate

// One application in the taskbar: a pinned launcher, a starting application
// or a running application with one or more windows. A button with a soft
// ground under the pointer and for the focused application, a small dot
// between the icon and the screen's edge under a running one and a long
// green one for the focused one.
Item {
    id: task

    required property int index
    required property var model

    required property var tasksModel
    required property int cellSize
    required property int iconSize
    required property QtObject motion
    // Magnification factor set by the bar (1 = normal size).
    property real zoom: 1
    // The magnification the icon pictures are drawn for: 1 at rest, the
    // largest one while the bar magnifies (set by the bar).
    property real renderZoom: 1
    // The edge of the screen the bar is on (Dock.qml): the icon keeps to the
    // edge and grows, lifts and opens its menu away from it.
    property string edge: "bottom"
    readonly property bool vertical: edge === "left" || edge === "right"
    property bool showFocus: false
    // What the application is doing (Dock.qml's activities): its progress,
    // 0 to 1 or -1, its count and its status text; null when idle.
    property var activity: null
    // Where in the bar's footer the next minimized window's tile appears
    // (Dock.qml), or -1: windows then minimize into this icon.
    property real tileOffset: -1
    // The bar, which tells KWin where windows minimise to
    // (Dock.publishMinimizeTarget), the centre of this icon and of the next
    // tile along the bar at rest, and the bar's layout at rest: any change
    // tells KWin again.
    property QtObject dockWindow: null
    property real restAlong: 0
    property real tileAlong: 0
    property string restLayout: ""
    onTileOffsetChanged: geometryTimer.restart()
    onRestAlongChanged: geometryTimer.restart()
    onTileAlongChanged: geometryTimer.restart()
    onRestLayoutChanged: geometryTimer.restart()
    // The windows of the application that was in front most recently
    // (the bar tells: a click gives the bar the keyboard).
    property var frontWindows: []
    readonly property bool wasInFront: {
        for (const window of winIds) {
            if (frontWindows.indexOf(window) >= 0) {
                return true;
            }
        }
        return false;
    }

    readonly property bool hovered: hoverHandler.hovered
    readonly property string appName: AppsModel.appName(model.AppId || "", model.AppName || model.display || "")
    readonly property bool running: !model.IsLauncher && !model.IsStartup
    readonly property string desktopId: (model.AppId || "").replace(/\.desktop$/, "")
    readonly property var winIds: model.WinIdList || []
    // The icon in this item's coordinates, for the label beside it.
    readonly property rect iconBox: Qt.rect(iconSlot.x, iconSlot.y, iconSlot.width, iconSlot.height)
    readonly property string launcherUrl: model.LauncherUrlWithoutIcon ? model.LauncherUrlWithoutIcon.toString() : ""
    readonly property bool pinned: tasksModel.launcherList.length >= 0 && launcherUrl.length > 0
        && tasksModel.launcherPosition(launcherUrl) >= 0
    // Only the urgency and the progress of the Unity LauncherEntry are
    // used; counts are not shown on the icon.
    readonly property var badge: UnityBadges.revision >= 0 && model.AppId ? UnityBadges.badge(model.AppId) : ({})

    // Whisper (ADR-0475): the sound of this application. The streams of
    // sound that belong to it are found by AppAudio (the id, the control
    // group or the process); the level shows in the bar's pill above the
    // icon and the mark on the icon says that sound is playing.
    readonly property string soundId: model.AppId || ""
    readonly property bool soundPlaying: AppAudio.revision >= 0 && soundId.length > 0 && AppAudio.playing(soundId)
    readonly property bool soundControl: AppAudio.revision >= 0 && soundId.length > 0 && AppAudio.controllable(soundId)
    readonly property bool soundMuted: (soundPlaying || soundControl) && AppAudio.levelRevision >= 0 && AppAudio.muted(soundId)
    property bool soundMarkShown: false
    function updateSoundMark() {
        if (!running && !soundPlaying && soundMarkShown) {
            soundGoneTimer.restart();
            return;
        }
        soundGoneTimer.stop();
        const state = SoundMarkPolicy.playbackChanged(soundPlaying, running, soundMarkShown, soundMarkTimer.running);
        if (state.stopTimer) {
            soundMarkTimer.stop();
        }
        if (state.startTimer) {
            soundMarkTimer.start();
        }
        soundMarkShown = state.shown;
    }
    onSoundPlayingChanged: updateSoundMark()
    Timer {
        id: soundMarkTimer
        // The mark goes soon after the sound.
        interval: 3000
        onTriggered: task.soundMarkShown = SoundMarkPolicy.expired()
    }
    // A task can read as not running for a moment while the bar groups its
    // windows again: the mark goes only if that lasts, and comes back with
    // the sound.
    Timer {
        id: soundGoneTimer
        interval: 1500
        onTriggered: if (!task.running) {
            soundMarkTimer.stop();
            task.soundMarkShown = false;
        }
    }
    // The wheel or the middle button changed the sound: the bar shows the level.
    signal soundAdjusted()

    readonly property real cellWidth: Math.round(cellSize * zoom)

    width: vertical ? cellSize : cellWidth
    height: vertical ? Math.round(cellSize * zoom) : cellSize

    // The Store's icon tells that apps have an update (Nightly 3, item 8):
    // the one place app updates show in the bar.
    readonly property bool hasAppUpdates: String(model.AppId).replace(/\.desktop$/, "") === "@DISTRO_ID@-store" && UpdatesStatus.appCount > 0

    Accessible.role: Accessible.Button
    Accessible.name: appName
    Accessible.description: {
        const parts = [];
        if (hasAppUpdates) {
            parts.push(i18nc("@info:whatsthis state of a dock item", "Apps have updates"));
        }
        if (running) {
            parts.push(i18nc("@info:whatsthis state of a dock item", "Running"));
        }
        if (activity && activity.status) {
            parts.push(activity.status);
        }
        if (activity && activity.progress >= 0) {
            parts.push(i18nc("@info:whatsthis state of a dock item, %1 is a percentage", "%1% done", Math.round(activity.progress * 100)));
        }
        if (soundPlaying) {
            parts.push(soundMuted ? i18nc("@info:whatsthis state of a dock item", "Sound is muted") : i18nc("@info:whatsthis state of a dock item", "Playing sound"));
        }
        return parts.join(", ");
    }
    Accessible.onPressAction: activate()

    function modelIndex(child) {
        return child === undefined ? tasksModel.makeModelIndex(index) : tasksModel.makeModelIndex(index, child);
    }

    // A click opens an application that is not running, brings a running
    // one to the front (restoring it when it is minimised) and, on the one
    // already in front, minimises it; another click brings it back
    // (ADR-0345). With several windows the click on the application in
    // front minimises them all, and the next one restores them.
    function activate() {
        if (ShellSurface.tracing) {
            ShellSurface.trace("dock click " + model.AppId + " launcher=" + model.IsLauncher + " starting=" + model.IsStartup
                + " group=" + model.IsGroupParent + " active=" + model.IsActive + " minimized=" + model.IsMinimized
                + " wasInFront=" + wasInFront);
        }
        // A pinned application starts on the graphics card chosen for it
        // (ADR-0313); the task model starts it only when that fails.
        if (model.IsLauncher && AppsModel.launch(String(model.LauncherUrlWithoutIcon || "")))
            return;
        if (model.IsLauncher || model.IsStartup) {
            tasksModel.requestActivate(modelIndex());
            return;
        }
        // In front: active, or active until this click gave the bar the
        // keyboard.
        const inFront = model.IsActive || (!model.IsMinimized && wasInFront);
        if (!model.IsGroupParent) {
            if (inFront) {
                tasksModel.requestToggleMinimized(modelIndex());
            } else {
                activateWindow(-1);
            }
            return;
        }
        if (inFront) {
            for (let child = 0; child < model.ChildCount; ++child) {
                const window = modelIndex(child);
                if (!tasksModel.data(window, TaskManager.AbstractTasksModel.IsMinimized)) {
                    tasksModel.requestToggleMinimized(window);
                }
            }
            return;
        }
        const top = topmostWindow();
        for (let child = 0; child < model.ChildCount; ++child) {
            const window = modelIndex(child);
            if (child !== top && tasksModel.data(window, TaskManager.AbstractTasksModel.IsMinimized)) {
                tasksModel.requestToggleMinimized(window);
            }
        }
        activateWindow(top);
    }

    // Super+number (Nightly 2): starts the application when it is not
    // running, otherwise brings it to the front, restoring its minimised
    // windows' topmost one. Unlike a click, it never minimises.
    function openOrRaise() {
        if (model.IsLauncher && AppsModel.launch(String(model.LauncherUrlWithoutIcon || "")))
            return;
        if (model.IsLauncher || model.IsStartup) {
            tasksModel.requestActivate(modelIndex());
            return;
        }
        activateWindow(model.IsGroupParent ? topmostWindow() : -1);
    }

    // Activates one window: a child of a group, or the task itself (-1).
    function activateWindow(child) {
        const target = child >= 0 ? modelIndex(child) : modelIndex();
        if (tasksModel.data(target, TaskManager.AbstractTasksModel.IsMinimized)) {
            tasksModel.requestToggleMinimized(target);
        }
        tasksModel.requestActivate(target);
    }

    // Activating a group parent does nothing, so pick its window that is
    // highest in the stacking order.
    function topmostWindow() {
        let best = 0;
        let bestOrder = -1;
        for (let child = 0; child < model.ChildCount; ++child) {
            const order = tasksModel.data(modelIndex(child), TaskManager.AbstractTasksModel.StackingOrder);
            if (order > bestOrder) {
                best = child;
                bestOrder = order;
            }
        }
        return best;
    }

    // Title of one window of this task, for the previews.
    function windowTitle(position) {
        if (model.IsGroupParent) {
            return tasksModel.data(modelIndex(position), Qt.DisplayRole) || appName;
        }
        return model.display || appName;
    }

    // The bar shows the menu (DockMenu.qml) with these rows, and closes
    // it when a drag begins.
    signal menuRequested(var rows)
    signal menuCloseRequested()

    function closeMenu() {
        menuCloseRequested();
    }

    // Open, or New Window for a running application; keep in the bar; Add to
    // Desktop; the options (open at login, show in Files); the sound
    // rows when the application has sound (Whisper); Quit for a running one
    // (docs/beta1-spec.md 2.1, ADR-0438).
    function openMenu() {
        const id = model.AppId || "";
        const pinnedNow = pinned;
        // The installed application behind the icon: the pinned one, or the
        // windows' own (a window of no installed application has none).
        const shortcutId = [launcherUrl.startsWith("applications:") ? launcherUrl : "", id]
            .find(candidate => DesktopShortcuts.canAddApplication(candidate)) || "";
        const rows = [
            {
                text: running ? i18nc("@action:inmenu", "New Window") : i18nc("@action:inmenu", "Open"),
                run: () => running ? tasksModel.requestNewInstance(modelIndex()) : AppsModel.launch(launcherUrl),
                enabled: running || launcherUrl.length > 0,
            },
            {
                // On a computer with two graphics cards (docs/beta1-spec.md 19).
                text: i18nc("@action:inmenu", "Open with Dedicated Graphics"),
                visible: launcherUrl.length > 0 && AppsModel.hasDedicatedGpu(),
                run: () => AppsModel.launchOnDedicatedGpu(launcherUrl),
            },
            { kind: "separator" },
            {
                text: pinnedNow ? i18nc("@action:inmenu", "Unpin from taskbar") : i18nc("@action:inmenu", "Pin to taskbar"),
                enabled: launcherUrl.length > 0,
                run: () => pinnedNow ? tasksModel.requestRemoveLauncher(model.LauncherUrlWithoutIcon) : tasksModel.requestAddLauncher(model.LauncherUrlWithoutIcon),
            },
            {
                text: i18nc("@action:inmenu puts a link to an application or file on the desktop", "Add to Desktop"),
                visible: shortcutId.length > 0,
                run: () => DesktopShortcuts.addApplication(shortcutId),
            },
            {
                text: i18nc("@action:inmenu submenu of a dock icon", "Options"),
                children: [
                    {
                        text: i18nc("@action:inmenu", "Open at Login"),
                        checkable: true,
                        checked: SessionControl.autostartEnabled(id),
                        enabled: id.length > 0,
                        run: () => SessionControl.setAutostart(id, !SessionControl.autostartEnabled(id)),
                    },
                    {
                        text: i18nc("@action:inmenu", "Show in Files"),
                        visible: SessionControl.canShowInFiles(id),
                        run: () => SessionControl.showInFiles(id),
                    },
                ],
            },
        ];
        if (soundControl) {
            for (const row of whisperRows.build({
                volume: AppAudio.volume(soundId),
                muted: AppAudio.muted(soundId),
                automatic: AppAudio.automaticOutput(soundId),
                outputs: AppAudio.outputs(soundId),
            }, {
                setVolume: percent => AppAudio.setVolume(soundId, percent),
                toggleMute: () => AppAudio.toggleMute(soundId),
                useAutomatic: () => AppAudio.useAutomaticOutput(soundId),
                setOutput: sink => AppAudio.setOutput(soundId, sink),
            })) {
                rows.push(row);
            }
        }
        if (running) {
            rows.push({ kind: "separator" });
            rows.push({ text: i18nc("@action:inmenu", "Quit"), run: () => tasksModel.requestClose(modelIndex()) });
        }
        menuRequested(rows);
    }

    WhisperRows {
        id: whisperRows
    }

    // The processes of this application's windows, for AppAudio to tell
    // which stream of sound is this application's.
    function soundProcesses() {
        const pids = [];
        if (model.IsGroupParent) {
            for (let child = 0; child < model.ChildCount; ++child) {
                pids.push(tasksModel.data(modelIndex(child), TaskManager.AbstractTasksModel.AppPid));
            }
        } else if (running) {
            pids.push(model.AppPid);
        }
        return pids.filter(pid => pid > 1);
    }
    property string soundRegistered: ""
    function registerSound() {
        if (soundRegistered.length > 0 && soundRegistered !== soundId) {
            AppAudio.removeTask(soundRegistered, task);
        }
        soundRegistered = soundId;
        if (soundId.length > 0) {
            AppAudio.setTask(soundId, appName, soundProcesses(), task);
        }
    }
    onSoundIdChanged: {
        soundMarkTimer.stop();
        soundMarkShown = false;
        registerSound();
        updateSoundMark();
    }
    onAppNameChanged: registerSound()

    // Tell the compositor where this application sits, so minimizing its
    // windows animates into its icon in the bar, or into the place of the
    // next tile when minimized windows get tiles of their own.
    function publishGeometry() {
        if (!running || !dockWindow) {
            return;
        }
        // A window that is already minimized has its own tile, which tells
        // KWin where it is.
        const tiled = tileOffset >= 0;
        const along = tiled ? tileAlong : restAlong;
        if (!(tiled && model.IsMinimized && !model.IsGroupParent)) {
            dockWindow.publishMinimizeTarget(tasksModel, modelIndex(), along);
        }
        for (let child = 0; child < model.ChildCount; ++child) {
            const window = modelIndex(child);
            if (!(tiled && tasksModel.data(window, TaskManager.AbstractTasksModel.IsMinimized))) {
                dockWindow.publishMinimizeTarget(tasksModel, window, along);
            }
        }
    }

    // A window that joins an application already in the bar minimises
    // into the same icon.
    onWinIdsChanged: {
        geometryTimer.restart();
        registerSound();
    }
    // The bar's recent applications remember what was opened (ADR-0188).
    function noteOpened() {
        if (running && model.AppId) {
            Settings.noteOpened(model.AppId);
        }
    }
    onRunningChanged: {
        geometryTimer.restart();
        noteOpened();
        updateSoundMark();
    }
    Component.onCompleted: {
        geometryTimer.restart();
        noteOpened();
        registerSound();
        updateSoundMark();
    }
    Component.onDestruction: {
        if (lifted)
            dockWindow.abandonReorder();
        if (soundRegistered.length > 0) {
            AppAudio.removeTask(soundRegistered, task);
        }
    }

    Keys.onMenuPressed: openMenu()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
            task.openMenu();
            event.accepted = true;
        }
    }

    // Once per change of the model and the layout, after both settle.
    Timer {
        id: geometryTimer
        interval: 0
        onTriggered: task.publishGeometry()
    }

    HoverHandler {
        id: hoverHandler
    }

    TapHandler {
        id: tapHandler
        acceptedButtons: Qt.LeftButton
        onTapped: task.activate()
    }

    // Dragging (docs/beta1-spec.md 8.5, ADR-0914): the icon lifts and follows
    // the pointer, the others slide aside to open the place under it, and let
    // go it settles there. The list is moved and the order stored only once
    // the icon has arrived, so nothing on screen jumps when the model sorts
    // itself again. Pulled well away from the bar and let go, a pinned
    // application that is not running leaves the bar. A running one goes
    // back to its place whatever is done: its icon never leaves a gap, and
    // its pin is kept (the drag ended outside the bar left the slot
    // invisible but alive, Beta 1 video of 20 December).
    readonly property bool dragging: dragHandler.active
    // Lifted: under the pointer, or on its way into its place.
    readonly property bool lifted: dockWindow !== null && dockWindow.reorderTask === task
    // How far the pointer went since the press, in the surface: not read from
    // the item, which moves itself.
    readonly property real pointerX: dragging ? dragHandler.centroid.scenePosition.x - dragHandler.centroid.scenePressPosition.x : 0
    readonly property real pointerY: dragging ? dragHandler.centroid.scenePosition.y - dragHandler.centroid.scenePressPosition.y : 0
    // Where the item was along the bar when the drag began: the bar may move
    // it meanwhile (a centred row, the bar joining its edge).
    property real dragStart: 0
    readonly property real dragAlong: dragging ? (vertical ? pointerY - (y - dragStart) : pointerX - (x - dragStart)) : 0
    // How far the pointer went away from the edge.
    readonly property real dragAway: !dragging ? 0 : edge === "left" ? pointerX
        : edge === "right" ? -pointerX : edge === "top" ? pointerY : -pointerY
    // Far enough from the bar that letting go removes it: a pinned
    // application that is not running.
    readonly property bool pulledOut: dragging && !givenUp && pinned && !running && dragAway > cellSize * 1.4

    // Where the icon is drawn from its place in the list, along the bar and
    // away from the edge: set at once under the pointer, reached on a spring
    // otherwise.
    property real offsetAlong: 0
    property real offsetAway: 0
    Spring on offsetAlong {
        id: alongSpring
        preset: Motion.snappy
        onRunningChanged: task.arrived()
    }
    Spring on offsetAway {
        id: awaySpring
        preset: Motion.snappy
        onRunningChanged: task.arrived()
    }
    function putAt(along, away) {
        alongSpring.jump(along);
        awaySpring.jump(away);
    }
    function glideTo(along, away) {
        settling = true;
        offsetAlong = along;
        offsetAway = away;
        // With motion off there is nothing to wait for.
        Qt.callLater(task.arrived);
    }
    property bool settling: false
    // Let go and at rest in the new place: the list takes the order.
    function arrived() {
        if (settling && lifted && !alongSpring.running && !awaySpring.running)
            dockWindow.finishReorder();
    }
    // The others make room for the one dragged.
    readonly property real room: dockWindow === null || lifted ? 0 : dockWindow.reorderShift(index)
    onRoomChanged: {
        if (lifted)
            return;
        if (dockWindow.reorderCommitting)
            alongSpring.jump(room);
        else
            offsetAlong = room;
    }
    onDragAlongChanged: follow()
    onDragAwayChanged: follow()
    function follow() {
        if (!dragging || !lifted || givenUp)
            return;
        wasPulledOut = pulledOut;
        putAt(dragAlong, dragAway);
        dockWindow.aimReorder();
    }
    property real lift: dragging && !givenUp ? 1 : 0
    Spring on lift {
        preset: Motion.snappy
    }
    transform: Translate {
        x: task.vertical ? (task.edge === "left" ? task.offsetAway : -task.offsetAway) : task.offsetAlong
        y: task.vertical ? task.offsetAlong : task.edge === "top" ? task.offsetAway : -task.offsetAway
    }
    // Removed: the icon dissolves where it was let go before the model drops
    // it.
    property bool removing: false
    property real gone: removing ? 1 : 0
    Spring on gone {
        preset: Motion.snappy
    }
    onGoneChanged: if (removing && gone >= 0.98) {
        if (lifted)
            dockWindow.finishReorder();
        tasksModel.requestRemoveLauncher(launcherUrl);
        unstick.restart();
    }
    // The icon is dropped from the model with its pin. One that the model
    // keeps (the application started meanwhile) comes back in its place
    // instead of staying invisible with its label, its previews and its dot.
    Timer {
        id: unstick
        interval: 300
        onTriggered: task.removing = false
    }
    z: lifted ? 10 : 0
    DragHandler {
        id: dragHandler
        target: null
        acceptedButtons: Qt.LeftButton
        onActiveChanged: {
            if (active) {
                task.closeMenu();
                task.dockWindow.beginReorder(task);
                task.dragStart = task.vertical ? task.y : task.x;
                task.follow();
                return;
            }
            if (task.lifted) {
                if (task.wasPulledOut && !task.givenUp)
                    task.removing = true;
                else
                    task.dockWindow.dropReorder(task.givenUp);
            }
            task.wasPulledOut = false;
            task.givenUp = false;
        }
        // The pointer was taken away: the icon goes back where it was.
        onCanceled: task.givenUp = true
    }
    property bool wasPulledOut: false
    property bool givenUp: false
    // Escape gives the drag up while the button is still held.
    function giveUp() {
        if (!dragging || !lifted || givenUp)
            return;
        givenUp = true;
        wasPulledOut = false;
        dockWindow.dropReorder(true);
    }

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: task.openMenu()
    }

    // The wheel or two fingers over the icon change the volume of this
    // application only; the middle button mutes it (Whisper, ADR-0475). A
    // wheel's notch is five percent, a touchpad's ten pixels one percent,
    // and what is left over adds to the next event (AppAudio.scroll).
    // Up is louder, as the user's own scroll direction setting turns it.
    WhisperWheel {
        enabled: Settings.dockAppVolume && task.soundControl
        onScrolled: (touchpad, delta) => {
            if (AppAudio.scroll(task.soundId, touchpad, delta) >= 0) {
                task.soundAdjusted();
            }
        }
    }
    TapHandler {
        enabled: Settings.dockAppVolume && task.soundControl
        acceptedButtons: Qt.MiddleButton
        onTapped: {
            AppAudio.toggleMute(task.soundId);
            task.soundAdjusted();
        }
    }

    // The button's ground, behind the icon and its dot; longer across the
    // bar than along it.
    Rectangle {
        visible: (task.hovered || task.model.IsActive === true) && !task.dragging
        anchors.centerIn: parent
        // Never onto the icon next to it, when the cells are narrow.
        readonly property int along: Math.min(Tokens.size.taskbarButton, task.cellSize)
        width: task.vertical ? Tokens.size.taskbarButtonHeight : along
        height: task.vertical ? along : Tokens.size.taskbarButtonHeight
        radius: Tokens.radius.taskbarButton
        color: Qt.alpha(Tokens.color.text, task.model.IsActive === true ? (Tokens.dark ? 0.12 : 0.08) : (Tokens.dark ? 0.10 : 0.07))
    }

    Item {
        id: iconSlot

        width: Math.round(task.iconSize * task.zoom)
        height: width
        // At the edge side of the item; magnified, it grows away from it.
        readonly property int margin: Math.round((task.cellSize - task.iconSize) / 2)
        // Standing a little away from the edge, which makes room for the dot.
        readonly property int inset: margin + Tokens.size.taskbarIconLift
        x: !task.vertical ? Math.round((task.cellWidth - width) / 2) : task.edge === "left" ? inset : parent.width - inset - width
        y: task.vertical ? Math.round((parent.height - height) / 2) : task.edge === "top" ? inset : parent.height - inset - height

        // Pressed, the icon gives a little.
        property real press: tapHandler.pressed ? 0.92 : 1
        Spring on press {
            preset: Motion.micro
        }
        scale: press * (1 + 0.25 * task.gone) * (task.pulledOut ? 0.85 : 1 + 0.12 * task.lift)
        opacity: (1 - task.gone) * (task.pulledOut ? 0.55 : 1)
        layer.enabled: task.gone > 0.02
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 16
            blur: task.gone
            autoPaddingEnabled: true
        }

        readonly property var iconSource: AppsModel.appIcon(task.model.AppId || "", "") || task.model.decoration
        // The pictures are drawn at one size per state, the bar's own size
        // at rest and the largest magnified size while it magnifies, and
        // scaled to the slot: a size that changed every frame made each
        // icon rasterise again on the main thread (up to
        // 40 ms a frame as the magnification began, ADR-0416).
        Item {
            id: art
            readonly property int size: Math.round(task.iconSize * task.renderZoom)
            anchors.centerIn: parent
            width: size
            height: size
            scale: iconSlot.width / Math.max(1, size)

            Kirigami.Icon {
                id: appIcon
                anchors.centerIn: parent
                width: parent.width
                height: width
                // The application's original icon when it has one.
                readonly property url original: AppsModel.iconTheme >= 0 ? AppsModel.originalIconUrl(iconSlot.iconSource, width) : ""
                source: original.toString().length > 0 ? original : iconSlot.iconSource
                fallback: "application-x-executable"
                active: task.hovered
            }
            // A window whose application id matches no desktop file and that
            // gives no icon of its own (an app started by hand with other
            // options) still shows an application icon, never an empty slot.
            Kirigami.Icon {
                anchors.fill: parent
                visible: !appIcon.valid
                source: "application-x-executable"
                active: task.hovered
            }
        }


        // A starting application: its dot pulses until the first window
        // appears; the icon does not bounce (docs/beta1-spec.md 7.3). The
        // starting task comes from libtaskmanager's startup model, which
        // drops it after the timeout in klaunchrc (10 s, set by <id>-base).
        readonly property bool starting: task.model.IsStartup === true

        // Sound is playing (Whisper, ADR-0475).
        WhisperMark {
            iconWidth: parent.width
            // Keep the mark briefly after playback stops, independent of
            // the stream's volume controls and the actual playback state.
            shown: task.soundMarkShown
            playing: task.soundPlaying
            muted: task.soundMuted
        }

        // Busy: the tile fills from the bottom with a light layer, as high
        // as the progress, inside the tile's rounded corners (ADR-0497).
        // The progress is the application's own (Unity LauncherEntry) or
        // that of the tasks it reports to the job tracker.
        Item {
            id: level
            readonly property real value: task.activity && task.activity.progress >= 0 ? task.activity.progress : -1
            property real shown: Math.max(0, value)
            Behavior on shown {
                enabled: Appearance.animationLevel !== Appearance.Minimal
                NumberAnimation {
                    duration: Tokens.motion.normal
                    easing.type: Tokens.motion.easing
                }
            }
            anchors.fill: parent
            visible: value >= 0 && shown > 0

            Item {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.round(parent.height * level.shown)
                clip: true

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: level.width
                    height: level.height
                    // The card's 10 px on a 40 px tile.
                    radius: Math.round(level.width / 4)
                    color: Qt.alpha(Tokens.color.text, 0.22)
                }
            }
        }

        // A dot for an application that asks for attention.
        Rectangle {
            visible: task.badge.urgent === true || task.model.IsDemandingAttention === true
                || task.hasAppUpdates
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: -Math.round(parent.width * 0.08)
            anchors.topMargin: -Math.round(parent.width * 0.08)
            width: Math.round(parent.height * 0.42)
            height: width
            radius: Tokens.radius.pill
            color: Tokens.color.badge
        }
    }

    // The dot between the icon and the edge: still for a running
    // application, pulsing for one that is starting. Long along the bar for
    // the focused one.
    Rectangle {
        id: dot
        readonly property bool pulsing: iconSlot.starting && Settings.dockLaunchAnimation && Tokens.motion.enabled
        readonly property bool focused: task.model.IsActive === true
        property real extent: focused ? Tokens.size.taskbarDotWide : Tokens.size.taskbarDot
        Behavior on extent {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.normal
                easing.type: Easing.OutCubic
            }
        }
        width: task.vertical ? Tokens.size.taskbarDot : extent
        height: task.vertical ? extent : Tokens.size.taskbarDot
        radius: Tokens.radius.pill
        color: focused ? Tokens.color.accent : Tokens.color.text
        opacity: (task.running && Settings.dockIndicators) || iconSlot.starting ? (!focused ? 0.7 : 1) : 0
        // A gap beyond the icon's resting side towards the edge (the
        // magnified icon grows away from the dot).
        readonly property int fromEdge: iconSlot.inset - Tokens.size.taskbarDotGap - Tokens.size.taskbarDot
        x: !task.vertical ? Math.round((task.cellWidth - width) / 2) : task.edge === "left" ? fromEdge : parent.width - fromEdge - width
        y: task.vertical ? Math.round((parent.height - height) / 2) : task.edge === "top" ? fromEdge : parent.height - fromEdge - height

        Behavior on opacity {
            enabled: !dot.pulsing
            NumberAnimation {
                duration: task.motion.appear
            }
        }
        SequentialAnimation {
            running: dot.pulsing
            loops: Animation.Infinite
            alwaysRunToEnd: true
            ParallelAnimation {
                NumberAnimation { target: dot; property: "scale"; to: 1.9; duration: 420; easing.type: Easing.InOutSine }
                NumberAnimation { target: dot; property: "opacity"; to: 1; duration: 420; easing.type: Easing.InOutSine }
            }
            ParallelAnimation {
                NumberAnimation { target: dot; property: "scale"; to: 1; duration: 420; easing.type: Easing.InOutSine }
                NumberAnimation { target: dot; property: "opacity"; to: 0.35; duration: 420; easing.type: Easing.InOutSine }
            }
        }
        onPulsingChanged: {
            if (!pulsing) {
                scale = 1;
            }
        }
    }

    // Keyboard focus ring.
    Rectangle {
        anchors.fill: iconSlot
        anchors.margins: -Tokens.spacing.xs
        radius: Tokens.radius.l
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: task.showFocus
    }
}
