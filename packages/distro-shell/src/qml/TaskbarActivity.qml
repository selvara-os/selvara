/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

import org.kde.bluezqt as BluezQt
import org.kde.notificationmanager as NotificationManager

import org.@DISTRO_ID@.design

import ShellPrivate
// This module, by name: its singleton (FocusSession).
import ShellQml

// The live activity of the taskbar (docs/design/taskbar-layout): a
// pill in the bar, before the status items, for what is going on: a call
// (an application recording from the microphone), a screen recording, a
// low battery, downloads and file copies, the timer, Keep Awake and the
// music, a Focus session. Two of them stand together: one in the pill, the
// other in a small bubble that splits off it and merges back; a click on the
// bubble swaps them. Three or more take turns every 4 seconds; the turns
// stop while the pointer or the keyboard is on the pill and while its
// popover is open. Alone, the pill also shows the camera or screen sharing in use,
// else an update that failed or waits. While the microphone, the camera
// or screen sharing is in use, a dot per use stays on the pill's edge. A
// short event (the volume, the brightness, a switch such as Do Not
// Disturb or Wi-Fi, a Bluetooth device that connects, charging that
// starts) takes the pill for two seconds and then gives it back (Nightly
// 4, items 50 and 51); it replaces the on-screen display. A click, Return
// or Space opens its popover with the controls
// (TaskbarActivityPopover.qml). Along a side of
// the screen the pill stands upright (TaskbarActivityColumn.qml), with the
// bubble under it.
// Coming and going it springs, its width follows its content, and what it
// shows leaves upwards as the next comes from below (TaskbarActivity shows
// ActivityFace twice for that). With motion reduced all of it is a fade.
Item {
    id: pill

    signal openRequested()
    // Its popover is open (Shell.qml).
    property bool popoverOpen: false

    // The bar stands along a side of the screen.
    property bool vertical: false
    // What the upright pill cannot show, for the bar's label beside it: the
    // words of an event, or of the activity while the pointer or the keyboard
    // is on it.
    readonly property string sideText: !vertical || !shown || !(eventActive || attended) ? ""
        : [titleOf(key), subtitleOf(key)].filter(words => words.length > 0).join(" · ")
    readonly property string appName: sideText
    readonly property rect iconBox: Qt.rect(0, 0, width, height)

    // A call: a program records from the microphone. The screen recording's
    // own use of it is not one: the dot says it, beside the recording.
    readonly property bool callActive: IslandService.microphoneInUse && !IslandService.microphoneByScreenRecording
    readonly property bool cameraActive: IslandService.cameraInUse
    readonly property bool sharingActive: Tray.screenSharing
    readonly property bool recordingActive: IslandService.screenRecording
    readonly property bool lowBatteryActive: BatteryStatus.present && !BatteryStatus.charging && !BatteryStatus.pluggedIn
        && BatteryStatus.percent <= IslandService.lowBatteryLevel
    readonly property bool timerActive: IslandTimer.running
    // The stopwatch, running or paused with time on it, and the files kept.
    readonly property bool stopwatchActive: Stopwatch.hasTime
    readonly property bool shelfActive: FileShelf.count > 0
    // A Focus session of a desktop Timer widget.
    readonly property QtObject focusSource: FocusSession.source
    readonly property bool focusActive: focusSource !== null
    readonly property bool mediaActive: MediaPlayer.available && MediaPlayer.loaded
    // The coding agents at work, the oldest turn first.
    readonly property var agentSessions: Agents.sessions
    readonly property bool agentsActive: agentSessions.length > 0
    readonly property var agentSession: agentsActive ? agentSessions[0] : null
    // The seconds from the start of a turn to a moment.
    function turnSeconds(session, end) {
        return session ? Math.max(0, (end - session.startedAt) / 1000) : 0;
    }

    // The activities going on, in the popover's order. A transfer is
    // "job" and its number.
    readonly property var activities: {
        const list = [];
        if (callActive)
            list.push("call");
        if (recordingActive)
            list.push("recording");
        if (lowBatteryActive)
            list.push("lowbattery");
        for (const transfer of jobs)
            list.push("job" + transfer.serial);
        if (agentsActive)
            list.push("agents");
        if (timerActive)
            list.push("timer");
        if (focusActive)
            list.push("focus");
        if (stopwatchActive)
            list.push("stopwatch");
        if (KeepAwake.active)
            list.push("awake");
        if (mediaActive)
            list.push("media");
        // The files kept stay listed until removed: the popover is the only
        // way to drag them out again.
        if (shelfActive)
            list.push("shelf");
        // Only when nothing else is going on: beside another activity the
        // dots say enough, and an update can wait.
        if (list.length === 0) {
            if (cameraActive || sharingActive)
                list.push("privacy");
            else if (UpdatesStatus.failed)
                list.push("updatefailed");
            else if (UpdatesStatus.visible)
                list.push("updates");
        }
        return list;
    }
    readonly property bool hasActivities: activities.length > 0

    // The activity whose turn it is. A new one takes the pill at once.
    property string turn: ""
    property var turnList: []
    function updateTurn() {
        const list = activities;
        const added = list.filter(key => turnList.indexOf(key) < 0);
        if (added.length > 0)
            turn = added[0];
        else if (list.length > 0 && list.indexOf(turn) < 0)
            turn = list[Math.max(0, turnList.indexOf(turn)) % list.length];
        // With nothing left the last one stays, to fade out.
        turnList = list;
    }
    onActivitiesChanged: updateTurn()
    onTurnChanged: if (turns.running) turns.restart()
    // The pointer or the keyboard is on the pill or on one of its buttons.
    readonly property bool attended: hover.hovered || pill.activeFocus || faceA.controlFocused || faceB.controlFocused || bubble.activeFocus
        || (upright.item !== null && upright.item.controlFocused)
    Timer {
        id: turns
        interval: 4000
        repeat: true
        running: pill.activities.length > 2 && !pill.eventActive && pill.visible && !pill.popoverOpen && !pill.attended
        onTriggered: pill.turn = pill.activities[(pill.activities.indexOf(pill.turn) + 1) % pill.activities.length]
    }
    readonly property string currentKey: eventActive ? eventKind
        : hasActivities ? turn : ""
    // The activity in the bubble: the one after the pill's.
    readonly property string secondKey: activities.length > 1 && activities.indexOf(turn) >= 0
        ? activities[(activities.indexOf(turn) + 1) % activities.length] : ""
    function swap() {
        if (secondKey.length > 0)
            turn = secondKey;
    }

    // The short event shown now: "osd", "bluetooth", "charging", "shelf",
    // "done" (a transfer that finished) or "agentdone" (an agent's turn).
    property string eventKind: ""
    readonly property bool eventActive: eventKind.length > 0
    function showEvent(name) {
        eventKind = name;
        // The end of a long piece of work is worth a longer look.
        eventTimer.interval = name === "agentdone" ? 5000 : 2000;
        eventTimer.restart();
    }
    // The system's on-screen display: a level from 0 to osdMaximum, or -1
    // with a few words.
    property string osdIcon: ""
    property int osdValue: -1
    property int osdMaximum: 100
    property string osdText: ""
    Timer {
        id: eventTimer
        interval: 2000
        onTriggered: pill.eventKind = ""
    }
    property var finishedTurn: null
    Connections {
        target: Agents
        function onFinished() {
            pill.finishedTurn = Agents.lastFinished;
            pill.showEvent("agentdone");
        }
    }
    // Files kept on the shelf: the pill says so for two seconds when they
    // come, whatever dropped them (the bar or the Island).
    // Not a binding: the count it compares with is the one before the change.
    property int keptBefore: 0
    Connections {
        target: FileShelf
        function onCountChanged() {
            if (FileShelf.count > pill.keptBefore)
                pill.showEvent("shelf");
            pill.keptBefore = FileShelf.count;
        }
    }
    // The Bluetooth device that connected. Its battery may be known a
    // little later; a level reported in coarse steps shows with "~".
    property QtObject eventDevice: null
    readonly property int deviceLevel: eventDevice && eventDevice.battery ? eventDevice.battery.percentage : -1
    readonly property string deviceLevelText: {
        if (deviceLevel < 0 || BluetoothBatteries.revision < 0)
            return "";
        return BluetoothBatteries.coarse(eventDevice.address)
            ? i18nc("@info:status approximate battery level of a device, %1 is a percentage", "~%1%", BluetoothBatteries.shownPercent(eventDevice.address, deviceLevel))
            : i18nc("@info:status battery level of a device", "%1%", deviceLevel);
    }
    Connections {
        target: IslandService
        function onOsdProgress(icon, percent, maximumPercent, additionalText) {
            pill.osdIcon = icon;
            pill.osdMaximum = Math.max(1, maximumPercent);
            pill.osdValue = percent;
            pill.osdText = additionalText;
            pill.showEvent("osd");
        }
        function onOsdText(icon, text) {
            pill.osdIcon = icon;
            pill.osdValue = -1;
            pill.osdText = text;
            pill.showEvent("osd");
        }
        function onBluetoothDeviceConnected(address) {
            const devices = BluezQt.Manager.connectedDevices;
            for (let i = 0; i < devices.length; ++i) {
                if (devices[i].address === address) {
                    pill.eventDevice = devices[i];
                    pill.showEvent("bluetooth");
                    return;
                }
            }
        }
        function onChargingStarted() {
            pill.showEvent("charging");
        }
    }
    // What the pill shows: the last activity while it fades out.
    property string key: ""
    readonly property string kind: kindOf(key)
    property string bubbleKey: ""
    onCurrentKeyChanged: if (currentKey.length > 0) show(currentKey)
    onSecondKeyChanged: if (secondKey.length > 0) bubbleKey = secondKey
    // Which of the two faces is on top.
    property bool secondFace: false
    function show(next) {
        if (next === key)
            return;
        key = next;
        const front = secondFace ? faceA : faceB;
        front.key = next;
        secondFace = !secondFace;
        front.arrive();
    }
    Component.onCompleted: {
        updateTurn();
        if (currentKey.length > 0)
            show(currentKey);
        bubbleKey = secondKey;
        keptBefore = FileShelf.count;
    }
    readonly property bool shown: currentKey.length > 0

    // The accent of the music's artwork (the waves here, the bar in the
    // popover), as IslandMediaCard uses it. It is read only while the pill
    // is visible and the player has a track: nothing is read when hidden.
    ArtworkAccent {
        id: mediaArt
        source: pill.mediaActive && pill.visible ? MediaPlayer.artUrl : ""
    }
    function relativeLuminance(color) {
        const linear = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b);
    }
    // The artwork's colour when it reads on the theme's background at 3:1
    // (WCAG 1.4.11, a graphic), else the user's accent. The background is
    // taken as black or white: the bar sits on the wallpaper, so this is a
    // conservative approximation.
    readonly property color mediaAccent: {
        if (!mediaArt.found)
            return Tokens.color.accent;
        const luminance = relativeLuminance(mediaArt.color);
        const background = Tokens.dark ? 0 : 1;
        const ratio = (Math.max(luminance, background) + 0.05) / (Math.min(luminance, background) + 0.05);
        return ratio >= 3.0 ? mediaArt.color : Tokens.color.accent;
    }

    // Transfers reported to the job tracker (org.kde.JobViewServerV2,
    // served in this process): every one running or paused.
    NotificationManager.Notifications {
        id: jobsModel
        showNotifications: false
        showJobs: true
        showExpired: false
        showDismissed: true
    }
    // The last part of an address or a path.
    function lastName(address) {
        const last = address.replace(/\/+$/, "").split("/").pop();
        // A plain path is not encoded, and may hold a "%" of its own.
        if (address.startsWith("/"))
            return last;
        try {
            return decodeURIComponent(last);
        } catch (error) {
            return last;
        }
    }
    property int lastSerial: 0
    Instantiator {
        id: jobItems
        model: jobsModel
        delegate: QtObject {
            id: transfer
            required property int index
            required property var jobDetails
            property int serial: 0
            readonly property int jobState: jobDetails ? jobDetails.state : NotificationManager.Notifications.JobStateStopped
            readonly property bool paused: jobState === NotificationManager.Notifications.JobStateSuspended
            readonly property int percent: jobDetails ? Math.max(0, Math.min(100, jobDetails.percentage)) : 0
            // Kept for after it has gone, to say that it finished.
            property int lastPercent: 0
            property string lastTitle: ""
            onPercentChanged: if (jobDetails) lastPercent = percent
            onTitleChanged: if (title.length > 0) lastTitle = title
            // The destination the transfer gave, or the one it settled on.
            readonly property url target: !jobDetails ? ""
                : jobDetails.destUrl.toString().length > 0 ? jobDetails.destUrl : jobDetails.effectiveDestUrl
            // Where it comes from, as KIO describes a transfer.
            readonly property string origin: jobDetails ? jobDetails.descriptionValue1 : ""
            // A download from the web, a copy or a move of files, or a
            // transfer that does not say.
            readonly property string transferKind: /^(https?|ftps?):/i.test(origin) ? "download"
                : target.toString().length > 0 && /^(\/|file:|smb:|sftp:|mtp:)/i.test(origin) ? "copy" : "other"
            // The file's name where the transfer says it, else what it is.
            readonly property string title: {
                if (!jobDetails)
                    return "";
                const destination = pill.lastName(target.toString());
                if (transferKind === "copy") {
                    if (jobDetails.totalFiles > 1 && destination.length > 0)
                        return i18ncp("@title a copy or move of several files, %2 is the folder they go to", "%1 file to %2", "%1 files to %2", jobDetails.totalFiles, destination);
                    const source = pill.lastName(origin);
                    if (source.length > 0)
                        return source;
                }
                return destination.length > 0 ? destination : jobDetails.summary.length > 0 ? jobDetails.summary : jobDetails.applicationName;
            }
            readonly property string statusText: paused ? i18nc("@info:status a paused transfer", "Paused")
                : jobDetails && jobDetails.summary.length > 0 && jobDetails.summary !== title ? jobDetails.summary
                : transferKind === "download" ? i18nc("@info:status a transfer of an application", "Downloading")
                : transferKind === "copy" ? i18nc("@info:status a transfer of files", "Copying")
                : i18nc("@info:status a transfer of an application that does not say what it is", "In progress")
            readonly property string glyph: transferKind === "copy" ? "edit-copy-symbolic"
                : transferKind === "download" ? "folder-download-symbolic" : "view-refresh-symbolic"
            onJobStateChanged: pill.refreshJobs(null)
            Component.onCompleted: {
                lastPercent = percent;
                lastTitle = title;
                serial = ++pill.lastSerial;
            }
        }
        onObjectAdded: pill.refreshJobs(null)
        onObjectRemoved: (index, object) => pill.refreshJobs(object)
    }
    // Changed only when a transfer comes or goes, so that what shows them
    // is not made again for each step of their progress.
    property var jobs: []
    property string doneName: ""
    function refreshJobs(removed) {
        const list = [];
        for (let i = 0; i < jobItems.count; ++i) {
            const item = jobItems.objectAt(i);
            if (item && item !== removed && item.jobDetails && item.jobState !== NotificationManager.Notifications.JobStateStopped)
                list.push(item);
        }
        for (const item of WebDownloads.downloads) {
            if (item.serial === 0)
                item.serial = ++lastSerial;
            list.push(item);
        }
        if (list.length !== jobs.length || list.some((item, i) => item !== jobs[i])) {
            const finished = jobs.find(item => item && list.indexOf(item) < 0 && item.lastPercent >= 100);
            const name = finished ? finished.lastTitle : "";
            jobs = list;
            if (name.length > 0) {
                doneName = name;
                showEvent("done");
            }
        }
    }
    // Browsers report their downloads to nobody (ADR-0986).
    Connections {
        target: WebDownloads
        function onDownloadsChanged() {
            pill.refreshJobs(null);
        }
    }
    // The transfer whose turn it is.
    readonly property QtObject job: jobFor(turn)
    function jobFor(name) {
        return jobs.find(item => "job" + item.serial === name) ?? null;
    }
    function suspendJob(item) {
        jobsModel.suspendJob(jobsModel.index(item.index, 0));
    }
    function resumeJob(item) {
        jobsModel.resumeJob(jobsModel.index(item.index, 0));
    }
    function killJob(item) {
        jobsModel.killJob(jobsModel.index(item.index, 0));
    }

    // Minutes and seconds, the timer's and the call's.
    function clock(seconds) {
        const whole = Math.max(0, Math.round(seconds));
        const s = whole % 60;
        const m = Math.floor(whole / 60);
        if (m >= 60)
            return Math.floor(m / 60) + ":" + (m % 60 < 10 ? "0" : "") + (m % 60) + ":" + (s < 10 ? "0" : "") + s;
        return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s;
    }
    // The place in a track, as players show it: minutes not padded.
    function trackClock(seconds) {
        const whole = Math.max(0, Math.round(seconds));
        const s = whole % 60;
        const m = Math.floor(whole / 60);
        if (m >= 60)
            return Math.floor(m / 60) + ":" + (m % 60 < 10 ? "0" : "") + (m % 60) + ":" + (s < 10 ? "0" : "") + s;
        return m + ":" + (s < 10 ? "0" : "") + s;
    }
    // How long the call and the screen recording have lasted, ticking once
    // a second while they show; the music's place in its track, read every
    // two seconds while the pill plays it.
    property double now: Date.now()
    readonly property bool ticksTime: kind === "call" || kind === "recording" || kind === "agents"
        || (popoverOpen && (callActive || recordingActive || agentsActive))
    readonly property bool ticksTrack: kind === "media" && !popoverOpen && MediaPlayer.playing && MediaPlayer.length > 0
    Timer {
        running: pill.shown && pill.visible && (pill.ticksTime || pill.ticksTrack)
        interval: pill.ticksTime ? 1000 : 2000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            pill.now = Date.now();
            if (pill.ticksTrack)
                MediaPlayer.refreshPosition();
        }
    }
    readonly property int callSeconds: IslandService.recordingSince > 0 ? Math.max(0, (now - IslandService.recordingSince) / 1000) : 0
    readonly property string callName: IslandService.recordingApp.length > 0 ? IslandService.recordingApp : i18nc("@info:status", "Call")
    readonly property string callStatus: IslandService.cameraInUse ? i18nc("@info:status", "Camera and microphone in use") : i18nc("@info:status", "Microphone in use")

    // The time recorded, empty when the start of the recording was not
    // seen (the shell started while it ran).
    readonly property string recordingTime: IslandService.screenRecordingSince > 0
        ? clock(Math.max(0, (now - IslandService.screenRecordingSince) / 1000)) : ""

    // The battery: low, or charging.
    readonly property string batteryTitle: i18nc("@info:status battery", "Battery %1%", BatteryStatus.percent)
    readonly property string lowBatteryHint: BatteryStatus.timeText.length > 0 ? BatteryStatus.timeText
        : i18nc("@info:status a low battery", "Connect the charger")
    readonly property string chargingTitle: i18nc("@info:status a battery that started charging", "Charging · %1%", BatteryStatus.percent)
    // The time to full, once the system knows it.
    readonly property string chargingHint: BatteryStatus.timeText === i18nc("@info:status battery", "Charging") ? "" : BatteryStatus.timeText

    // Who uses the microphone, the camera and the screen, for the dots and
    // the popover.
    readonly property string microphoneText: IslandService.recordingApp.length > 0
        ? i18nc("@info:status %1 is an application", "%1 is using your microphone", IslandService.recordingApp)
        : i18nc("@info:status", "A microphone is in use")
    readonly property string cameraText: IslandService.cameraApp.length > 0
        ? i18nc("@info:status %1 is an application", "%1 is using your camera", IslandService.cameraApp)
        : i18nc("@info:status", "A camera is in use")
    readonly property string sharingText: IslandService.screenSharingText.length > 0 ? IslandService.screenSharingText
        : i18nc("@info:status", "The screen is being shared")
    // What the dots say and the pill's content does not.
    readonly property var privacyWords: [IslandService.microphoneInUse && kind !== "call" ? microphoneText : "",
        cameraActive && kind !== "privacy" ? cameraText : "",
        sharingActive && !(kind === "privacy" && !cameraActive) ? sharingText : ""].filter(words => words.length > 0)

    // What each activity or event shows, for the pill, its bubble and the
    // popover's cards. A transfer is named by its key.
    function kindOf(name) {
        return name.startsWith("job") ? "download" : name;
    }
    function titleOf(name) {
        const transfer = jobFor(name);
        switch (kindOf(name)) {
        case "media": return MediaPlayer.title || MediaPlayer.identity;
        case "agents": return agentSession ? i18nc("@title %1 is a coding assistant", "%1 is working", agentSession.name) : "";
        case "agentdone": return finishedTurn ? i18nc("@title %1 is a coding assistant", "%1 finished", finishedTurn.name) : "";
        case "timer": return i18nc("@title the timer of the taskbar", "Timer");
        case "focus": return focusSource && focusSource.phase !== 0 ? i18nc("@title a break between focus sessions", "Break")
            : i18nc("@title a focus session", "Focus");
        case "stopwatch": return i18nc("@title the stopwatch of the taskbar", "Stopwatch");
        case "download": return transfer ? transfer.title : "";
        case "done": return doneName;
        case "call": return callName;
        case "recording": return i18nc("@title the screen is being recorded", "Recording");
        case "lowbattery": return batteryTitle;
        case "charging": return chargingTitle;
        case "bluetooth": return eventDevice ? eventDevice.name : "";
        case "shelf": return i18ncp("@title the number of files kept for the session", "%1 file kept", "%1 files kept", FileShelf.count);
        case "privacy": return !cameraActive ? i18nc("@title what is being shared", "Screen")
            : IslandService.cameraApp.length > 0 ? IslandService.cameraApp : i18nc("@title what is in use", "Camera");
        case "camera": return IslandService.cameraApp.length > 0 ? IslandService.cameraApp : i18nc("@title what is in use", "Camera");
        case "sharing": return i18nc("@title", "Screen sharing");
        case "osd": return osdText;
        case "updates":
        case "updatefailed": return UpdatesStatus.shortTitle;
        case "awake": return i18nc("@info:status Keep Awake is on", "Keeping awake");
        }
        return "";
    }
    function subtitleOf(name) {
        const transfer = jobFor(name);
        switch (kindOf(name)) {
        case "media": return MediaPlayer.artist;
        case "agents": return !agentSession ? "" : agentSessions.length > 1
            ? i18ncp("@info:status %2 is a folder, %1 how many more are working", "%2 and %1 more", "%2 and %1 more", agentSessions.length - 1, agentSession.folder)
            : agentSession.folder;
        case "agentdone": return finishedTurn ? finishedTurn.folder : "";
        case "timer": return IslandTimer.paused ? i18nc("@info:status the timer", "Paused") : i18nc("@info:status the timer", "Running");
        case "focus": return !focusSource ? "" : focusSource.running ? focusSource.phaseText() : i18nc("@info:status the timer", "Paused");
        case "stopwatch": return Stopwatch.running ? i18nc("@info:status the stopwatch", "Running") : i18nc("@info:status the stopwatch", "Paused");
        case "download": return transfer ? transfer.statusText : "";
        case "done": return i18nc("@info:status a transfer that finished", "Done");
        case "call": return callStatus;
        case "recording": return i18nc("@info:status what is being recorded", "Screen");
        case "lowbattery": return lowBatteryHint;
        case "charging": return chargingHint;
        case "bluetooth": return i18nc("@info:status", "Connected");
        case "shelf": return i18nc("@info:status", "Drag them out");
        case "privacy": return cameraActive ? i18nc("@info:status", "Camera in use") : i18nc("@info:status", "Being shared");
        case "camera": return i18nc("@info:status", "Camera in use");
        case "sharing": return sharingText;
        case "updates": return UpdatesStatus.scheduled ? i18nc("@info:status an update", "Tonight") : i18nc("@info:status an update", "Available");
        case "updatefailed": return i18nc("@info:status an update", "Did not install");
        case "awake": return KeepAwake.timed ? i18nc("@info %1 a time of day", "Ends at %1", KeepAwake.endText)
            : i18nc("@info:status Keep Awake is on", "The computer stays awake");
        }
        return "";
    }
    function figureOf(name) {
        const transfer = jobFor(name);
        switch (kindOf(name)) {
        case "timer": return clock(IslandTimer.remaining);
        case "agents": return agentSession ? trackClock(turnSeconds(agentSession, now)) : "";
        case "agentdone": return finishedTurn ? trackClock(turnSeconds(finishedTurn, finishedTurn.endedAt)) : "";
        case "focus": return focusSource ? focusSource.timeText(focusSource.remaining) : "";
        case "stopwatch": return Stopwatch.text;
        case "download": return !transfer ? "" : transfer.percent >= 0 ? i18nc("@info:status percentage", "%1%", transfer.percent)
            : Qt.locale().formattedDataSize(transfer.processedBytes, 0);
        case "call": return clock(callSeconds);
        case "recording": return recordingTime;
        case "lowbattery":
        case "charging": return "";
        case "bluetooth": return deviceLevelText;
        case "awake": return KeepAwake.timed ? KeepAwake.remainingText : "";
        case "osd": return osdValue >= 0 ? i18nc("@info:status a level in percent", "%1%", Math.round(osdValue * 100 / osdMaximum)) : "";
        }
        return "";
    }
    // The widest the figure gets, so that the pill keeps its width.
    function widestFigureOf(name) {
        switch (kindOf(name)) {
        case "timer": return clock(Math.max(IslandTimer.total, IslandTimer.remaining));
        case "agents": return trackClock(Math.max(turnSeconds(agentSession, now), 600));
        case "agentdone": return figureOf(name);
        case "focus": return focusSource ? focusSource.timeText(focusSource.length) : "";
        case "stopwatch": return Stopwatch.clockText(Math.max(Stopwatch.seconds, 600));
        case "download":
            // Without a total, the size received so far.
            if (jobFor(name) && jobFor(name).percent < 0)
                return Qt.locale().formattedDataSize(999 * 1024 * 1024, 0);
            return i18nc("@info:status percentage", "%1%", 100);
        case "osd": return i18nc("@info:status percentage", "%1%", 100);
        case "call": return clock(Math.max(callSeconds, 600));
        case "awake": return KeepAwake.timed ? KeepAwake.durationText(Math.max(KeepAwake.total, 3600 + 59 * 60)) : "";
        case "recording": return recordingTime.length > 0 ? "00:00" : "";
        }
        return "";
    }
    // From 0 to 1, -1 where there is no progress.
    function progressOf(name) {
        const transfer = jobFor(name);
        switch (kindOf(name)) {
        case "media": return MediaPlayer.length > 0 ? Math.min(1, MediaPlayer.position / MediaPlayer.length) : -1;
        case "timer": return IslandTimer.total > 0 ? 1 - IslandTimer.remaining / IslandTimer.total : -1;
        case "focus": return focusSource && focusSource.length > 0 ? 1 - focusSource.remaining / focusSource.length : -1;
        case "download": return transfer && transfer.percent >= 0 ? transfer.percent / 100 : -1;
        case "done": return 1;
        case "awake": return KeepAwake.timed && KeepAwake.total > 0 ? KeepAwake.remaining / KeepAwake.total : -1;
        case "lowbattery":
        case "charging": return BatteryStatus.percent / 100;
        case "bluetooth": return deviceLevel >= 0 ? deviceLevel / 100 : -1;
        case "osd": return osdValue >= 0 ? Math.min(1, osdValue / osdMaximum) : -1;
        }
        return -1;
    }
    // The user's accent, unless the artwork gives one or the colour means
    // something: charging, a use of the camera or the screen, danger.
    function accentOf(name) {
        switch (kindOf(name)) {
        case "media": return mediaAccent;
        case "charging": return Tokens.color.success;
        case "recording":
        case "lowbattery":
        case "updatefailed": return Tokens.color.destructiveText;
        case "camera": return ImageTokens.success;
        case "sharing": return ImageTokens.sharing;
        case "privacy": return cameraActive ? ImageTokens.success : ImageTokens.sharing;
        case "osd":
        case "updates": return Tokens.color.text;
        }
        return Tokens.color.accent;
    }
    function iconOf(name) {
        const transfer = jobFor(name);
        switch (kindOf(name)) {
        case "timer": return "timer-symbolic";
        case "agents": return "utilities-terminal-symbolic";
        case "agentdone": return "object-select-symbolic";
        case "focus": return "timer-symbolic";
        case "stopwatch": return "stopwatch-symbolic";
        case "download": return transfer ? transfer.glyph : "folder-download-symbolic";
        case "done": return "object-select-symbolic";
        case "call": return IslandService.microphoneMuted ? "microphone-sensitivity-muted-symbolic" : "audio-input-microphone-symbolic";
        case "lowbattery": return "battery-caution-symbolic";
        case "charging": return "battery-good-charging-symbolic";
        case "bluetooth": return eventDevice && eventDevice.icon.length > 0 ? eventDevice.icon + "-symbolic" : "@DISTRO_ID@-bluetooth-connected-symbolic";
        case "shelf": return "folder-documents-symbolic";
        case "camera": return "camera-web-symbolic";
        case "sharing": return "video-display-symbolic";
        case "privacy": return cameraActive ? "camera-web-symbolic" : "video-display-symbolic";
        case "osd": return osdIcon;
        case "updates": return "system-software-update-symbolic";
        case "updatefailed": return "dialog-warning-symbolic";
        case "awake": return "@DISTRO_ID@-tile-awake-symbolic";
        }
        return "";
    }
    // The one action the pill offers without opening its popover.
    function actionIconOf(name) {
        const transfer = jobFor(name);
        switch (kindOf(name)) {
        case "timer": return IslandTimer.paused ? "media-playback-start-symbolic" : "media-playback-pause-symbolic";
        case "focus": return !focusSource ? "" : focusSource.running ? "media-playback-pause-symbolic" : "media-playback-start-symbolic";
        case "stopwatch": return Stopwatch.running ? "media-playback-pause-symbolic" : "media-playback-start-symbolic";
        case "download": return transfer && transfer.jobDetails && transfer.jobDetails.suspendable
            ? (transfer.paused ? "media-playback-start-symbolic" : "media-playback-pause-symbolic") : "";
        case "call": return IslandService.microphoneMuted ? "microphone-sensitivity-muted-symbolic" : "audio-input-microphone-symbolic";
        case "recording": return "media-playback-stop-symbolic";
        case "awake": return "window-close-symbolic";
        }
        return "";
    }
    function actionLabelOf(name) {
        const transfer = jobFor(name);
        switch (kindOf(name)) {
        case "timer": return IslandTimer.paused ? i18nc("@action:button the timer", "Resume") : i18nc("@action:button the timer", "Pause");
        case "focus": return focusSource && focusSource.running ? i18nc("@action:button the timer", "Pause") : i18nc("@action:button the timer", "Resume");
        case "stopwatch": return Stopwatch.running ? i18nc("@action:button the stopwatch", "Pause") : i18nc("@action:button the stopwatch", "Resume");
        case "download": return transfer && transfer.paused ? i18nc("@action:button a transfer", "Resume") : i18nc("@action:button a transfer", "Pause");
        case "call": return IslandService.microphoneMuted ? i18nc("@action:button", "Turn Microphone On") : i18nc("@action:button", "Mute Microphone");
        case "recording": return i18nc("@action:button", "Stop Recording");
        case "awake": return i18nc("@action:button Keep Awake", "Turn Off");
        }
        return "";
    }
    function runAction(name) {
        const transfer = jobFor(name);
        switch (kindOf(name)) {
        case "timer": IslandTimer.paused ? IslandTimer.resume() : IslandTimer.pause(); break;
        case "focus": if (focusSource) focusSource.toggle(); break;
        case "stopwatch": Stopwatch.toggle(); break;
        case "download": if (transfer) transfer.paused ? resumeJob(transfer) : suspendJob(transfer); break;
        case "call": IslandService.toggleMicrophoneMute(); break;
        case "recording": IslandService.stopScreenRecording(); break;
        case "awake": KeepAwake.stop(); break;
        }
    }

    // What a screen reader says, as in the design.
    readonly property string activityText: kind === "media" ? i18nc("@info:accessibility %1 title, %2 artist", "Now playing: %1 by %2", MediaPlayer.title, MediaPlayer.artist)
        : kind === "timer" ? (IslandTimer.paused ? i18nc("@info:accessibility %1 time left", "Timer paused, %1 left", clock(IslandTimer.remaining))
                                                 : i18nc("@info:accessibility %1 time left", "Timer, %1 left", clock(IslandTimer.remaining)))
        : kind === "focus" ? i18nc("@info:accessibility %1 focus or break, %2 time left", "%1, %2 left", titleOf(key), figureOf(key))
        : kind === "stopwatch" ? (Stopwatch.running ? i18nc("@info:accessibility %1 time counted", "Stopwatch running, %1", Stopwatch.text)
                                                    : i18nc("@info:accessibility %1 time counted", "Stopwatch paused, %1", Stopwatch.text))
        : kind === "agents" || kind === "agentdone" ? [titleOf(key), subtitleOf(key), figureOf(key)].filter(words => words.length > 0).join(", ")
        : kind === "shelf" ? i18ncp("@info:accessibility %1 number of files kept", "%1 file kept", "%1 files kept", FileShelf.count)
        : kind === "download" && jobFor(key) && jobFor(key).percent < 0 ? i18nc("@info:accessibility %1 file name, %2 size received", "%1, %2 downloaded", titleOf(key), figureOf(key))
        : kind === "download" ? i18nc("@info:accessibility %1 file name, %2 percent", "%1, %2 percent", titleOf(key), jobFor(key) ? jobFor(key).percent : 0)
        : kind === "done" ? i18nc("@info:accessibility %1 file name", "%1, done", doneName)
        : kind === "call" ? i18nc("@info:accessibility %1 application, %2 duration", "Call in %1, %2", callName, clock(callSeconds))
        : kind === "recording" ? (recordingTime.length > 0 ? i18nc("@info:accessibility %1 time recorded", "Recording the screen, %1", recordingTime)
                                                           : i18nc("@info:accessibility", "Recording the screen"))
        : kind === "lowbattery" ? batteryTitle + ", " + lowBatteryHint
        : kind === "charging" ? [chargingTitle, chargingHint].filter(words => words.length > 0).join(", ")
        : kind === "bluetooth" ? [eventDevice ? eventDevice.name : "", i18nc("@info:status", "Connected"), deviceLevelText].filter(words => words.length > 0).join(", ")
        : kind === "privacy" ? (cameraActive ? cameraText : sharingText)
        : kind === "osd" ? (osdValue >= 0 ? i18nc("@info:accessibility %1 percent", "Level %1 percent", Math.round(osdValue * 100 / osdMaximum)) : osdText)
        : kind === "updates" || kind === "updatefailed" || kind === "awake" ? titleOf(key) + ", " + subtitleOf(key)
        : ""
    readonly property string spokenText: [activityText].concat(privacyWords).filter(words => words.length > 0).join(". ")

    // A short event has no controls of its own; the end of an agent's turn
    // leads to its window.
    function activate() {
        if (eventKind === "agentdone" || (!eventActive && hasActivities))
            openRequested();
    }

    // Coming and going: it springs open to its width (a fade with motion
    // reduced). The width then follows what it shows.
    property real amount: shown ? 1 : 0
    Spring on amount {
        preset: Motion.snappy
        reduced: Spring.Fade
    }
    readonly property real wantedWidth: Math.max(Tokens.size.taskbarStatusHeight,
        (secondFace ? faceB.implicitWidth : faceA.implicitWidth) + Tokens.size.taskbarSpaceXs + Tokens.size.taskbarSpaceXxs + Tokens.size.taskbarSpaceS + dotRoom)
    // The privacy dots stand in a column of their own before the picture.
    readonly property real dotRoom: IslandService.microphoneInUse || cameraActive || sharingActive
        ? Tokens.size.taskbarSpaceS + Tokens.size.taskbarSpaceXxs + Tokens.size.taskbarSpaceXs + Tokens.size.taskbarSpaceXxs : 0
    property real contentWidth: wantedWidth
    // A pill that is coming takes its width at once: only its coming grows.
    Spring on contentWidth {
        preset: Motion.morph
        enabled: pill.amount > 0.9
    }
    // The bubble leaves the pill and goes back into it.
    property real split: secondKey.length > 0 ? 1 : 0
    Spring on split {
        preset: Motion.snappy
        reduced: Spring.Fade
    }
    readonly property real bubbleRoom: Tokens.size.taskbarStatusHeight + Tokens.size.taskbarSpaceXs
    // The empty room the pill may open into, and how much it opens at most.
    property real openRoom: 0
    readonly property real mediaGrowth: faceA.mediaGrowth
    // The room the pill asks for beside the widgets: its width at rest, with
    // or without its bubble and with its buttons shown or not, so that the
    // widgets do not change their form each time the pill does.
    readonly property real reservedLength: !shown ? 0 : bubbleRoom + (vertical ? uprightHeight
        : Math.max(wantedWidth - (secondFace ? faceB.opened : faceA.opened), faceA.mediaWidth + Tokens.size.taskbarSpaceXs + Tokens.size.taskbarSpaceXxs + Tokens.size.taskbarSpaceS + dotRoom))
    readonly property real uprightHeight: upright.item ? upright.item.implicitHeight : 0
    width: vertical ? Tokens.size.taskbarColumnWidth : Math.round((contentWidth + bubbleRoom * Math.max(0, split)) * Math.max(0, amount))
    height: !vertical ? Tokens.size.taskbarStatusHeight : Math.round((uprightHeight + bubbleRoom * Math.max(0, split)) * Math.max(0, amount))
    visible: amount > 0.001
    opacity: Math.min(1, Math.max(0, amount))

    activeFocusOnTab: shown
    Accessible.role: Accessible.Button
    Accessible.name: spokenText
    Accessible.description: i18nc("@info:whatsthis", "Opens the controls")
    Accessible.pressed: popoverOpen
    Accessible.onPressAction: activate()
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()
    Keys.onSpacePressed: activate()

    HoverHandler {
        id: hover
    }

    Item {
        id: main
        width: pill.vertical ? parent.width : Math.round(pill.contentWidth * Math.max(0, pill.amount))
        height: pill.vertical ? Math.round(pill.uprightHeight * Math.max(0, pill.amount)) : parent.height
        Behavior on height {
            enabled: pill.vertical && pill.amount > 0.99 && Tokens.motion.enabled && !Motion.reduced
            NumberAnimation {
                duration: Tokens.motion.normal
                easing.type: Tokens.motion.easing
            }
        }
        scale: !Tokens.motion.enabled || Motion.reduced ? 1 : drop.containsDrag ? 1.05 : tap.pressed ? 0.97 : 1
        Behavior on scale {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.fast
                easing.type: Tokens.motion.easing
            }
        }

        TapHandler {
            id: tap
            onTapped: pill.activate()
        }
        // Files dragged onto the pill are kept for the session.
        DropArea {
            id: drop
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: event => {
                let kept = false;
                for (let i = 0; i < event.urls.length; ++i)
                    kept = FileShelf.add(event.urls[i].toString()) || kept;
                if (kept)
                    event.accept(Qt.CopyAction);
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Tokens.radius.taskbarStatus
            color: hover.hovered || pill.popoverOpen || tap.pressed || drop.containsDrag ? Tokens.color.controlHover : "transparent"
            border.width: drop.containsDrag ? 2 : 0
            border.color: Tokens.color.accent
            Behavior on color {
                enabled: Tokens.motion.enabled
                ColorAnimation {
                    duration: Tokens.motion.normal
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -Tokens.size.taskbarSpaceXxs
            radius: Tokens.radius.taskbarStatus
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            // The keyboard's: a click gives no focus, and the pointer on the
            // pill hides it.
            visible: pill.activeFocus && !hover.hovered
        }

        // Upright, in place of the two faces.
        Item {
            anchors.fill: parent
            visible: pill.vertical
            clip: true
            opacity: Math.max(0, Math.min(1, (pill.amount - 0.75) / 0.23))
            Loader {
                id: upright
                width: parent.width
                active: pill.vertical
                sourceComponent: TaskbarActivityColumn {
                    pill: main.parent
                }
            }
        }

        Item {
            visible: !pill.vertical
            anchors.fill: parent
            anchors.rightMargin: Tokens.size.taskbarSpaceXs
            clip: true
            // The words come once the pill is nearly there, so none is seen
            // cut at its round end while it grows.
            opacity: Math.max(0, Math.min(1, (pill.amount - 0.75) / 0.23))
            Face {
                id: faceA
                pill: main.parent
                current: !pill.secondFace
            }
            Face {
                id: faceB
                pill: main.parent
                current: pill.secondFace
            }
        }
    }

    // One of the two faces: the one on top comes from below as the other
    // leaves upwards, a whole height each, so that the words of the two are
    // never drawn over one another.
    component Face: ActivityFace {
        property real presence: current ? 1 : 0
        x: Tokens.size.taskbarSpaceXs + Tokens.size.taskbarSpaceXxs + (pill ? pill.dotRoom : 0)
        height: Tokens.size.taskbarStatusHeight
        live: pill !== null && !pill.vertical && pill.visible && presence > 0.001
        attended: pill !== null && pill.attended
        openRoom: pill !== null ? pill.openRoom : 0
        visible: presence > 0.001
        // A face on its way in also waits until the pill is wide enough.
        opacity: !current || presence > 0.999 || pill === null ? presence
            : presence * Math.max(0, Math.min(1, ((pill.contentWidth / Math.max(1, pill.wantedWidth)) - 0.75) / 0.23))
        enabled: current
        transform: Translate {
            y: Motion.reduced ? 0 : (1 - presence) * (current ? 1 : -1) * Tokens.size.taskbarStatusHeight
        }
        Behavior on presence {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Motion.reduced ? Motion.fade : Tokens.motion.normal
                easing.type: Tokens.motion.easing
            }
        }
    }

    // The second activity: a bubble beside the pill. A click brings it into
    // the pill.
    Item {
        id: bubble
        width: Tokens.size.taskbarStatusHeight
        height: width
        x: pill.vertical ? Math.round((parent.width - width) / 2) : main.width - width + pill.bubbleRoom * pill.split
        y: pill.vertical ? main.height - width + pill.bubbleRoom * pill.split : 0
        visible: pill.split > 0.001 && pill.bubbleKey.length > 0
        opacity: Math.min(1, Math.max(0, pill.split))
        scale: Motion.reduced ? 1 : (0.5 + 0.5 * pill.split) * (!Tokens.motion.enabled ? 1 : bubbleTap.pressed ? 0.9 : bubbleHover.hovered ? 1.06 : 1)
        enabled: pill.secondKey.length > 0
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Button
        Accessible.name: i18nc("@action:button %1 is a live activity", "Switch to %1", pill.titleOf(pill.bubbleKey))
        Accessible.onPressAction: pill.swap()
        Keys.onReturnPressed: pill.swap()
        Keys.onEnterPressed: pill.swap()
        Keys.onSpacePressed: pill.swap()
        HoverHandler {
            id: bubbleHover
        }
        TapHandler {
            id: bubbleTap
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: pill.swap()
        }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: bubbleHover.hovered ? Tokens.color.controlHover : Tokens.color.control
            border.width: bubble.activeFocus ? 2 : 1
            border.color: bubble.activeFocus ? Tokens.color.focusRing : Tokens.color.border
        }
        // The music is a disc with its place in the track around it.
        ActivityRing {
            visible: bubbleGlyph.kind === "media"
            anchors.fill: parent
            anchors.margins: Tokens.size.taskbarSpaceXxs + 1
            thickness: 2
            value: Math.max(0, pill.progressOf(bubble.parent.bubbleKey))
            color: pill.mediaAccent
            animate: bubble.visible
        }
        ActivityGlyph {
            id: bubbleGlyph
            anchors.centerIn: parent
            circular: true
            width: kind === "media" ? Tokens.size.taskbarArt - Tokens.size.taskbarSpaceXs - Tokens.size.taskbarSpaceXxs : Tokens.size.taskbarArt
            height: width
            pill: bubble.parent
            key: bubble.parent.bubbleKey
            live: bubble.visible
            onKeyChanged: arrive()
        }
        // How many more wait their turn.
        Rectangle {
            visible: pill.activities.length > 2
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Math.max(height, more.implicitWidth + Tokens.size.taskbarSpaceXs)
            height: Tokens.size.taskbarSpaceM + Tokens.size.taskbarSpaceXxs
            radius: height / 2
            color: Tokens.color.accent
            Text {
                id: more
                anchors.centerIn: parent
                text: "+" + Math.max(1, pill.activities.length - 2)
                textFormat: Text.PlainText
                color: Tokens.textOn(Tokens.color.accent)
                font.family: Tokens.font.data
                font.pixelSize: Tokens.size.taskbarTextUpright
                font.weight: Tokens.font.semibold
                Accessible.ignored: true
            }
        }
    }

    // A dot of a use of the microphone, the camera or the screen; the
    // pointer on it says who.
    component PrivacyDot: Rectangle {
        id: dot
        property string label
        property bool used: false
        property real presence: used ? 1 : 0
        Behavior on presence {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.slow
                easing.type: Motion.reduced ? Tokens.motion.easing : Tokens.motion.easingEmphasized
            }
        }
        visible: presence > 0.001
        opacity: Math.min(1, presence)
        scale: Motion.reduced ? 1 : presence
        width: Tokens.size.taskbarSpaceS + Tokens.size.taskbarSpaceXxs
        height: width
        radius: width / 2
        border.width: 1
        border.color: Tokens.color.tooltip
        Accessible.role: Accessible.Indicator
        Accessible.name: label
        HoverHandler {
            id: dotHover
            margin: Tokens.size.taskbarSpaceXxs
        }
        BarHint {
            target: dot
            shown: dotHover.hovered
            edge: pill.Window.window && pill.Window.window.edge !== undefined ? pill.Window.window.edge : "bottom"
            text: dot.label
        }
    }

    // The dots stay at the pill's start whatever it shows: a column before
    // the picture, or upright a row above it.
    Grid {
        x: pill.vertical ? Math.round((parent.width - width) / 2) : Tokens.size.taskbarSpaceS
        y: pill.vertical ? Tokens.size.taskbarSpaceXs + Tokens.size.taskbarSpaceXxs : Math.round((parent.height - height) / 2)
        columns: pill.vertical ? 3 : 1
        spacing: Tokens.size.taskbarSpaceXxs
        PrivacyDot {
            used: IslandService.microphoneInUse
            color: ImageTokens.warning
            label: pill.microphoneText
        }
        PrivacyDot {
            used: pill.cameraActive
            color: ImageTokens.success
            label: pill.cameraText
        }
        PrivacyDot {
            used: pill.sharingActive
            color: ImageTokens.sharing
            label: pill.sharingText
        }
    }
}
