// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The real ActionsMenu of the shell, open, for the pictures: the rows are
// the names of the catalogue files in /catalogue in the language of the
// process; with the argument "full" the rows of the whole list of
// docs/beta1-signature-features.md section 4 are shown instead, in English
// (stand-in rows: those features do not exist yet). Run by shots.sh.
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.selvara.design
import "file:///shellqml"
import ShellPrivate

Window {
    id: host

    width: 560
    height: 420
    visible: true
    color: Tokens.dark ? "#2b3a36" : "#b9c9c4"

    readonly property bool full: Qt.application.arguments.indexOf("full") >= 0

    // The strip of the top bar with the button.
    Rectangle {
        width: parent.width
        height: 32
        color: Qt.alpha(Tokens.color.text, 0.08)
    }
    Item {
        id: button
        x: 60
        y: 0
        width: 40
        height: 32
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Tokens.size.topBarIcon
            height: width
            source: "selvara-actions-symbolic"
            isMask: true
            color: Tokens.color.text
        }
    }

    ActionsMenu {
        id: menu
        topOffset: 32
        trigger: button
    }

    // The Name of a catalogue file, in the language of the process.
    function nameOf(file) {
        const request = new XMLHttpRequest();
        request.open("GET", "file:///catalogue/" + file, false);
        request.send();
        const language = Qt.locale().name.split("_")[0];
        let plain = "";
        let local = "";
        for (const line of request.responseText.split("\n")) {
            if (line.startsWith("Name="))
                plain = line.slice(5);
            else if (line.startsWith("Name[" + language + "]="))
                local = line.slice(language.length + 7);
        }
        return local || plain;
    }

    Timer {
        interval: 200
        running: true
        onTriggered: {
            if (host.full) {
                Actions.append({actionId: "leaf", text: "Add Leaf to report.pdf", iconName: "bookmark-new-symbolic", shortcut: ""});
                Actions.append({actionId: "shelf", text: "Add to Shelf", iconName: "go-down-symbolic", shortcut: ""});
                Actions.append({actionId: "undo", text: "Undo Rename", iconName: "edit-undo-symbolic", shortcut: "Ctrl+Z"});
            }
            Actions.append({actionId: "screenshot", text: host.full ? "Screenshot" : host.nameOf("screenshot.action"), iconName: "selvara-screenshot-symbolic", shortcut: ""});
            Actions.append({actionId: "screen-recording", text: host.full ? "Screen Recording" : host.nameOf("screen-recording.action"), iconName: "selvara-record-symbolic", shortcut: ""});
            if (host.full) {
                Actions.append({actionId: "grove", text: "New Grove", iconName: "list-add-symbolic", shortcut: ""});
                Actions.append({actionId: "switch", text: "Switch Grove", iconName: "view-grid-symbolic", shortcut: ""});
                Actions.append({actionId: "ring", text: "New Ring", iconName: "media-record-symbolic", shortcut: ""});
            }
            menu.requestOpen(button);
        }
    }
}
