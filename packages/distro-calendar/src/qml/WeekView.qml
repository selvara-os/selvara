// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.selvara.design 1.0
import "Lanes.js" as Lanes

Item {
    id: root
    property date shownDate: new Date()
    property var store
    property string timeZoneId: ""
    property int firstDayOfWeek: 1
    property var days: []
    property var events: []
    signal createRequested(date day, int hour)
    signal editRequested(string uid)
    function refresh() {
        var weekStart = firstDayOfWeek % 7
        var start = new Date(shownDate.getFullYear(), shownDate.getMonth(), shownDate.getDate() - ((shownDate.getDay() - weekStart + 7) % 7))
        var list = []
        for (var i = 0; i < 7; ++i) list.push(new Date(start.getFullYear(), start.getMonth(), start.getDate() + i))
        days = list
        events = store.eventsBetween(days[0], days[6], timeZoneId)
    }
    Component.onCompleted: refresh()
    onShownDateChanged: refresh()
    onTimeZoneIdChanged: refresh()
    onFirstDayOfWeekChanged: refresh()
    Connections { target: root.store; function onChanged() { root.refresh() } }
    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.s
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs
            Item { Layout.preferredWidth: 42 }
            Repeater {
                model: root.days
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: 100000
                    spacing: 2
                    Label { Layout.alignment: Qt.AlignHCenter; text: modelData.toLocaleDateString(Qt.locale(), "ddd"); color: Tokens.color.textTertiary; font.pixelSize: Tokens.font.small }
                    Label { Layout.alignment: Qt.AlignHCenter; text: modelData.getDate(); color: Tokens.color.text; font.pixelSize: Tokens.font.headline; font.weight: Font.Medium }
                }
            }
        }
        RowLayout {
            id: allDayStrip
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            Layout.maximumHeight: 28
            spacing: Tokens.spacing.xs
            Item { Layout.preferredWidth: 42 }
            Repeater {
                id: allDayCells
                    model: root.days
                    delegate: Item {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.minimumWidth: 0
                        Layout.fillHeight: true
                        property var dayEvents: root.events.filter(function(event) {
                            var key = modelData.getFullYear().toString().padStart(4, "0") + "-" + (modelData.getMonth() + 1).toString().padStart(2, "0") + "-" + modelData.getDate().toString().padStart(2, "0")
                            return event.allDay && event.dateKey <= key && event.endDateKey >= key
                        })
                        Rectangle {
                            visible: parent.dayEvents.length > 0
                            x: 2
                            y: 2
                            width: parent.width - 4
                            height: 24
                            radius: Tokens.radius.row
                            color: visible ? Qt.alpha(parent.dayEvents[0].calendarColor, Tokens.dark ? 0.3 : 0.22) : "transparent"
                            border.color: visible ? parent.dayEvents[0].calendarColor : "transparent"
                            border.width: visible ? 2 : 0
                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.spacing.xs
                                anchors.rightMargin: Tokens.spacing.xs
                                verticalAlignment: Text.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: parent.parent.dayEvents.length > 1 ? parent.parent.dayEvents[0].title + " +" + (parent.parent.dayEvents.length - 1) : parent.parent.dayEvents.length ? parent.parent.dayEvents[0].title : ""
                                color: Tokens.color.text
                                elide: Text.ElideRight
                                font.pixelSize: Tokens.font.small
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: parent.dayEvents.length ? parent.dayEvents[0].title + ", " + i18n("All day") : ""
                            TapHandler { onTapped: if (parent.parent.dayEvents.length) root.editRequested(parent.parent.dayEvents[0].uid) }
                        }
                    }
                }
        }
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: 24 * 52
            contentY: 7 * 52
            clip: true
            ScrollBar.vertical: ScrollBar {}
            RowLayout {
                width: parent.width
                height: 24 * 52
                spacing: Tokens.spacing.xs
                Column {
                    Layout.preferredWidth: 42
                    Repeater {
                        model: 24
                        delegate: Label {
                            required property int index
                            width: 42
                            height: 52
                            text: index === 0 ? "" : index.toString().padStart(2, "0")
                            color: Tokens.color.textTertiary
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.small
                            verticalAlignment: Text.AlignTop
                        }
                    }
                }
                Repeater {
                    model: root.days
                    delegate: Item {
                        id: dayColumn
                        readonly property string dayKey: modelData.getFullYear().toString().padStart(4, "0") + "-" + (modelData.getMonth() + 1).toString().padStart(2, "0") + "-" + modelData.getDate().toString().padStart(2, "0")
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.minimumWidth: 0
                        Layout.fillHeight: true
                        Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Tokens.color.separator; radius: Tokens.radius.tile }
                        DropArea {
                            anchors.fill: parent
                            onDropped: function(drop) {
                                var uid = drop.getDataAsString("text/selvara-event")
                                var event = root.store.eventInfo(uid)
                                var hour = Math.max(0, Math.min(23, Math.floor(drop.y / 52)))
                                var minute = Math.round((drop.y % 52) / 52 * 4) * 15
                                var start = new Date(dayColumn.modelData.getFullYear(), dayColumn.modelData.getMonth(), dayColumn.modelData.getDate(), hour, minute).getTime()
                                root.store.moveEvent(uid, start, start + (event.endMs - event.startMs))
                                drop.acceptProposedAction()
                            }
                        }
                        Repeater {
                            model: 24
                            delegate: Rectangle {
                                required property int index
                                x: 0; y: index * 52; width: dayColumn.width; height: 52
                                color: "transparent"
                                border.color: Tokens.color.separator
                                border.width: 0.5
                                Accessible.role: Accessible.Button
                                Accessible.name: dayColumn.modelData.toLocaleDateString(Qt.locale(), "dddd, d MMMM") + ", " + index.toString().padStart(2, "0") + ":00"
                                activeFocusOnTab: true
                                Keys.onReturnPressed: root.createRequested(dayColumn.modelData, index)
                                TapHandler { onTapped: root.createRequested(dayColumn.modelData, index) }
                            }
                        }
                        Repeater {
                            model: Lanes.arrange(root.events.filter(function(event) { return !event.allDay && event.dateKey === dayColumn.dayKey }))
                            delegate: Rectangle {
                                id: timedEvent
                                required property var modelData
                                readonly property var event: modelData.event
                                x: 3 + modelData.lane * ((dayColumn.width - 6) / modelData.lanes)
                                y: Math.max(0, new Date(event.startMs).getHours() * 52 + new Date(event.startMs).getMinutes() * 52 / 60)
                                width: (dayColumn.width - 6) / modelData.lanes - (modelData.lanes > 1 ? Tokens.spacing.xs : 0)
                                height: Math.max(22, (event.endMs - event.startMs) / 3600000 * 52)
                                radius: Tokens.radius.row
                                color: Qt.alpha(event.calendarColor, Tokens.dark ? 0.3 : 0.22)
                                border.color: event.calendarColor
                                border.width: 2
                                Accessible.role: Accessible.Button
                                Accessible.name: event.title + ", " + event.startTime
                                activeFocusOnTab: true
                                Keys.onReturnPressed: root.editRequested(event.uid)
                                Drag.active: eventDrag.active
                                Drag.mimeData: ({ "text/selvara-event": event.uid })
                                Drag.supportedActions: Qt.MoveAction
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: Tokens.spacing.xs
                                    Label { Layout.fillWidth: true; text: event.title; color: Tokens.color.text; elide: Text.ElideRight; font.pixelSize: Tokens.font.small }
                                    Label { visible: modelData.lanes === 1; text: event.startTime; color: Tokens.color.textSecondary; font.family: Tokens.font.mono; font.pixelSize: Tokens.font.small }
                                }
                                TapHandler { onTapped: root.editRequested(event.uid) }
                                DragHandler { id: eventDrag; target: null; acceptedButtons: Qt.LeftButton }
                            }
                        }
                    }
                }
            }
        }
    }
}
