// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The real ActionsMenu of the shell, with the registry replaced by a list:
// the registry's menu signal (what Super+A makes) opens it, a second one
// closes it, a row runs its action and closes it, and with no action the
// menu does not open. Prints one line per check and quits with the number
// of failures. Run by tests/actions/run.sh.
import QtQuick
import QtQuick.Window
import "file:///shellqml"
import ShellPrivate

Window {
    id: host

    width: 900
    height: 500
    visible: true
    color: "white"

    // The break the test is shown failing on: the menu does not listen to
    // the registry.
    readonly property bool broken: Qt.application.arguments.indexOf("--broken") >= 0

    Item {
        id: button
        x: 60
        y: 0
        width: 40
        height: 32
    }
    ActionsMenu {
        id: menu
        topOffset: 32
        trigger: button
    }

    property int failures: 0
    function check(name, ok) {
        console.log((ok ? "PASS " : "FAIL ") + name);
        if (!ok)
            failures++;
    }
    function rows(item) {
        let found = [];
        for (const child of item.children) {
            if (child.Accessible && child.Accessible.role === Accessible.MenuItem)
                found.push(child);
            found = found.concat(rows(child));
        }
        return found;
    }

    property int step: 0
    Timer {
        interval: 300
        running: true
        repeat: true
        onTriggered: host.next()
    }
    function next() {
        switch (step++) {
        case 0:
            Actions.append({actionId: "screenshot", text: "Screenshot", iconName: "selvara-screenshot-symbolic", shortcut: ""});
            Actions.append({actionId: "screen-recording", text: "Screen Recording", iconName: "selvara-record-symbolic", shortcut: "Meta+Shift+R"});
            check("the stand-in registry has two actions", Actions.count === 2);
            check("the menu starts closed", !menu.opened && !menu.visible);
            if (!broken)
                Actions.menuRequested();
            break;
        case 1:
            check("the registry's menu signal opens the menu", menu.opened && menu.visible);
            check("the menu has one row per action", rows(menu.contentItem).length === 2);
            check("the menu sits under its button", menu.panelX === 60 && menu.panelY === 32 + 8);
            Actions.menuRequested();
            break;
        case 2:
            check("a second signal closes it", !menu.opened);
            break;
        case 4:
            Actions.menuRequested();
            break;
        case 5: {
            const list = rows(menu.contentItem);
            check("it opens again", menu.opened && list.length === 2);
            list[1].clicked();
            break;
        }
        case 6:
            check("a row runs its action", Actions.triggered.length === 1 && Actions.triggered[0] === "screen-recording");
            check("and closes the menu", !menu.opened);
            break;
        case 8:
            Actions.clear();
            Actions.menuRequested();
            break;
        case 9:
            check("with no action the menu does not open", !menu.opened && !menu.visible);
            Qt.exit(failures);
            break;
        }
    }
}
