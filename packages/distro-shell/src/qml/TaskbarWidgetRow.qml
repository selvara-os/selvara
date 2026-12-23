/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

import "TaskbarWidgetFit.js" as TaskbarWidgetFit

// The widgets on the taskbar (docs/design/taskbar-widgets.md): capsules as
// high as the status capsule and with its glass, in the person's order.
// When the applications need the room they turn compact and then move into
// one overflow button, from the last. Upright they stand in a column. Their
// figures are read only while their capsule is on a bar that shows.
Grid {
    id: widgets

    property bool vertical: false
    // What the bar leaves free along its edge.
    property real room: 0
    // Of that room, what stays empty while a shorter widget can free it.
    property real comfort: 0
    // The bar shows: not slid away and not under a full-screen application.
    property bool watched: true

    signal widgetRequested(Item source, string widgetId)
    signal overflowRequested(Item source, var widgetIds)

    readonly property DeviceLevels levels: DeviceLevels {}
    // What this computer can show, of what the person chose. Kept as words,
    // so the capsules are built again only when the list itself changes.
    readonly property string idList: {
        const list = [];
        for (const id of TaskbarWidgets.ids) {
            if (id === "battery" ? BatteryStatus.present : id === "codex-usage" ? Agents.usage.some(account => account.provider === "codex")
                : id === "usage" ? Agents.usage.length > 0
                    : id === "weather" ? DesktopWidgets.weatherEnabled : id === "sound" ? AudioControl.available
                    : id === "devices" ? levels.list.length > 0 : true)
                list.push(id);
        }
        return list.join(" ");
    }
    readonly property var ids: idList.length > 0 ? idList.split(" ") : []
    property var lengths: ({})
    function report(id, full, compact) {
        const old = lengths[id];
        if (old && old.full === full && old.compact === compact)
            return;
        const next = Object.assign({}, lengths);
        next[id] = { full: full, compact: compact };
        lengths = next;
    }
    readonly property var modes: TaskbarWidgetFit.fit(ids.map(id => lengths[id] ?? { full: 0, compact: 0 }), room, spacing, moreLength, comfort)
    readonly property var overflowIds: ids.filter((id, i) => modes[i] === "overflow")
    readonly property real moreLength: Tokens.size.taskbarStatusHeight

    visible: ids.length > 0
    // As many columns as there are capsules while lying: either of the two
    // may change first when the bar changes edge.
    columns: vertical ? 1 : ids.length + 1
    rows: -1
    spacing: Tokens.size.taskbarSpaceXs
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter

    // The minute the appointment is counted from.
    property date now: new Date()
    Timer {
        running: widgets.watched && (widgets.ids.indexOf("appointment") >= 0 || widgets.ids.indexOf("date") >= 0)
        repeat: false
        interval: 60000 - widgets.now.getSeconds() * 1000 - widgets.now.getMilliseconds()
        onTriggered: {
            widgets.now = new Date();
            restart();
        }
        onRunningChanged: if (running) widgets.now = new Date()
    }

    Repeater {
        model: widgets.ids
        delegate: StatusButton {
            id: capsule

            required property string modelData
            required property int index
            readonly property string mode: widgets.modes[index] ?? "full"
            readonly property bool onBar: widgets.watched && mode !== "overflow"
            readonly property TaskbarWidgetFace face: TaskbarWidgetFace {
                widgetId: capsule.modelData
                now: widgets.now
            }
            readonly property string words: mode === "full" && !widgets.vertical ? face.full
                : widgets.vertical && mode !== "full" ? "" : face.compact
            // Upright, the system widget keeps every figure, one under the
            // other, as the bar showed them before.
            readonly property string column: face.widgetId === "system" && mode === "full"
                ? face.figures.map(figure => figure.text.replace(" ", "\n")).join("\n") : words.replace(/ /g, "\n")
            readonly property bool columnPicture: face.widgetId !== "system" || mode !== "full"

            visible: mode !== "overflow"
            height: widgets.vertical ? Math.max(Tokens.size.taskbarStatusHeight, contentHeight + Tokens.size.taskbarSpaceS * 2) : Tokens.size.taskbarStatusHeight
            width: widgets.vertical ? Tokens.size.taskbarColumnWidth : implicitWidth
            // A change between the two forms is a movement, so what stands
            // beside the widgets does not jump.
            clip: widthMotion.running
            Behavior on width {
                enabled: capsule.placed && !widgets.vertical && Tokens.motion.enabled && !Motion.reduced
                NumberAnimation {
                    id: widthMotion
                    duration: Tokens.motion.normal
                    easing.type: Tokens.motion.easing
                }
            }
            property bool placed: false
            minimumWidth: Tokens.size.taskbarStatusHeight
            itemPadding: Tokens.size.taskbarSpaceS
            iconSize: Tokens.size.taskbarStatusIcon
            textSize: widgets.vertical ? Tokens.size.taskbarTextUpright : Tokens.size.taskbarText
            backgroundInset: 0
            backgroundRadius: Tokens.radius.taskbarStatus
            hoverAlpha: 0.10
            iconName: widgets.vertical ? "" : face.icon
            text: widgets.vertical ? "" : words
            widestText: widgets.vertical || mode !== "full" ? "" : face.widest
            accessibleName: face.name
            accessibleDescription: face.spoken
            leading: widgets.vertical ? upright : null
            onActivated: widgets.widgetRequested(capsule, modelData)
            onContextRequested: widgets.widgetRequested(capsule, modelData)

            Component {
                id: upright
                Column {
                    spacing: Tokens.size.taskbarSpaceXxs
                    Kirigami.Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: capsule.columnPicture
                        width: capsule.iconSize
                        height: width
                        source: capsule.face.icon
                        isMask: true
                        color: capsule.contentColor
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: text.length > 0
                        width: Math.min(implicitWidth, Tokens.size.taskbarColumnWidth - Tokens.size.taskbarSpaceXxs * 2)
                        horizontalAlignment: Text.AlignHCenter
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Tokens.size.taskbarTextUpright - 1
                        text: capsule.column
                        textFormat: Text.PlainText
                        color: capsule.contentColor
                        font.family: Tokens.font.family
                        font.pixelSize: capsule.textSize
                        font.weight: Tokens.font.medium
                        font.features: Tokens.font.tabular
                    }
                }
            }

            // The lengths of both forms along the bar, from the words, so the
            // fit does not depend on the form shown.
            FontMetrics {
                id: metrics
                font.family: Tokens.font.family
                font.pixelSize: capsule.textSize
                font.weight: Tokens.font.medium
                font.features: Tokens.font.tabular
            }
            function lengthOf(text, wide) {
                if (widgets.vertical) {
                    const lines = text.length > 0 ? text.split("\n").length : 0;
                    const picture = lines === 0 || capsule.columnPicture ? capsule.iconSize + Tokens.size.taskbarSpaceXxs : 0;
                    return Math.max(Tokens.size.taskbarStatusHeight, picture + lines * metrics.height + Tokens.size.taskbarSpaceS * 2);
                }
                const words = Math.max(text.length > 0 ? metrics.advanceWidth(text) : 0, wide.length > 0 ? metrics.advanceWidth(wide) : 0);
                return Math.max(Tokens.size.taskbarStatusHeight,
                                Math.ceil(capsule.itemPadding * 2 + capsule.iconSize + (words > 0 ? words + Tokens.size.taskbarSpaceXs : 0)));
            }
            readonly property real fullLength: lengthOf(!widgets.vertical ? face.full
                : face.widgetId === "system" ? face.figures.map(figure => figure.text.replace(" ", "\n")).join("\n") : face.compact.replace(/ /g, "\n"),
                widgets.vertical ? "" : face.widest)
            readonly property real compactLength: lengthOf(widgets.vertical ? "" : face.compact, "")
            function tell() {
                widgets.report(modelData, fullLength, compactLength);
            }
            onFullLengthChanged: later.restart()
            onCompactLengthChanged: later.restart()

            // What it shows is read only while it shows.
            function watch(on) {
                if (modelData === "disk" || modelData === "appointment" || modelData === "network" || modelData === "uptime")
                    TaskbarWidgets.watch(capsule, modelData, on);
                else if (modelData === "drives")
                    TaskbarWidgets.watch(capsule, "disk", on);
                else if (modelData === "usage" || modelData === "codex-usage")
                    Agents.setUsageViewer(capsule, on);
                else if (modelData === "weather" && on)
                    DesktopWidgets.refreshWeather();
            }
            onOnBarChanged: later.restart()
            // Later, not inside the binding that decided it: asking for a
            // figure can change what the bar shows. A timer of the capsule,
            // so nothing runs for one that is gone.
            readonly property Timer later: Timer {
                interval: 0
                onTriggered: {
                    capsule.tell();
                    capsule.watch(capsule.onBar);
                }
            }
            Component.onCompleted: {
                tell();
                later.restart();
                Qt.callLater(() => capsule.placed = true);
            }
            Timer {
                running: capsule.modelData === "weather" && capsule.onBar
                repeat: true
                interval: DesktopWidgets.weatherState === "offline" ? 5 * 60000 : 30 * 60000
                onTriggered: DesktopWidgets.refreshWeather()
            }
        }
    }

    StatusButton {
        id: more
        visible: widgets.overflowIds.length > 0
        height: Tokens.size.taskbarStatusHeight
        width: widgets.vertical ? Tokens.size.taskbarColumnWidth : widgets.moreLength
        itemPadding: 0
        backgroundInset: 0
        backgroundRadius: height / 2
        restAlpha: 0.08
        iconName: "view-more-symbolic"
        accessibleName: i18nc("@action:button the widgets that do not fit on the taskbar", "More Widgets")
        onActivated: widgets.overflowRequested(more, widgets.overflowIds)
    }
}
