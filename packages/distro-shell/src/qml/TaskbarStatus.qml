/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.bluezqt as BluezQt
import org.kde.kirigami as Kirigami
import org.kde.notificationmanager as NotificationManager

import org.@DISTRO_ID@.design

import ShellPrivate

import "BluetoothIcon.js" as BluetoothIcon

// The end of the taskbar (docs/design/taskbar-layout), in order: the live activity, the clipboard, the status capsule
// (the network, Bluetooth, sound, the battery with its percentage when there is one,
// and the Do Not Disturb moon while it is on; it opens the Control Center,
// Bluetooth opens its own panel), and the date
// and time pill, with the status icons of applications and the optional
// system figures before them. Upright, along a side of the screen, the same
// items stand in a column: figures, the capsule and the clock on several
// short lines.
Grid {
    id: taskbarStatus

    property QtObject dockWindow: null
    // The applications need the date's room (a small screen, many of them).
    property bool crowded: false
    readonly property bool showDate: Settings.topBarShowDate && (vertical || !crowded)
    readonly property bool vertical: dockWindow !== null && dockWindow.vertical === true
    readonly property string edge: dockWindow && dockWindow.edge !== undefined ? dockWindow.edge : "bottom"
    readonly property Item pill: activityPill
    // The room the widgets may take along the bar, and what they take now.
    property real widgetRoom: 0
    // The empty room beside the applications, which the pill may open into.
    property real openRoom: 0
    // What stands here besides the widgets, with the pill at the room it asks
    // for and not at its width of the moment.
    readonly property real othersLength: {
        let length = activityPill.shown ? activityPill.reservedLength + spacing : 0;
        for (let i = 0; i < children.length; ++i) {
            const item = children[i];
            if (item === activityPill || item === widgetRow || !item.visible || item.width <= 0 || item.height <= 0)
                continue;
            length += (vertical ? item.height : item.width) + spacing;
        }
        return length;
    }
    readonly property real widgetLength: !widgetRow.visible ? 0 : (vertical ? widgetRow.height : widgetRow.width) + spacing
    property bool watched: true

    signal activityRequested(Item source)
    signal trayRequested(Item source)
    signal widgetRequested(Item source, string widgetId)
    signal widgetOverflowRequested(Item source, var widgetIds)
    signal clipboardRequested(Item source)
    signal bluetoothRequested(Item source)
    signal controlCenterRequested(Item source)
    signal notificationsRequested(Item source)

    columns: vertical ? 1 : -1
    rows: vertical ? -1 : 1
    spacing: Tokens.size.taskbarSpaceXxs
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter

    Accessible.role: Accessible.ToolBar
    Accessible.name: i18nc("@info:whatsthis accessible name", "Taskbar status")

    // The taskbar's status items: 36 px high, 7 px inside, 17 px symbols,
    // Geist Mono 12 for figures.
    component StatusItem: StatusButton {
        height: taskbarStatus.vertical ? Math.max(Tokens.size.taskbarStatusHeight, contentHeight + Tokens.size.taskbarSpaceS * 2) : Tokens.size.taskbarStatusHeight
        width: taskbarStatus.vertical ? Tokens.size.taskbarColumnWidth : implicitWidth
        minimumWidth: Tokens.size.taskbarStatusMinWidth
        itemPadding: Tokens.size.taskbarStatusPadding
        iconSize: Tokens.size.taskbarStatusIcon
        textSize: taskbarStatus.vertical ? Tokens.size.taskbarTextUpright : Tokens.size.taskbarText
        backgroundInset: 0
        backgroundRadius: Tokens.radius.taskbarStatus
        hoverAlpha: 0.10
    }

    // Do Not Disturb, by hand, by a schedule or by an application.
    NotificationManager.Settings {
        id: dndSettings
        live: true
    }
    readonly property bool doNotDisturb: {
        const until = dndSettings.notificationsInhibitedUntil;
        return (until !== undefined && !isNaN(until.getTime()) && until > DndSchedule.now) || dndSettings.notificationsInhibitedByApplication;
    }
    // The same as the Control Center's tile.
    function setDoNotDisturb(on) {
        if (on) {
            const until = new Date();
            until.setFullYear(until.getFullYear() + 1);
            dndSettings.notificationsInhibitedUntil = until;
        } else {
            dndSettings.notificationsInhibitedUntil = undefined;
            dndSettings.revokeApplicationInhibitions();
        }
        dndSettings.save();
    }

    TaskbarActivity {
        id: activityPill
        vertical: taskbarStatus.vertical
        openRoom: taskbarStatus.openRoom
        onOpenRequested: taskbarStatus.activityRequested(this)
    }
    // The pill stands 6 px from the next item.
    Item {
        width: !taskbarStatus.vertical && activityPill.shown ? Tokens.size.taskbarSpaceXs : taskbarStatus.vertical ? 1 : 0
        height: taskbarStatus.vertical && activityPill.shown ? Tokens.size.taskbarSpaceXs : 1
    }

    // The background applications (ADR-0355, ADR-0918): one chevron opens
    // the grid of their icons; those the person keeps here, and any that
    // asks for attention, stand on the bar.
    StatusItem {
        id: chevron
        visible: Tray.count > 0
        iconName: taskbarStatus.edge === "bottom" ? "arrow-up-symbolic" : taskbarStatus.edge === "top" ? "arrow-down-symbolic"
            : taskbarStatus.edge === "left" ? "arrow-right-symbolic" : "arrow-left-symbolic"
        accessibleName: i18nc("@action:button", "Background Applications")
        accessibleDescription: Tray.attention > 0 ? i18ncp("@info:status", "One needs attention", "%1 need attention", Tray.attention) : ""
        onActivated: taskbarStatus.trayRequested(this)
        Rectangle {
            visible: Tray.attention > 0
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Tokens.size.taskbarSpaceXs
            width: Tokens.size.taskbarSpaceS
            height: width
            radius: width / 2
            color: Tokens.color.accent
            Accessible.ignored: true
        }
        // An icon dragged onto the chevron moves between the bar and the grid.
        DropArea {
            id: chevronDrop
            anchors.fill: parent
            keys: ["application/x-@DISTRO_ID@-tray"]
            onDropped: drop => {
                const key = drop.getDataAsString("application/x-@DISTRO_ID@-tray");
                TaskbarWidgets.setTrayPinned(key, TaskbarWidgets.trayPinned.indexOf(key) < 0);
                drop.accept(Qt.MoveAction);
            }
        }
        checked: chevronDrop.containsDrag
    }
    Repeater {
        model: Tray
        delegate: TrayButton {
            visible: pinned || wantsAttention
            height: taskbarStatus.vertical ? Math.max(Tokens.size.taskbarStatusHeight, contentHeight + Tokens.size.taskbarSpaceS * 2) : Tokens.size.taskbarStatusHeight
            width: taskbarStatus.vertical ? Tokens.size.taskbarColumnWidth : implicitWidth
            minimumWidth: Tokens.size.taskbarStatusMinWidth
            itemPadding: Tokens.size.taskbarStatusPadding
            iconSize: Tokens.size.taskbarStatusIcon
            backgroundInset: 0
            backgroundRadius: Tokens.radius.taskbarStatus
            hoverAlpha: 0.10
            DropArea {
                anchors.fill: parent
                keys: ["application/x-@DISTRO_ID@-tray"]
                onDropped: drop => {
                    TaskbarWidgets.setTrayPinned(drop.getDataAsString("application/x-@DISTRO_ID@-tray"), true);
                    drop.accept(Qt.MoveAction);
                }
            }
        }
    }

    // The person's widgets, the system figures among them (Settings >
    // Taskbar).
    TaskbarWidgetRow {
        id: widgetRow
        vertical: taskbarStatus.vertical
        room: taskbarStatus.widgetRoom
        // The pill keeps clear of the applications: the widgets are short
        // before it stands next to them.
        // Enough for the pill to open beside the applications.
        comfort: !activityPill.shown ? 0 : taskbarStatus.vertical ? Tokens.size.taskbarCell * 4 : activityPill.mediaGrowth + Tokens.size.taskbarSpaceS
        watched: taskbarStatus.watched
        onWidgetRequested: (source, widgetId) => taskbarStatus.widgetRequested(source, widgetId)
        onOverflowRequested: (source, widgetIds) => taskbarStatus.widgetOverflowRequested(source, widgetIds)
    }

    StatusItem {
        iconName: "edit-paste-symbolic"
        accessibleName: i18nc("@action:button", "Clipboard")
        onActivated: taskbarStatus.clipboardRequested(this)
    }

    // The status capsule (Nightly 4, item 48): Wi-Fi or the wired
    // connection, sound, the battery and the Do Not Disturb indicator in one
    // glass capsule, like the pill. One click opens the Control Center, which
    // replaces the separate icon; while Do Not Disturb is on, its moon ends
    // it. Volume and brightness stay in the Control Center.
    StatusItem {
        id: capsule
        backgroundRadius: Tokens.radius.taskbarStatus
        itemPadding: Tokens.size.taskbarSpaceS
        accessibleName: i18nc("@action:button", "Control Center")
        accessibleDescription: [NetworkStatus.description,
                                AudioControl.available ? (AudioControl.muted ? i18nc("@info:status", "Muted") : i18nc("@info:status volume", "Volume %1%", AudioControl.volume)) : "",
                                BatteryStatus.present ? BatteryStatus.description : "",
                                BatteryStatus.energySaver ? i18nc("@info:status", "Power saver is on") : "",
                                taskbarStatus.doNotDisturb ? i18nc("@info:status", "Do Not Disturb is on") : ""].filter(t => t.length > 0).join(", ")
        onActivated: taskbarStatus.controlCenterRequested(this)
        leading: Component {
            Grid {
                columns: taskbarStatus.vertical ? 1 : -1
                rows: taskbarStatus.vertical ? -1 : 1
                spacing: Tokens.size.taskbarSpaceS
                horizontalItemAlignment: Grid.AlignHCenter
                verticalItemAlignment: Grid.AlignVCenter
                Kirigami.Icon {
                    width: Tokens.size.taskbarStatusIcon
                    height: width
                    source: NetworkStatus.iconName
                    isMask: true
                    color: capsule.contentColor
                }
                // Bluetooth, between the network and the sound: its own
                // button inside the capsule (it opens the Bluetooth panel;
                // the rest of the capsule opens the Control Center). The
                // item is the symbol's size so that the capsule spaces its
                // symbols evenly; the hover circle and the area that takes
                // the click reach the 24 px around it.
                Item {
                    id: bluetoothItem
                    readonly property bool on: BluezQt.Manager.bluetoothOperational
                    readonly property int connected: BluezQt.Manager.connectedDevices.length
                    readonly property string stateText: !on ? i18nc("@info:status", "Off")
                        : connected > 0 ? i18ncp("@info:status", "One device connected", "%1 devices connected", connected)
                        : i18nc("@info:status", "On")

                    visible: BluezQt.Manager.usableAdapter !== null || BluezQt.Manager.bluetoothBlocked
                    width: Tokens.size.taskbarStatusIcon
                    height: width
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: i18nc("@action:button", "Bluetooth")
                    Accessible.description: stateText
                    Accessible.onPressAction: taskbarStatus.bluetoothRequested(bluetoothItem)
                    Keys.onSpacePressed: taskbarStatus.bluetoothRequested(bluetoothItem)
                    Keys.onReturnPressed: taskbarStatus.bluetoothRequested(bluetoothItem)
                    Keys.onEnterPressed: taskbarStatus.bluetoothRequested(bluetoothItem)
                    HoverHandler {
                        id: bluetoothHover
                        margin: Tokens.size.taskbarSpaceXs
                    }
                    TapHandler {
                        // An exclusive grab: the capsule under it does not
                        // get the same click.
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        margin: Tokens.size.taskbarSpaceXs
                        onTapped: taskbarStatus.bluetoothRequested(bluetoothItem)
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width + Tokens.size.taskbarSpaceXs * 2
                        height: width
                        radius: width / 2
                        color: bluetoothHover.hovered ? Qt.alpha(capsule.contentColor, 0.14) : "transparent"
                        border.width: bluetoothItem.activeFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                        Behavior on color {
                            enabled: Tokens.motion.enabled
                            ColorAnimation { duration: Tokens.motion.fast }
                        }
                    }
                    Kirigami.Icon {
                        anchors.fill: parent
                        source: BluetoothIcon.name(bluetoothItem.on, bluetoothItem.connected)
                        isMask: true
                        color: capsule.contentColor
                    }
                    BarHint {
                        target: bluetoothItem
                        shown: bluetoothHover.hovered
                        edge: taskbarStatus.edge
                        text: !bluetoothItem.on ? i18nc("@info:tooltip", "Bluetooth is off")
                            : bluetoothItem.connected > 0 ? i18ncp("@info:tooltip", "Bluetooth: one device connected", "Bluetooth: %1 devices connected", bluetoothItem.connected)
                            : i18nc("@info:tooltip", "Bluetooth is on")
                    }
                }
                Kirigami.Icon {
                    visible: AudioControl.available
                    width: Tokens.size.taskbarStatusIcon
                    height: width
                    source: AudioControl.muted || AudioControl.volume === 0 ? "audio-volume-muted-symbolic"
                        : AudioControl.volume < 34 ? "audio-volume-low-symbolic"
                        : AudioControl.volume < 67 ? "audio-volume-medium-symbolic" : "audio-volume-high-symbolic"
                    isMask: true
                    color: capsule.contentColor
                }
                Grid {
                    visible: BatteryStatus.present
                    columns: taskbarStatus.vertical ? 1 : 2
                    spacing: Tokens.size.taskbarSpaceXs
                    horizontalItemAlignment: Grid.AlignHCenter
                    verticalItemAlignment: Grid.AlignVCenter
                    BatteryGlyph {
                        percent: BatteryStatus.percent
                        bodyHeight: Tokens.taskbarScale * Tokens.size.topBarIcon * 0.6
                        charging: BatteryStatus.charging
                        pluggedIn: BatteryStatus.pluggedIn
                        color: capsule.contentColor
                    }
                    Text {
                        visible: Settings.topBarBatteryPercent
                        width: taskbarStatus.vertical ? implicitWidth : Math.max(implicitWidth, fullBattery.implicitWidth)
                        horizontalAlignment: Text.AlignRight
                        text: i18nc("@info:status battery percentage", "%1%", BatteryStatus.percent)
                        textFormat: Text.PlainText
                        color: capsule.contentColor
                        font.family: Tokens.font.family
                        font.pixelSize: capsule.textSize
                        font.weight: Tokens.font.medium
                        font.features: Tokens.font.tabular
                        Text {
                            id: fullBattery
                            visible: false
                            text: i18nc("@info:status battery percentage", "%1%", 100)
                            textFormat: Text.PlainText
                            font: parent.font
                        }
                    }
                }
                // Power saver, only while it is on: it slows the whole
                // computer, and without a battery nothing else would say so
                // (it once stayed on for a week unnoticed). A click ends it.
                Item {
                    id: saver
                    visible: BatteryStatus.energySaver
                    width: Tokens.size.taskbarStatusHeight - Tokens.size.taskbarStatusPadding
                    height: width
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: i18nc("@action:button", "Switch to Balanced power mode")
                    Accessible.onPressAction: BatteryStatus.setEnergySaver(false)
                    Keys.onSpacePressed: BatteryStatus.setEnergySaver(false)
                    Keys.onReturnPressed: BatteryStatus.setEnergySaver(false)
                    HoverHandler {
                        id: saverHover
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        onTapped: BatteryStatus.setEnergySaver(false)
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Qt.alpha(Tokens.color.warning, saverHover.hovered ? 0.34 : 0.22)
                        border.width: saver.activeFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                    }
                    PowerModeGlyph {
                        anchors.centerIn: parent
                        width: Tokens.size.taskbarStatusIcon
                        height: width
                        mode: "power-saver"
                        color: Tokens.color.warning
                    }
                    BarHint {
                        target: saver
                        shown: saverHover.hovered
                        edge: taskbarStatus.edge
                        text: i18nc("@info:tooltip", "Power saver is on and the computer is slower. Click to switch to Balanced.")
                    }
                }
                // The Do Not Disturb moon, only while it is on: an
                // indicator that can end it. Off, it is not there to be
                // clicked by mistake; Control Center and Settings turn it on.
                Item {
                    visible: taskbarStatus.doNotDisturb
                    width: Tokens.size.taskbarStatusHeight - Tokens.size.taskbarStatusPadding
                    height: width
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: i18nc("@action:button", "Do Not Disturb")
                    Accessible.checkable: true
                    Accessible.checked: taskbarStatus.doNotDisturb
                    Accessible.onPressAction: taskbarStatus.setDoNotDisturb(!taskbarStatus.doNotDisturb)
                    Keys.onSpacePressed: taskbarStatus.setDoNotDisturb(!taskbarStatus.doNotDisturb)
                    Keys.onReturnPressed: taskbarStatus.setDoNotDisturb(!taskbarStatus.doNotDisturb)
                    HoverHandler {
                        id: moonHover
                    }
                    TapHandler {
                        // An exclusive grab: the capsule under it does not
                        // get the same click.
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        onTapped: taskbarStatus.setDoNotDisturb(!taskbarStatus.doNotDisturb)
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: taskbarStatus.doNotDisturb ? Tokens.color.accent
                            : moonHover.hovered ? Qt.alpha(capsule.contentColor, 0.14) : "transparent"
                        border.width: parent.activeFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                    }
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: Tokens.size.taskbarStatusIcon
                        height: width
                        source: "@DISTRO_ID@-do-not-disturb-symbolic"
                        isMask: true
                        color: taskbarStatus.doNotDisturb ? Tokens.color.textOnAccent : capsule.contentColor
                    }
                    BarHint {
                        target: parent
                        shown: moonHover.hovered
                        edge: taskbarStatus.edge
                        text: !taskbarStatus.doNotDisturb ? i18nc("@info:tooltip", "Do Not Disturb is off")
                            : DndSchedule.enabled && DndSchedule.summary.length > 0
                              ? i18nc("@info:tooltip", "Do Not Disturb is on: %1", DndSchedule.summary)
                              : i18nc("@info:tooltip", "Do Not Disturb is on")
                    }
                }
            }
        }
    }

    // The date and the time on one line, in the locale's names and its 12
    // or 24 hour clock.
    QtObject {
        id: clock
        property date now: new Date()
        readonly property string timeText: Settings.topBarClockSeconds
            ? now.toLocaleTimeString(Qt.locale(), Qt.locale().timeFormat(Locale.ShortFormat).replace("mm", "mm:ss"))
            : now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
        // The widest time of this clock (two figures for the hour), whose
        // room the pill keeps.
        readonly property string widestTime: {
            const late = new Date(2000, 0, 1, 22, 0, 0);
            return Settings.topBarClockSeconds
                ? late.toLocaleTimeString(Qt.locale(), Qt.locale().timeFormat(Locale.ShortFormat).replace("mm", "mm:ss"))
                : late.toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
        }
        readonly property string dateText: now.toLocaleDateString(Qt.locale(), "ddd d MMM")
        // Upright: the weekday, the day and month, and the time with its
        // seconds or its half of the day on a line of their own.
        readonly property string columnText: {
            const lines = taskbarStatus.showDate ? [now.toLocaleDateString(Qt.locale(), "ddd"), now.toLocaleDateString(Qt.locale(), "d MMM")] : [];
            const parts = timeText.split(/\s+/);
            const time = parts[0].split(":");
            lines.push(time.slice(0, 2).join(":"));
            if (time.length > 2)
                lines.push(":" + time[2]);
            return lines.concat(parts.slice(1)).join("\n");
        }
        readonly property string spokenDate: now.toLocaleDateString(Qt.locale(), "dddd d MMMM")
    }
    Connections {
        target: TimeZoneWatcher
        function onChanged() {
            clock.now = new Date();
        }
    }
    // Wakes up at the start of each minute, or of each second while the
    // clock shows seconds.
    Timer {
        running: taskbarStatus.visible
        repeat: false
        interval: Settings.topBarClockSeconds ? 1000 - clock.now.getMilliseconds() : 1000 * (60 - clock.now.getSeconds())
        onTriggered: {
            clock.now = new Date();
            restart();
        }
        onRunningChanged: if (running) clock.now = new Date()
    }

    // The two pills stand a little apart.
    Item {
        width: taskbarStatus.vertical ? 1 : Tokens.size.taskbarSpaceXxs
        height: taskbarStatus.vertical ? Tokens.size.taskbarSpaceXxs : 1
    }

    // A pill as high as the status capsule and with its glass.
    StatusItem {
        id: clockButton
        backgroundRadius: Tokens.radius.taskbarStatus
        itemPadding: taskbarStatus.vertical ? Tokens.size.taskbarSpaceXxs : Tokens.size.taskbarSpaceM
        accessibleName: i18nc("@info:whatsthis the clock of the taskbar: %1 the date, %2 the time", "%1, %2", clock.spokenDate, clock.timeText)
        accessibleDescription: i18nc("@info:whatsthis", "Opens the notification history")
        leading: Component {
            Text {
                id: pillText
                width: taskbarStatus.vertical ? implicitWidth : Math.max(implicitWidth, widestClock.implicitWidth)
                horizontalAlignment: Text.AlignHCenter
                // Two spaces between the date and the time.
                text: taskbarStatus.vertical ? clock.columnText
                    : taskbarStatus.showDate ? clock.dateText + "  " + clock.timeText : clock.timeText
                textFormat: Text.PlainText
                color: clockButton.contentColor
                font.family: Tokens.font.family
                font.pixelSize: clockButton.textSize
                font.weight: Tokens.font.medium
                font.features: Tokens.font.tabular
                Text {
                    id: widestClock
                    visible: false
                    text: taskbarStatus.showDate ? clock.dateText + "  " + clock.widestTime : clock.widestTime
                    textFormat: Text.PlainText
                    font: pillText.font
                }
            }
        }
        onActivated: taskbarStatus.notificationsRequested(this)
    }
}
