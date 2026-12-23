/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The popover of a taskbar widget: what it knows in more words, and one or
// two things to do about it. The overflow of the widgets that do not fit is
// the same popover, as a list.
ShellPopup {
    id: popover

    // A widget's id, or "overflow".
    property string kind: ""
    property var overflowIds: []
    property Item source: null

    function openFor(item, widgetId) {
        if (opened && source === item) {
            close();
            return;
        }
        close();
        source = item;
        kind = widgetId;
        moveTo(item);
        setTrigger(item);
        open();
        Qt.callLater(focusFirst);
    }
    function openOverflow(item, ids) {
        overflowIds = ids;
        openFor(item, "overflow");
    }
    // The first action has the keyboard from the start; its ring shows once
    // the keyboard is what moves it.
    property Item firstFocus: null
    property bool keyboardNav: false
    function focusFirst() {
        keyboardNav = false;
        const next = column.nextItemInFocusChain(true);
        firstFocus = next;
        if (next)
            next.forceActiveFocus();
    }
    onActiveFocusItemChanged: if (firstFocus && activeFocusItem && activeFocusItem !== firstFocus)
        keyboardNav = true

    readonly property TaskbarWidgetFace face: TaskbarWidgetFace {
        widgetId: popover.kind === "overflow" ? "" : popover.kind
    }

    title: kind === "overflow" ? i18nc("@title:window accessible name", "More Widgets") : face.name
    panelRadius: Tokens.radius.panel
    besideBar: true
    easesHeight: true
    panelWidth: Math.min(sized(Tokens.size.activityPopoverWidth), screenWidth - Tokens.size.panelGap * 2)
    panelHeight: Math.min(column.implicitHeight + Tokens.spacing.l * 2, besideHeight)
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    // The figures of the card are read while it shows, also when its capsule
    // is in the overflow.
    readonly property string watchedKind: opened ? kind : ""
    onWatchedKindChanged: {
        TaskbarWidgets.watch(popover, "disk", watchedKind === "disk" || watchedKind === "drives");
        TaskbarWidgets.watch(popover, "network", watchedKind === "network");
        TaskbarWidgets.watch(popover, "uptime", watchedKind === "uptime");
        TaskbarWidgets.watch(popover, "appointment", watchedKind === "appointment");
        Agents.setUsageViewer(popover, (watchedKind === "usage" || watchedKind === "codex-usage"));
        if ((watchedKind === "usage" || watchedKind === "codex-usage"))
            Agents.refreshUsage();
        if (watchedKind === "weather")
            DesktopWidgets.refreshWeather();
        if (watchedKind !== "")
            now = new Date();
    }
    property date now: new Date()
    Timer {
        running: popover.watchedKind === "appointment" || popover.watchedKind === "usage" || popover.watchedKind === "codex-usage"
        interval: 15000
        repeat: true
        onTriggered: popover.now = new Date()
    }
    Binding {
        target: popover.face
        property: "now"
        value: popover.now
    }

    component Action: Item {
        id: action
        property string text
        property bool destructive: false
        signal activated()
        Layout.fillWidth: true
        implicitWidth: label.implicitWidth + Tokens.spacing.l * 2
        implicitHeight: Math.max(34, label.implicitHeight + Tokens.spacing.s * 2)
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: activated()
        Keys.onReturnPressed: activated()
        Keys.onEnterPressed: activated()
        Keys.onSpacePressed: activated()
        HoverHandler {
            id: hover
        }
        TapHandler {
            id: tap
            onTapped: action.activated()
        }
        Give {
            id: give
            pressed: tap.pressed
        }
        Rectangle {
            anchors.fill: parent
            scale: give.value
            radius: Tokens.radius.m
            color: tap.pressed ? Tokens.color.controlPressed : hover.hovered ? Tokens.color.controlHover : Tokens.color.control
            border.width: action.activeFocus && (popover.keyboardNav || action !== popover.firstFocus) ? 2 : 0
            border.color: Tokens.color.focusRing
        }
        Text {
            id: label
            anchors.centerIn: parent
            width: Math.min(implicitWidth, action.width - Tokens.spacing.m * 2)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: action.text
            textFormat: Text.PlainText
            color: action.destructive ? Tokens.color.destructiveText : Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
    }
    component Words: Text {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.label
    }
    component Headline: Words {
        color: Tokens.color.text
        font.pixelSize: Tokens.font.title
        font.weight: Tokens.font.semibold
        font.features: Tokens.font.tabular
    }
    component Meter: Rectangle {
        property real value: 0
        property color fill: value >= 0.9 ? Tokens.color.destructiveText : Tokens.color.accent
        Layout.fillWidth: true
        implicitHeight: Tokens.spacing.xs
        radius: height / 2
        color: Tokens.color.control
        Accessible.ignored: true
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, parent.value))
            height: parent.height
            radius: parent.radius
            color: parent.fill
        }
    }
    component Actions2: RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.s
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: contentHeight > height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: column
            width: parent.width
            spacing: Tokens.spacing.s

            Words {
                text: popover.title
                color: Tokens.color.text
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Loader {
                Layout.fillWidth: true
                sourceComponent: {
                    switch (popover.kind) {
                    case "appointment": return appointmentBody;
                    case "system": return systemBody;
                    case "disk": return diskBody;
                    case "codex-usage":
                    case "usage": return usageBody;
                    case "battery": return batteryBody;
                    case "weather": return weatherBody;
                    case "network": return networkBody;
                    case "sound": return soundBody;
                    case "drives": return drivesBody;
                    case "devices": return devicesBody;
                    case "date": return dateBody;
                    case "uptime": return uptimeBody;
                    case "overflow": return overflowBody;
                    }
                    return null;
                }
            }
            Actions2 {
                Action {
                    text: i18nc("@action:button choose the widgets of the taskbar", "Edit Widgets")
                    onActivated: {
                        popover.close();
                        SessionControl.openSettings("kcm_@DISTRO_ID@_taskbar");
                    }
                }
                Action {
                    visible: popover.kind !== "overflow"
                    text: i18nc("@action:button take this widget off the taskbar", "Remove")
                    Accessible.name: i18nc("@action:button accessible name, %1 a widget", "Remove %1 from the taskbar", popover.face.name)
                    onActivated: {
                        const id = popover.kind;
                        popover.close();
                        TaskbarWidgets.setShown(id, false);
                    }
                }
            }
        }
    }

    Component {
        id: overflowBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            Repeater {
                model: popover.overflowIds
                delegate: Action {
                    id: row
                    required property string modelData
                    readonly property TaskbarWidgetFace of: TaskbarWidgetFace {
                        widgetId: row.modelData
                    }
                    text: of.full.length > 0 ? i18nc("@action:button %1 a widget, %2 what it says", "%1 · %2", of.name, of.full) : of.name
                    onActivated: {
                        popover.kind = modelData;
                        Qt.callLater(popover.focusFirst);
                    }
                }
            }
        }
    }

    Component {
        id: networkBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            readonly property bool read: TaskbarWidgets.network.down !== undefined
            Headline {
                text: parent.read ? i18nc("@info the download speed", "Receiving %1", popover.face.speed(TaskbarWidgets.network.down)) : i18nc("@info:status", "Reading…")
            }
            Words {
                visible: parent.read
                text: parent.read ? i18nc("@info the upload speed", "Sending %1", popover.face.speed(TaskbarWidgets.network.up)) : ""
            }
            Action {
                text: i18nc("@action:button", "Network Settings")
                onActivated: {
                    popover.close();
                    SessionControl.openSettings("kcm_networkmanagement");
                }
            }
        }
    }

    Component {
        id: soundBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            PanelSlider {
                Layout.fillWidth: true
                iconName: AudioControl.muted || AudioControl.volume === 0 ? "audio-volume-muted" : "audio-volume-high"
                from: 0
                to: 100
                stepSize: 1
                value: AudioControl.volume
                enabled: AudioControl.available
                dimmed: AudioControl.muted
                iconClickable: true
                onIconClicked: AudioControl.muted = !AudioControl.muted
                Accessible.name: i18nc("@label:slider", "Volume")
                onMoved: AudioControl.volume = value
            }
            Repeater {
                model: AudioControl.outputs
                delegate: MenuRow {
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData.name
                    checkable: true
                    checked: modelData.current
                    onClicked: AudioControl.setOutput(modelData.id)
                }
            }
            Action {
                text: i18nc("@action:button", "Sound Settings")
                onActivated: {
                    popover.close();
                    SessionControl.openSettings("kcm_pulseaudio");
                }
            }
        }
    }

    Component {
        id: drivesBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            Words {
                visible: popover.face.drives.length === 0
                text: i18nc("@info", "No external drive is connected.")
            }
            Repeater {
                model: popover.face.drives
                delegate: ColumnLayout {
                    id: drive
                    required property var modelData
                    spacing: Tokens.spacing.xxs
                    Words {
                        text: i18nc("@info %1 a drive, %2 free room, %3 its size", "%1: %2 free of %3", drive.modelData.name,
                            popover.face.bytes(drive.modelData.available), popover.face.bytes(drive.modelData.size))
                        Accessible.name: text
                    }
                    Meter {
                        value: drive.modelData.percent / 100
                    }
                    Action {
                        text: i18nc("@action:button %1 a drive", "Open %1", drive.modelData.name)
                        onActivated: {
                            Qt.openUrlExternally("file://" + drive.modelData.path.split("/").map(encodeURIComponent).join("/"));
                            popover.close();
                        }
                    }
                }
            }
            Action {
                text: i18nc("@action:button", "Storage Settings")
                onActivated: {
                    popover.close();
                    SessionControl.openSettings("kcm_@DISTRO_ID@_storage");
                }
            }
        }
    }

    Component {
        id: devicesBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            Words {
                visible: popover.face.levels.list.length === 0
                text: i18nc("@info", "No device reports its battery.")
            }
            Repeater {
                model: popover.face.levels.list
                delegate: ColumnLayout {
                    id: device
                    required property var modelData
                    spacing: Tokens.spacing.xxs
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.xs
                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: Tokens.size.iconSmall
                            implicitHeight: Tokens.size.iconSmall
                            visible: device.modelData.icon !== undefined && device.modelData.icon.length > 0
                            source: device.modelData.icon || ""
                            fallback: "preferences-desktop-peripherals"
                            Accessible.ignored: true
                        }
                        Words {
                            text: device.modelData.charging === true
                                ? i18nc("@info %1 a device, %2 its battery, it is charging", "%1: %2, charging", device.modelData.name,
                                    (device.modelData.coarse ? "~" : "") + popover.face.percent(device.modelData.percent))
                                : i18nc("@info %1 a measure, %2 its value", "%1: %2", device.modelData.name,
                                    (device.modelData.coarse ? "~" : "") + popover.face.percent(device.modelData.percent))
                            Accessible.name: text
                        }
                    }
                    Meter {
                        value: device.modelData.percent / 100
                        fill: device.modelData.low === true || device.modelData.percent <= 20 && device.modelData.charging !== true ? Tokens.color.destructiveText : Tokens.color.accent
                    }
                }
            }
            Action {
                text: i18nc("@action:button", "Bluetooth Settings")
                onActivated: {
                    popover.close();
                    SessionControl.openSettings("kcm_bluetooth");
                }
            }
        }
    }

    Component {
        id: dateBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            Headline {
                text: popover.face.full
            }
            Words {
                text: popover.face.now.toLocaleDateString(Qt.locale(), Locale.LongFormat)
            }
            Words {
                text: i18nc("@info the day of the year", "Day %1 of the year", popover.face.dayOfYear(popover.face.now))
            }
            Action {
                text: i18nc("@action:button", "Date and Time Settings")
                onActivated: {
                    popover.close();
                    SessionControl.openSettings("kcm_@DISTRO_ID@_datetime");
                }
            }
        }
    }

    Component {
        id: uptimeBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            Headline {
                text: popover.face.full.length > 0 ? popover.face.full : i18nc("@info:status", "Reading…")
            }
            Words {
                visible: TaskbarWidgets.uptime > 0
                text: i18nc("@info %1 a date and time", "Started %1", new Date(popover.now.getTime() - TaskbarWidgets.uptime * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat))
            }
            Action {
                text: i18nc("@action:button", "Open Activity Monitor")
                onActivated: {
                    AppsModel.launch("@DISTRO_ID@-monitor.desktop");
                    popover.close();
                }
            }
        }
    }

    Component {
        id: appointmentBody
        ColumnLayout {
            id: appointment
            spacing: Tokens.spacing.s
            readonly property var next: TaskbarWidgets.appointment
            readonly property bool found: next.startMs !== undefined
            Headline {
                visible: appointment.found
                text: appointment.found ? appointment.next.title : ""
            }
            Words {
                text: appointment.found
                    ? i18nc("@info %1 a date and time, %2 how soon", "%1 (%2)", new Date(appointment.next.startMs).toLocaleString(Qt.locale(), Locale.ShortFormat), popover.face.full)
                    : i18nc("@info", "Nothing in the next seven days. Calendar files (.ics) kept in the calendar folder show here.")
            }
            Action {
                text: i18nc("@action:button", "Open Calendar Folder")
                onActivated: {
                    TaskbarWidgets.ensureCalendarDirectory();
                    Qt.openUrlExternally("file://" + TaskbarWidgets.calendarDirectory);
                    popover.close();
                }
            }
        }
    }

    Component {
        id: systemBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            Repeater {
                model: [
                    { name: i18nc("@label", "Processor"), value: SystemStats.cpuPercent, share: SystemStats.cpuPercent / 100,
                      words: i18nc("@info:status a percentage", "%1%", SystemStats.cpuPercent) },
                    { name: i18nc("@label", "Memory"), value: SystemStats.memoryPercent, share: SystemStats.memoryPercent / 100,
                      words: i18nc("@info:status a percentage", "%1%", SystemStats.memoryPercent) },
                    { name: i18nc("@label", "Temperature"), value: SystemStats.temperature, share: SystemStats.temperature / 100,
                      words: i18nc("@info:status temperature in degrees Celsius in the taskbar", "%1 °C", SystemStats.temperature) }
                ]
                delegate: ColumnLayout {
                    required property var modelData
                    visible: modelData.value >= 0
                    spacing: Tokens.spacing.xxs
                    Words {
                        text: i18nc("@info %1 a measure, %2 its value", "%1: %2", modelData.name, modelData.words)
                        Accessible.name: text
                    }
                    Meter {
                        value: modelData.share
                    }
                }
            }
            Action {
                text: i18nc("@action:button", "Open Activity Monitor")
                onActivated: {
                    AppsModel.launch("@DISTRO_ID@-monitor.desktop");
                    popover.close();
                }
            }
        }
    }

    Component {
        id: diskBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            Words {
                visible: TaskbarWidgets.disks.length === 0
                text: i18nc("@info:status", "Reading…")
            }
            Repeater {
                model: TaskbarWidgets.disks
                delegate: ColumnLayout {
                    required property var modelData
                    required property int index
                    spacing: Tokens.spacing.xxs
                    Words {
                        text: i18nc("@info %1 a drive, %2 free room, %3 its size", "%1: %2 free of %3",
                            index === 0 ? i18nc("@label the drive with your files", "This computer")
                            : modelData.path === "/" ? i18nc("@label the drive the system is on", "System drive") : modelData.name,
                            popover.face.bytes(modelData.available), popover.face.bytes(modelData.size))
                        Accessible.name: text
                    }
                    Meter {
                        value: modelData.percent / 100
                    }
                }
            }
            Action {
                text: i18nc("@action:button", "Storage Settings")
                onActivated: {
                    popover.close();
                    SessionControl.openSettings("kcm_@DISTRO_ID@_storage");
                }
            }
        }
    }

    Component {
        id: usageBody
        ColumnLayout {
            id: usageContent
            readonly property var accounts: popover.kind === "codex-usage"
                ? Agents.usage.filter(account => account.provider === "codex") : Agents.usage
            spacing: Tokens.spacing.s
            Words {
                visible: usageContent.accounts.length === 0
                text: i18nc("@info", "No coding assistant with usage limits is installed, or their display is off in Privacy.")
            }
            Repeater {
                model: usageContent.accounts
                delegate: ColumnLayout {
                    id: account
                    required property var modelData
                    spacing: Tokens.spacing.xs
                    Words {
                        text: i18nc("@title:group %1 is a coding assistant", "%1 usage", account.modelData.name)
                        color: Tokens.color.text
                        font.weight: Tokens.font.semibold
                    }
                    Words {
                        visible: text.length > 0
                        text: popover.limits ? popover.limits.ageText(account.modelData, Math.max(popover.now.getTime(), account.modelData.answeredAt)) : ""
                    }
                    Words {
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
                            spacing: Tokens.spacing.xxs
                            Words {
                                text: popover.limits ? popover.limits.limitText(limit.modelData) : ""
                                Accessible.name: text
                            }
                            Meter {
                                value: limit.modelData.expired === true ? 0 : limit.modelData.used / 100
                            }
                        }
                    }
                }
            }
            Action {
                text: i18nc("@action:button", "Privacy Settings")
                onActivated: {
                    popover.close();
                    SessionControl.openSettings("kcm_@DISTRO_ID@_privacy");
                }
            }
        }
    }
    // The activity popover, for the words of a limit (one place says them).
    property var limits: null

    Component {
        id: batteryBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            Headline {
                text: i18nc("@info:status battery percentage", "%1%", BatteryStatus.percent)
            }
            Words {
                text: BatteryStatus.timeText.length > 0 ? BatteryStatus.timeText : BatteryStatus.description
            }
            Meter {
                fill: BatteryStatus.percent <= IslandService.lowBatteryLevel ? Tokens.color.destructiveText : Tokens.color.accent
                value: BatteryStatus.percent / 100
            }
            Actions2 {
                Action {
                    visible: BatteryStatus.energySaverAvailable
                    text: BatteryStatus.energySaver ? i18nc("@action:button", "Turn Off Power Saver") : i18nc("@action:button", "Turn On Power Saver")
                    onActivated: BatteryStatus.energySaver = !BatteryStatus.energySaver
                }
                Action {
                    text: i18nc("@action:button", "Battery Settings")
                    onActivated: {
                        popover.close();
                        SessionControl.openSettings("kcm_@DISTRO_ID@_battery");
                    }
                }
            }
        }
    }

    Component {
        id: weatherBody
        ColumnLayout {
            spacing: Tokens.spacing.s
            readonly property bool ready: DesktopWidgets.weatherState === "ready"
            Headline {
                visible: parent.ready
                text: popover.face.temperatureText()
            }
            Words {
                text: parent.ready ? i18nc("@info %1 the sky, %2 a city", "%1 in %2", popover.face.sky.describe(DesktopWidgets.weatherCode).text, DesktopWidgets.weatherPlace)
                    : DesktopWidgets.weatherState === "loading" ? i18nc("@info:status", "Asking…")
                    : i18nc("@info", "The weather could not be read. Check the connection and try again.")
            }
            Words {
                text: i18nc("@info", "From Open-Meteo, which receives the place of your city.")
            }
            Action {
                text: i18nc("@action:button", "Refresh")
                onActivated: DesktopWidgets.refreshWeather()
            }
        }
    }
}
