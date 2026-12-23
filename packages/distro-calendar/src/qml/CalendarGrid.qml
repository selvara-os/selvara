// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.selvara.design 1.0

Item {
    id: root
    property date shownDate: new Date()
    property var store
    property string timeZoneId: ""
    property int firstDayOfWeek: 1
    property var days: []
    property var events: []
    property int motionTick: 0
    property var weekdayLabels: []
    signal createRequested(date start, date end, bool allDay)
    signal editRequested(string uid)

    function iso(value) {
        return value.getFullYear().toString().padStart(4, "0") + "-" + (value.getMonth() + 1).toString().padStart(2, "0") + "-" + value.getDate().toString().padStart(2, "0")
    }
    function refresh() {
        if (!store) return
        motionTick += 1
        var first = new Date(shownDate.getFullYear(), shownDate.getMonth(), 1)
        var weekStart = firstDayOfWeek % 7
        var offset = (first.getDay() - weekStart + 7) % 7
        var start = new Date(first.getFullYear(), first.getMonth(), first.getDate() - offset)
        var nextDays = []
        for (var index = 0; index < 42; ++index)
            nextDays.push(new Date(start.getFullYear(), start.getMonth(), start.getDate() + index))
        days = nextDays
        var labels = [i18n("Mon"), i18n("Tue"), i18n("Wed"), i18n("Thu"), i18n("Fri"), i18n("Sat"), i18n("Sun")]
        var first = ((firstDayOfWeek + 6) % 7)
        weekdayLabels = labels.slice(first).concat(labels.slice(0, first))
        events = store.eventsBetween(nextDays[0], nextDays[41], timeZoneId)
    }
    function eventsOn(day) {
        var key = iso(day)
        return events.filter(function(event) { return event.dateKey <= key && event.endDateKey >= key })
    }
    function movedStart(event, day) {
        var previous = new Date(event.startMs)
        return new Date(day.getFullYear(), day.getMonth(), day.getDate(), previous.getHours(), previous.getMinutes()).getTime()
    }
    function movedEnd(event, day) {
        var previousStart = new Date(event.startMs)
        var previousEnd = new Date(event.endMs)
        var date = new Date(day.getFullYear(), day.getMonth(), day.getDate() + (previousEnd.getDate() - previousStart.getDate()), previousEnd.getHours(), previousEnd.getMinutes())
        return date.getTime()
    }

    Component.onCompleted: refresh()
    onShownDateChanged: refresh()
    onTimeZoneIdChanged: refresh()
    onFirstDayOfWeekChanged: refresh()
    Connections { target: root.store; function onChanged() { root.refresh() } }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.s
        GridLayout {
            Layout.fillWidth: true
            columns: 7
            columnSpacing: 0
            uniformCellWidths: true
            Repeater {
                model: root.weekdayLabels
                delegate: Label {
                    required property var modelData
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    color: Tokens.color.textSecondary
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Medium
                }
            }
        }
        GridLayout {
            id: dayGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: 7
            uniformCellWidths: true
            rowSpacing: 0
            columnSpacing: 0
            Repeater {
                model: root.days
                delegate: Rectangle {
                    id: cell
                    required property int index
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 72
                    readonly property bool today: modelData.toDateString() === new Date().toDateString()
                    color: "transparent"
                    clip: true
                    // One line over each week, one before each day but the first.
                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Tokens.color.separator
                    }
                    Rectangle {
                        visible: cell.index % 7 > 0
                        width: 1
                        height: parent.height
                        color: Tokens.color.separator
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        visible: cell.activeFocus
                        color: "transparent"
                        radius: Tokens.radius.control
                        border.width: 2
                        border.color: Tokens.color.focusRing
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.toLocaleDateString(Qt.locale(), "dddd, d MMMM")
                    activeFocusOnTab: true
                    Keys.onReturnPressed: root.createRequested(modelData, modelData, true)
                    Keys.onSpacePressed: root.createRequested(modelData, modelData, true)
                    Entrance { id: cellEntrance; trigger: root.motionTick; order: index }
                    opacity: cellEntrance.opacity
                    transform: Translate { y: cellEntrance.offset }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Tokens.spacing.s
                        spacing: Tokens.spacing.xs
                        Label {
                            Layout.preferredHeight: 22
                            leftPadding: cell.today ? Tokens.spacing.s : 0
                            rightPadding: leftPadding
                            verticalAlignment: Text.AlignVCenter
                            text: modelData.getDate()
                            color: cell.today ? Tokens.color.textOnAccent
                                : modelData.getMonth() === root.shownDate.getMonth() ? Tokens.color.text : Tokens.color.textTertiary
                            font.pixelSize: Tokens.font.label
                            font.weight: cell.today ? Tokens.font.semibold : Tokens.font.regular
                            // Today: its number on the accent.
                            background: Rectangle {
                                visible: cell.today
                                radius: Tokens.radius.control
                                color: Tokens.color.accent
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Repeater {
                                model: root.eventsOn(modelData).slice(0, 3)
                                delegate: Rectangle {
                                    id: eventChip
                                    required property var modelData
                                    Layout.fillWidth: true
                                    height: 20
                                    radius: Tokens.radius.row
                                    color: Qt.alpha(modelData.calendarColor, Tokens.dark ? 0.28 : 0.22)
                                    border.width: activeFocus ? 2 : 0
                                    border.color: Tokens.color.focusRing
                                    Accessible.role: Accessible.Button
                                    Accessible.name: modelData.title + ", " + modelData.startTime
                                    activeFocusOnTab: true
                                    Keys.onReturnPressed: root.editRequested(modelData.uid)
                                    Keys.onSpacePressed: root.editRequested(modelData.uid)
                                    Drag.active: eventDrag.active
                                    Drag.source: eventChip
                                    Drag.mimeData: ({ "text/selvara-event": modelData.uid })
                                    Drag.supportedActions: Qt.MoveAction
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: Tokens.spacing.xs
                                        anchors.rightMargin: Tokens.spacing.xs
                                        spacing: Tokens.spacing.xs
                                        Label {
                                            text: modelData.allDay ? i18n("All day") : modelData.startTime
                                            color: Tokens.color.textSecondary
                                            font.pixelSize: Tokens.font.small
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: modelData.title
                                            color: Tokens.color.text
                                            elide: Text.ElideRight
                                            font.pixelSize: Tokens.font.small
                                            font.weight: Font.Medium
                                        }
                                    }
                                    DragHandler { id: eventDrag; target: null; acceptedButtons: Qt.LeftButton }
                                    TapHandler { onTapped: root.editRequested(modelData.uid) }
                                }
                            }
                            Label {
                                visible: root.eventsOn(modelData).length > 3
                                text: i18np("%1 more", "%1 more", root.eventsOn(modelData).length - 3)
                                color: Tokens.color.textTertiary
                                font.pixelSize: Tokens.font.small
                            }
                        }
                        Item { Layout.fillHeight: true }
                    }
                    DropArea {
                        anchors.fill: parent
                        onDropped: function(drop) {
                            if (drop.source && drop.source.Drag.mimeData["text/selvara-event"] !== undefined) {
                                var uid = drop.source.Drag.mimeData["text/selvara-event"]
                                var event = root.store.eventInfo(uid)
                                root.store.moveEvent(uid, root.movedStart(event, modelData), root.movedEnd(event, modelData))
                                drop.acceptProposedAction()
                            }
                        }
                    }
                    TapHandler {
                        onTapped: function(eventPoint) {
                            if (eventPoint.position.y < 30) root.createRequested(modelData, modelData, false)
                        }
                    }
                    DragHandler {
                        id: rangeDrag
                        target: null
                        acceptedButtons: Qt.LeftButton
                        property int targetIndex: index
                        property point origin
                        property real dragDistance: 0
                        onActiveChanged: {
                            if (active) {
                                origin = centroid.position
                                dragDistance = 0
                            } else if (dragDistance > 20) {
                                var position = cell.mapToItem(dayGrid, centroid.position.x, centroid.position.y)
                                targetIndex = Math.max(0, Math.min(41, Math.floor(position.y / (dayGrid.height / 6)) * 7 + Math.floor(position.x / (dayGrid.width / 7))))
                                var first = root.days[index]
                                var last = root.days[targetIndex]
                                if (last < first) { var swap = first; first = last; last = swap }
                                root.createRequested(first, last, true)
                            }
                        }
                        onCentroidChanged: if (active) dragDistance = Math.max(dragDistance, Math.hypot(centroid.position.x - origin.x, centroid.position.y - origin.y))
                    }
                }
            }
        }
    }
}
