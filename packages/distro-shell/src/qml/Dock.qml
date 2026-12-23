/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.layershell as LayerShell
import org.kde.notificationmanager as NotificationManager
import org.kde.pipewire as PipeWire
import org.kde.plasma.core as PlasmaCore
import org.kde.taskmanager as TaskManager

import org.@DISTRO_ID@.design

import ShellPrivate

// The taskbar: the shell's only bar (ADR-0898), anchored on the layer-shell
// top layer to the edge of the screen chosen in Settings > Taskbar: bottom
// (the default), top, left or right. Along a side it stands upright, with
// the logo at its top and the status items at its bottom. The surface is
// deeper than the bar: the space beyond it, away from the edge, holds
// magnified icons, the label and window previews. The input region follows
// what is visible, so the transparent space never blocks clicks. (The file
// keeps the name it had when the bar was a dock.)
Window {
    id: dock

    // Popups and tray menus find the bar they were opened from by this.
    readonly property bool isTaskbar: true
    // The edge of the screen the bar is on. It follows the setting only
    // through moveToEdge, in one step: see there.
    readonly property string wantedEdge: Settings.taskbarPosition
    property string edge: "bottom"
    // True while the surface is off the screen to be moved to another edge.
    property bool placing: false
    readonly property bool vertical: edge === "left" || edge === "right"
    // The direction away from the edge, towards the middle of the screen.
    readonly property int awayX: edge === "left" ? 1 : edge === "right" ? -1 : 0
    readonly property int awayY: edge === "bottom" ? -1 : edge === "top" ? 1 : 0
    // The length of the screen along the edge.
    readonly property real screenAlong: vertical ? Screen.height : Screen.width
    // The bar's size across the edge: its height lying, its width upright.
    readonly property int thickness: Tokens.size.taskbarHeight

    // Every duration of the bar comes from here, through the shared
    // animation level (Tokens.motion).
    readonly property QtObject motion: QtObject {
        readonly property int press: Tokens.motion.fast
        readonly property int appear: Tokens.motion.normal
        // One full bounce of a starting application (up and down).
        readonly property int bounce: Tokens.motion.emphasized
        readonly property int previewDelay: Tokens.motion.previewDelay
        // Auto-hide (Nightly 2, P1-6): the pointer rests at the edge this
        // long before the bar comes, and has been away this long before it
        // goes; the slide itself is the autoHide spring below, which the
        // animation level shortens (Reduced) or skips (Minimal). Delays
        // express intent and stay the same at every level.
        readonly property int revealDelay: 60
        readonly property int hideDelay: 180
        readonly property SpringPreset autoHide: SpringPreset { response: 0.18; damping: 1.0 }
    }

    // Cells of 44 px with a 32 px icon at the default size, smaller only when
    // the applications would not fit between the logo and the status items;
    // under the smallest normal size the icons get smaller still.
    readonly property int minimizedCount: minimizedTiles ? minimizedModel.count : 0
    readonly property int smallestCell: Tokens.size.iconSmall + Tokens.spacing.m
    // The icons would be small even so: the date gives its room. From the
    // screen and the count alone, not from the status items' length, which
    // the answer changes.
    readonly property bool crowded: !vertical && (appsModel.count + recentShown.length + minimizedCount) * (smallestCell + Tokens.spacing.xs)
        > screenAlong - floatingInset * 2 - appsStart - Tokens.taskbarPx(330)
    readonly property int cellSize: Math.max(smallestCell,
        Math.min(Tokens.size.taskbarCell, Math.floor(appsRoom / Math.max(1, appsModel.count + recentShown.length + minimizedCount))))
    // With many applications on a small screen the space between the icons
    // gives way first: the icons lose less than their cells do.
    readonly property int iconSize: {
        const gap = Tokens.size.taskbarCell - Tokens.size.taskbarIcon;
        const lost = Math.max(0, Tokens.size.taskbarCell - cellSize);
        return cellSize - Math.max(Math.min(gap, Tokens.spacing.xs), Math.round(gap - lost * 0.55));
    }
    readonly property int barPadding: Math.round((thickness - Tokens.size.taskbarCell) / 2)

    // The bar (docs/design/taskbar-layout) floats 12 px off its edge, in from
    // both ends, with corners of 20 and Selvara Glass. Under a maximized or
    // full-screen window it joins the edge: the whole length, no gap, no
    // corners, denser glass and a hairline on its inner side. One amount
    // moves between the two on the design's curve (460 ms, a little past the
    // end and back), so the length, the gap, the corners and the glass move
    // together; popups that are open follow it.
    // Snap to screen edges (Settings > Taskbar): the bar always spans the
    // screen against its edges. Otherwise it floats and joins the edge under
    // a maximized window when that is asked for.
    readonly property bool snapped: Settings.taskbarSnap
    readonly property bool maximizedAttach: Settings.taskbarAttach && (maximizedWindows.count > 0 || fullScreenFront)
    readonly property bool attached: snapped || maximizedAttach
    property real attachAmount: attached ? 1 : 0
    // The denser glass is for a bar under a maximized window only: snapped
    // on its own it has the glass of the floating bar.
    property real denseAmount: maximizedAttach ? 1 : 0
    Behavior on denseAmount {
        enabled: Tokens.motion.taskbarAttach > 0
        NumberAnimation {
            duration: Tokens.motion.taskbarAttach
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Tokens.motion.taskbarCurve
        }
    }
    readonly property real denseClamped: Math.max(0, Math.min(1, denseAmount))

    // What moves the bar, line by line (tracing is on with
    // @DISTRO_ID@_SURFACE_TRACE=1): the exclusive zone, the window's size, the
    // bar's own place and opacity, and the amounts that animate it.
    function traceBar(what) {
        if (!ShellSurface.tracing)
            return;
        ShellSurface.trace("bar " + what + " edge=" + edge + " zone=" + exclusiveZone + " window=" + width + "x" + height
            + " bar=" + bar.x + "," + bar.y + " " + bar.width + "x" + bar.height
            + " barOpacity=" + bar.opacity + " attach=" + attachAmount.toFixed(3) + " dense=" + denseAmount.toFixed(3) + " side=" + barInset.toFixed(1)
            + " gap=" + barGap.toFixed(1) + " radius=" + barRadius.toFixed(1) + " maximized=" + maximizedWindows.count + " attached=" + attached);
    }
    onExclusiveZoneChanged: traceBar("zone")
    onHeightChanged: traceBar("height")
    onWidthChanged: traceBar("width")
    onAttachedChanged: traceBar("attached")
    onAttachAmountChanged: traceBar("attachAmount")
    onBarGapChanged: traceBar("gap")
    onBarInsetChanged: traceBar("side")
    Connections {
        target: maximizedWindows
        function onCountChanged() {
            dock.traceBar("maximizedCount");
        }
    }
    Behavior on attachAmount {
        enabled: Tokens.motion.taskbarAttach > 0
        NumberAnimation {
            id: attachAnimation
            duration: Tokens.motion.taskbarAttach
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Tokens.motion.taskbarCurve
        }
    }
    readonly property real attachClamped: Math.max(0, Math.min(1, attachAmount))
    readonly property bool attachMoving: attachAnimation.running
    // The floating bar's inset from each end of the edge: a share of the
    // screen's width lying; upright a smaller share of its height, which is
    // the short side of a screen.
    readonly property int floatingInset: Math.round(screenAlong * (vertical ? Tokens.size.taskbarEndInset : Tokens.size.taskbarSideInset))
    // Whole device pixels: a bar and its icons that move on fractions of a
    // pixel while the bar joins the edge or floats again shimmer
    // (Nightly 4).
    function snapPx(value) {
        const ratio = Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1;
        return Math.round(value * ratio) / ratio;
    }
    // The inset from each end, the gap to the edge and the corners, now;
    // floating they are the design's, attached none.
    readonly property real barInset: snapPx(floatingInset * (1 - attachClamped))
    readonly property real barGap: snapPx(Tokens.size.taskbarEdgeGap * (1 - attachClamped))
    readonly property real barRadius: Tokens.taskbarPx(Tokens.radius.taskbar) * (1 - attachClamped)
    // The same once the motion has settled, for the places published to
    // KWin.
    readonly property real restInset: attached ? 0 : floatingInset
    readonly property real restGap: attached ? 0 : Tokens.size.taskbarEdgeGap
    // What popups read to stand beside the bar (ShellPopup): from the edge of
    // the screen to the inner side of the bar, the bar's two ends along the
    // edge, and the room between the bar and a popup.
    readonly property real barDepth: barGap + thickness
    readonly property real barStart: barInset
    readonly property real barEnd: screenAlong - barInset
    readonly property real popupGap: Tokens.size.taskbarPopupGap + (Tokens.size.taskbarPopupGapAttached - Tokens.size.taskbarPopupGap) * attachClamped
    // Where these come to rest, for the popups that are closed (ShellPopup).
    readonly property real restDepth: restGap + thickness
    readonly property real restStart: restInset
    readonly property real restEnd: screenAlong - restInset
    readonly property real restPopupGap: attached ? Tokens.size.taskbarPopupGapAttached : Tokens.size.taskbarPopupGap
    // The parts of the bar from its start: the padding, the logo, the
    // separator with its margins, and the gaps between them (6 px).
    readonly property int partGap: 6
    // The least between the last application and the first status item.
    readonly property int statusGap: Tokens.spacing.xl
    readonly property int appsStart: Tokens.size.taskbarPadding + Tokens.size.taskbarButton + partGap + Tokens.spacing.xs * 2 + 1 + partGap
    readonly property real statusLength: vertical ? status.height : status.width
    // The room the applications have between the separator and the status
    // items of the floating bar.
    readonly property real appsRoom: screenAlong - floatingInset * 2 - appsStart - statusLength - statusGap - Tokens.size.taskbarPadding
    // What the widgets may take: what is left with every application at its
    // full size. They turn compact and move into their overflow before an
    // icon gives way. Set after the layout settles, since they are part of
    // the status items' length.
    property real widgetRoom: 0
    property real openRoom: 0
    readonly property var widgetRoomInputs: [screenAlong, floatingInset, appsStart, status.othersLength, status.widgetLength,
        appsModel.count, recentShown.length, minimizedCount, Settings.dockTaskbarCentered]
    onWidgetRoomInputsChanged: Qt.callLater(fitWidgets)
    function fitWidgets() {
        const icons = (appsModel.count + recentShown.length + minimizedCount) * Tokens.size.taskbarCell
            + (recentShown.length > 0 ? separatorWidth : 0) + (minimizedCount > 0 ? separatorWidth : 0);
        widgetRoom = Math.max(0, screenAlong - floatingInset * 2 - appsStart - status.othersLength - statusGap - Tokens.size.taskbarPadding - icons - status.spacing);
        // What stays empty between the applications and the status items at
        // rest: the pill opens into it and moves neither.
        let free = widgetRoom + status.spacing - status.widgetLength;
        if (Settings.dockTaskbarCentered)
            free = Math.min(free, free - ((screenAlong - icons) / 2 - floatingInset - appsStart));
        openRoom = Math.max(0, free - Tokens.spacing.s);
    }
    // The glass: denser attached, opaque with Reduce transparency or
    // without blur (Tokens.glass).
    readonly property color barColor: Qt.alpha(Tokens.glass.surface, Tokens.glass.opacity(1 + 0.5 * denseClamped))
    TaskManager.TasksModel {
        id: maximizedWindows
        screenGeometry: appsModel.screenGeometry
        virtualDesktop: virtualDesktopInfo.currentDesktop
        filterByScreen: true
        filterByVirtualDesktop: true
        filterMinimized: true
        filterNotMaximized: true
        groupMode: TaskManager.TasksModel.GroupDisabled
    }
    // Where the row of icons starts along the edge: right after the logo, or
    // centred on the screen as far as the status items let it.
    // The row's length as the list lays it out (its footer can hold more than
    // baseRowLength counts), unmagnified: the places published to KWin are
    // those of the icons on the screen.
    readonly property real rowLength: zoomAmount > 0 ? baseRowLength : vertical ? taskList.contentHeight : taskList.contentWidth
    // Centred on the screen, and moved towards the start only as far as the
    // status items need (Nightly 4, item 13): never centred in what is left
    // between the two groups.
    function centredOrigin(length, inset, start, statusLength, rowLength) {
        const least = inset + start;
        const most = length - inset - Tokens.size.taskbarPadding - statusLength - statusGap - rowLength;
        const centre = (length - rowLength) / 2;
        return Math.max(least, Math.min(centre, most));
    }
    // 0 for icons in the centre, 1 for icons at the start.
    property real startAmount: Settings.dockTaskbarCentered ? 0 : 1
    Spring on startAmount {
        preset: Motion.morph
    }
    readonly property real rowOrigin: {
        const first = barInset + appsStart;
        return first + (centredOrigin(screenAlong, barInset, appsStart, statusLength, rowLength) - first) * (1 - startAmount);
    }
    // The same once the springs have settled: where the row ends up. The
    // places published to KWin come from this, so a change of the side the
    // icons gather on or of the floating gap is announced with its final
    // places and not the places of the moment it was made.
    readonly property real restRowOrigin: !Settings.dockTaskbarCentered ? restInset + appsStart
        : centredOrigin(screenAlong, restInset, appsStart, statusLength, rowLength)
    readonly property int separatorWidth: Tokens.spacing.xl
    // Room beyond the bar for magnified icons, the label and previews: the
    // magnified icon, then one row of previews with titles beside a lying
    // bar, or one column of previews beside an upright one.
    readonly property int overlaySpace: vertical
        ? Math.ceil(zoomExtra) + Tokens.size.previewWidth + Tokens.spacing.xxl * 3
        : Math.ceil(zoomExtra) + Math.round(Tokens.size.previewWidth * 9 / 16) + Tokens.font.caption * 2 + Tokens.spacing.xxl * 2
    // The surface across the edge, with room for the attach motion's
    // overshoot, so it is never resized frame by frame.
    readonly property int depth: Math.ceil(thickness + Tokens.size.taskbarEdgeGap + Tokens.spacing.xs) + overlaySpace
    // Reserved along the edge so maximized windows stop beside the bar. Where
    // the bar attaches under a maximized window (or is snapped), the attached
    // size is reserved all the time: reserving the floating gap until the bar
    // had attached made KWin size a maximized window twice, and an
    // application that draws slowly (Discord) showed two pictures of itself
    // while maximizing or coming back (ADR-0907). A bar that never attaches
    // reserves its gap too.
    readonly property bool reservesAttached: attached || Settings.taskbarAttach
    readonly property int exclusiveZone: thickness + (reservesAttached ? 0 : Tokens.size.taskbarEdgeGap)
    // How far from its edge the bar as drawn reaches, which is more than it
    // reserves while it floats over a minimized maximized window: what must
    // not cover the bar (the full-screen launcher) goes by this.
    readonly property int footprint: thickness + restGap

    // Magnification: icons under the pointer grow up to maxZoom, with a
    // cosine falloff over zoomRadius on each side.
    // From the bar settings (ADR-0188): 1 is off.
    readonly property real maxZoom: Math.max(1, Settings.dockMagnification)
    readonly property real zoomRadius: cellSize * 2.2
    readonly property real zoomExtra: iconSize * (maxZoom - 1)
    readonly property real zoomTarget: maxZoom > 1 && hoverZone.hovered && !menuOpen && !launcherBackdrop ? 1 : 0
    // Two followers of the target: a spring that overshoots (Full animation
    // level only) and a plain eased one (Reduced; instant at Minimal).
    property real zoomAmount: zoomTarget
    Spring on zoomAmount {
        preset: Motion.snappy
    }

    // Length of the bar's applications without magnification, and the
    // pointer in that unmagnified layout. The row keeps its place while it
    // grows, so the mapping does not depend on the current magnification.
    readonly property real baseRowLength: appsModel.count * cellSize + recentWidth + minimizedWidth + (minimizedCount > 0 ? separatorWidth : 0)

    // Minimized windows as tiles of their own after the applications, when
    // they do not minimize into their application's icon (ADR-0377).
    readonly property bool minimizedTiles: !Settings.dockMinimizeIntoApp
    readonly property real minimizedWidth: minimizedCount * cellSize
    // Where in the footer the next minimized window's tile will appear, for
    // the applications to tell KWin where their windows minimize to; -1
    // when windows minimize into their application's icon.
    readonly property real nextTileOffset: minimizedTiles ? recentWidth + separatorWidth + minimizedWidth : -1

    // Recently opened applications (ADR-0188): up to three that are neither
    // pinned nor running, by desktop id without ".desktop", newest first.
    readonly property var recentShown: {
        if (!Settings.dockRecentApps) {
            return [];
        }
        const inDock = [];
        for (let i = 0; i < appsModel.count; ++i) {
            const id = appsModel.data(appsModel.makeModelIndex(i), TaskManager.AbstractTasksModel.AppId) || "";
            inDock.push(id.replace(/\.desktop$/, ""));
        }
        return Settings.recentApps.filter(id => inDock.indexOf(id) < 0 && AppsModel.isShown(id + ".desktop")).slice(0, 3);
    }
    readonly property real recentWidth: recentShown.length > 0 ? separatorWidth + recentShown.length * cellSize : 0
    readonly property real pointerBase: (vertical ? hoverZone.pointerY : hoverZone.pointerX) - rowOrigin

    // The size the icon pictures are drawn for (DockTask.renderZoom).
    readonly property real renderZoom: zoomAmount > 0 ? maxZoom : 1

    function zoomAt(baseCenter) {
        if (zoomAmount <= 0) {
            return 1;
        }
        const distance = Math.abs(baseCenter - pointerBase);
        const falloff = distance >= zoomRadius ? 0 : (Math.cos(Math.PI * distance / zoomRadius) + 1) / 2;
        return 1 + (maxZoom - 1) * zoomAmount * falloff;
    }

    // Desktop id of the active application, without the .desktop suffix.
    readonly property string activeAppId: {
        const id = appsModel.activeTask.valid ? appsModel.data(appsModel.activeTask, TaskManager.AbstractTasksModel.AppId) : "";
        return id ? id.replace(/\.desktop$/, "") : "";
    }

    // The centre of an application along the row without magnification, from
    // its place in the plain row of cells.
    function taskCentre(index) {
        return index * cellSize + cellSize / 2;
    }
    // Where the footer starts along the row, without magnification.
    readonly property real footerStart: appsModel.count * cellSize

    // Where windows minimise to (Nightly 2, P1-19): the icon's place with
    // the bar at rest, whatever the bar is doing at that moment
    // (magnified, slid out for auto-hide or a full-screen window, the bar
    // centring itself again after a change), so a window always goes to
    // its icon. libtaskmanager reads the place on Wayland from the item it
    // is handed, in the surface's coordinates (WaylandTasksModel::
    // requestPublishDelegateGeometry, which ignores the rectangle): this
    // item is put there before each request. X11 reads the rectangle, on
    // the screen.
    Item {
        id: minimizeProbe
        visible: false
    }
    // Changes whenever the places at rest change.
    readonly property string restLayout: [width, height, edge, baseRowLength, cellSize, iconSize, restRowOrigin, restGap].join(" ")
    // The icon whose centre is @p along the row at rest, in the surface.
    function restRect(along) {
        const centre = restRowOrigin + along;
        const inwards = restGap + thickness / 2;
        const across = edge === "bottom" ? height - inwards : edge === "right" ? width - inwards : inwards;
        const half = iconSize / 2;
        return vertical ? Qt.rect(Math.round(across - half), Math.round(centre - half), iconSize, iconSize)
                        : Qt.rect(Math.round(centre - half), Math.round(across - half), iconSize, iconSize);
    }
    function publishMinimizeTarget(model, index, along) {
        const rect = restRect(along);
        minimizeProbe.x = rect.x;
        minimizeProbe.y = rect.y;
        minimizeProbe.width = rect.width;
        minimizeProbe.height = rect.height;
        const origin = screenOrigin();
        model.requestPublishDelegateGeometry(index, Qt.rect(Screen.virtualX + origin.x + rect.x, Screen.virtualY + origin.y + rect.y, rect.width, rect.height),
                                             minimizeProbe);
    }

    // What the applications are doing (ADR-0497), for their icons: the
    // progress they report through the Unity LauncherEntry interface
    // (unitybadges.cpp), the update waiting in Settings (its name), and the
    // tasks they report to the job tracker (org.kde.JobViewServerV2, which
    // libnotificationmanager serves in this process), whose message is the
    // status text ("Copying"). One entry per application, in the order they
    // started: { appId, name, icon, status, progress (0 to 1, or -1) }.
    NotificationManager.Notifications {
        id: jobsModel
        showNotifications: false
        showJobs: true
        showExpired: false
        showDismissed: true
    }
    property int jobsRevision: 0
    Instantiator {
        id: jobItems
        model: jobsModel
        delegate: QtObject {
            required property var jobDetails
            readonly property string summary: jobDetails ? jobDetails.summary : ""
            readonly property int percentage: jobDetails ? jobDetails.percentage : 0
            readonly property int state: jobDetails ? jobDetails.state : NotificationManager.Notifications.JobStateStopped
            readonly property string desktopEntry: jobDetails ? jobDetails.desktopEntry : ""
            readonly property string applicationName: jobDetails ? jobDetails.applicationName : ""
            readonly property string applicationIconName: jobDetails ? jobDetails.applicationIconName : ""
            onSummaryChanged: dock.jobsRevision++
            onPercentageChanged: dock.jobsRevision++
            onStateChanged: dock.jobsRevision++
        }
        onObjectAdded: dock.jobsRevision++
        onObjectRemoved: dock.jobsRevision++
    }
    readonly property string updateLine: UpdatesStatus.failed || UpdatesStatus.visible ? UpdatesStatus.shortTitle : ""
    readonly property var activities: {
        const byApp = ({});
        const order = [];
        const entry = (appId, name, icon) => {
            if (!byApp[appId]) {
                byApp[appId] = { appId: appId, name: name, icon: icon, status: "", progress: -1, jobs: 0, jobProgress: 0 };
                order.push(appId);
            }
            return byApp[appId];
        };
        const ownEntry = appId => entry(appId, AppsModel.appName(appId + ".desktop", appId), AppsModel.appIcon(appId + ".desktop", "") || appId);
        for (const badge of UnityBadges.active) {
            if (!badge.progressVisible)
                continue;
            const item = ownEntry(badge.appId);
            item.progress = badge.progress;
        }
        // Settings has an update to tell about (ADR-0224), by its name and
        // never by a number; not once the user dismissed it or chose
        // tonight; again if the install failed.
        if (dock.updateLine.length > 0) {
            const item = ownEntry("@DISTRO_ID@-settings");
            item.status = UpdatesStatus.failed ? UpdatesStatus.failureTitle : UpdatesStatus.title;
        }
        for (let i = 0; jobsRevision >= 0 && i < jobItems.count; ++i) {
            const job = jobItems.objectAt(i);
            if (!job || job.state === NotificationManager.Notifications.JobStateStopped)
                continue;
            const item = job.desktopEntry.length > 0 ? ownEntry(job.desktopEntry)
                : entry("job:" + job.applicationName, job.applicationName, job.applicationIconName);
            item.jobs += 1;
            item.jobProgress += Math.max(0, Math.min(100, job.percentage)) / 100;
            if (item.status.length === 0)
                item.status = job.summary;
        }
        return order.map(id => {
            const item = byApp[id];
            if (item.progress < 0 && item.jobs > 0)
                item.progress = item.jobProgress / item.jobs;
            return item;
        });
    }
    // The same by desktop id, for the icons.
    readonly property var activityByApp: {
        const map = ({});
        for (const item of activities)
            map[item.appId] = item;
        return map;
    }

    // A full-screen window is in front on this screen: the window that was
    // active most recently, on this screen and desktop, covers the screen.
    // The bar then hides. Followed live, window by window: activeTask alone
    // does not change when the active window enters or leaves full screen,
    // and a surface of the shell taking the keyboard does not make the
    // window any less in front (Nightly 2, P0-6).
    TaskManager.TasksModel {
        id: frontModel
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortLastActivated
        filterByScreen: true
        filterByVirtualDesktop: true
        filterByActivity: true
        filterMinimized: true
        virtualDesktop: virtualDesktopInfo.currentDesktop
        activity: activityInfo.currentActivity
        screenGeometry: appsModel.screenGeometry
    }
    property int frontRevision: 0
    Instantiator {
        id: frontRows
        model: frontModel
        delegate: QtObject {
            readonly property int row: index
            readonly property bool fullScreen: model.IsFullScreen === true
            onRowChanged: dock.frontRevision++
            onFullScreenChanged: dock.frontRevision++
        }
        onObjectAdded: dock.frontRevision++
        onObjectRemoved: dock.frontRevision++
    }
    readonly property QtObject frontRow: {
        if (frontRevision < 0)
            return null;
        for (let i = 0; i < frontRows.count; ++i) {
            const row = frontRows.objectAt(i);
            if (row && row.row === 0)
                return row;
        }
        return null;
    }
    readonly property bool fullScreenFront: frontRow !== null && frontRow.fullScreen

    // The windows by application, for the live activities' popover.
    readonly property var tasksModel: appsModel

    // The window the actions act on (the Actions menu, Super+A): the one in
    // front, kept while a surface of the shell holds the keyboard. Shell.qml
    // drops it while the desktop itself is in front.
    property var actionTask: null
    function rememberActionTask() {
        const index = appsModel.activeTask;
        if (index.valid && (appsModel.data(index, TaskManager.AbstractTasksModel.AppId) || "").replace(/\.desktop$/, "") !== "@DISTRO_ID@-shell")
            actionTask = appsModel.makePersistentModelIndex(index.row);
    }

    // Opens or raises the application at a position of the bar, counted
    // from 1 from the first application after the launcher (Super+number).
    function openOrRaiseAt(position) {
        const item = taskList.itemAtIndex(position - 1);
        if (item)
            item.openOrRaise();
    }

    // Pins an application at the place under a point of the screen
    // (dragged there from the launcher); an application already pinned
    // moves there.
    function pinAt(desktopId, screenX, screenY) {
        const origin = screenOrigin();
        pinAtScene(desktopId, screenX - origin.x, screenY - origin.y);
    }
    function pinAtScene(desktopId, sceneX, sceneY) {
        const url = "applications:" + desktopId.replace(/\.desktop$/, "") + ".desktop";
        if (appsModel.launcherPosition(url) < 0)
            appsModel.requestAddLauncher(url);
        let row = -1;
        for (let i = 0; i < appsModel.count; ++i) {
            const launcher = appsModel.data(appsModel.makeModelIndex(i), TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon);
            if (launcher && launcher.toString() === url) {
                row = i;
                break;
            }
        }
        if (row < 0)
            return;
        const local = taskList.mapFromItem(null, sceneX, sceneY);
        const along = vertical ? local.y : local.x;
        const target = Math.max(0, Math.min(appsModel.count - 1, Math.floor(along / dock.cellSize)));
        if (target !== row)
            appsModel.move(row, target);
        appsModel.syncLaunchers();
    }

    // Reordering by dragging (DockTask, ADR-0914): the list stays as it is
    // while an icon is dragged; the others are drawn aside, and the model is
    // moved once the icon has arrived in the place left open for it.
    property Item reorderTask: null
    property int reorderTo: -1
    property real reorderExtent: 0
    property bool reorderCommitting: false
    function pinnedAt(row) {
        const url = appsModel.data(appsModel.makeModelIndex(row), TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon);
        return !!url && appsModel.launcherPosition(url) >= 0;
    }
    // How far the application in a row stands aside.
    function reorderShift(row) {
        if (!reorderTask || reorderTo < 0)
            return 0;
        const from = reorderTask.index;
        if (row > from && row <= reorderTo)
            return -reorderExtent;
        if (row < from && row >= reorderTo)
            return reorderExtent;
        return 0;
    }
    function beginReorder(task) {
        finishReorder();
        // No label or previews under a moving icon.
        previewTimer.stop();
        previewTask = null;
        labelledItem = null;
        reorderExtent = vertical ? task.height : task.width;
        reorderTo = task.index;
        task.settling = false;
        reorderTask = task;
    }
    // The row the dragged icon is over. Pinned applications and the others
    // keep to their own part of the row, as the model does (separateLaunchers).
    function aimReorder() {
        const task = reorderTask;
        if (!task)
            return;
        const from = task.index;
        let to = from;
        if (!task.pulledOut) {
            const pinned = pinnedAt(from);
            const centre = (vertical ? task.y + task.height / 2 : task.x + task.width / 2) + task.offsetAlong;
            for (let row = from + 1; row < appsModel.count && pinnedAt(row) === pinned; ++row) {
                const item = taskList.itemAtIndex(row);
                if (!item || centre <= (vertical ? item.y : item.x))
                    break;
                to = row;
            }
            for (let row = from - 1; row >= 0 && pinnedAt(row) === pinned; --row) {
                const item = taskList.itemAtIndex(row);
                if (!item || centre >= (vertical ? item.y + item.height : item.x + item.width))
                    break;
                to = row;
            }
        }
        reorderTo = to;
    }
    function dropReorder(givenUp) {
        const task = reorderTask;
        if (!task)
            return;
        if (givenUp)
            reorderTo = task.index;
        const item = reorderTo === task.index ? null : taskList.itemAtIndex(reorderTo);
        let along = 0;
        if (item && reorderTo > task.index)
            along = vertical ? item.y + item.height - task.height - task.y : item.x + item.width - task.width - task.x;
        else if (item)
            along = vertical ? item.y - task.y : item.x - task.x;
        task.glideTo(along, 0);
    }
    function finishReorder() {
        const task = reorderTask;
        if (!task)
            return;
        const from = task.index;
        const to = reorderTo;
        reorderCommitting = true;
        reorderTask = null;
        reorderTo = -1;
        task.settling = false;
        task.putAt(0, 0);
        if (!task.removing && to >= 0 && to !== from) {
            appsModel.move(from, to);
            // The items take their new places before anything else looks at
            // them: the hover would otherwise land on a neighbour.
            taskList.forceLayout();
        }
        reorderCommitting = false;
        appsModel.syncLaunchers();
    }
    // The dragged application left the list.
    function abandonReorder() {
        reorderCommitting = true;
        reorderTask = null;
        reorderTo = -1;
        reorderCommitting = false;
    }
    Shortcut {
        sequence: "Escape"
        enabled: dock.reorderTask !== null
        onActivated: dock.reorderTask.giveUp()
    }
    // Applications that come or go meanwhile move the rows: aim again, or
    // end a settling at once.
    Connections {
        target: appsModel
        function onCountChanged() {
            if (!dock.reorderTask)
                return;
            if (dock.reorderTask.settling) {
                dock.reorderTo = dock.reorderTask.index;
                dock.finishReorder();
            } else {
                Qt.callLater(dock.aimReorder);
            }
        }
    }

    // Applications were asked for (the logo, set to open the launcher).
    signal launcherRequested()
    // The centre of the logo on the screen, for the launcher panel that
    // opens from it (ADR-0161); the bar reserves exclusiveZone.
    readonly property real logoAlong: restInset + Tokens.size.taskbarPadding + Tokens.size.taskbarButton / 2
    readonly property real logoAcross: restGap + thickness / 2
    readonly property real launcherIconX: !vertical ? logoAlong : edge === "left" ? logoAcross : Screen.width - logoAcross
    readonly property real launcherIconY: vertical ? logoAlong : edge === "top" ? logoAcross : Screen.height - logoAcross

    // The item whose label is shown above the bar, or null.
    property Item labelledItem: null
    // The icon whose application's volume is being changed (Whisper,
    // ADR-0475): its level shows in the place of the label for a moment.
    property Item levelItem: null
    function showLevel(item) {
        levelItem = item;
        // The window thumbnails would sit in the same place.
        previewTask = null;
        previewTimer.stop();
        levelTimer.restart();
    }
    Timer {
        id: levelTimer
        interval: 1400
        onTriggered: dock.levelItem = null
    }
    // A menu of the bar is open (its own surface, DockMenu.qml): the bar
    // stays up while it is.
    readonly property bool menuOpen: dockMenu.opened
    // The menu of every icon (DockMenu.qml).
    property DockMenu dockMenu: DockMenu {
        dockWindow: dock
    }
    // The top left of this surface on the screen.
    function screenOrigin() {
        return edge === "bottom" ? Qt.point(0, Screen.height - height) : edge === "right" ? Qt.point(Screen.width - width, 0) : Qt.point(0, 0);
    }

    // Auto-hide: the bar slides out and comes back when the pointer touches
    // its edge of the screen.
    // The pointer has to rest at the edge for a moment, so a pass along it
    // does not bring the bar up, and the bar goes only once the pointer
    // has left both the edge and the bar for a while. The area that keeps
    // the bar up reaches down to the edge it rose from, so coming up never
    // puts the pointer outside it (docs/beta1-spec.md 4.2, ADR-0345).
    readonly property bool autoHide: Settings.dockAutoHide
    property bool edgeRevealed: false
    readonly property bool pointerInside: edgeHover.hovered || hoverZone.hovered || gapHover.hovered || previewsHover.hovered || previewBridge.hovered
    // The panels open beside this bar (ShellPopup.heldBar): it stays up
    // with them, so none is left floating without it.
    property int openPanels: 0
    readonly property bool held: menuOpen || previews.visible || openPanels > 0
    readonly property bool revealed: !fullScreenFront && (!autoHide || edgeRevealed || held)
    onPointerInsideChanged: {
        if (pointerInside) {
            hideTimer.stop();
            if (autoHide && !edgeRevealed) {
                revealTimer.restart();
            }
        } else {
            revealTimer.stop();
            hideTimer.restart();
        }
    }
    onHeldChanged: {
        if (held) {
            // Once let go, the bar leaves by the timer like any other time.
            edgeRevealed = autoHide;
        } else if (!pointerInside) {
            hideTimer.restart();
        }
    }
    onAutoHideChanged: if (!autoHide) edgeRevealed = false

    // 0 in place, 1 out of the screen; critically damped, so it never
    // passes either end.
    property real slide: revealed ? 0 : 1
    Spring on slide {
        id: slideSpring
        preset: dock.motion.autoHide
        onRunningChanged: dock.updateInputRegion()
    }
    // A bar moved to another edge comes in over it: 1 out of the screen, at
    // once, then back to 0 on the spring.
    property real arriving: 0
    Spring on arriving {
        id: arriveSpring
        preset: Motion.morph
        onRunningChanged: dock.updateInputRegion()
    }
    function arrive() {
        if (!Tokens.motion.enabled || Motion.reduced)
            return;
        arriveSpring.enabled = false;
        arriving = 1;
        arriveSpring.enabled = true;
        arriving = 0;
    }

    // Window previews of a running application.
    property Item previewTask: null

    // The label follows the hovered item at once. The window thumbnails of
    // an open application show after previewDelay of hovering its icon,
    // move to another icon only through that delay again, and go the
    // moment the pointer leaves both the icon and the thumbnails
    // (ADR-0211).
    function setLabelled(item, hovered) {
        if (hovered && reorderTask)
            return;
        if (hovered) {
            labelledItem = item;
            if (levelItem !== item) {
                levelItem = null;
            }
            if (previewTask !== item) {
                previewTask = null;
            }
            if (item.running && item.winIds && item.winIds.length > 0 && levelItem === null) {
                if (previewTask !== item) {
                    previewTimer.restart();
                }
            } else {
                previewTimer.stop();
            }
        } else if (labelledItem === item) {
            labelledItem = null;
            previewTimer.stop();
            Qt.callLater(dropPreviews);
        }
    }

    // Called once the pointer may have moved from an icon into the
    // thumbnails: they stay only while the pointer is on them or their icon.
    function dropPreviews() {
        if (previewTask !== null && !previewsHover.hovered && !previewBridge.hovered && labelledItem !== previewTask) {
            previewTask = null;
        }
    }

    // The region last given, so an unchanged one is not sent again: each
    // change commits the surface.
    property rect inputRect: Qt.rect(-2, -2, 0, 0)
    function setInputRect(rect) {
        if (rect.x === inputRect.x && rect.y === inputRect.y && rect.width === inputRect.width && rect.height === inputRect.height)
            return;
        inputRect = rect;
        ShellSurface.setInputRegion(dock, rect);
    }
    function updateInputRegion() {
        if (fullScreenFront && !slideSpring.running) {
            // Hidden for a full-screen window: no input at all, the edge
            // brings nothing back.
            setInputRect(Qt.rect(0, 0, 0, 0));
        } else if (!revealed && !slideSpring.running) {
            // Only the strip along the edge, to bring the bar back.
            setInputRect(Qt.rect(edgeStrip.x, edgeStrip.y, edgeStrip.width, edgeStrip.height));
        } else if (attachMoving || arriveSpring.running) {
            // The bar joining the edge or floating again: both forms at once,
            // the whole length from the floating bar's inner side, so the
            // region does not change on every frame of the motion.
            const reach = Math.ceil(thickness + Tokens.size.taskbarEdgeGap + Tokens.spacing.xs) + (zoomAmount > 0 ? Math.ceil(zoomExtra) : 0);
            setInputRect(edge === "bottom" ? Qt.rect(0, height - reach, width, reach) : edge === "top" ? Qt.rect(0, 0, width, reach)
                : edge === "left" ? Qt.rect(0, 0, reach, height) : Qt.rect(width - reach, 0, reach, height));
        } else {
            // The bar, with the magnified icons that grow away from the
            // edge, and the previews.
            const extra = zoomAmount > 0 ? Math.ceil(zoomExtra) : 0;
            let left = bar.x - (edge === "right" ? extra : 0);
            let right = bar.x + bar.width + (edge === "left" ? extra : 0);
            let top = bar.y - (edge === "bottom" ? extra : 0);
            let bottom = bar.y + bar.height + (edge === "top" ? extra : 0);
            if (previews.visible) {
                top = Math.min(top, previews.y);
                bottom = Math.max(bottom, previews.y + previews.height);
                left = Math.min(left, previews.x);
                right = Math.max(right, previews.x + previews.width);
            }
            // Out to the edge of the screen: the gap between the bar and
            // the edge, and the strip that brought it back, belong to the
            // bar.
            if (edge === "bottom") {
                bottom = height;
            } else if (edge === "top") {
                top = 0;
            } else if (edge === "left") {
                left = 0;
            } else {
                right = width;
            }
            setInputRect(Qt.rect(Math.floor(left), Math.floor(top), Math.ceil(right - left), Math.ceil(bottom - top)));
        }
    }
    onAttachMovingChanged: updateInputRegion()

    // The type KWin gives the surface (ADR-0181).

    LayerShell.Window.scope: "dock"
    LayerShell.Window.layer: LayerShell.Window.LayerTop
    LayerShell.Window.exclusionZone: autoHide ? 0 : exclusiveZone
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand

    // The screen this one is on (ADR-0225).
    property var targetScreen: ScreenGuard.primary
    screen: targetScreen
    LayerShell.Window.screenConfiguration: LayerShell.Window.ScreenFromQWindow

    title: i18nc("@title:window", "Taskbar")
    color: "transparent"
    width: vertical ? depth : Screen.width
    height: vertical ? Screen.height : depth
    // Shown once the layer-shell properties above are in place.
    visible: false
    // A change of edge is one step (docs/design/dock-return.md). The surface
    // changes its size, its anchors and its exclusion zone, and Qt tells the
    // compositor each of them as it happens; its render thread meanwhile
    // commits frames of its own, so a picture of the old edge reached the
    // compositor stretched to the size of the new one, for as long as the
    // first picture of the new edge took (measured with
    // tests/vm/taskbar-position). The surface is therefore taken off the
    // screen first, changed while it has no surface at all, and shown again
    // once the content has been laid out for the new edge: the compositor
    // sees it go and come, never in between. The bar then slides in from
    // its new edge (arrive).
    onWantedEdgeChanged: moveToEdge()
    function moveToEdge() {
        if (edge === wantedEdge)
            return;
        previewTask = null;
        labelledItem = null;
        dockMenu.close();
        if (!visible) {
            // Not on the screen: nothing is shown in between.
            applyEdge();
            return;
        }
        placing = true;
        applyEdge();
        // After the layout that follows the change has been made.
        placeTimer.restart();
    }
    // The anchors and the edge of the exclusion zone (shellsurface.h).
    function applyEdge() {
        edge = wantedEdge;
        ShellSurface.setEdge(dock, edge);
        updateInputRegion();
        traceBar("edge");
    }
    Timer {
        id: placeTimer
        interval: 0
        onTriggered: {
            // From outside the screen, then to its place; the first picture
            // shows the bar still away from it.
            dock.arrive();
            dock.placing = false;
        }
    }
    Component.onCompleted: {
        edge = wantedEdge;
        ShellSurface.setEdge(dock, edge);
        visible = Qt.binding(() => ScreenGuard.available && !dock.placing);
        ScreenGuard.keep(dock);
        ShellSurface.traceWindow(dock, "dock");
    }

    // The bar's state on every step of the animation clock, when the
    // surface trace is on (shellsurface.h).
    FrameAnimation {
        running: ShellSurface.tracing
        onTriggered: ShellSurface.trace("dock state visible=" + dock.visible + " revealed=" + dock.revealed
            + " autoHide=" + dock.autoHide + " inside=" + dock.pointerInside + " edge=" + edgeHover.hovered
            + " gap=" + gapHover.hovered + " latched=" + dock.edgeRevealed + " offset=" + barOffset.x.toFixed(1) + "," + barOffset.y.toFixed(1) + " opacity=" + bar.opacity.toFixed(2)
            + " hovered=" + hoverZone.hovered + " zoom=" + dock.zoomAmount.toFixed(3) + " backdrop=" + dock.launcherBackdrop)
    }

    // True while the full-screen launcher is open above the rest of the
    // screen: the bar's surface then shows the launcher's blurred, dimmed
    // wallpaper under the bar, so the picture continues (ADR-0176).
    property bool launcherBackdrop: false
    property bool launcherDimmed: false
    // How far the launcher is open, 0 to 1: the bar's part of the picture
    // fades with the launcher's own, frame by frame, so no edge shows where
    // the launcher's surface ends above the bar.
    property real launcherProgress: launcherBackdrop ? 1 : 0

    Item {
        anchors.fill: parent
        clip: true
        opacity: Math.min(1, Math.max(0, dock.launcherProgress))
        visible: opacity > 0
        // The launcher's picture, aligned to the screen.
        Image {
            x: -dock.screenOrigin().x
            y: -dock.screenOrigin().y
            width: Screen.width
            height: Screen.height
            source: dock.launcherBackdrop || parent.visible ? Settings.blurredWallpaper(Screen.width, Screen.height, Tokens.dark, Tokens.blur.launcher) : ""
            sourceSize.width: Screen.width
            sourceSize.height: Screen.height
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
        }
        // The same veil as the launcher's (Launcher.qml).
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Tokens.glass.surface, Tokens.dark ? 0.50 : 0.42)
        }
    }

    onMenuOpenChanged: updateInputRegion()
    onRevealedChanged: updateInputRegion()
    onZoomAmountChanged: updateInputRegion()

    TaskManager.VirtualDesktopInfo {
        id: virtualDesktopInfo
    }

    // The minimized windows, one entry each, the most recent last.
    TaskManager.TasksModel {
        id: minimizedModel
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortLastActivated
        filterNotMinimized: true
        filterByVirtualDesktop: false
        filterByActivity: false
        filterByScreen: false
        virtualDesktop: virtualDesktopInfo.currentDesktop
        activity: activityInfo.currentActivity
        screenGeometry: appsModel.screenGeometry
    }

    TaskManager.ActivityInfo {
        id: activityInfo
    }

    // The windows of the application that was in front most recently. A
    // click on the bar gives the bar the keyboard, so at that moment no
    // application is active any more; this is what tells a click on the
    // application in front (it minimises) from one on another (it comes
    // forward).
    property var frontWindows: []

    // At the first login Welcome opens full screen while the shell starts,
    // and a surface of the shell can take the keyboard from it: KWin then
    // stacks it under the top bar and the bar. Once the shell's surfaces
    // are up, Welcome is brought back to the front (ADR-0369).
    Timer {
        interval: 3000
        running: true
        onTriggered: {
            for (let i = 0; i < appsModel.count; ++i) {
                const index = appsModel.makeModelIndex(i);
                const id = appsModel.data(index, TaskManager.AbstractTasksModel.AppId) || "";
                if (id.replace(/\.desktop$/, "") === "@DISTRO_ID@-welcome" && !appsModel.data(index, TaskManager.AbstractTasksModel.IsLauncher)
                    && !appsModel.data(index, TaskManager.AbstractTasksModel.IsActive)) {
                    appsModel.requestActivate(index);
                }
            }
        }
    }

    TaskManager.TasksModel {
        id: appsModel

        onActiveTaskChanged: {
            if (activeTask.valid) {
                const id = data(activeTask, TaskManager.AbstractTasksModel.AppId) || "";
                if (id.replace(/\.desktop$/, "") !== "@DISTRO_ID@-shell") {
                    dock.frontWindows = data(activeTask, TaskManager.AbstractTasksModel.WinIdList) || [];
                    dock.rememberActionTask();
                }
            }
        }

        // One entry per application, pinned applications first in the
        // stored order, a running pinned application in place of its
        // launcher. Like the macOS Dock, windows on every desktop, activity
        // and screen are listed.
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        groupingWindowTasksThreshold: -1
        sortMode: TaskManager.TasksModel.SortManual
        separateLaunchers: true
        launchInPlace: true
        hideActivatedLaunchers: true
        filterByVirtualDesktop: false
        filterByActivity: false
        filterByScreen: false

        virtualDesktop: virtualDesktopInfo.currentDesktop
        activity: activityInfo.currentActivity
        screenGeometry: Qt.rect(dock.screen.virtualX, dock.screen.virtualY, dock.screen.width, dock.screen.height)

        onLauncherListChanged: Settings.launchers = launcherList

        Component.onCompleted: launcherList = Settings.launchers

        // Installed or removed applications change the pins that show.
        readonly property Connections pinsWatcher: Connections {
            target: Settings
            function onLaunchersChanged() {
                if (appsModel.launcherList.toString() !== Settings.launchers.toString()) {
                    appsModel.launcherList = Settings.launchers;
                }
            }
        }
    }

    Timer {
        id: hideTimer
        interval: dock.motion.hideDelay
        onTriggered: {
            if (!dock.pointerInside) {
                dock.previewTask = null;
                if (!dock.held)
                    dock.edgeRevealed = false;
            }
        }
    }

    Timer {
        id: revealTimer
        interval: dock.motion.revealDelay
        onTriggered: {
            // While the bar is out, the surface takes the pointer only at
            // the edge, so anything under the pointer means it rests there.
            if (dock.pointerInside) {
                dock.edgeRevealed = true;
            }
        }
    }

    Timer {
        id: previewTimer
        interval: dock.motion.previewDelay
        onTriggered: dock.previewTask = dock.labelledItem
    }

    // The strip along the edge that brings an auto-hidden dock back, and
    // keeps it while the pointer stays at the edge.
    Item {
        id: edgeStrip
        x: dock.edge === "right" ? dock.width - width : 0
        y: dock.edge === "bottom" ? dock.height - height : 0
        width: dock.vertical ? 4 : dock.width
        height: dock.vertical ? dock.height : 4

        // The surface changes its depth with the bar's size: hidden, the
        // strip is all that takes the pointer, so its region moves with it.
        // Later, once its place and its size both have their new values.
        onXChanged: Qt.callLater(dock.updateInputRegion)
        onYChanged: Qt.callLater(dock.updateInputRegion)
        onWidthChanged: Qt.callLater(dock.updateInputRegion)
        onHeightChanged: Qt.callLater(dock.updateInputRegion)

        HoverHandler {
            id: edgeHover
            enabled: dock.autoHide && !dock.fullScreenFront
        }
    }

    GlassBackground {
        id: bar

        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false

        width: dock.vertical ? dock.thickness : dock.snapPx(dock.screenAlong - dock.barInset * 2)
        height: dock.vertical ? dock.snapPx(dock.screenAlong - dock.barInset * 2) : dock.thickness
        // Along its edge, barGap away from it.
        x: !dock.vertical ? dock.barInset : dock.snapPx(dock.edge === "left" ? dock.barGap : dock.width - dock.barGap - width)
        y: dock.vertical ? dock.barInset : dock.snapPx(dock.edge === "top" ? dock.barGap : dock.height - dock.barGap - height)

        radius: dock.barRadius
        Accessible.role: Accessible.ToolBar
        Accessible.name: i18nc("@title:window", "Taskbar")

        // A right click on an empty part of the bar, the Menu key or
        // Shift+F10: the taskbar's own menu. Icons, widgets and status items
        // keep their own right click.
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: eventPoint => {
                if (!dock.emptyAt(bar, eventPoint.position.x, eventPoint.position.y))
                    return;
                const at = bar.mapToItem(null, eventPoint.position.x, eventPoint.position.y);
                dock.taskbarMenuRequested(dock, at.x, at.y);
            }
        }
        Keys.onMenuPressed: dock.taskbarMenuRequested(dock, NaN, NaN)
        Keys.onPressed: event => {
            if (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
                dock.taskbarMenuRequested(dock, NaN, NaN);
                event.accepted = true;
            }
        }

        // While the bar joins its edge or floats again the blur keeps one
        // bounding box, from the screen's edge to the floating bar's inner
        // side and over the whole length (ADR-0911).
        readonly property real spanDepth: dock.thickness + Tokens.size.taskbarEdgeGap
        blurSpan: !dock.attachMoving ? Qt.rect(0, 0, 0, 0)
            : dock.edge === "bottom" ? Qt.rect(0, dock.height - spanDepth, dock.width, spanDepth)
            : dock.edge === "top" ? Qt.rect(0, 0, dock.width, spanDepth)
            : dock.edge === "left" ? Qt.rect(0, 0, spanDepth, dock.height)
            : Qt.rect(dock.width - spanDepth, 0, spanDepth, dock.height)
        color: dock.barColor
        // Joined to the edge the light of the glass gives way to a hairline
        // on the inner side.
        light: 1 - dock.attachClamped

        // Hidden, or arriving at a new edge, the bar slides over its edge.
        transform: Translate {
            id: barOffset
            readonly property real out: Math.max(dock.slide, dock.arriving) * (dock.thickness + dock.barGap + Tokens.spacing.s)
            x: -dock.awayX * out
            y: -dock.awayY * out
        }

        onXChanged: dock.updateInputRegion()
        onYChanged: dock.updateInputRegion()
        onWidthChanged: dock.updateInputRegion()
        onHeightChanged: dock.updateInputRegion()

        // Files dropped on the taskbar are kept on the shelf (FileShelf): the
        // taskbar's pill says so and the popover lists them. The bar lights up
        // while files are dragged over it. It comes before the application
        // drop area below, which takes the drops of applications first.
        DropArea {
            id: shelfDrop
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: drop => {
                for (const url of drop.urls)
                    FileShelf.add(url.toString());
                drop.accept(Qt.CopyAction);
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: bar.radius
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.taskbarFocus
            visible: shelfDrop.containsDrag
        }

        // An application dragged from Search or the launcher's panel is
        // pinned where it is let go (AppTile.qml).
        DropArea {
            anchors.fill: parent
            keys: ["application/x-@DISTRO_ID@-desktop-id"]
            onEntered: drag => {
                if (ShellSurface.tracing) {
                    ShellSurface.trace("dock drag entered formats=" + drag.formats);
                }
            }
            onDropped: drop => {
                if (ShellSurface.tracing) {
                    ShellSurface.trace("dock drop formats=" + drop.formats);
                }
                const desktopId = drop.getDataAsString("application/x-@DISTRO_ID@-desktop-id");
                if (desktopId.length === 0)
                    return;
                const point = bar.mapToItem(null, drop.x, drop.y);
                dock.pinAtScene(desktopId, point.x, point.y);
                drop.accept(Qt.CopyAction);
            }
        }

        // Tracks the pointer over the bar and, through the margin, over the
        // magnified icons that grow above it.
        HoverHandler {
            id: hoverZone

            // Window coordinates: independent of the bar, which grows with
            // the magnification this value drives.
            readonly property real pointerX: point.scenePosition.x
            readonly property real pointerY: point.scenePosition.y

            margin: Math.ceil(dock.zoomExtra)
        }

        // The gap between the bar and the edge of the screen keeps the
        // bar too.
        Item {
            x: dock.edge === "left" ? -dock.barGap : dock.edge === "right" ? bar.width : 0
            y: dock.edge === "top" ? -dock.barGap : dock.edge === "bottom" ? bar.height : 0
            width: dock.vertical ? dock.barGap : bar.width
            height: dock.vertical ? bar.height : dock.barGap
            HoverHandler {
                id: gapHover
            }
        }

        ListView {
            id: taskList

            // Sized by its content, not anchored to the bar: anchoring would
            // form a binding loop. Centred on the screen as far as the status
            // items let it (centredOrigin, which the published places use
            // too), or after the separator at the bar's start.
            readonly property real along: dock.appsStart + (dock.centredOrigin(dock.screenAlong, dock.barInset, dock.appsStart, dock.statusLength,
                dock.vertical ? contentHeight : contentWidth) - dock.barInset - dock.appsStart) * (1 - dock.startAmount)
            x: dock.vertical ? Math.round((bar.width - dock.cellSize) / 2) : Math.round(along)
            y: dock.vertical ? Math.round(along) : Math.round((bar.height - dock.cellSize) / 2)
            width: dock.vertical ? dock.cellSize : contentWidth
            height: dock.vertical ? contentHeight : dock.cellSize
            orientation: dock.vertical ? ListView.Vertical : ListView.Horizontal
            interactive: false
            keyNavigationEnabled: true
            activeFocusOnTab: true
            highlightFollowsCurrentItem: false

            model: appsModel

            Accessible.role: Accessible.List
            Accessible.name: i18nc("@info:whatsthis accessible name of the taskbar's applications", "Applications on the taskbar")
            Accessible.description: i18nc("@info:whatsthis", "Pinned and running applications")

            Keys.onReturnPressed: currentItem?.activate()
            Keys.onEnterPressed: currentItem?.activate()
            Keys.onSpacePressed: currentItem?.activate()
            // The menu of the current icon. Only while the list itself has
            // the keyboard: a button at its start or end handles its own.
            Keys.onPressed: event => {
                if (dock.activeFocusItem === taskList && (event.key === Qt.Key_Menu
                        || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)))) {
                    currentItem?.openMenu();
                    event.accepted = true;
                }
            }

            // No fade for a new item: an application that starts is
            // replaced in the model twice (pinned, starting, running), and
            // a fade from nothing each time blinks its icon, or leaves it
            // out when the second change cuts the first fade short.

            delegate: DockTask {
                tasksModel: appsModel
                edge: dock.edge
                dockWindow: dock
                restAlong: dock.taskCentre(index)
                tileAlong: dock.footerStart + dock.nextTileOffset + dock.cellSize / 2
                restLayout: dock.restLayout
                tileOffset: dock.nextTileOffset
                cellSize: dock.cellSize
                iconSize: dock.iconSize
                renderZoom: dock.renderZoom
                motion: dock.motion
                frontWindows: dock.frontWindows
                zoom: dock.zoomAt(dock.taskCentre(index))
                showFocus: taskList.activeFocus && ListView.isCurrentItem
                activity: dock.activityByApp[desktopId] || null
                onHoveredChanged: dock.setLabelled(this, hovered)
                onSoundAdjusted: dock.showLevel(this)
                onMenuRequested: rows => dock.dockMenu.openFor(this, rows)
                onMenuCloseRequested: dock.dockMenu.close()
                Component.onDestruction: dock.setLabelled(this, false)
            }

            // The recent applications and the minimized windows' tiles,
            // each group after a separator.
            footer: Grid {
                // One row along a lying bar, one column upright.
                columns: dock.vertical ? 1 : -1
                DockSeparator {
                    visible: dock.recentShown.length > 0
                }
                Repeater {
                    model: dock.recentShown
                    delegate: DockButton {
                        required property string modelData
                        required property int index
                        readonly property var app: AppsModel.application(modelData + ".desktop")
                        edge: dock.edge
                        cellSize: dock.cellSize
                        iconSize: dock.iconSize
                        renderZoom: dock.renderZoom
                        motion: dock.motion
                        iconName: app.iconName || "application-x-executable"
                        appName: app.name || modelData
                        zoom: dock.zoomAt(dock.footerStart + dock.separatorWidth + index * dock.cellSize + dock.cellSize / 2)
                        menuDesktopId: modelData + ".desktop"
                        onActivated: AppsModel.launch(modelData + ".desktop")
                        onHoveredChanged: dock.setLabelled(this, hovered)
                        onMenuRequested: rows => dock.dockMenu.openFor(this, rows)
                        Component.onDestruction: dock.setLabelled(this, false)
                    }
                }
                DockSeparator {
                    visible: dock.minimizedCount > 0
                }
                Repeater {
                    model: dock.minimizedTiles ? minimizedModel : null
                    delegate: DockWindowTile {
                        tasksModel: minimizedModel
                        edge: dock.edge
                        dockWindow: dock
                        restAlong: dock.footerStart + dock.recentWidth + dock.separatorWidth + index * dock.cellSize + dock.cellSize / 2
                        restLayout: dock.restLayout
                        cellSize: dock.cellSize
                        iconSize: dock.iconSize
                        renderZoom: dock.renderZoom
                        motion: dock.motion
                        zoom: dock.zoomAt(dock.footerStart + dock.recentWidth + dock.separatorWidth + index * dock.cellSize + dock.cellSize / 2)
                        onHoveredChanged: dock.setLabelled(this, hovered)
                        onMenuRequested: rows => dock.dockMenu.openFor(this, rows)
                        Component.onDestruction: dock.setLabelled(this, false)
                    }
                }
            }
        }

        // A hairline on the inner side of the attached bar, the logo and a
        // separator at the start, the live activity, the status items and
        // the clock at the end.
        Rectangle {
            x: dock.edge === "left" ? parent.width - width : 0
            y: dock.edge === "top" ? parent.height - height : 0
            width: dock.vertical ? 1 : parent.width
            height: dock.vertical ? parent.height : 1
            color: Tokens.color.separator
            opacity: dock.attachClamped
            visible: opacity > 0
        }

        StatusButton {
            id: logoButton

            readonly property bool open: dock.logoOpen
            x: dock.vertical ? Math.round((parent.width - width) / 2) : Tokens.size.taskbarPadding
            y: dock.vertical ? Tokens.size.taskbarPadding : Math.round((parent.height - height) / 2)
            width: Tokens.size.taskbarButton
            height: Tokens.size.taskbarButton
            itemPadding: 0
            iconSize: Tokens.size.taskbarLogo
            backgroundInset: 0
            backgroundRadius: Tokens.radius.taskbarButton
            hoverAlpha: 0.10
            checked: open
            // Monochrome in the text's colour, green while what it opens is
            // open.
            contentColor: open ? Tokens.color.accent : Tokens.color.text
            iconName: "@DISTRO_ID@-logo-symbolic"
            accessibleName: Settings.taskbarLogoOpens === "launcher" ? i18nc("@action:button the logo of the taskbar", "Applications")
                : Settings.taskbarLogoOpens === "spotlight" ? i18nc("@action:button the logo of the taskbar", "Search")
                : i18nc("@action:button the logo of the taskbar", "App menu")
            Accessible.role: Accessible.Button
            Accessible.pressed: open
            onActivated: dock.logoRequested(this)
        }

        Rectangle {
            readonly property int along: Tokens.size.taskbarPadding + Tokens.size.taskbarButton + dock.partGap + Tokens.spacing.xs
            x: dock.vertical ? Math.round((parent.width - width) / 2) : along
            y: dock.vertical ? along : Math.round((parent.height - height) / 2)
            width: dock.vertical ? Tokens.size.taskbarSeparator : 1
            height: dock.vertical ? 1 : Tokens.size.taskbarSeparator
            color: Tokens.color.border
        }

        TaskbarStatus {
            id: status

            x: dock.vertical ? Math.round((parent.width - width) / 2) : parent.width - width - Tokens.size.taskbarPadding
            y: dock.vertical ? parent.height - height - Tokens.size.taskbarPadding : Math.round((parent.height - height) / 2)
            dockWindow: dock
            watched: dock.revealed
            crowded: dock.crowded
            widgetRoom: dock.widgetRoom
            openRoom: dock.openRoom
            onTrayRequested: source => dock.trayRequested(source)
            onWidgetRequested: (source, widgetId) => dock.widgetRequested(source, widgetId)
            onWidgetOverflowRequested: (source, widgetIds) => dock.widgetOverflowRequested(source, widgetIds)
            onClipboardRequested: source => dock.clipboardRequested(source)
            onBluetoothRequested: source => dock.bluetoothRequested(source)
            onControlCenterRequested: source => dock.controlCenterRequested(source)
            onNotificationsRequested: source => dock.notificationsRequested(source)
            onActivityRequested: source => dock.activityRequested(source)
        }
    }

    // The menus of the applications' status icons, beside their icons.
    property TrayMenuPopup trayMenu: TrayMenuPopup {}
    Connections {
        target: Tray
        function onMenuBuilt(menuAction, anchor) {
            if (anchor.Window.window !== dock)
                return;
            dock.trayMenu.openFor(anchor, () => TrayMenus.entries(menuAction), () => Tray.menuClosed());
        }
    }

    // What the logo, the live activity and the status items ask for.
    signal logoRequested(Item source)
    signal activityRequested(Item source)
    signal trayRequested(Item source)
    signal taskbarMenuRequested(Window dockWindow, real x, real y)
    // Whether nothing that is pressed stands at a point of @p item: no
    // button of the bar (they take the keyboard too) and no icon.
    function emptyAt(item, x, y) {
        const children = item.children;
        for (let i = 0; i < children.length; ++i) {
            const child = children[i];
            if (!child.visible || child.opacity === 0)
                continue;
            const at = child.mapFromItem(item, x, y);
            const inside = at.x >= 0 && at.y >= 0 && at.x < child.width && at.y < child.height;
            if (inside && (child.activeFocusOnTab || child.iconBox !== undefined))
                return false;
            if ((inside || !child.clip) && !emptyAt(child, at.x, at.y))
                return false;
        }
        return true;
    }
    signal widgetRequested(Item source, string widgetId)
    signal widgetOverflowRequested(Item source, var widgetIds)
    signal clipboardRequested(Item source)
    signal bluetoothRequested(Item source)
    signal controlCenterRequested(Item source)
    signal notificationsRequested(Item source)
    // What the logo opens is open (Shell.qml).
    property bool logoOpen: false
    // The live activity's pill, for its popover to read.
    readonly property Item activityPill: status.pill
    // The main screen's bar: popups with no button of their own stand beside
    // it (TaskbarPlace).
    property bool primary: false
    Binding {
        target: TaskbarPlace
        property: "primary"
        value: dock
        when: dock.primary
    }

    component DockSeparator: Item {
        width: dock.vertical ? dock.cellSize : dock.separatorWidth
        height: dock.vertical ? dock.separatorWidth : dock.cellSize

        Rectangle {
            anchors.centerIn: parent
            width: dock.vertical ? Math.round(dock.iconSize * 0.7) : 1
            height: dock.vertical ? 1 : Math.round(dock.iconSize * 0.7)
            color: Tokens.color.separator
        }
    }

    // A pill beside an item of the bar, on the side away from the edge:
    // where its top left goes for an item at @p icon (in the surface).
    function besidePoint(icon, width, height) {
        const gap = Tokens.spacing.s;
        const along = vertical ? Math.max(gap, Math.min(dock.height - height - gap, icon.y + icon.height / 2 - height / 2))
                               : Math.max(gap, Math.min(dock.width - width - gap, icon.x + icon.width / 2 - width / 2));
        const across = edge === "bottom" ? Math.min(icon.y, bar.y) - height - gap
            : edge === "top" ? Math.max(icon.y + icon.height, bar.y + bar.height) + gap
            : edge === "left" ? Math.max(icon.x + icon.width, bar.x + bar.width) + gap
            : Math.min(icon.x, bar.x) - width - gap;
        return vertical ? Qt.point(Math.round(across), Math.round(along)) : Qt.point(Math.round(along), Math.round(across));
    }

    // Pill-shaped name beside the hovered item, away from the edge. Upright,
    // the live activity has no room for its words: they stand here.
    property Window nameBubble: BarBubble {
        id: label
        host: dock

        readonly property Item target: dock.labelledItem ?? (dock.vertical && status.pill.sideText.length > 0 && !status.pill.popoverOpen ? status.pill : null)
        // The icon in the surface, also lifted or magnified. A name that fades
        // away keeps its place and its words: without them it was an empty
        // bubble at the end of the bar, seen on slow computers.
        property rect lastIcon: Qt.rect(0, 0, 0, 0)
        property string lastName: ""
        readonly property rect icon: target ? target.mapToItem(dock.contentItem, target.iconBox) : lastIcon
        readonly property string name: target ? target.appName : lastName
        onIconChanged: if (target) lastIcon = icon
        onNameChanged: if (target) lastName = name

        pillWidth: Math.min(labelText.implicitWidth, dock.vertical ? dock.overlaySpace - Tokens.spacing.xxl : dock.width - Tokens.spacing.xxl) + Tokens.spacing.m * 2
        pillHeight: labelText.implicitHeight + Tokens.spacing.xs * 2
        // Clear of the bar.
        place: dock.besidePoint(icon, pillWidth, pillHeight)

        shownOpacity: target !== null && labelText.text.length > 0 && !dock.menuOpen && !previews.visible && !dock.launcherBackdrop && dock.levelItem === null ? 1 : 0
        Behavior on shownOpacity {
            NumberAnimation {
                duration: dock.motion.press
            }
        }

        Text {
            id: labelText
            anchors.centerIn: parent
            width: label.pillWidth - Tokens.spacing.m * 2
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: label.name
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.body
            font.weight: Tokens.font.regular
        }
    }

    // The volume of the hovered icon's application while the wheel changes
    // it: a pill where the name is, so nothing in the bar moves (Whisper,
    // ADR-0475).
    property Window volumeBubble: BarBubble {
        id: levelPill
        host: dock

        readonly property Item target: dock.levelItem
        // Kept while it fades away, as the name above.
        property rect lastIcon: Qt.rect(0, 0, 0, 0)
        property string lastName: ""
        property int lastPercent: 0
        property bool lastMuted: false
        readonly property rect icon: target ? target.mapToItem(dock.contentItem, target.iconBox) : lastIcon
        readonly property string name: target ? target.appName : lastName
        readonly property int percent: target && AppAudio.levelRevision >= 0 ? AppAudio.volume(target.soundId) : lastPercent
        readonly property bool muted: target && AppAudio.levelRevision >= 0 ? AppAudio.muted(target.soundId) : lastMuted
        onIconChanged: if (target) lastIcon = icon
        onNameChanged: if (target) lastName = name
        onPercentChanged: if (target) lastPercent = percent
        onMutedChanged: if (target) lastMuted = muted

        pillWidth: levelContent.implicitWidth + Tokens.spacing.m * 2
        pillHeight: levelContent.implicitHeight + Tokens.spacing.s * 2
        place: dock.besidePoint(icon, pillWidth, pillHeight)

        shownOpacity: target !== null && !dock.menuOpen && !dock.launcherBackdrop ? 1 : 0
        Behavior on shownOpacity {
            NumberAnimation {
                duration: dock.motion.press
            }
        }

        WhisperLevel {
            id: levelContent
            anchors.centerIn: parent
            appName: levelPill.name
            percent: levelPill.percent
            muted: levelPill.muted
        }
    }

    // Live previews of the windows of the hovered application, through KWin
    // screencasts (PipeWire). Streams exist only while the previews show.
    GlassBackground {
        id: previews

        readonly property Item task: dock.previewTask
        // Smaller when the application's windows would not fit along the
        // screen's edge.
        readonly property int windowCount: task && task.winIds ? Math.max(1, task.winIds.length) : 1
        readonly property real fittingWidth: dock.vertical
            ? ((dock.height - Tokens.spacing.s * 4) / windowCount - Tokens.font.caption * 2 - Tokens.spacing.l) * 16 / 9
            : (dock.width - Tokens.spacing.s * 4) / windowCount - Tokens.spacing.s
        readonly property real thumbWidth: Math.max(Tokens.size.iconLarge * 2, Math.min(Tokens.size.previewWidth, Math.floor(fittingWidth)))
        readonly property real thumbHeight: Math.round(thumbWidth * 9 / 16)
        readonly property rect icon: task ? task.mapToItem(dock.contentItem, task.iconBox) : Qt.rect(0, 0, 0, 0)

        visible: task !== null && task.running && task.winIds.length > 0 && !dock.menuOpen && !dock.launcherBackdrop
        width: previewRow.implicitWidth + Tokens.spacing.s * 2
        height: previewRow.implicitHeight + Tokens.spacing.s * 2
        // Beside the icon, away from the edge, inside the surface.
        readonly property point place: dock.besidePoint(icon, width, height)
        x: place.x
        y: place.y
        radius: Tokens.radius.l
        color: Tokens.color.panel

        onVisibleChanged: dock.updateInputRegion()
        onXChanged: dock.updateInputRegion()
        onYChanged: dock.updateInputRegion()
        onWidthChanged: dock.updateInputRegion()
        onHeightChanged: dock.updateInputRegion()

        HoverHandler {
            id: previewsHover
            onHoveredChanged: {
                if (!hovered) {
                    dock.dropPreviews();
                }
            }
        }

        // The gap between the thumbnails and their icon: the pointer crosses
        // it on the way up without the thumbnails going.
        Item {
            id: previewBridge
            readonly property bool hovered: bridgeHover.hovered
            x: dock.edge === "left" ? -width : dock.edge === "right" ? previews.width : previews.icon.x - previews.x
            y: dock.edge === "top" ? -height : dock.edge === "bottom" ? previews.height : previews.icon.y - previews.y
            width: dock.vertical ? Tokens.spacing.s * 2 : previews.icon.width
            height: dock.vertical ? previews.icon.height : Tokens.spacing.s * 2
            HoverHandler {
                id: bridgeHover
                onHoveredChanged: if (!hovered) dock.dropPreviews()
            }
        }

        // A row beside a lying bar, a column beside an upright one.
        Grid {
            id: previewRow
            anchors.centerIn: parent
            spacing: Tokens.spacing.s
            columns: dock.vertical ? 1 : -1

            Repeater {
                model: previews.visible ? previews.task.winIds : []

                delegate: Item {
                    id: card

                    required property var modelData
                    required property int index

                    width: previews.thumbWidth
                    height: previews.thumbHeight + titleText.implicitHeight + Tokens.spacing.s

                    Accessible.role: Accessible.Button
                    Accessible.name: titleText.text

                    TapHandler {
                        onTapped: {
                            const task = previews.task;
                            dock.previewTask = null;
                            task.activateWindow(task.model.IsGroupParent ? card.index : -1);
                        }
                    }

                    Rectangle {
                        id: frame
                        width: parent.width
                        height: previews.thumbHeight
                        radius: Tokens.radius.s
                        color: Tokens.color.control
                        clip: true

                        // Wayland: a KWin screencast through PipeWire, always
                        // visible because KPipeWire only runs the stream of a
                        // visible item. X11: KWin's thumbnail of the window
                        // (ADR-0219). The icon covers either until the first
                        // frame arrives (and for minimized windows).
                        readonly property bool x11: SessionControl.sessionType === "x11"
                        readonly property bool ready: x11 ? (x11Thumbnail.item ? x11Thumbnail.item.thumbnailAvailable : false) : thumbnail.ready
                        // Sharp at 100, 125, 150 and 200% (item 16). KWin
                        // streams the window at its own size, many times the
                        // preview's: sampled straight down, every few pixels
                        // of text were skipped and the preview looked
                        // pixelated. The stream is drawn into a layer four
                        // times the preview's size in device pixels (at most
                        // half the window's size per step) and the layer is
                        // reduced with mipmaps, which average every pixel.
                        // The layer exists only while the preview is open.
                        readonly property real captureScale: 4

                        PipeWire.PipeWireSourceItem {
                            id: thumbnail
                            width: Math.round(frame.width * frame.captureScale)
                            height: Math.round(frame.height * frame.captureScale)
                            scale: 1 / frame.captureScale
                            transformOrigin: Item.TopLeft
                            smooth: true
                            visible: !frame.x11
                            nodeId: frame.x11 ? 0 : screencast.nodeId
                            layer.enabled: !frame.x11
                            layer.smooth: true
                            layer.mipmap: true

                            TaskManager.ScreencastingRequest {
                                id: screencast
                                uuid: frame.x11 ? "" : card.modelData
                            }
                        }

                        Loader {
                            id: x11Thumbnail
                            anchors.fill: parent
                            active: frame.x11
                            sourceComponent: PlasmaCore.WindowThumbnail {
                                winId: card.modelData
                            }
                        }

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: Tokens.size.iconLarge
                            height: width
                            source: previews.task ? previews.task.model.decoration : ""
                            visible: !frame.ready
                        }
                    }

                    Text {
                        id: titleText
                        anchors.top: frame.bottom
                        anchors.topMargin: Tokens.spacing.s
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: previews.task ? previews.task.windowTitle(card.index) : ""
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.caption
                    }
                }
            }
        }
    }
}
