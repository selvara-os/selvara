/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2

import org.@DISTRO_ID@.design

import ShellPrivate

// A small note, saved a moment after the last key. Every Notes widget has
// its own text: ~/.local/share/@DISTRO_ID@/widgets/notes/<widget id>.txt
// (the single note of Nightly 2.2 moves to the first one after the update).
Item {
    id: notes

    property string widgetId: ""
    property var settings: ({})
    signal settingChanged(string key, string value)

    // The card's top band is for dragging.
    readonly property real bandHeight: 30

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }
    readonly property int textSize: {
        const size = setting("size", "medium");
        return size === "small" ? Tokens.font.caption : size === "large" ? Tokens.font.headline : Tokens.font.body;
    }

    Component.onDestruction: if (save.running) { save.stop(); DesktopWidgets.saveNote(widgetId, area.text); }

    Timer {
        id: save
        interval: 700
        onTriggered: DesktopWidgets.saveNote(notes.widgetId, area.text)
    }

    // The text comes once the card has told the widget which note it is (the
    // layer sets the id just after the item is made), and the note of
    // Nightly 2.2 is taken over by the first one that opens.
    onWidgetIdChanged: if (widgetId !== "" && area.text === "") area.text = DesktopWidgets.loadNote(widgetId)

    function settingsRows() {
        return [
            { text: i18nc("@action:inmenu a note's text size", "Text Size"), children: [
                { text: i18nc("@action:inmenu note text size", "Small"), checkable: true, checked: setting("size", "medium") === "small", run: () => notes.settingChanged("size", "small") },
                { text: i18nc("@action:inmenu note text size", "Medium"), checkable: true, checked: setting("size", "medium") === "medium", run: () => notes.settingChanged("size", "medium") },
                { text: i18nc("@action:inmenu note text size", "Large"), checkable: true, checked: setting("size", "medium") === "large", run: () => notes.settingChanged("size", "large") }
            ] }
        ];
    }

    // The band that drags the card says what it is.
    WidgetHeader {
        x: Tokens.spacing.m
        y: Tokens.spacing.s
        width: parent.width - Tokens.spacing.xxxl - Tokens.spacing.m
        iconName: "document-edit-symbolic"
        title: i18nc("@title widget name", "Notes")
    }

    QQC2.ScrollView {
        anchors.fill: parent
        anchors.topMargin: notes.bandHeight
        anchors.leftMargin: Tokens.spacing.s
        anchors.rightMargin: Tokens.spacing.s
        anchors.bottomMargin: Tokens.spacing.s

        QQC2.TextArea {
            id: area
            wrapMode: TextEdit.Wrap
            background: null
            placeholderText: i18nc("@info:placeholder", "Write a note")
            placeholderTextColor: Tokens.color.textSecondary
            color: Tokens.color.text
            selectionColor: Tokens.color.accent
            selectedTextColor: Tokens.color.textOnAccent
            font.family: Tokens.font.textFamily
            font.pixelSize: notes.textSize
            textFormat: TextEdit.PlainText
            Accessible.name: i18nc("@info:whatsthis accessible name", "Note")
            onTextChanged: if (activeFocus) save.restart()
            onActiveFocusChanged: if (!activeFocus && save.running) { save.stop(); DesktopWidgets.saveNote(notes.widgetId, text); }
            Keys.onEscapePressed: { area.focus = false; notes.forceActiveFocus(); }
        }
    }
}
