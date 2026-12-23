/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

import org.@DISTRO_ID@.design

import ShellPrivate

// The controls of the taskbar's live activities (docs/design/taskbar-layout),
// beside the pill. The activity the pill showed stands first on a large card
// with all its controls; the others follow on compact cards, which a click
// makes the large one. The files kept always show whole, and at the bottom a
// timer or a stopwatch can be started. The popover is born from the pill,
// its cards come in one after the other and slide when they change places.
// 320 px wide, corners of 20, on the popover spring; it follows the bar and
// scrolls when it is taller than the screen.
ShellPopup {
    id: popover

    // The pill it belongs to (TaskbarActivity.qml), for what it shows.
    // Brings forward the window of the application with this desktop entry
    // or name, restoring it if it was minimized. False when it has none.
    function activateWindowOf(entry, name) {
        if (!tasksModel)
            return false;
        // A player without a desktop entry names itself loosely (Liner says
        // "@liner/client"): the scope of such a name is the application's, and
        // the bus name of a Chromium player carries its process.
        const scoped = /^@([^/]+)\//.exec(String(name || ""));
        const wanted = [entry, name, scoped ? scoped[1] : ""].map(text => String(text || "").replace(/\.desktop$/, "").toLowerCase()).filter(text => text.length > 0);
        const instance = /\.instance(\d+)$/.exec(String(MediaPlayer.service || ""));
        const process = instance ? Number(instance[1]) : 0;
        // Liner's Chromium MPRIS endpoint can omit DesktopEntry and report
        // its internal package name instead of the desktop application's ID.
        if (!entry && wanted.includes("@liner/client"))
            wanted.push("liner");
        for (let i = 0; i < tasksModel.count; ++i) {
            const index = tasksModel.makeModelIndex(i);
            const id = String(tasksModel.data(index, TaskManager.AbstractTasksModel.AppId) || "").replace(/\.desktop$/, "").toLowerCase();
            const title = String(tasksModel.data(index, TaskManager.AbstractTasksModel.AppName) || "").toLowerCase();
            if (!(process > 0 && Number(tasksModel.data(index, TaskManager.AbstractTasksModel.AppPid)) === process)
                && !wanted.some(text => id === text || title === text || id.split(".").pop() === text.split(".").pop()))
                continue;
            if (tasksModel.data(index, TaskManager.AbstractTasksModel.IsGroupParent)) {
                tasksModel.requestActivate(tasksModel.makeModelIndex(i, 0));
                return true;
            }
            if (tasksModel.data(index, TaskManager.AbstractTasksModel.IsWindow)) {
                tasksModel.requestActivate(index);
                return true;
            }
        }
        return false;
    }

    property Item pill: null
    // The windows, for showing the application of a call.
    property var tasksModel: null
    // The volume of each application and the output were asked for.
    signal mixerRequested(Item source)
    // The player's queue is open on its card.
    property bool queueShown: false
    // The activities shown: the pill's, and the last ones while the
    // popover closes after they ended.
    readonly property var liveActivities: pill ? pill.activities : []
    property var activities: []
    onLiveActivitiesChanged: if (liveActivities.length > 0) activities = liveActivities
    function listed(key) {
        return activities.indexOf(key) >= 0;
    }
    // The cards wanted, in the activities' order: the camera and the shared
    // screen have one each.
    readonly property var wantedKeys: {
        if (!pill)
            return [];
        const list = activities.filter(key => key !== "privacy");
        if (pill.cameraActive)
            list.push("camera");
        if (pill.sharingActive)
            list.push("sharing");
        return list;
    }
    readonly property int cardCount: wantedKeys.length
    readonly property bool stacked: cardCount > 1
    // The activity on the large card.
    property string primary: ""
    onPrimaryChanged: if (opened) arrange()
    onWantedKeysChanged: if (opened) arrange()

    ListModel {
        id: cards
    }
    function indexOfCard(key) {
        for (let i = 0; i < cards.count; ++i) {
            if (cards.get(i).key === key)
                return i;
        }
        return -1;
    }
    // Brings the cards to what is wanted, moving the ones that stay.
    function arrange() {
        const wanted = wantedKeys.slice();
        if (wanted.indexOf(primary) < 0) {
            const turn = pill && wanted.indexOf(pill.turn) >= 0 ? pill.turn : wanted.length > 0 ? wanted[0] : "";
            if (turn !== primary) {
                primary = turn;
                return;
            }
        }
        const first = wanted.indexOf(primary);
        if (first > 0)
            wanted.unshift(wanted.splice(first, 1)[0]);
        for (let i = 0; i < cards.count; ++i)
            cards.setProperty(i, "leaving", wanted.indexOf(cards.get(i).key) < 0);
        let place = 0;
        for (const key of wanted) {
            while (place < cards.count && cards.get(place).leaving)
                ++place;
            const found = indexOfCard(key);
            if (found < 0)
                cards.insert(place, { key: key, leaving: false });
            else if (found !== place)
                cards.move(found, place, 1);
            ++place;
        }
    }
    function drop(key) {
        const found = indexOfCard(key);
        if (found >= 0 && cards.get(found).leaving)
            cards.remove(found);
    }
    onVisibleChanged: if (!visible) {
        settled = false;
        cards.clear();
    }

    // Sizes follow the screen (Tokens.screenScale).
    readonly property real k: Tokens.screenScale(screenWidth, screenHeight)
    function px(value) {
        return Math.round(value * k);
    }
    readonly property int padding: px(18)

    // Brings forward the window an agent works in: the first of its
    // processes, from the agent up to its parents, that owns one, and of
    // several windows the one named after the folder.
    function activateAgent(session) {
        if (!tasksModel || !session)
            return false;
        for (const pid of session.pids) {
            let found = null;
            for (let row = 0; row < tasksModel.count; ++row) {
                const group = tasksModel.makeModelIndex(row);
                const children = tasksModel.rowCount(group);
                for (let child = 0; child < Math.max(1, children); ++child) {
                    const window = children > 0 ? tasksModel.makeModelIndex(row, child) : group;
                    if (tasksModel.data(window, TaskManager.AbstractTasksModel.AppPid) !== pid
                        || !tasksModel.data(window, TaskManager.AbstractTasksModel.IsWindow))
                        continue;
                    if (!found || String(tasksModel.data(window, Qt.DisplayRole)).includes(session.folder))
                        found = window;
                }
            }
            if (found) {
                tasksModel.requestActivate(found);
                return true;
            }
        }
        return false;
    }

    function openFor(item) {
        if (item.eventKind === "agentdone") {
            pill = item;
            activateAgent(item.finishedTurn);
            return;
        }
        pill = item;
        moveTo(item);
        setTrigger(item);
        toggle();
    }

    // Nothing going on any more: the popover goes too.
    Connections {
        target: popover.pill
        function onHasActivitiesChanged() {
            if (popover.pill && !popover.pill.hasActivities)
                popover.close();
        }
    }

    // The place in the track, read now and then while it shows.
    Timer {
        running: popover.opened && popover.listed("media") && MediaPlayer.playing
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: MediaPlayer.refreshPosition()
    }

    // The focus ring shows for the keyboard only: a popover opened with
    // the mouse shows none (Nightly 4, item 15). Only the keyboard moves
    // the focus after the first control has it.
    property bool keyboardNav: false
    property Item firstFocus: null
    property Item playButton: null
    // Laid out once: from then on a change of height is a movement.
    property bool settled: false
    onOpenedChanged: {
        if (pill)
            pill.popoverOpen = opened;
        if (opened) {
            keyboardNav = false;
            firstFocus = null;
            queueShown = false;
            scroller.contentY = 0;
            primary = pill && wantedKeys.indexOf(pill.turn) >= 0 ? pill.turn : "";
            arrange();
            // Initial focus on Play/Pause for the music, else the first
            // control.
            Qt.callLater(() => {
                popover.settled = true;
                const first = popover.primary === "media" && popover.playButton ? popover.playButton : column.nextItemInFocusChain(true);
                if (first)
                    first.forceActiveFocus();
                popover.firstFocus = first;
            });
        }
    }

    title: stacked ? i18nc("@title the popover of the live activities", "Activities") : pill ? pill.spokenText : ""
    motionPreset: Motion.popover
    panelRadius: Tokens.radius.activityPopover
    panelWidth: Math.min(px(Tokens.size.activityPopoverWidth), screenWidth - Tokens.size.panelGap * 2)
    besideBar: true
    leavesWithBar: true
    panelHeight: Math.min(column.implicitHeight + padding * 2, besideHeight)
    Spring on panelHeight {
        preset: Motion.morph
        enabled: popover.settled && popover.opened
    }
    // The surface keeps one size while the panel's height moves.
    reservedArea: Qt.rect(panelX, besideY(besideHeight), panelWidth, besideHeight)
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    // A round button of the player.
    component PlayerButton: Item {
        id: round
        scale: !Tokens.motion.enabled || Motion.reduced ? 1 : roundTap.pressed ? 0.94 : 1
        Behavior on scale {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.fast
            }
        }
        property string iconName
        property string label
        property bool main: false
        signal activated()
        implicitWidth: popover.px(Tokens.size.taskbarButton)
        implicitHeight: popover.px(Tokens.size.taskbarButton)
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: activated()
        Keys.onReturnPressed: activated()
        Keys.onEnterPressed: activated()
        Keys.onSpacePressed: activated()
        HoverHandler {
            id: roundHover
        }
        TapHandler {
            id: roundTap
            onTapped: round.activated()
        }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: roundTap.pressed ? Tokens.color.controlPressed
                : roundHover.hovered || round.main ? Tokens.color.controlHover : "transparent"
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -Tokens.spacing.xxs
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: round.activeFocus && popover.keyboardNav
        }
        MorphIcon {
            anchors.centerIn: parent
            width: round.main ? 22 : Tokens.size.icon
            height: width
            source: round.iconName
            color: Tokens.color.text
        }
    }

    // A button of a row of actions; destructive ones in red text.
    component ActionButton: Item {
        id: action
        scale: !Tokens.motion.enabled || Motion.reduced ? 1 : actionTap.pressed ? 0.94 : 1
        Behavior on scale {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.fast
            }
        }
        property string text
        property bool destructive: false
        // One of several choices: whether it is the one in use.
        property bool checkable: false
        property bool chosen: false
        signal activated()
        Layout.fillWidth: true
        implicitWidth: label.implicitWidth + Tokens.spacing.l * 2
        implicitHeight: popover.px(34)
        activeFocusOnTab: true
        Accessible.role: checkable ? Accessible.RadioButton : Accessible.Button
        Accessible.checkable: checkable
        Accessible.checked: chosen
        Accessible.name: text
        Accessible.onPressAction: activated()
        Keys.onReturnPressed: activated()
        Keys.onEnterPressed: activated()
        Keys.onSpacePressed: activated()
        HoverHandler {
            id: actionHover
        }
        TapHandler {
            id: actionTap
            onTapped: action.activated()
        }
        Rectangle {
            anchors.fill: parent
            radius: Tokens.radius.m
            color: actionTap.pressed ? Tokens.color.controlPressed : actionHover.hovered ? Tokens.color.controlHover : Tokens.color.control
            border.width: action.chosen ? 2 : 0
            border.color: Tokens.color.accent
            Behavior on color {
                enabled: Tokens.motion.enabled
                ColorAnimation {
                    duration: Tokens.motion.fast
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -Tokens.spacing.xxs
            radius: Tokens.radius.m + Tokens.spacing.xxs
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: action.activeFocus && popover.keyboardNav
        }
        Text {
            id: label
            anchors.centerIn: parent
            width: parent.width - Tokens.spacing.s * 2
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: action.text
            color: action.destructive ? Tokens.color.destructiveText : Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
    }

    // A thin bar of progress.
    // A bar of progress; with seekable it is also the track's scrubber: a
    // click or a drag moves the player there, the arrow keys move it by 5
    // seconds. A player that cannot seek (CanSeek false) gets the plain bar,
    // which takes no input (Nightly 4, item 7).
    component Progress: Item {
        id: prog
        property real value: 0
        property color fill: Tokens.color.accent
        property bool seekable: false
        // The size of one key step, as a share of the whole.
        property real step: 0.02
        property real dragFraction: 0
        // A step forward moves there; a drag is followed at once.
        property real eased: value
        Behavior on eased {
            // Not for a place chosen by hand: the bar is already there.
            enabled: Tokens.motion.enabled && popover.settled && !scrub.active && !prog.placing
            NumberAnimation {
                duration: Tokens.motion.normal
                easing.type: Tokens.motion.easing
            }
        }
        readonly property real shown: scrub.active ? dragFraction : eased
        signal seeked(real fraction)
        // While a chosen place is being taken, so that the bar does not set
        // out again from where it was before the drag.
        property bool placing: false
        function place(fraction) {
            placing = true;
            dragFraction = fraction;
            seeked(fraction);
            Qt.callLater(() => prog.placing = false);
        }
        Layout.fillWidth: true
        implicitHeight: seekable ? 18 : 5
        activeFocusOnTab: seekable
        function clamped(x) {
            return Math.max(0, Math.min(1, x / Math.max(1, prog.width)));
        }
        Keys.onLeftPressed: if (seekable) seeked(Math.max(0, value - step))
        Keys.onRightPressed: if (seekable) seeked(Math.min(1, value + step))
        Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 5
            radius: height / 2
            color: Qt.alpha(Tokens.color.text, Tokens.dark ? 0.14 : 0.10)
            clip: true
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, prog.shown))
                height: parent.height
                radius: height / 2
                color: prog.fill
            }
        }
        Rectangle {
            visible: prog.seekable && (scrubHover.hovered || scrub.active || prog.activeFocus)
            width: 12
            height: 12
            radius: 6
            color: Tokens.color.text
            anchors.verticalCenter: parent.verticalCenter
            x: Math.round(Math.max(0, Math.min(1, prog.shown)) * (prog.width - width))
        }
        HoverHandler {
            id: scrubHover
            enabled: prog.seekable
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            enabled: prog.seekable
            onTapped: eventPoint => prog.place(prog.clamped(eventPoint.position.x))
        }
        DragHandler {
            id: scrub
            enabled: prog.seekable
            target: null
            yAxis.enabled: false
            onCentroidChanged: if (active) prog.dragFraction = prog.clamped(centroid.position.x)
            onActiveChanged: if (!active) prog.place(prog.dragFraction)
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -Tokens.spacing.xxs
            radius: Tokens.radius.m
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: prog.activeFocus && popover.keyboardNav
        }
    }

    // A line of detail on a card.
    component Detail: Text {
        Layout.fillWidth: true
        visible: text.length > 0
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.caption
    }

    // The controls of a large card; the card gives its activity.
    component Body: ColumnLayout {
        readonly property string key: parent && parent.cardKey !== undefined ? parent.cardKey : ""
        width: parent ? parent.width : 0
        spacing: Tokens.spacing.m
    }

    // The large time of a card, its digits rolling.
    component BigTime: RollingText {
        Layout.fillWidth: true
        alignRight: false
        pixelSize: Tokens.font.activityTime
        animate: popover.opened
    }

    // The control the keyboard moves to stays in sight.
    onActiveFocusItemChanged: {
        if (firstFocus && activeFocusItem && activeFocusItem !== firstFocus)
            keyboardNav = true;
        Qt.callLater(showFocused);
    }
    function showFocused() {
        const item = popover.activeFocusItem;
        if (!item || !scroller.interactive)
            return;
        let parent = item;
        while (parent && parent !== column)
            parent = parent.parent;
        if (!parent)
            return;
        const top = item.mapToItem(column, 0, 0).y;
        if (top < scroller.contentY)
            scroller.contentY = Math.max(0, top - Tokens.spacing.m);
        else if (top + item.height > scroller.contentY + scroller.height)
            scroller.contentY = Math.min(scroller.contentHeight - scroller.height, top + item.height - scroller.height + Tokens.spacing.m);
    }

    Flickable {
        id: scroller

        x: popover.padding
        y: popover.padding
        width: popover.panelWidth - popover.padding * 2
        height: popover.panelHeight - popover.padding * 2
        contentWidth: width
        contentHeight: column.implicitHeight
        interactive: contentHeight > height
        // Only while it scrolls, so a focus ring at the edge is whole.
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column

            width: scroller.width
            spacing: Tokens.spacing.s
            // Cards that change places slide there.
            move: Transition {
                enabled: Tokens.motion.enabled && !Motion.reduced && popover.settled
                NumberAnimation {
                    properties: "y"
                    duration: Tokens.motion.slow
                    easing.type: Tokens.motion.easing
                }
            }

            Accessible.role: Accessible.Dialog
            Accessible.name: popover.title

            Repeater {
                model: cards
                delegate: TaskbarActivityCard {
                    id: entry
                    required property int index
                    required property var model
                    width: column.width
                    pill: popover.pill
                    key: model.key
                    leaving: model.leaving
                    order: index
                    live: popover.opened
                    keyboardNav: popover.keyboardNav
                    large: key === popover.primary || key === "shelf"
                    heading: key === "shelf" ? i18nc("@title the files kept for the session", "Kept files") : ""
                    body: popover.bodyFor(popover.pill ? popover.pill.kindOf(key) : "")
                    onPromoted: popover.primary = key
                    onGone: popover.drop(key)
                }
            }
        }
    }

    function bodyFor(kind) {
        switch (kind) {
        case "call": return callBody;
        case "sharing": return sharingBody;
        case "recording": return recordingBody;
        case "lowbattery": return batteryBody;
        case "download": return transferBody;
        case "shelf": return shelfBody;
        case "timer": return timerBody;
        case "focus": return focusBody;
        case "stopwatch": return stopwatchBody;
        case "awake": return awakeBody;
        case "media": return mediaBody;
        case "agents": return agentsBody;
        case "updates":
        case "updatefailed": return updateBody;
        }
        return null;
    }

    // A call: the microphone in use.
    Component {
        id: callBody
        Body {
            BigTime {
                text: popover.pill ? popover.pill.clock(popover.pill.callSeconds) : ""
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.s
                ActionButton {
                    text: IslandService.microphoneMuted ? i18nc("@action:button", "Turn Microphone On") : i18nc("@action:button", "Mute Microphone")
                    onActivated: IslandService.toggleMicrophoneMute()
                }
                ActionButton {
                    visible: IslandService.recordingPid > 0 && popover.tasksModel !== null
                    text: i18nc("@action:button bring the application of the call to the front", "Show")
                    onActivated: {
                        const task = popover.callTask();
                        if (task)
                            popover.tasksModel.requestActivate(task);
                        popover.close();
                    }
                }
            }
        }
    }

    // The screen being shared. The portal's own menu ends it, shown at the
    // pill.
    Component {
        id: sharingBody
        Body {
            RowLayout {
                Layout.fillWidth: true
                ActionButton {
                    text: i18nc("@action:button opens the menu that ends screen sharing", "Stop Sharing…")
                    destructive: true
                    onActivated: {
                        popover.close();
                        Tray.screenSharingMenu(popover.pill);
                    }
                }
            }
        }
    }

    Component {
        id: recordingBody
        Body {
            BigTime {
                visible: text.length > 0
                text: popover.pill ? popover.pill.recordingTime : ""
            }
            RowLayout {
                Layout.fillWidth: true
                ActionButton {
                    text: i18nc("@action:button", "Stop Recording")
                    destructive: true
                    onActivated: IslandService.stopScreenRecording()
                }
            }
        }
    }

    Component {
        id: batteryBody
        Body {
            Progress {
                fill: Tokens.color.destructiveText
                value: BatteryStatus.percent / 100
            }
            RowLayout {
                visible: BatteryStatus.energySaverAvailable
                Layout.fillWidth: true
                ActionButton {
                    text: BatteryStatus.energySaver ? i18nc("@action:button", "Turn Off Power Saver") : i18nc("@action:button", "Turn On Power Saver")
                    onActivated: BatteryStatus.energySaver = !BatteryStatus.energySaver
                }
            }
        }
    }

    // A download or a file copy: how much, how fast, how long.
    Component {
        id: transferBody
        Body {
            id: transferCard
            readonly property QtObject job: popover.pill ? popover.pill.jobFor(key) : null
            readonly property var details: job ? job.jobDetails : null
            // A browser does not say how large its download will be.
            readonly property bool measured: job !== null && job.percent >= 0
            RowLayout {
                Layout.fillWidth: true
                BigTime {
                    text: !transferCard.job ? "" : transferCard.measured ? i18nc("@info:status percentage", "%1%", transferCard.job.percent)
                        : Qt.locale().formattedDataSize(transferCard.job.processedBytes, 1)
                }
            }
            Progress {
                visible: transferCard.measured
                fill: Tokens.color.accent
                value: transferCard.job ? transferCard.job.percent / 100 : 0
                Accessible.role: Accessible.ProgressBar
                Accessible.name: transferCard.job ? i18nc("@info:accessibility", "%1 percent", transferCard.job.percent) : ""
            }
            Detail {
                font.family: Tokens.font.data
                font.pixelSize: Tokens.font.small
                font.features: Tokens.font.tabular
                text: {
                    const details = transferCard.details;
                    if (!details)
                        return "";
                    const paused = transferCard.job.paused;
                    const parts = [];
                    if (details.totalBytes > 0)
                        parts.push(i18nc("@info %1 done, %2 total", "%1 of %2", Qt.locale().formattedDataSize(details.processedBytes, 1), Qt.locale().formattedDataSize(details.totalBytes, 1)));
                    if (details.speed > 0 && !paused)
                        parts.push(i18nc("@info a speed per second", "%1/s", Qt.locale().formattedDataSize(details.speed, 0)));
                    if (details.speed > 0 && details.totalBytes > details.processedBytes && !paused) {
                        const seconds = (details.totalBytes - details.processedBytes) / details.speed;
                        parts.push(seconds >= 60 ? i18ncp("@info time left", "%1 min left", "%1 min left", Math.ceil(seconds / 60))
                                                 : i18ncp("@info time left", "%1 s left", "%1 s left", Math.max(1, Math.ceil(seconds))));
                    }
                    // A line breaks between the parts, not inside one.
                    return parts.map(part => part.replace(/ /g, "\u00a0")).join(" · ");
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.s
                ActionButton {
                    visible: transferCard.details !== null && transferCard.details.suspendable
                    text: transferCard.job && transferCard.job.paused ? i18nc("@action:button a transfer", "Resume") : i18nc("@action:button a transfer", "Pause")
                    onActivated: transferCard.job.paused ? popover.pill.resumeJob(transferCard.job) : popover.pill.suspendJob(transferCard.job)
                }
                ActionButton {
                    readonly property url file: transferCard.job ? transferCard.job.target : ""
                    visible: file.toString().length > 0
                    text: i18nc("@action:button", "Show in Files")
                    onActivated: {
                        SessionControl.showFile(file);
                        popover.close();
                    }
                }
                ActionButton {
                    visible: transferCard.details !== null && transferCard.details.killable
                    text: i18nc("@action:button a transfer", "Cancel")
                    destructive: true
                    onActivated: popover.pill.killJob(transferCard.job)
                }
            }
        }
    }

    // The files kept for the session: copies in Temporary (ADR-0929),
    // listed, dragged out, opened or removed. Removing one deletes only its
    // copy, for good; the file that was dropped is never touched.
    Component {
        id: shelfBody
        Body {
            spacing: Tokens.spacing.s
            Detail {
                text: i18nc("@info", "These are copies in Temporary. Drag one out to use it. Removing one deletes only the copy.")
            }
            Repeater {
                model: FileShelf
                delegate: Item {
                    id: keptRow
                    required property int index
                    required property string url
                    required property string name
                    Layout.fillWidth: true
                    implicitHeight: popover.px(40)
                    activeFocusOnTab: true
                    Accessible.role: Accessible.ListItem
                    Accessible.name: keptRow.name
                    Accessible.description: i18nc("@info:whatsthis", "Opens the file")
                    Accessible.onPressAction: SessionControl.openUrl(keptRow.url)
                    Keys.onReturnPressed: SessionControl.openUrl(keptRow.url)
                    Keys.onEnterPressed: SessionControl.openUrl(keptRow.url)
                    Keys.onSpacePressed: SessionControl.openUrl(keptRow.url)

                    // It lifts while it is dragged.
                    opacity: keptDrag.active ? 0.6 : 1
                    scale: !Tokens.motion.enabled || Motion.reduced ? 1 : keptDrag.active || keptTap.pressed ? 0.96 : 1
                    Behavior on scale {
                        enabled: Tokens.motion.enabled
                        NumberAnimation {
                            duration: Tokens.motion.fast
                        }
                    }

                    // Dragged out as a file, with a copy only: the file
                    // itself is never moved by the shelf.
                    Drag.active: keptDrag.active
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.CopyAction
                    Drag.proposedAction: Qt.CopyAction
                    Drag.mimeData: ({ "text/uri-list": keptRow.url + String.fromCharCode(13, 10), "text/plain": keptRow.url })
                    DragHandler {
                        id: keptDrag
                        target: null
                    }
                    TapHandler {
                        id: keptTap
                        onTapped: SessionControl.openUrl(keptRow.url)
                    }
                    HoverHandler {
                        id: keptHover
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Tokens.radius.m
                        color: keptTap.pressed ? Tokens.color.controlPressed
                            : keptHover.hovered ? Tokens.color.controlHover : Tokens.color.control
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -Tokens.spacing.xxs
                        radius: Tokens.radius.m + Tokens.spacing.xxs
                        color: "transparent"
                        border.width: 2
                        border.color: Tokens.color.focusRing
                        visible: keptRow.activeFocus && popover.keyboardNav
                    }
                    Kirigami.Icon {
                        id: keptIcon
                        anchors.left: parent.left
                        anchors.leftMargin: Tokens.spacing.s
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.size.iconMedium
                        height: width
                        source: SessionControl.iconForUrl(keptRow.url)
                    }
                    Text {
                        anchors.left: keptIcon.right
                        anchors.leftMargin: Tokens.spacing.s
                        anchors.right: removeKept.left
                        anchors.rightMargin: Tokens.spacing.xs
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideMiddle
                        textFormat: Text.PlainText
                        text: keptRow.name
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                    }
                    PlayerButton {
                        id: removeKept
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.spacing.xxs
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "window-close-symbolic"
                        label: i18nc("@action:button take a file out of the kept list", "Remove %1", keptRow.name)
                        onActivated: FileShelf.remove(keptRow.index)
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                ActionButton {
                    visible: FileShelf.count > 1
                    text: i18nc("@action:button take all files out of the kept list", "Clear All")
                    onActivated: FileShelf.clear()
                }
            }
        }
    }

    // The timer's controls while it runs.
    Component {
        id: timerBody
        Body {
            BigTime {
                text: popover.pill ? popover.pill.clock(IslandTimer.remaining) : ""
            }
            Progress {
                fill: Tokens.color.accent
                value: IslandTimer.total > 0 ? 1 - IslandTimer.remaining / IslandTimer.total : 0
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.s
                ActionButton {
                    text: IslandTimer.paused ? i18nc("@action:button the timer", "Resume") : i18nc("@action:button the timer", "Pause")
                    onActivated: IslandTimer.paused ? IslandTimer.resume() : IslandTimer.pause()
                }
                ActionButton {
                    text: i18nc("@action:button add one minute to the timer", "+1 min")
                    onActivated: IslandTimer.addTime(60)
                }
                ActionButton {
                    text: i18nc("@action:button the timer", "Cancel")
                    destructive: true
                    onActivated: IslandTimer.stop()
                }
            }
        }
    }

    // A Focus session of a desktop Timer widget.
    Component {
        id: focusBody
        Body {
            id: focusCard
            readonly property QtObject session: popover.pill ? popover.pill.focusSource : null
            BigTime {
                text: popover.pill ? popover.pill.figureOf("focus") : ""
            }
            Progress {
                fill: Tokens.color.accent
                value: popover.pill ? Math.max(0, popover.pill.progressOf("focus")) : 0
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.s
                ActionButton {
                    text: focusCard.session && focusCard.session.running ? i18nc("@action:button the timer", "Pause") : i18nc("@action:button the timer", "Resume")
                    onActivated: focusCard.session.toggle()
                }
                ActionButton {
                    text: i18nc("@action:button end the focus session", "End Session")
                    destructive: true
                    onActivated: focusCard.session.setFocusEnded()
                }
            }
        }
    }

    Component {
        id: stopwatchBody
        Body {
            BigTime {
                text: Stopwatch.text
                Accessible.name: i18nc("@info:accessibility %1 time counted", "Stopwatch, %1", Stopwatch.text)
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.s
                ActionButton {
                    text: Stopwatch.running ? i18nc("@action:button the stopwatch", "Pause")
                        : Stopwatch.hasTime ? i18nc("@action:button the stopwatch", "Resume")
                        : i18nc("@action:button the stopwatch", "Start")
                    onActivated: Stopwatch.toggle()
                }
                ActionButton {
                    visible: Stopwatch.hasTime && !Stopwatch.running
                    text: i18nc("@action:button put the stopwatch back to zero", "Reset")
                    destructive: true
                    onActivated: Stopwatch.reset()
                }
            }
        }
    }

    Component {
        id: awakeBody
        Body {
            BigTime {
                visible: KeepAwake.timed
                text: KeepAwake.remainingText
                Accessible.name: i18nc("@info:status %1 a length of time such as 1 h 12 min", "%1 left", KeepAwake.remainingText)
            }
            Progress {
                visible: KeepAwake.timed
                fill: Tokens.color.accent
                value: KeepAwake.total > 0 ? KeepAwake.remaining / KeepAwake.total : 0
            }
            Detail {
                // With an end, the line under the name says when.
                visible: !KeepAwake.timed
                text: i18nc("@info", "The computer does not go to sleep on its own.")
            }
            Detail {
                visible: !KeepAwake.keepScreenOn
                text: i18nc("@info", "The screen can dim, turn off and lock. The computer stays awake.")
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.s
                uniformCellSizes: true
                ActionButton {
                    visible: KeepAwake.timed
                    text: i18nc("@action:button make Keep Awake last longer", "+30 min")
                    onActivated: KeepAwake.addTime(30 * 60)
                }
                ActionButton {
                    text: i18nc("@action:button stop Keep Awake", "Stop")
                    destructive: true
                    onActivated: KeepAwake.stop()
                }
            }
        }
    }

    // The music: the place in the track, the waves and the transport.
    Component {
        id: mediaBody
        Body {
            id: player
            spacing: Tokens.spacing.xs
            Progress {
                visible: MediaPlayer.length > 0
                fill: popover.pill ? popover.pill.mediaAccent : Tokens.color.accent
                value: MediaPlayer.length > 0 ? MediaPlayer.position / MediaPlayer.length : 0
                seekable: MediaPlayer.canSeek
                step: MediaPlayer.length > 0 ? 5 / MediaPlayer.length : 0.02
                onSeeked: fraction => MediaPlayer.setPosition(fraction * MediaPlayer.length)
                Accessible.role: seekable ? Accessible.Slider : Accessible.ProgressBar
                Accessible.name: i18nc("@info:accessibility %1 time played, %2 length", "%1 of %2", popover.pill ? popover.pill.trackClock(MediaPlayer.position) : "", popover.pill ? popover.pill.trackClock(MediaPlayer.length) : "")
            }
            RowLayout {
                visible: MediaPlayer.length > 0
                Layout.fillWidth: true
                Text {
                    textFormat: Text.PlainText
                    text: popover.pill ? popover.pill.trackClock(MediaPlayer.position) : ""
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.data
                    font.pixelSize: Tokens.font.small
                    font.features: Tokens.font.tabular
                }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: bigWaves.implicitHeight
                    // The waves of the music, between the two times.
                    ActivityWaves {
                        id: bigWaves
                        anchors.centerIn: parent
                        color: popover.pill ? popover.pill.mediaAccent : Tokens.color.accent
                        running: popover.opened && MediaPlayer.playing && Appearance.animationLevel === Appearance.Full
                    }
                }
                Text {
                    textFormat: Text.PlainText
                    text: popover.pill ? popover.pill.trackClock(MediaPlayer.length) : ""
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.data
                    font.pixelSize: Tokens.font.small
                    font.features: Tokens.font.tabular
                }
            }
            RowLayout {
                id: transportRow
                Layout.alignment: Qt.AlignHCenter
                spacing: 18
                    PlayerButton {
                        iconName: "media-skip-backward-symbolic"
                        label: i18nc("@action:button", "Previous")
                        onActivated: MediaPlayer.previous()
                    }
                    PlayerButton {
                        id: mainPlayerButton
                        main: true
                        iconName: MediaPlayer.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                        label: MediaPlayer.playing ? i18nc("@action:button", "Pause") : i18nc("@action:button", "Play")
                        onActivated: MediaPlayer.playPause()
                        Component.onCompleted: popover.playButton = mainPlayerButton
                    }
                    PlayerButton {
                        iconName: "media-skip-forward-symbolic"
                        label: i18nc("@action:button", "Next")
                        onActivated: MediaPlayer.next()
                    }
                }
            // Which player the pill follows, when several have something to
            // play.
            Flow {
                visible: MediaPlayer.sources.length > 1
                Layout.fillWidth: true
                spacing: Tokens.spacing.xs
                Accessible.role: Accessible.Grouping
                Accessible.name: i18nc("@title:group the players that have something to play", "Player")
                ActionButton {
                    width: Math.min(implicitWidth, parent.width)
                    height: implicitHeight
                    checkable: true
                    text: i18nc("@item:inmenu follow the player that started last", "Automatic")
                    chosen: MediaPlayer.selectedSource === ""
                    onActivated: MediaPlayer.selectSource("")
                }
                Repeater {
                    model: MediaPlayer.sources.length > 1 ? MediaPlayer.sources : []
                    delegate: ActionButton {
                        required property var modelData
                        width: Math.min(implicitWidth, popover.panelWidth - popover.padding * 4)
                        height: implicitHeight
                        checkable: true
                        text: modelData.identity
                        chosen: MediaPlayer.selectedSource === modelData.service
                        onActivated: MediaPlayer.selectSource(modelData.service)
                    }
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: Tokens.spacing.s
                rowSpacing: Tokens.spacing.s
                ActionButton {
                    text: i18nc("@action:button the sound of each application", "Volume Mixer")
                    onActivated: {
                        popover.close();
                        popover.mixerRequested(popover.pill);
                    }
                }
                ActionButton {
                    text: i18nc("@action:button raise the window of the app that plays", "Open Player")
                    onActivated: {
                        // Its window is brought forward through the bar's own
                        // list of windows: many players say they can be raised
                        // and then are not, as Wayland lets no application
                        // take the front by itself.
                        if (!popover.activateWindowOf(MediaPlayer.desktopEntry, MediaPlayer.identity)
                            && !MediaPlayer.raise() && MediaPlayer.desktopEntry.length > 0)
                            SessionControl.launch(MediaPlayer.desktopEntry);
                        popover.close();
                    }
                }
                ActionButton {
                    visible: MediaQueue.available
                    Layout.columnSpan: 2
                    text: popover.queueShown ? i18nc("@action:button the player's list of tracks", "Hide Queue")
                        : i18nc("@action:button the player's list of tracks", "Show Queue")
                    onActivated: popover.queueShown = !popover.queueShown
                }
            }
            ActivityQueue {
                Layout.fillWidth: true
                visible: popover.queueShown && MediaQueue.available
            }
        }
    }

    // The coding agents at work, each with its folder and its time, and
    // below them their usage limits. A click on one brings its window
    // forward. The limits are asked for only while this card shows.
    Component {
        id: agentsBody
        Body {
            id: agents
            readonly property bool showing: popover.opened
            onShowingChanged: Agents.setUsageShown(showing)
            property real now: Date.now()
            Timer {
                running: agents.showing
                interval: 15000
                repeat: true
                triggeredOnStart: true
                onTriggered: agents.now = Date.now()
            }
            Component.onCompleted: Agents.setUsageShown(showing)
            Component.onDestruction: Agents.setUsageShown(false)
            Repeater {
                model: Agents.sessions
                delegate: ActionButton {
                    required property var modelData
                    text: i18nc("@action:button %1 coding assistant, %2 folder, %3 time at work; a click shows its window", "%1 · %2 · %3",
                        modelData.name, modelData.folder, popover.pill ? popover.pill.trackClock(popover.pill.turnSeconds(modelData, popover.pill.now)) : "")
                    Accessible.description: i18nc("@info:whatsthis", "Shows its window")
                    onActivated: {
                        popover.activateAgent(modelData);
                        popover.close();
                    }
                }
            }
            Repeater {
                model: Agents.usage
                delegate: ColumnLayout {
                    id: account
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.xs
                    Detail {
                        text: i18nc("@title:group %1 is a coding assistant", "%1 usage", account.modelData.name)
                        color: Tokens.color.text
                        font.weight: Tokens.font.semibold
                    }
                    Detail {
                        visible: text.length > 0
                        // A new answer rebuilds this row: its age counts
                        // from then.
                        text: popover.ageText(account.modelData, Math.max(agents.now, account.modelData.answeredAt))
                    }
                    Detail {
                        visible: account.modelData.windows.length === 0
                        text: account.modelData.state === "asking" ? i18nc("@info:status", "Asking…")
                            : account.modelData.state === "none" ? i18nc("@info", "No limits to show. Sign in with a subscription to see them.")
                            : account.modelData.state === "failed" ? i18nc("@info", "The limits could not be read. They are asked for again in a few minutes.") : ""
                    }
                    Repeater {
                        model: account.modelData.windows
                        delegate: ColumnLayout {
                            id: limit
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.xxs
                            Detail {
                                text: popover.limitText(limit.modelData)
                                Accessible.name: text
                            }
                            Progress {
                                fill: limit.modelData.used >= 90 ? Tokens.color.destructiveText : Tokens.color.accent
                                opacity: limit.modelData.expired === true ? 0 : 1
                                value: limit.modelData.used / 100
                            }
                        }
                    }
                }
            }
        }
    }

    // How old the figures of an account are, and whether it is being asked
    // again. Empty before the first question.
    function ageText(account, now) {
        if (account.answeredAt <= 0)
            return "";
        const minutes = Math.floor(Math.max(0, now - account.answeredAt) / 60000);
        const age = minutes < 1 ? i18nc("@info:status the age of some figures", "Updated just now")
            : i18ncp("@info:status the age of some figures", "Updated %1 minute ago", "Updated %1 minutes ago", minutes);
        if (account.asking)
            return i18nc("@info:status %1 how old the figures are", "%1 · asking…", age);
        return account.state === "failed" ? i18nc("@info:status %1 how old the figures are", "%1 · the last question failed", age) : age;
    }

    // One usage limit in words: its window, the share used and when it
    // starts again.
    function limitText(limit) {
        const hours = Math.round(limit.minutes / 60);
        const span = limit.minutes === 10080 ? i18nc("@label a usage limit", "Week")
            : hours >= 24 ? i18ncp("@label a usage limit", "%1 day", "%1 days", Math.round(hours / 24))
            : i18ncp("@label a usage limit", "%1 hour", "%1 hours", Math.max(1, hours));
        const name = limit.model.length > 0 ? i18nc("@label %1 a usage limit, %2 a model", "%1, %2", span, limit.model) : span;
        if (limit.expired === true)
            return i18nc("@info %1 name of a usage limit that started again", "%1: started again, asking…", name);
        const used = i18nc("@info %1 name of a limit, %2 percent", "%1: %2% used", name, Math.round(limit.used));
        if (limit.resetsAt <= 0)
            return used;
        const at = new Date(limit.resetsAt);
        const today = at.toDateString() === new Date().toDateString();
        return i18nc("@info %1 how much is used, %2 a time or a day and time", "%1, resets %2", used,
            today ? at.toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : at.toLocaleString(Qt.locale(), "ddd " + Qt.locale().timeFormat(Locale.ShortFormat)));
    }

    // An update that waits or did not install, with its actions (Nightly 4,
    // item 50).
    Component {
        id: updateBody
        Body {
            id: updateCard
            readonly property bool failed: key === "updatefailed"
            Detail {
                text: updateCard.failed ? UpdatesStatus.failureReason
                    : UpdatesStatus.scheduled ? i18nc("@info", "It installs tonight.") : i18nc("@info", "Nothing is installed until you choose.")
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: Tokens.spacing.s
                rowSpacing: Tokens.spacing.s
                ActionButton {
                    visible: !updateCard.failed && UpdatesStatus.scheduled
                    text: i18nc("@action:button", "Cancel Tonight")
                    onActivated: UpdatesStatus.cancelTonight()
                }
                ActionButton {
                    visible: !updateCard.failed && UpdatesStatus.scheduled
                    text: i18nc("@action:button", "Update Now")
                    onActivated: {
                        UpdatesStatus.updateNow();
                        popover.close();
                    }
                }
                ActionButton {
                    text: i18nc("@action:button", "Open Software Update")
                    onActivated: {
                        SessionControl.openSettings("kcm_@DISTRO_ID@_updates");
                        popover.close();
                    }
                }
                ActionButton {
                    text: i18nc("@action:button", "Dismiss")
                    onActivated: {
                        updateCard.failed ? UpdatesStatus.dismissFailure() : UpdatesStatus.dismiss();
                        popover.close();
                    }
                }
            }
        }
    }

    // The window of the program of the call, by its process.
    function callTask() {
        if (!tasksModel || IslandService.recordingPid <= 0)
            return null;
        for (let row = 0; row < tasksModel.count; ++row) {
            const index = tasksModel.makeModelIndex(row);
            if (tasksModel.data(index, TaskManager.AbstractTasksModel.AppPid) === IslandService.recordingPid)
                return index;
            for (let child = 0; child < tasksModel.rowCount(index); ++child) {
                const window = tasksModel.makeModelIndex(row, child);
                if (tasksModel.data(window, TaskManager.AbstractTasksModel.AppPid) === IslandService.recordingPid)
                    return window;
            }
        }
        return null;
    }
}
