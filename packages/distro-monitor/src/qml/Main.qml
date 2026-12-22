// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design
import org.@DISTRO_ID@.controls as Controls

// @DISTRO_BRAND@ Activity Monitor: what is running, how busy the computer
// is, and ending what stopped responding.
QQC2.ApplicationWindow {
    id: window

    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    width: 1040
    height: 700
    minimumWidth: 720
    minimumHeight: 480
    visible: true
    title: i18nc("@title:window", "Activity Monitor")
    color: Tokens.color.background

    readonly property bool compact: width < 900
    readonly property var pages: [
        { id: "processes", title: i18nc("@title page", "Processes"), symbol: "view-list-details-symbolic" },
        { id: "performance", title: i18nc("@title page", "Performance"), symbol: "office-chart-line-symbolic" },
        { id: "history", title: i18nc("@title page", "App History"), symbol: "document-open-recent-symbolic" },
        { id: "startup", title: i18nc("@title page", "Startup Apps"), symbol: "system-run-symbolic" },
        { id: "users", title: i18nc("@title page", "Users"), symbol: "system-users-symbolic" },
        { id: "details", title: i18nc("@title page", "Details"), symbol: "view-list-text-symbolic" },
        { id: "services", title: i18nc("@title page", "Services"), symbol: "preferences-system-symbolic" }
    ]
    readonly property var page: pages.find(p => p.id === backend.page) || pages[0]
    readonly property var selection: backend.selection
    readonly property bool canEnd: selection.canEnd === true && ["processes", "details", "users", "history"].includes(backend.page)

    function usageColumns() {
        return [
            { key: "cpu", title: i18nc("@title:column the processor", "CPU"), width: 92, numeric: true, total: true },
            { key: "memory", title: i18nc("@title:column", "Memory"), width: 112, numeric: true, total: true },
            { key: "disk", title: i18nc("@title:column", "Disk"), width: 112, numeric: true, total: true },
            { key: "network", title: i18nc("@title:column", "Network"), width: 112, numeric: true, total: true }
        ];
    }

    readonly property var columns: {
        switch (backend.page) {
        case "details":
            return [
                { key: "pid", title: i18nc("@title:column process number", "PID"), width: 76, numeric: true },
                { key: "status", title: i18nc("@title:column", "Status"), width: 96 },
                { key: "user", title: i18nc("@title:column", "User"), width: 96 },
                { key: "cpu", title: i18nc("@title:column the processor", "CPU"), width: 76, numeric: true },
                { key: "memory", title: i18nc("@title:column", "Memory"), width: 100, numeric: true },
                { key: "threads", title: i18nc("@title:column processor threads", "Threads"), width: 82, numeric: true },
                { key: "priority", title: i18nc("@title:column", "Priority"), width: 82 },
                { key: "command", title: i18nc("@title:column", "Started as"), width: 360 }
            ];
        case "services":
            return [
                { key: "description", title: i18nc("@title:column", "Description"), width: 0 },
                { key: "status", title: i18nc("@title:column", "Status"), width: 100 },
                { key: "scope", title: i18nc("@title:column whom it belongs to", "Belongs to"), width: 130 }
            ];
        case "startup":
            return [
                { key: "description", title: i18nc("@title:column", "Description"), width: 0 },
                { key: "source", title: i18nc("@title:column", "Added by"), width: 190 },
                { key: "status", title: i18nc("@title:column", "At sign-in"), width: 100 }
            ];
        case "history":
            return [
                { key: "time", title: i18nc("@title:column", "Processor time"), width: 130, numeric: true },
                { key: "read", title: i18nc("@title:column", "Disk read"), width: 108, numeric: true },
                { key: "written", title: i18nc("@title:column", "Disk written"), width: 112, numeric: true },
                { key: "peak", title: i18nc("@title:column", "Most memory"), width: 118, numeric: true },
                { key: "network", title: i18nc("@title:column", "Network"), width: 90, numeric: true },
                { key: "status", title: i18nc("@title:column", "Status"), width: 80 }
            ];
        default:
            return usageColumns();
        }
    }

    readonly property string note: {
        switch (backend.page) {
        case "processes":
        case "users":
            return i18nc("@info", "— means not available: network use of each program cannot be measured here, and disk use only of your own programs.");
        case "history":
            return i18nc("@info", "Counted since each app was opened, for the apps seen while this window was open. Nothing is recorded while it is closed. Network use is not available.");
        case "startup":
            return i18nc("@info", "These apps open by themselves when you sign in. Changes apply from the next time you sign in.");
        case "services":
            return i18nc("@info", "Parts of the system that work in the background. Stopping one can switch off a feature.");
        default:
            return "";
        }
    }

    function requestEnd(force) {
        if (!canEnd) {
            return;
        }
        const question = backend.endQuestion();
        if (question.title === undefined && !force) {
            backend.endSelected(false);
            return;
        }
        ask(question.title || i18nc("@title:window", "Force %1 to stop?", selection.name),
            question.warning || i18nc("@info", "It stops at once and unsaved work in it is lost."),
            force ? i18nc("@action:button", "Force Stop") : i18nc("@action:button", "End Anyway"), force);
    }

    function ask(title, body, accept, force) {
        const key = backend.selected;
        sheet.title = title;
        sheet.body = body;
        sheet.acceptText = accept;
        sheet.destructive = true;
        sheet.hasField = false;
        sheet.problem = "";
        sheet.onAccept = () => {
            if (backend.selected === key) {
                backend.endSelected(force);
            }
            return true;
        };
        sheet.open();
    }

    function newTask() {
        sheet.title = i18nc("@title:window", "Run New Task");
        sheet.body = i18nc("@info", "Type the name of a program, a folder, a file or a web address.");
        sheet.acceptText = i18nc("@action:button", "Open");
        sheet.destructive = false;
        sheet.hasField = true;
        sheet.fieldText = "";
        sheet.problem = "";
        sheet.onAccept = () => {
            if (backend.runTask(sheet.fieldText)) {
                return true;
            }
            sheet.problem = i18nc("@info", "Nothing with that name was found. Check the spelling, or type the full location of the file.");
            return false;
        };
        sheet.open();
    }

    function controlService(action, title, accept) {
        if (action === "StartUnit") {
            backend.controlService(action);
            return;
        }
        sheet.title = title.arg(selection.name);
        sheet.body = i18nc("@info", "Features that depend on it can stop working until it runs again.");
        sheet.acceptText = accept;
        sheet.destructive = true;
        sheet.hasField = false;
        sheet.problem = "";
        sheet.onAccept = () => {
            backend.controlService(action);
            return true;
        };
        sheet.open();
    }

    function stopService() {
        controlService("StopUnit", i18nc("@title:window", "Stop %1?"), i18nc("@action:button", "Stop"));
    }

    function restartService() {
        controlService("RestartUnit", i18nc("@title:window", "Restart %1?"), i18nc("@action:button", "Restart"));
    }

    Connections {
        target: backend
        function onMessage(text) {
            sheet.title = i18nc("@title:window", "Something went wrong");
            sheet.body = text;
            sheet.acceptText = "";
            sheet.hasField = false;
            sheet.problem = "";
            sheet.open();
        }
        function onStillRunning(name) {
            if (!sheet.visible) {
                window.ask(i18nc("@title:window", "%1 did not close", name),
                    i18nc("@info", "You can force it to stop. Unsaved work in it is lost."),
                    i18nc("@action:button", "Force Stop"), true);
            }
        }
        function onPageChanged() {
            search.text = backend.search;
        }
    }

    Shortcut { sequences: [StandardKey.Find]; onActivated: search.forceActiveFocus(Qt.ShortcutFocusReason) }
    Shortcut { sequences: [StandardKey.Quit, StandardKey.Close]; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+N"; onActivated: window.newTask() }
    Shortcut { sequences: ["Meta+,", "Ctrl+,"]; onActivated: options.popup(more, 0, more.height) }
    Repeater {
        model: window.pages.length
        Item {
            required property int index
            Shortcut { sequence: "Ctrl+" + (parent.index + 1); onActivated: backend.page = window.pages[parent.index].id }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        ColumnLayout {
            Layout.preferredWidth: window.compact ? 52 : 210
            Layout.maximumWidth: Layout.preferredWidth
            Layout.fillHeight: true
            Layout.margins: Tokens.spacing.s
            spacing: Tokens.spacing.xs
            Accessible.role: Accessible.PageTabList
            Accessible.name: i18nc("@info accessible", "Pages")
            Repeater {
                model: window.pages
                NavItem {
                    required property var modelData
                    Layout.fillWidth: true
                    compact: window.compact
                    text: modelData.title
                    symbol: modelData.symbol
                    checked: backend.page === modelData.id
                    onClicked: backend.page = modelData.id
                    QQC2.ToolTip.visible: window.compact && hovered
                    QQC2.ToolTip.text: modelData.title
                }
            }
            Item { Layout.fillHeight: true }
        }

        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            color: Tokens.color.separator
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.margins: Tokens.spacing.m
                spacing: Tokens.spacing.s

                Text {
                    visible: window.width >= 1000 || backend.page === "performance"
                    Layout.fillWidth: backend.page === "performance"
                    Layout.rightMargin: Tokens.spacing.s
                    text: window.page.title
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.title
                    font.weight: Tokens.font.semibold
                    Accessible.role: Accessible.Heading
                }
                SearchField {
                    id: search
                    visible: backend.page !== "performance"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 140
                    placeholderText: ["processes", "details", "users"].includes(backend.page)
                        ? i18nc("@info:placeholder", "Type a name or PID") : i18nc("@info:placeholder", "Type a name")
                    Accessible.name: i18nc("@info accessible", "Search")
                    onTextChanged: backend.search = text
                    Keys.onEscapePressed: text = ""
                    Keys.onDownPressed: table.forceActiveFocus(Qt.TabFocusReason)
                }
                Controls.Button {
                    text: i18nc("@action:button", "Run New Task")
                    icon.name: "list-add-symbolic"
                    display: window.compact ? QQC2.AbstractButton.IconOnly : QQC2.AbstractButton.TextBesideIcon
                    Accessible.name: text
                    onClicked: window.newTask()
                }
                Controls.Button {
                    visible: ["processes", "details", "users", "history"].includes(backend.page)
                    enabled: window.canEnd
                    text: i18nc("@action:button", "End Task")
                    icon.name: "process-stop-symbolic"
                    Accessible.name: text
                    onClicked: window.requestEnd(false)
                }
                Controls.Button {
                    visible: ["processes", "details"].includes(backend.page) && !window.compact
                    enabled: window.canEnd
                    text: window.selection.lowered ? i18nc("@action:button", "Normal Priority") : i18nc("@action:button", "Lower Priority")
                    onClicked: backend.togglePriority()
                }
                Controls.Button {
                    visible: backend.page === "startup"
                    enabled: window.selection.key !== undefined
                    text: window.selection.enabled === false ? i18nc("@action:button", "Turn On") : i18nc("@action:button", "Turn Off")
                    onClicked: backend.toggleStartup()
                }
                Controls.Button {
                    visible: backend.page === "services"
                    enabled: window.selection.key !== undefined
                    text: window.selection.running ? i18nc("@action:button", "Stop") : i18nc("@action:button", "Start")
                    onClicked: window.selection.running ? window.stopService() : window.controlService("StartUnit", "", "")
                }
                Controls.Button {
                    visible: backend.page === "services"
                    enabled: window.selection.running === true
                    text: i18nc("@action:button", "Restart")
                    onClicked: window.restartService()
                }
                Controls.Button {
                    id: more
                    flat: true
                    text: "…"
                    Accessible.name: i18nc("@action:button accessible", "More options")
                    onClicked: options.popup(more, 0, more.height)
                }
            }

            DataTable {
                id: table
                visible: backend.page !== "performance"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: Tokens.spacing.s
                focus: true
                columns: window.columns
                emptyText: backend.page === "history" ? i18nc("@info", "No apps have been seen yet.")
                    : backend.page === "startup" ? i18nc("@info", "No apps open at sign-in.")
                    : i18nc("@info", "Reading…")
                onEndRequested: window.requestEnd(false)
                onMenuRequested: rowMenu.popup()
            }

            PerformancePage {
                visible: backend.page === "performance"
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            RowLayout {
                visible: window.note !== ""
                Layout.fillWidth: true
                Layout.margins: Tokens.spacing.m
                spacing: Tokens.spacing.m
                Text {
                    Layout.fillWidth: true
                    text: window.note
                    wrapMode: Text.Wrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
                Controls.Button {
                    visible: backend.page === "startup"
                    text: i18nc("@action:button", "Login Items Settings")
                    onClicked: backend.openStartupSettings()
                }
            }
        }
    }

    QQC2.Menu {
        id: options
        title: i18nc("@title:menu", "Update Speed")
        Repeater {
            model: [
                { ms: 1000, label: i18nc("@option:radio", "Update every second") },
                { ms: 2000, label: i18nc("@option:radio", "Update every 2 seconds") },
                { ms: 5000, label: i18nc("@option:radio", "Update every 5 seconds") }
            ]
            QQC2.MenuItem {
                required property var modelData
                text: modelData.label
                checkable: true
                checked: backend.interval === modelData.ms
                onTriggered: backend.interval = modelData.ms
            }
        }
    }

    QQC2.Menu {
        id: rowMenu
        QQC2.MenuItem {
            visible: window.canEnd
            height: visible ? implicitHeight : 0
            text: i18nc("@action:inmenu", "End Task")
            onTriggered: window.requestEnd(false)
        }
        QQC2.MenuItem {
            visible: window.canEnd
            height: visible ? implicitHeight : 0
            text: i18nc("@action:inmenu", "Force Stop…")
            onTriggered: window.requestEnd(true)
        }
        QQC2.MenuItem {
            visible: window.canEnd
            height: visible ? implicitHeight : 0
            text: window.selection.lowered ? i18nc("@action:inmenu", "Normal Priority") : i18nc("@action:inmenu", "Lower Priority")
            onTriggered: backend.togglePriority()
        }
        QQC2.MenuItem {
            visible: backend.page === "startup"
            height: visible ? implicitHeight : 0
            text: window.selection.enabled === false ? i18nc("@action:inmenu", "Turn On") : i18nc("@action:inmenu", "Turn Off")
            onTriggered: backend.toggleStartup()
        }
        QQC2.MenuItem {
            visible: backend.page === "services"
            height: visible ? implicitHeight : 0
            text: window.selection.running ? i18nc("@action:inmenu", "Stop…") : i18nc("@action:inmenu", "Start")
            onTriggered: window.selection.running ? window.stopService() : window.controlService("StartUnit", "", "")
        }
        QQC2.MenuItem {
            text: i18nc("@action:inmenu", "Copy Name")
            onTriggered: backend.copyText(window.selection.name)
        }
    }

    Sheet { id: sheet }
}
