// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import org.selvara.design 1.0

Dialog {
    id: editor
    property var store
    property string timeZoneId: ""
    property var eventData: ({})
    property string eventUid: ""
    title: eventUid ? i18n("Edit event") : i18n("New event")
    modal: true
    width: 520
    anchors.centerIn: Overlay.overlay
    property string errorText: ""

    footer: DialogButtonBox {
        Button { text: i18n("Cancel"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
        Button { text: i18n("Save"); highlighted: true; onClicked: editor.save() }
    }

    onOpened: titleField.forceActiveFocus()

    function openFor(day, uid, allDayEvent, endDay, hour) {
        var startHour = hour === undefined ? 9 : hour
        var lastDay = endDay || day
        eventUid = uid || ""
        errorText = ""
        eventData = uid ? store.eventInfo(uid) : ({
            calendarId: store.selectedCalendar,
            title: "",
            description: "",
            location: "",
            startMs: new Date(day.getFullYear(), day.getMonth(), day.getDate(), startHour, 0).getTime(),
            endMs: allDayEvent ? new Date(lastDay.getFullYear(), lastDay.getMonth(), lastDay.getDate() + 1, 0, 0).getTime()
                               : new Date(day.getFullYear(), day.getMonth(), day.getDate(), startHour + 1, 0).getTime(),
            allDay: !!allDayEvent,
            timeZoneId: timeZoneId,
            repeat: "none",
            reminderMinutes: -1
        })
        titleField.text = eventData.title || ""
        locationField.text = eventData.location || ""
        descriptionField.text = eventData.description || ""
        var start = new Date(eventData.startMs)
        var end = new Date(eventData.endMs)
        if (eventData.allDay) end.setDate(end.getDate() - 1)
        startDate.text = iso(start)
        startTime.text = clock(start)
        endDate.text = iso(end)
        endTime.text = clock(end)
        allDay.checked = eventData.allDay || false
        if (!uid) allDay.checked = !!allDayEvent
        repeat.currentIndex = ["none", "daily", "weekly", "monthly", "yearly"].indexOf(eventData.repeat || "none")
        repeatInterval.value = eventData.interval || 1
        repeatCount.value = eventData.repeatCount > 0 ? eventData.repeatCount : 0
        repeatUntil.text = eventData.repeatUntil || ""
        reminder.currentIndex = [ -1, 0, 5, 15, 30, 60 ].indexOf(eventData.reminderMinutes === undefined ? -1 : eventData.reminderMinutes)
        calendarChoice.currentIndex = Math.max(0, store.calendars.findIndex(function(item) { return item.id === eventData.calendarId }))
        open()
    }
    function iso(value) {
        return value.getFullYear().toString().padStart(4, "0") + "-" + (value.getMonth() + 1).toString().padStart(2, "0") + "-" + value.getDate().toString().padStart(2, "0")
    }
    function clock(value) {
        return value.getHours().toString().padStart(2, "0") + ":" + value.getMinutes().toString().padStart(2, "0")
    }
    function localDateTime(dateValue, timeValue, isAllDay) {
        var dateParts = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(dateValue.trim())
        var timeParts = /^(\d{1,2}):(\d{2})$/.exec(timeValue.trim())
        if (!dateParts || (!isAllDay && !timeParts)) return NaN
        var hour = isAllDay ? 0 : Number(timeParts[1])
        var minute = isAllDay ? 0 : Number(timeParts[2])
        var value = new Date(Number(dateParts[1]), Number(dateParts[2]) - 1, Number(dateParts[3]), hour, minute)
        if (value.getMonth() !== Number(dateParts[2]) - 1 || value.getDate() !== Number(dateParts[3]) || hour > 23 || minute > 59) return NaN
        return value.getTime()
    }
    function save() {
        var startMs = localDateTime(startDate.text, startTime.text, allDay.checked)
        var endMs = localDateTime(endDate.text, endTime.text, allDay.checked)
        if (isNaN(startMs) || isNaN(endMs)) {
            errorText = i18n("Check the dates and times. Write a date like 2026-12-31 and a time like 18:30.")
            return
        }
        if (allDay.checked) {
            var exclusiveEnd = new Date(endMs)
            exclusiveEnd.setDate(exclusiveEnd.getDate() + 1)
            endMs = exclusiveEnd.getTime()
        }
        if (endMs <= startMs) {
            errorText = i18n("The event cannot end before it starts.")
            return
        }
        if (repeatUntil.text.length > 0 && !/^\d{4}-\d{2}-\d{2}$/.test(repeatUntil.text.trim())) {
            errorText = i18n("Check the date the repeat stops. Write it like 2026-12-31.")
            return
        }
        if (!store.saveEvent({
            uid: eventUid,
            calendarId: calendarChoice.currentValue,
            title: titleField.text,
            location: locationField.text,
            description: descriptionField.text,
            startMs: startMs,
            endMs: endMs,
            allDay: allDay.checked,
            timeZoneId: eventData.timeZoneId || timeZoneId,
            repeat: ["none", "daily", "weekly", "monthly", "yearly"][repeat.currentIndex],
            interval: repeatInterval.value,
            repeatCount: repeatCount.value,
            repeatUntil: repeatUntil.text.trim(),
            reminderMinutes: [-1, 0, 5, 15, 30, 60][reminder.currentIndex]
        })) {
            errorText = i18n("The event could not be saved. Your other events are safe. Try again.")
            return
        }
        close()
    }

    contentItem: ColumnLayout {
        spacing: Tokens.spacing.m
        TextField { id: titleField; onAccepted: editor.save(); Layout.fillWidth: true; placeholderText: i18n("Event name"); Accessible.name: i18n("Event name") }
        TextField { id: locationField; onAccepted: editor.save(); Layout.fillWidth: true; placeholderText: i18n("Location"); Accessible.name: i18n("Location") }
        ComboBox {
            id: calendarChoice
            Layout.fillWidth: true
            model: editor.store ? editor.store.calendars : []
            textRole: "name"
            valueRole: "id"
            Accessible.name: i18n("Calendar")
        }
        RowLayout {
            Layout.fillWidth: true
            TextField { id: startDate; onAccepted: editor.save(); Layout.fillWidth: true; placeholderText: i18n("Start date, YYYY-MM-DD"); Accessible.name: i18n("Start date") }
            TextField { id: startTime; onAccepted: editor.save(); Layout.preferredWidth: 88; placeholderText: i18n("Time"); Accessible.name: i18n("Start time") }
        }
        RowLayout {
            Layout.fillWidth: true
            TextField { id: endDate; onAccepted: editor.save(); Layout.fillWidth: true; placeholderText: i18n("End date, YYYY-MM-DD"); Accessible.name: i18n("End date") }
            TextField { id: endTime; onAccepted: editor.save(); Layout.preferredWidth: 88; placeholderText: i18n("Time"); Accessible.name: i18n("End time") }
        }
        CheckBox { id: allDay; text: i18n("All day"); Accessible.name: i18n("All day") }
        ComboBox { id: repeat; Layout.fillWidth: true; model: [i18n("Does not repeat"), i18n("Every day"), i18n("Every week"), i18n("Every month"), i18n("Every year")]; Accessible.name: i18n("Repeat") }
        RowLayout {
            Layout.fillWidth: true
            visible: repeat.currentIndex > 0
            spacing: Tokens.spacing.s
            Label { text: i18n("Repeat every"); color: Tokens.color.textSecondary }
            SpinBox { id: repeatInterval; from: 1; to: 366; value: 1; editable: true; Accessible.name: i18n("Repeat interval") }
            Item { Layout.fillWidth: true }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: repeat.currentIndex > 0
            spacing: Tokens.spacing.s
            Label { text: i18n("Stop after"); color: Tokens.color.textSecondary }
            SpinBox { id: repeatCount; from: 0; to: 1000; value: 0; editable: true; textFromValue: function(value) { return value === 0 ? i18n("Never") : value }; Accessible.name: i18n("Repeat count") }
            TextField { id: repeatUntil; onAccepted: editor.save(); Layout.fillWidth: true; placeholderText: i18n("Or stop on, YYYY-MM-DD"); Accessible.name: i18n("Repeat until") }
        }
        ComboBox { id: reminder; Layout.fillWidth: true; model: [i18n("No reminder"), i18n("At event time"), i18n("5 minutes before"), i18n("15 minutes before"), i18n("30 minutes before"), i18n("1 hour before")]; Accessible.name: i18n("Reminder") }
        TextArea { id: descriptionField; Layout.fillWidth: true; Layout.preferredHeight: 84; placeholderText: i18n("Notes"); Accessible.name: i18n("Notes"); wrapMode: TextEdit.Wrap }
        Label {
            Layout.fillWidth: true
            text: editor.errorText
            visible: opacity > 0
            opacity: editor.errorText.length > 0 ? 1 : 0
            wrapMode: Text.Wrap
            color: Tokens.color.destructiveText
            Accessible.role: Accessible.AlertMessage
            Accessible.name: text
            Behavior on opacity { NumberAnimation { duration: Tokens.motion.enabled ? Motion.fade : 0; easing.type: Easing.OutCubic } }
        }
        Button { visible: editor.eventUid.length > 0; text: i18n("Delete event"); Accessible.name: i18n("Delete event"); onClicked: { editor.store.removeEvent(editor.eventUid); editor.close() } }
    }
}
