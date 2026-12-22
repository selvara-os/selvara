/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

import org.@DISTRO_ID@.design

import ShellPrivate

// The memory window (ADR-0135, Nightly 3 Block 2 items 3 and 4; Canopy Beta 1:
// the shell only asks, it never closes anything by itself). The running
// applications with the memory each one uses (RAM and swap, from its own
// systemd unit), the heaviest first and chosen; "Not responding" when KWin
// found the application not answering. Force Quit asks the windows to close
// first and ends what is left after a few seconds. Meta+Alt+Esc and
// Ctrl+Alt+Esc open it from anywhere; it opens by itself when memory is
// really short (MemoryGuard, MemoryPolicy), titled for that case.
ShellPopup {
    id: panel

    // [{ key, name, icon, pid, pids, bytes, text, unresponsive }], heaviest first.
    property var apps: []
    property string selectedKey: ""
    property bool refreshing: false
    property bool pending: false
    // The heaviest one is chosen when the window opens, once.
    property bool chosenAtOpen: false
    property string signature: ""
    // Seconds the windows get to close before the application is ended.
    readonly property int politeMs: 5000

    // Where the windows come from: the tasks, or the test file.
    property var windows: []

    function openAutomatically() {
        if (panel.opened) {
            return;
        }
        panel.open();
    }

    function collect() {
        const list = [];
        for (let row = 0; row < tasks.count; ++row) {
            const index = tasks.index(row, 0);
            const pid = tasks.data(index, TaskManager.AbstractTasksModel.AppPid);
            if (pid > 0) {
                list.push({
                    pid: pid,
                    name: tasks.data(index, TaskManager.AbstractTasksModel.AppName) || tasks.data(index, Qt.DisplayRole),
                    icon: tasks.data(index, Qt.DecorationRole)
                });
            }
        }
        return list;
    }

    // The cgroup files are read in a pool thread: the window never waits
    // for them, also when memory is the very thing that is short.
    function refresh() {
        const fake = MemoryGuard.fakeApps();
        if (fake.length > 0) {
            panel.show(fake);
            return;
        }
        if (panel.pending) {
            return;
        }
        panel.windows = collect();
        if (panel.windows.length === 0) {
            panel.show([]);
            return;
        }
        panel.pending = true;
        MemoryGuard.requestApps(panel.windows.map(entry => entry.pid));
    }

    function merge(infos) {
        const byPid = {};
        for (const info of infos) {
            byPid[info.pid] = info;
        }
        const seen = {};
        const list = [];
        for (const window of panel.windows) {
            const info = byPid[window.pid];
            if (!info || !info.canQuit) {
                continue;
            }
            if (seen[info.key]) {
                seen[info.key].pids.push(window.pid);
                continue;
            }
            const entry = {
                key: info.key,
                name: window.name,
                icon: window.icon,
                pid: window.pid,
                pids: [window.pid],
                bytes: info.bytes,
                text: info.text,
                unresponsive: false
            };
            seen[info.key] = entry;
            list.push(entry);
        }
        for (const entry of list) {
            entry.unresponsive = entry.pids.some(pid => Unresponsive.isUnresponsive(pid));
        }
        panel.show(list);
    }

    function show(list) {
        list.sort((a, b) => b.bytes - a.bytes);
        // Replace the rows only when something changed: the list keeps its
        // selection and its scroll position while it is read.
        const signature = JSON.stringify(list.map(entry => [entry.key, entry.text, entry.unresponsive]));
        if (signature === panel.signature) {
            return;
        }
        panel.signature = signature;
        panel.refreshing = true;
        panel.apps = list;
        let at = -1;
        for (let i = 0; i < list.length; ++i) {
            if (list[i].key === panel.selectedKey) {
                at = i;
            }
        }
        // The first time, the one that uses the most is chosen (it is only
        // chosen: nothing happens until Force Quit is pressed).
        if (at < 0 && !panel.chosenAtOpen && list.length > 0) {
            at = 0;
            panel.chosenAtOpen = true;
        }
        panel.refreshing = false;
        listView.currentIndex = at;
        panel.selectedKey = at >= 0 ? list[at].key : "";
    }

    function quit(entry) {
        for (let row = 0; row < tasks.count; ++row) {
            const index = tasks.index(row, 0);
            if (entry.pids.indexOf(tasks.data(index, TaskManager.AbstractTasksModel.AppPid)) >= 0) {
                tasks.requestClose(index);
            }
        }
        for (const pid of entry.pids) {
            // An application that does not answer is not asked: it cannot close.
            SessionControl.forceQuitAfter(pid, entry.unresponsive ? 0 : panel.politeMs);
        }
    }

    onOpenedChanged: {
        if (opened) {
            MemoryGuard.dialogShown();
            panel.signature = "";
            panel.selectedKey = "";
            panel.chosenAtOpen = false;
            panel.pending = false;
            refresh();
            Qt.callLater(() => listView.forceActiveFocus());
        }
    }

    title: MemoryGuard.lowMemory
        ? i18nc("@title", "Your computer is running out of memory")
        : i18nc("@title", "Force Quit Applications")
    panelWidth: Math.min(sized(480), maxPanelWidth)
    panelHeight: Math.min(layout.implicitHeight + Tokens.spacing.l * 2, roomBelow(panelY))
    panelX: (screenWidth - panelWidth) / 2
    panelY: screenHeight * 0.22

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        sortMode: TaskManager.TasksModel.SortAlpha
        filterByVirtualDesktop: false
        filterByScreen: false
        filterByActivity: false
    }

    Connections {
        target: MemoryGuard
        function onAppsReady(infos) {
            panel.pending = false;
            if (panel.opened) {
                panel.merge(infos);
            }
        }
    }
    Connections {
        target: Unresponsive
        enabled: panel.opened
        function onChanged() {
            panel.signature = "";
            panel.refresh();
        }
    }

    // The sizes move: read them every two seconds while the window is open,
    // and not at all while it is closed.
    Timer {
        interval: 2000
        repeat: true
        running: panel.opened
        onTriggered: panel.refresh()
    }
    Connections {
        target: tasks
        enabled: panel.opened
        function onCountChanged() {
            panel.refresh();
        }
    }

    Entrance {
        id: titleEntrance
        trigger: panel.openings
        order: 1
    }
    Entrance {
        id: bodyEntrance
        trigger: panel.openings
        order: 3
    }
    Entrance {
        id: buttonsEntrance
        trigger: panel.openings
        order: 5
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        spacing: Tokens.spacing.m

        Accessible.role: Accessible.Dialog
        Accessible.name: panel.title

        QQC2.Label {
            Layout.fillWidth: true
            opacity: titleEntrance.opacity
            transform: Translate {
                y: titleEntrance.offset
            }
            text: panel.title
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
        }
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            opacity: bodyEntrance.opacity
            transform: Translate {
                y: bodyEntrance.offset
            }
            text: MemoryGuard.lowMemory
                ? i18nc("@info", "Choose an application to close so the others keep running smoothly. The ones using the most memory are at the top. Unsaved changes may be lost.")
                : i18nc("@info", "If an application is not responding, select it and choose Force Quit. The ones using the most memory are at the top. Unsaved changes may be lost.")
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
            Accessible.role: Accessible.StaticText
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(320, Math.max(1, listView.count) * 44 + Tokens.spacing.s * 2)
            radius: Tokens.radius.m
            color: Tokens.color.control
            opacity: bodyEntrance.opacity

            // Nothing to choose from: say so, not an empty box.
            QQC2.Label {
                anchors.centerIn: parent
                visible: listView.count === 0
                text: i18nc("@info:status shown when no application is open", "No applications are open")
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }

            ListView {
                id: listView
                anchors.fill: parent
                anchors.margins: Tokens.spacing.s
                clip: true
                model: panel.apps
                currentIndex: -1
                keyNavigationEnabled: true
                Accessible.role: Accessible.List
                Accessible.name: i18nc("@info accessible name", "Running applications, by memory use")
                onCurrentIndexChanged: {
                    if (!panel.refreshing) {
                        panel.selectedKey = currentIndex >= 0 && currentIndex < panel.apps.length ? panel.apps[currentIndex].key : "";
                    }
                }
                // Return does not end anything: a window that opens by
                // itself must never be answered by a key typed elsewhere.
                // The button is pressed, or reached with Tab and Space.
                Keys.onTabPressed: forceButton.forceActiveFocus()

                delegate: QQC2.ItemDelegate {
                    id: entry
                    required property int index
                    required property var modelData
                    width: ListView.view.width
                    height: 44
                    highlighted: ListView.isCurrentItem
                    onClicked: listView.currentIndex = index
                    Accessible.name: (modelData.text
                        ? i18nc("@info accessible name, %1 is an application's name, %2 its memory use such as 1.2 GB", "%1, using %2", modelData.name, modelData.text)
                        : modelData.name) + (modelData.unresponsive ? ", " + i18nc("@info accessible name", "not responding") : "")
                    contentItem: RowLayout {
                        spacing: Tokens.spacing.s
                        Kirigami.Icon {
                            implicitWidth: Tokens.size.icon
                            implicitHeight: Tokens.size.icon
                            source: entry.modelData.icon
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            QQC2.Label {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: entry.modelData.name
                                color: Tokens.color.text
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.body
                            }
                            QQC2.Label {
                                visible: entry.modelData.unresponsive
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: i18nc("@info:status an application that does not answer", "Not responding")
                                color: Tokens.color.destructiveText
                                font.family: Tokens.font.textFamily
                                font.pixelSize: Tokens.font.caption
                                Accessible.ignored: true
                            }
                        }
                        QQC2.Label {
                            text: entry.modelData.text
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.body
                            Accessible.ignored: true
                        }
                    }
                    background: Rectangle {
                        radius: Tokens.radius.row
                        color: entry.highlighted ? Tokens.color.selectionTint : entry.hovered ? Tokens.color.controlHover : "transparent"
                    }
                }
            }
        }

        // The buttons only fade: they are where they are pressed.
        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.s
            opacity: buttonsEntrance.opacity
            QQC2.Button {
                text: i18nc("@action:button close the window and keep everything open", "Not Now")
                onClicked: panel.close()
            }
            QQC2.Button {
                id: forceButton
                text: i18nc("@action:button", "Force Quit")
                highlighted: true
                enabled: listView.currentIndex >= 0 && listView.currentIndex < panel.apps.length
                onClicked: {
                    const entry = panel.apps[listView.currentIndex];
                    if (entry) {
                        panel.quit(entry);
                    }
                    panel.close();
                }
            }
        }
    }
}
