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
    property var events: []
    signal createRequested(date day, int hour)
    signal editRequested(string uid)
    function refresh() {
        var key = shownDate.getFullYear().toString().padStart(4, "0") + "-" + (shownDate.getMonth() + 1).toString().padStart(2, "0") + "-" + shownDate.getDate().toString().padStart(2, "0")
        events = store.eventsBetween(shownDate, shownDate, timeZoneId).filter(function(event) { return event.dateKey <= key && event.endDateKey >= key })
    }
    Component.onCompleted: refresh()
    onShownDateChanged: refresh()
    onTimeZoneIdChanged: refresh()
    Connections { target: root.store; function onChanged() { root.refresh() } }
    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.m
        Label { text: root.shownDate.toLocaleDateString(Qt.locale(), "dddd, d MMMM yyyy"); color: Tokens.color.text; font.pixelSize: Tokens.font.title; font.weight: Font.Medium }
        Flow {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs
            Repeater {
                model: root.events.filter(function(event) { return event.allDay })
                delegate: Button {
                    required property var modelData
                    text: modelData.title
                    Accessible.name: modelData.title + ", " + i18n("All day")
                    onClicked: root.editRequested(modelData.uid)
                    background: Rectangle { radius: Tokens.radius.row; color: Qt.alpha(modelData.calendarColor, Tokens.dark ? 0.3 : 0.22); border.color: modelData.calendarColor; border.width: 2 }
                }
            }
        }
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: 24 * 58
            contentY: 7 * 58
            clip: true
            ScrollBar.vertical: ScrollBar {}
            RowLayout {
                width: parent.width
                height: 24 * 58
                spacing: Tokens.spacing.s
                Column {
                    Layout.preferredWidth: 48
                    Repeater {
                        model: 24
                        delegate: Label {
                            required property int index
                            width: 48; height: 58
                            text: index === 0 ? "" : index.toString().padStart(2, "0") + ":00"
                            color: Tokens.color.textTertiary
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.small
                            verticalAlignment: Text.AlignTop
                        }
                    }
                }
                Item {
                    id: timeline
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    DropArea {
                        anchors.fill: parent
                        onDropped: function(drop) {
                            var uid = drop.getDataAsString("text/selvara-event")
                            var event = root.store.eventInfo(uid)
                            var hour = Math.max(0, Math.min(23, Math.floor(drop.y / 58)))
                            var minute = Math.round((drop.y % 58) / 58 * 4) * 15
                            var start = new Date(root.shownDate.getFullYear(), root.shownDate.getMonth(), root.shownDate.getDate(), hour, minute).getTime()
                            root.store.moveEvent(uid, start, start + (event.endMs - event.startMs))
                            drop.acceptProposedAction()
                        }
                    }
                    Repeater {
                        model: 24
                        delegate: Rectangle {
                            required property int index
                            x: 0; y: index * 58; width: timeline.width; height: 58
                            color: "transparent"
                            border.color: Tokens.color.separator; border.width: 0.5
                            Accessible.role: Accessible.Button
                            Accessible.name: root.shownDate.toLocaleDateString(Qt.locale(), "dddd, d MMMM") + ", " + index.toString().padStart(2, "0") + ":00"
                            activeFocusOnTab: true
                            Keys.onReturnPressed: root.createRequested(root.shownDate, index)
                            TapHandler { onTapped: root.createRequested(root.shownDate, index) }
                        }
                    }
                    Repeater {
                        model: Lanes.arrange(root.events.filter(function(event) { return !event.allDay }))
                        delegate: Rectangle {
                            id: timedEvent
                            required property var modelData
                            readonly property var event: modelData.event
                            x: 4 + modelData.lane * ((timeline.width - 8) / modelData.lanes)
                            y: new Date(event.startMs).getHours() * 58 + new Date(event.startMs).getMinutes() * 58 / 60
                            width: (timeline.width - 8) / modelData.lanes - (modelData.lanes > 1 ? Tokens.spacing.xs : 0)
                            height: Math.max(28, (event.endMs - event.startMs) / 3600000 * 58)
                            radius: Tokens.radius.row
                            color: Qt.alpha(event.calendarColor, Tokens.dark ? 0.3 : 0.22)
                            border.color: event.calendarColor; border.width: 2
                            Accessible.role: Accessible.Button
                            Accessible.name: event.title + ", " + event.startTime
                            activeFocusOnTab: true
                            Keys.onReturnPressed: root.editRequested(event.uid)
                            Drag.active: eventDrag.active
                            Drag.mimeData: ({ "text/selvara-event": event.uid })
                            Drag.supportedActions: Qt.MoveAction
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: Tokens.spacing.s
                                Label { Layout.fillWidth: true; text: event.title; color: Tokens.color.text; elide: Text.ElideRight; font.pixelSize: Tokens.font.caption }
                                Label { text: event.startTime + " – " + event.endTime; color: Tokens.color.textSecondary; font.family: Tokens.font.mono; font.pixelSize: Tokens.font.small }
                            }
                            DragHandler { id: eventDrag; target: null; acceptedButtons: Qt.LeftButton }
                            TapHandler { onTapped: root.editRequested(event.uid) }
                        }
                    }
                }
            }
        }
    }
}
