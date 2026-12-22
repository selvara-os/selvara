/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import ShellPrivate

// What one widget of the taskbar says (docs/design/taskbar-widgets.md): its
// name, its picture and its words, whole and compact, and whether this
// computer can show it at all. The bar, the overflow and the popover read
// the same one.
QtObject {
    id: face

    property string widgetId: ""
    // The time the appointment is counted from.
    property date now: new Date()

    readonly property WeatherSky sky: WeatherSky {}

    readonly property DeviceLevels levels: DeviceLevels {}
    readonly property var drives: widgetId === "drives" ? TaskbarWidgets.disks.filter(drive => /^\/(run\/)?media\//.test(drive.path)) : []

    function speed(bytesASecond) {
        return i18nc("@info:status a speed, %1 is an amount of data", "%1/s", Qt.locale().formattedDataSize(bytesASecond, bytesASecond >= 1024 * 1024 ? 1 : 0, Locale.DataSizeTraditionalFormat));
    }
    // The number of the week as the calendar standard counts it (ISO 8601).
    function weekOf(date) {
        const day = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
        day.setUTCDate(day.getUTCDate() + 4 - (day.getUTCDay() || 7));
        return Math.ceil(((day - new Date(Date.UTC(day.getUTCFullYear(), 0, 1))) / 86400000 + 1) / 7);
    }
    function dayOfYear(date) {
        return Math.round((new Date(date.getFullYear(), date.getMonth(), date.getDate()) - new Date(date.getFullYear(), 0, 0)) / 86400000);
    }
    function duration(seconds) {
        const days = Math.floor(seconds / 86400);
        const hours = Math.floor(seconds / 3600) % 24;
        const minutes = Math.floor(seconds / 60) % 60;
        return days > 0 ? i18nc("@info:status days and hours", "%1 d %2 h", days, hours)
            : hours > 0 ? i18nc("@info:status hours and minutes", "%1 h %2 min", hours, minutes)
            : i18nc("@info:status minutes", "%1 min", minutes);
    }
    function percent(value) {
        return i18nc("@info:status a percentage", "%1%", value);
    }

    readonly property bool available: widgetId === "codex-usage" ? Agents.usage.some(account => account.provider === "codex")
        : widgetId === "usage" ? Agents.usage.length > 0
        : widgetId === "sound" ? AudioControl.available
        : widgetId === "devices" ? levels.list.length > 0
        : widgetId === "battery" ? BatteryStatus.present
        : widgetId === "weather" ? DesktopWidgets.weatherEnabled
        : widgetId !== ""

    readonly property string name: {
        switch (widgetId) {
        case "appointment": return i18nc("@title a taskbar widget", "Next Appointment");
        case "system": return i18nc("@title a taskbar widget", "Computer Activity");
        case "disk": return i18nc("@title a taskbar widget", "Disk Space");
        case "codex-usage": return i18nc("@title a taskbar widget", "Codex Usage");
        case "usage": return i18nc("@title a taskbar widget", "AI Usage");
        case "battery": return i18nc("@title a taskbar widget", "Battery");
        case "weather": return i18nc("@title a taskbar widget", "Weather");
        case "network": return i18nc("@title a taskbar widget", "Network Speed");
        case "sound": return i18nc("@title a taskbar widget", "Sound Output");
        case "drives": return i18nc("@title a taskbar widget", "External Drives");
        case "devices": return i18nc("@title a taskbar widget", "Device Batteries");
        case "date": return i18nc("@title a taskbar widget", "Week Number");
        case "uptime": return i18nc("@title a taskbar widget", "Time Since Start");
        }
        return "";
    }

    readonly property string icon: {
        switch (widgetId) {
        case "appointment": return "view-calendar-symbolic";
        case "system": return "utilities-system-monitor-symbolic";
        case "disk": return "drive-harddisk-symbolic";
        case "codex-usage":
        case "usage": return "utilities-terminal-symbolic";
        case "battery": return BatteryStatus.iconName;
        case "weather": return sky.describe(DesktopWidgets.weatherCode).icon + "-symbolic";
        case "network": return "network-wired-symbolic";
        case "sound": return AudioControl.muted || AudioControl.volume === 0 ? "audio-volume-muted-symbolic" : "audio-speakers-symbolic";
        case "drives": return "drive-removable-media-symbolic";
        case "devices": return "@DISTRO_ID@-bluetooth-symbolic";
        case "date": return "view-calendar-symbolic";
        case "uptime": return "preferences-system-time-symbolic";
        }
        return "";
    }

    // When an appointment starts, as the bar says it.
    function whenText(startMs) {
        const minutes = Math.ceil((startMs - now.getTime()) / 60000);
        if (minutes <= 0)
            return i18nc("@info:status an appointment that has started", "Now");
        if (minutes <= 60)
            return i18nc("@info:status an appointment starts soon, %1 minutes", "in %1 min", minutes);
        const start = new Date(startMs);
        const time = start.toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
        return start.toDateString() === now.toDateString() ? time : start.toLocaleDateString(Qt.locale(), "ddd") + " " + time;
    }

    function bytes(value) {
        return Qt.locale().formattedDataSize(value, value >= 100 * 1024 * 1024 * 1024 ? 0 : 1, Locale.DataSizeTraditionalFormat);
    }

    // The limit closest to being reached, of the first assistant that has one.
    readonly property var limit: {
        if (widgetId !== "usage" && widgetId !== "codex-usage")
            return null;
        for (const account of Agents.usage) {
            if (widgetId === "codex-usage" && account.provider !== "codex")
                continue;
            let most = null;
            for (const window of account.windows) {
                // One that started again says nothing until the new answer.
                if (window.expired !== true && (!most || window.used > most.used))
                    most = window;
            }
            if (most)
                return { name: account.name, used: Math.round(most.used) };
        }
        return null;
    }

    function temperatureText() {
        const celsius = DesktopWidgets.weatherTemperature;
        return i18nc("@info:status a temperature in degrees", "%1°", DesktopWidgets.weatherFahrenheit ? Math.round(celsius * 9 / 5 + 32) : celsius);
    }

    // The enabled figures of the system widget, each as "CPU 45%".
    readonly property var figures: {
        const list = [];
        if (widgetId !== "system")
            return list;
        if (SystemStats.showCpu)
            list.push({ text: SystemStats.cpuPercent >= 0 ? i18nc("@info:status CPU load in the taskbar", "CPU %1%", SystemStats.cpuPercent) : i18nc("@info:status CPU load not known yet", "CPU"),
                        short: SystemStats.cpuPercent >= 0 ? i18nc("@info:status a percentage", "%1%", SystemStats.cpuPercent) : "",
                        widest: i18nc("@info:status CPU load in the taskbar", "CPU %1%", 100) });
        if (SystemStats.showMemory)
            list.push({ text: SystemStats.memoryPercent >= 0 ? i18nc("@info:status memory use in the taskbar", "RAM %1%", SystemStats.memoryPercent) : i18nc("@info:status memory use not known yet", "RAM"),
                        short: SystemStats.memoryPercent >= 0 ? i18nc("@info:status a percentage", "%1%", SystemStats.memoryPercent) : "",
                        widest: i18nc("@info:status memory use in the taskbar", "RAM %1%", 100) });
        if (SystemStats.showTemperature && SystemStats.temperature >= 0)
            list.push({ text: i18nc("@info:status temperature in degrees Celsius in the taskbar", "%1 °C", SystemStats.temperature),
                        short: i18nc("@info:status temperature in degrees Celsius in the taskbar", "%1 °C", SystemStats.temperature),
                        widest: i18nc("@info:status temperature in degrees Celsius in the taskbar", "%1 °C", 100) });
        return list;
    }

    // The words beside the picture, whole.
    readonly property string full: {
        switch (widgetId) {
        case "network": return TaskbarWidgets.network.down === undefined ? "" : i18nc("@info:status %1 the download speed, %2 the upload speed", "↓ %1  ↑ %2", speed(TaskbarWidgets.network.down), speed(TaskbarWidgets.network.up));
        case "sound": {
            const output = AudioControl.outputs.find(o => o.current);
            const name = !output ? "" : output.name.length > 18 ? output.name.slice(0, 17) + "…" : output.name;
            const level = AudioControl.muted ? i18nc("@info:status", "Muted") : percent(AudioControl.volume);
            return name.length > 0 ? i18nc("@info:status %1 a sound device, %2 its volume", "%1 %2", name, level) : level;
        }
        case "drives": return drives.length === 0 ? i18nc("@info:status no external drive is connected", "No drive")
            : drives.length === 1 ? i18nc("@info:status free room on a drive, %1 is a size", "%1 free", bytes(drives[0].available))
            : i18ncp("@info:status external drives connected", "%1 drive", "%1 drives", drives.length);
        case "devices": return levels.list.length > 0 ? i18nc("@info:status %1 a device, %2 its battery", "%1 %2", levels.list[0].name, (levels.list[0].coarse ? "~" : "") + percent(levels.list[0].percent)) : "";
        case "date": return i18nc("@info:status the number of the week", "Week %1", weekOf(now));
        case "uptime": return TaskbarWidgets.uptime > 0 ? duration(TaskbarWidgets.uptime) : "";
        case "appointment": {
            const next = TaskbarWidgets.appointment;
            return next.startMs === undefined ? i18nc("@info:status the calendar", "No events") : whenText(next.startMs);
        }
        case "system": return figures.map(figure => figure.text).join("  ");
        case "disk": return TaskbarWidgets.disks.length > 0 ? i18nc("@info:status free room on a drive, %1 is a size", "%1 free", bytes(TaskbarWidgets.disks[0].available)) : "";
        case "codex-usage":
        case "usage": return limit ? i18nc("@info:status %1 is a coding assistant, %2 the share of its limit used", "%1 %2%", limit.name, limit.used) : "";
        case "battery": return BatteryStatus.timeText.length > 0 ? BatteryStatus.timeText : i18nc("@info:status a percentage", "%1%", BatteryStatus.percent);
        case "weather": return DesktopWidgets.weatherState === "ready"
            ? i18nc("@info:status %1 a temperature, %2 a city", "%1 %2", temperatureText(), DesktopWidgets.weatherPlace) : "";
        }
        return "";
    }

    // The words of the compact form, and of the upright bar.
    readonly property string compact: {
        switch (widgetId) {
        case "network": return TaskbarWidgets.network.down === undefined ? "" : speed(TaskbarWidgets.network.down);
        case "sound": return AudioControl.muted ? "" : percent(AudioControl.volume);
        case "drives": return drives.length === 0 ? "" : drives.length === 1 ? percent(drives[0].percent) : String(drives.length);
        case "devices": return levels.list.length > 0 ? (levels.list[0].coarse ? "~" : "") + percent(levels.list[0].percent) : "";
        case "date": return i18nc("@info:status the number of the week, short", "W%1", weekOf(now));
        case "uptime": return TaskbarWidgets.uptime <= 0 ? "" : TaskbarWidgets.uptime >= 86400
            ? i18nc("@info:status days", "%1 d", Math.floor(TaskbarWidgets.uptime / 86400)) : duration(TaskbarWidgets.uptime).split(" ").slice(0, 2).join(" ");
        case "appointment": return TaskbarWidgets.appointment.startMs === undefined ? "" : whenText(TaskbarWidgets.appointment.startMs);
        case "system": return figures.length > 0 ? figures[0].short : "";
        case "disk": return TaskbarWidgets.disks.length > 0 ? i18nc("@info:status a percentage", "%1%", TaskbarWidgets.disks[0].percent) : "";
        case "codex-usage":
        case "usage": return limit ? i18nc("@info:status a percentage", "%1%", limit.used) : "";
        case "battery": return i18nc("@info:status a percentage", "%1%", BatteryStatus.percent);
        case "weather": return DesktopWidgets.weatherState === "ready" ? temperatureText() : "";
        }
        return "";
    }

    // The widest the whole words get, so nothing beside moves when they
    // change.
    readonly property string widest: widgetId === "system" ? figures.map(figure => figure.widest).join("  ")
        : widgetId === "network" ? i18nc("@info:status %1 the download speed, %2 the upload speed", "↓ %1  ↑ %2", speed(888 * 1024), speed(888 * 1024)) : ""

    // For a screen reader: the name and everything the widget knows.
    readonly property string spoken: {
        const next = TaskbarWidgets.appointment;
        const words = widgetId === "appointment" && next.startMs !== undefined ? next.title + ", " + full
            : widgetId === "disk" ? full : widgetId === "weather" && DesktopWidgets.weatherState === "ready"
              ? full + ", " + sky.describe(DesktopWidgets.weatherCode).text : full;
        return words;
    }
}
