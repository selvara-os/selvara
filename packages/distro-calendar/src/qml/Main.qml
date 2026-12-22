// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import org.selvara.design 1.0

ApplicationWindow {
    id: window
    width: 1180
    height: 780
    minimumWidth: 720
    minimumHeight: 540
    visible: true
    title: i18n("Calendar")
    color: Tokens.color.background
    font.family: Tokens.font.family
    property date shownDate: new Date()
    property string viewMode: initialCalendarView

    Component.onCompleted: if (initialAppearance !== "System") Tokens.appearanceOverride = initialAppearance

    function shiftDate(amount) {
        if (viewMode === "month") shownDate = new Date(shownDate.getFullYear(), shownDate.getMonth() + amount, 1)
        else shownDate = new Date(shownDate.getFullYear(), shownDate.getMonth(), shownDate.getDate() + amount * (viewMode === "week" ? 7 : 1))
    }
    function openEditor(day, uid, hour) { editor.openFor(day, uid || "", false, undefined, hour) }
    function dateTitle() {
        if (viewMode === "month") return shownDate.toLocaleDateString(Qt.locale(), "MMMM yyyy")
        if (viewMode === "day") return shownDate.toLocaleDateString(Qt.locale(), "dddd, d MMMM yyyy")
        var start = new Date(shownDate.getFullYear(), shownDate.getMonth(), shownDate.getDate() - ((shownDate.getDay() - (backend.firstDayOfWeek % 7) + 7) % 7))
        var end = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 6)
        return start.toLocaleDateString(Qt.locale(), "d MMM") + " – " + end.toLocaleDateString(Qt.locale(), "d MMM yyyy")
    }

    Shortcut { sequence: "Ctrl+N"; onActivated: window.openEditor(window.shownDate) }
    Shortcut { sequence: "Ctrl+T"; onActivated: window.shownDate = new Date() }
    Shortcut { sequence: "Ctrl+G"; onActivated: goToDate.open() }
    Shortcut { sequence: "Meta+,"; onActivated: preferences.open() }
    Shortcut { sequence: "Ctrl+Left"; onActivated: window.shiftDate(-1) }
    Shortcut { sequence: "Ctrl+Right"; onActivated: window.shiftDate(1) }

    header: ToolBar {
        background: Rectangle { color: Tokens.color.surface1; border.color: Tokens.color.separator; border.width: 1 }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.spacing.l
            anchors.rightMargin: Tokens.spacing.l
            spacing: Tokens.spacing.m
            Label { text: i18n("Calendar"); color: Tokens.color.text; font.pixelSize: Tokens.font.title; font.weight: Font.DemiBold }
            ToolButton { text: "‹"; Accessible.name: i18n("Previous period"); onClicked: window.shiftDate(-1) }
            ToolButton { text: i18n("Today"); onClicked: window.shownDate = new Date() }
            ToolButton { text: "›"; Accessible.name: i18n("Next period"); onClicked: window.shiftDate(1) }
            Label { Layout.fillWidth: true; text: window.dateTitle(); color: Tokens.color.text; font.pixelSize: Tokens.font.headline; font.weight: Font.Medium }
            ComboBox {
                id: viewPicker
                model: [i18n("Month"), i18n("Week"), i18n("Day")]
                currentIndex: ["month", "week", "day"].indexOf(window.viewMode)
                onActivated: window.viewMode = ["month", "week", "day"][currentIndex]
                Accessible.name: i18n("Calendar view")
            }
            ToolButton { text: i18n("New event"); icon.name: "list-add"; onClicked: window.openEditor(window.shownDate) }
            ToolButton { text: "⋯"; Accessible.name: i18n("Calendar actions"); onClicked: actions.open() }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            Layout.preferredWidth: 244
            Layout.fillHeight: true
            color: Tokens.color.surface1
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.l
                spacing: Tokens.spacing.l
                Label { text: i18n("My calendars"); color: Tokens.color.textSecondary; font.pixelSize: Tokens.font.caption; font.weight: Font.DemiBold }
                Repeater {
                    model: backend.store.calendars
                    delegate: ItemDelegate {
                        required property var modelData
                        Layout.fillWidth: true
                        Accessible.name: modelData.name
                        highlighted: modelData.id === backend.store.selectedCalendar
                        onClicked: backend.store.selectedCalendar = modelData.id
                        contentItem: RowLayout {
                            Rectangle { width: 10; height: 10; radius: 5; color: modelData.color }
                            Label { Layout.fillWidth: true; text: modelData.name; color: Tokens.color.text; elide: Text.ElideRight }
                        }
                        background: Rectangle {
                            radius: Tokens.radius.row
                            color: modelData.id === backend.store.selectedCalendar ? Tokens.color.selectionTint : "transparent"
                            border.width: modelData.id === backend.store.selectedCalendar ? 1 : 0
                            border.color: Tokens.color.accent
                        }
                    }
                }
                Button { text: i18n("Add calendar"); Layout.fillWidth: true; onClicked: addCalendarDialog.open() }
                Item { Layout.fillHeight: true }
                Label {
                    Layout.fillWidth: true
                    text: i18n("Your events stay on this device.")
                    wrapMode: Text.Wrap
                    color: Tokens.color.textTertiary
                    font.pixelSize: Tokens.font.small
                }
            }
        }
        Rectangle { Layout.preferredWidth: 1; Layout.fillHeight: true; color: Tokens.color.separator }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Loader {
                id: calendarView
                anchors.fill: parent
                anchors.margins: Tokens.spacing.l
                sourceComponent: window.viewMode === "month" ? monthView : window.viewMode === "week" ? weekView : dayView
                onSourceComponentChanged: {
                    if (Tokens.motion.enabled && !Motion.reduced) {
                        opacity = 0
                        viewFade.restart()
                    } else {
                        opacity = 1
                    }
                }
            }
            NumberAnimation { id: viewFade; target: calendarView; property: "opacity"; from: 0; to: 1; duration: Motion.fade * 1.4; easing.type: Easing.OutCubic }
        }
    }

    Component {
        id: monthView
        CalendarGrid {
            shownDate: window.shownDate
            store: backend.store
            timeZoneId: backend.timeZoneId
            firstDayOfWeek: backend.firstDayOfWeek
            onCreateRequested: function(start, end, allDay) { editor.openFor(start, "", allDay, end) }
            onEditRequested: function(uid) { window.openEditor(window.shownDate, uid) }
        }
    }
    Component {
        id: weekView
        WeekView {
            shownDate: window.shownDate
            store: backend.store
            timeZoneId: backend.timeZoneId
            firstDayOfWeek: backend.firstDayOfWeek
            onCreateRequested: function(day, hour) { window.openEditor(day, "", hour) }
            onEditRequested: function(uid) { window.openEditor(window.shownDate, uid) }
        }
    }
    Component {
        id: dayView
        DayView {
            shownDate: window.shownDate
            store: backend.store
            timeZoneId: backend.timeZoneId
            onCreateRequested: function(day, hour) { window.openEditor(day, "", hour) }
            onEditRequested: function(uid) { window.openEditor(window.shownDate, uid) }
        }
    }

    EventEditor { id: editor; store: backend.store; timeZoneId: backend.timeZoneId }
    Dialog {
        id: addCalendarDialog
        modal: true
        title: i18n("New calendar")
        standardButtons: Dialog.Save | Dialog.Cancel
        anchors.centerIn: Overlay.overlay
        property string chosenColor: Tokens.accents[0]
        onAboutToShow: { calendarName.text = ""; chosenColor = Tokens.accents[0] }
        contentItem: ColumnLayout {
            spacing: Tokens.spacing.m
            TextField { id: calendarName; Layout.fillWidth: true; placeholderText: i18n("Calendar name"); Accessible.name: i18n("Calendar name") }
            Label { text: i18n("Color"); color: Tokens.color.textSecondary }
            Row {
                spacing: Tokens.spacing.s
                Repeater {
                    model: Tokens.accents
                    delegate: Rectangle {
                        required property string modelData
                        required property int index
                        width: 28; height: 28; radius: 14
                        color: modelData
                        border.width: addCalendarDialog.chosenColor === modelData ? 3 : 0
                        border.color: Tokens.color.text
                        activeFocusOnTab: true
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: i18n("Calendar color %1", index + 1)
                        Accessible.checked: addCalendarDialog.chosenColor === modelData
                        Keys.onSpacePressed: addCalendarDialog.chosenColor = modelData
                        Keys.onReturnPressed: addCalendarDialog.chosenColor = modelData
                        TapHandler { onTapped: addCalendarDialog.chosenColor = modelData }
                        Behavior on border.width { NumberAnimation { duration: Tokens.motion.enabled ? Motion.fade : 0 } }
                    }
                }
            }
        }
        onAccepted: backend.store.createCalendar(calendarName.text, chosenColor)
    }
    Menu {
        id: actions
        MenuItem { text: i18n("Import calendar file…"); onTriggered: importDialog.open() }
        MenuItem { text: i18n("Export selected calendar…"); onTriggered: exportDialog.open() }
    }
    FileDialog {
        id: importDialog
        title: i18n("Import calendar file")
        nameFilters: [i18n("Calendar files (*.ics)")]
        onAccepted: backend.store.importFile(selectedFile)
    }
    FileDialog {
        id: exportDialog
        title: i18n("Export calendar")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "ics"
        nameFilters: [i18n("Calendar files (*.ics)")]
        onAccepted: backend.store.exportCalendar(backend.store.selectedCalendar, selectedFile)
    }
    Dialog {
        id: goToDate
        modal: true
        title: i18n("Go to date")
        standardButtons: Dialog.Ok | Dialog.Cancel
        anchors.centerIn: Overlay.overlay
        contentItem: TextField { id: goDateText; placeholderText: i18n("Date, YYYY-MM-DD"); Accessible.name: i18n("Date") }
        onAccepted: {
            var parts = goDateText.text.trim().split("-")
            if (parts.length === 3 && parts.every(function(part) { return /^\d+$/.test(part) })) {
                var date = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
                if (!isNaN(date.getTime())) window.shownDate = date
            }
        }
    }
    Dialog {
        id: preferences
        modal: true
        title: i18n("Calendar settings")
        width: 460
        standardButtons: Dialog.Close
        anchors.centerIn: Overlay.overlay
        contentItem: ColumnLayout {
            width: 420
            Label { text: i18n("Time zone") }
            TextField { Layout.fillWidth: true; text: backend.timeZoneId; readOnly: true; Accessible.name: i18n("Current time zone") }
            Label { Layout.fillWidth: true; text: i18n("Calendar files are stored in %1", backend.store.folder); wrapMode: Text.Wrap }
        }
    }
}
