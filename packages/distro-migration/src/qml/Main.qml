// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// @DISTRO_BRAND@ Migration Assistant: finds another Linux system on this
// computer and brings files, browser data, Wi-Fi networks and apps from it.
// The other system is only ever read.
QQC2.ApplicationWindow {
    id: window

    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    width: 800
    height: 700
    minimumWidth: 560
    minimumHeight: 480
    visible: true
    title: i18nc("@title:window", "Migration Assistant")
    color: Tokens.color.background

    // "intro", "scanning", "systems", "options", "review", "working", "done"
    property string step: "intro"
    property int systemIndex: -1
    property int userIndex: 0
    property var plan: ({})
    property bool confirmed: false
    // With one system and one account there is nothing to choose: straight to
    // what to bring, the first time.
    property bool chooseAlone: true

    Component.onCompleted: if (lookAtOnce) {
        step = "scanning";
        backend.scan();
    }

    // What the person ticked.
    property var browserChecks: ({})
    property bool wifiCheck: true
    property var flatpakChecks: ({})
    property var nativeChecks: ({})
    property int revision: 0

    function touch() {
        revision++;
    }

    function defaultChoices() {
        const o = backend.options;
        let browsers = {};
        for (const b of o.browsers) {
            browsers[b.id] = { bookmarks: b.bookmarks > 0, passwords: b.passwordsMovable, extensions: b.extensionsMovable && b.extensions > 0 };
        }
        browserChecks = browsers;
        wifiCheck = o.wifi;
        let flatpaks = {};
        for (const a of o.flatpaks) flatpaks[a.id] = true;
        flatpakChecks = flatpaks;
        let natives = {};
        for (const a of o.natives) natives[a.name] = true;
        nativeChecks = natives;
        touch();
    }

    function browserCheck(id, key) {
        const c = browserChecks[id];
        return c !== undefined && c[key] === true;
    }

    function selection() {
        const o = backend.options;
        const browsers = [];
        for (const b of o.browsers) {
            const c = browserChecks[b.id];
            if (c && (c.bookmarks || c.passwords || c.extensions)) {
                browsers.push({ id: b.id, bookmarks: c.bookmarks, passwords: c.passwords, extensions: c.extensions });
            }
        }
        return {
            browsers: browsers,
            wifi: o.wifi && wifiCheck,
            flatpaks: o.flatpaks.filter(a => flatpakChecks[a.id]).map(a => a.id),
            natives: o.natives.filter(a => nativeChecks[a.name]).map(a => ({ name: a.name, kind: a.kind, id: a.id }))
        };
    }

    Connections {
        target: backend
        function onScanned() {
            const found = backend.systems;
            if (window.chooseAlone && found.length === 1 && found[0].users.length === 1 && found[0].users[0].readable) {
                window.chooseAlone = false;
                window.systemIndex = 0;
                window.userIndex = 0;
                backend.inspect(0, 0);
                return;
            }
            window.step = "systems";
        }
        function onInspected() {
            window.defaultChoices();
            window.step = "options";
        }
        function onImportFinished() {
            window.step = "done";
        }
    }

    onClosing: backend.finishSession()

    StackLayout {
        anchors.fill: parent
        currentIndex: ["intro", "scanning", "systems", "options", "review", "working", "done"].indexOf(window.step)

        // ---- Intro ----
        PageFrame {
            title: i18nc("@title", "Bring your things from another system")
            subtitle: i18nc("@info", "If this computer also has another Linux system on it, you can bring your files, browser data, Wi-Fi networks and apps here.")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.l
                Kirigami.Icon {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 96
                    Layout.preferredHeight: 96
                    source: "@DISTRO_ID@-migration"
                    Accessible.ignored: true
                }
                SettingsGroup {
                    SettingsRow {
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text + ". " + description
                        text: i18nc("@label", "The other system is never changed")
                        description: i18nc("@info", "It is only read. Nothing is moved, deleted or written there.")
                    }
                    SettingsRow {
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text + ". " + description
                        text: i18nc("@label", "Everything stays on this computer")
                        description: i18nc("@info", "Nothing is sent anywhere. Only the apps you choose are downloaded, after you say so.")
                    }
                    SettingsRow {
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text + ". " + description
                        text: i18nc("@label", "You choose what comes")
                        description: i18nc("@info", "You see a summary before anything starts, and another when it ends.")
                    }
                }
            }
            buttons: [
                Item { Layout.fillWidth: true },
                QQC2.Button {
                    text: i18nc("@action:button", "Look for Other Systems")
                    highlighted: true
                    onClicked: {
                        window.step = "scanning";
                        backend.scan();
                    }
                }
            ]
        }

        // ---- Scanning ----
        PageFrame {
            title: i18nc("@title", "Looking at the disks…")
            subtitle: i18nc("@info", "You may be asked for your password, because the other disks are only opened for reading.")
            QQC2.BusyIndicator {
                Layout.alignment: Qt.AlignHCenter
                running: window.step === "scanning"
                Accessible.name: i18nc("@label accessible name", "Looking at the disks")
            }
        }

        // ---- Systems found ----
        PageFrame {
            id: systemsPage
            title: backend.systems.length > 0 ? i18nc("@title", "Choose a system") : i18nc("@title", "Nothing found")
            subtitle: backend.scanMessage
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.l
                Repeater {
                    model: backend.systems
                    delegate: SettingsGroup {
                        id: card
                        required property var modelData
                        required property int index
                        property int user: 0
                        title: modelData.name
                        footer: modelData.homeMissing ? i18nc("@info", "The personal files of this system are on another disk that could not be found.") : ""
                        SettingsRow {
                            text: modelData.detail
                            description: modelData.users.length > 0 ? i18ncp("@info", "%1 account found", "%1 accounts found", modelData.users.length) : i18nc("@info", "No personal files found")
                        }
                        SettingsRow {
                            visible: modelData.users.length > 1
                            text: i18nc("@label", "Bring things from")
                            QQC2.ComboBox {
                                model: modelData.users.map(u => u.name)
                                Accessible.name: i18nc("@label accessible name", "Account to bring things from")
                                onActivated: card.user = currentIndex
                            }
                        }
                        SettingsRow {
                            visible: modelData.users.length > 0 && !modelData.users[card.user].readable
                            text: i18nc("@info", "The files of this account are private and cannot be read from here.")
                        }
                        SettingsRow {
                            QQC2.Button {
                                text: i18nc("@action:button", "Choose")
                                highlighted: true
                                enabled: modelData.users.length > 0 && modelData.users[card.user].readable
                                Accessible.name: i18nc("@action:button accessible name, %1 is a system", "Choose %1", modelData.name)
                                onClicked: {
                                    window.systemIndex = card.index;
                                    window.userIndex = card.user;
                                    window.step = "scanning";
                                    backend.inspect(card.index, card.user);
                                }
                            }
                        }
                    }
                }
            }
            buttons: [
                QQC2.Button {
                    text: i18nc("@action:button", "Back")
                    onClicked: window.step = "intro"
                },
                Item { Layout.fillWidth: true },
                QQC2.Button {
                    text: i18nc("@action:button", "Look Again")
                    onClicked: {
                        window.step = "scanning";
                        backend.scan();
                    }
                }
            ]
        }

        // ---- What to bring ----
        PageFrame {
            id: optionsPage
            title: i18nc("@title", "What do you want to bring?")
            subtitle: i18nc("@info, %1 is a system", "From %1.", backend.options.system || "")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.xl
                // The check marks are read through "revision" so the rows follow changes.
                FilePicker {
                    visible: (backend.options.folders || []).length > 0
                    Layout.fillWidth: true
                }
                Repeater {
                    model: backend.options.browsers || []
                    delegate: SettingsGroup {
                        id: browserGroup
                        required property var modelData
                        title: modelData.title
                        footer: modelData.passwords > 0 && !modelData.passwordsMovable
                                ? i18nc("@info", "The saved passwords of this browser stay locked with the login of the other system, so they cannot be brought.") : ""
                        CheckRow {
                            visible: modelData.bookmarks > 0
                            text: i18nc("@label", "Bookmarks")
                            description: i18ncp("@info", "%1 bookmark", "%1 bookmarks", modelData.bookmarks)
                            checked: { window.revision; return window.browserCheck(modelData.id, "bookmarks"); }
                            onChanged: value => { if (window.browserCheck(modelData.id, "bookmarks") !== value && window.browserChecks[modelData.id]) { window.browserChecks[modelData.id].bookmarks = value; window.touch(); } }
                        }
                        CheckRow {
                            visible: modelData.passwords > 0
                            text: i18nc("@label", "Saved passwords")
                            description: i18ncp("@info", "%1 password. You will be asked to confirm.", "%1 passwords. You will be asked to confirm.", modelData.passwords)
                            boxEnabled: modelData.passwordsMovable
                            checked: { window.revision; return window.browserCheck(modelData.id, "passwords"); }
                            onChanged: value => { if (window.browserCheck(modelData.id, "passwords") !== value && window.browserChecks[modelData.id]) { window.browserChecks[modelData.id].passwords = value; window.touch(); } }
                        }
                        CheckRow {
                            visible: modelData.extensions > 0
                            text: i18nc("@label", "Extensions")
                            description: modelData.extensionsMovable ? i18ncp("@info", "%1 extension", "%1 extensions", modelData.extensions)
                                                                     : i18nc("@info", "Extensions of this browser do not work in the browser of this computer.")
                            boxEnabled: modelData.extensionsMovable
                            checked: { window.revision; return window.browserCheck(modelData.id, "extensions"); }
                            onChanged: value => { if (window.browserCheck(modelData.id, "extensions") !== value && window.browserChecks[modelData.id]) { window.browserChecks[modelData.id].extensions = value; window.touch(); } }
                        }
                    }
                }
                SettingsGroup {
                    visible: backend.options.wifi === true
                    title: i18nc("@title:group", "Wi-Fi networks")
                    footer: i18nc("@info", "Networks with a password are added with that password. Your password is needed to read them.")
                    CheckRow {
                        text: i18nc("@label", "Saved Wi-Fi networks and their passwords")
                        checked: { window.revision; return window.wifiCheck; }
                        onChanged: value => { if (window.wifiCheck !== value) { window.wifiCheck = value; window.touch(); } }
                    }
                }
                SettingsGroup {
                    visible: (backend.options.flatpaks || []).length > 0
                    title: i18nc("@title:group", "Apps from Flathub")
                    footer: i18nc("@info", "These apps are downloaded from the internet when you start.")
                    Repeater {
                        model: backend.options.flatpaks || []
                        delegate: CheckRow {
                            required property var modelData
                            text: modelData.name
                            description: modelData.source
                            checked: { window.revision; return window.flatpakChecks[modelData.id] === true; }
                            onChanged: value => { if (window.flatpakChecks[modelData.id] !== value) { window.flatpakChecks[modelData.id] = value; window.touch(); } }
                        }
                    }
                }
                SettingsGroup {
                    visible: (backend.options.natives || []).length > 0
                    title: i18nc("@title:group", "Other apps")
                    footer: (backend.options.missing || []).length > 0
                            ? i18nc("@info, %1 is a list of apps", "No version for this computer was found for: %1.", backend.options.missing.join(", "))
                            : i18nc("@info", "These apps are downloaded from the internet when you start.")
                    Repeater {
                        model: backend.options.natives || []
                        delegate: CheckRow {
                            required property var modelData
                            text: modelData.name
                            description: modelData.source
                            checked: { window.revision; return window.nativeChecks[modelData.name] === true; }
                            onChanged: value => { if (window.nativeChecks[modelData.name] !== value) { window.nativeChecks[modelData.name] = value; window.touch(); } }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: backend.options.nativesUnreadable === true
                    wrapMode: Text.WordWrap
                    text: i18nc("@info", "The list of apps of this system is in a form this assistant cannot read yet, so apps are not offered.")
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.caption
                }
            }
            buttons: [
                QQC2.Button {
                    text: i18nc("@action:button", "Back")
                    onClicked: window.step = "systems"
                },
                Item { Layout.fillWidth: true },
                QQC2.Button {
                    text: i18nc("@action:button", "Continue")
                    highlighted: true
                    enabled: backend.picker.selectedCount === 0 || (!backend.picker.calculating && backend.picker.enough)
                    onClicked: {
                        window.plan = backend.plan(window.selection());
                        window.confirmed = false;
                        window.step = "review";
                    }
                }
            ]
        }

        // ---- Summary before ----
        PageFrame {
            title: i18nc("@title", "Ready to start")
            subtitle: window.plan.empty ? i18nc("@info", "Nothing is selected.") : i18nc("@info", "This is what will happen. Nothing on the other system is changed.")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.l
                SettingsGroup {
                    visible: !window.plan.empty
                    Repeater {
                        model: window.plan.lines || []
                        delegate: SettingsRow {
                            required property string modelData
                            text: modelData
                            Accessible.role: Accessible.StaticText
                            Accessible.name: text
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: window.plan.enough === false
                    wrapMode: Text.WordWrap
                    text: i18nc("@info, %1 and %2 are sizes", "There is not enough free space on this computer: %1 are needed and %2 are free. Choose fewer files, or free some space.", window.plan.needed || "", window.plan.free || "")
                    color: Tokens.color.destructiveText
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.body
                    Accessible.role: Accessible.StaticText
                    Accessible.name: text
                }
                QQC2.CheckBox {
                    visible: window.plan.sensitive === true
                    text: i18nc("@option:check", "I understand that saved passwords will be copied to this computer.")
                    checked: window.confirmed
                    onCheckedChanged: window.confirmed = checked
                }
            }
            buttons: [
                QQC2.Button {
                    text: i18nc("@action:button", "Back")
                    onClicked: window.step = "options"
                },
                Item { Layout.fillWidth: true },
                QQC2.Button {
                    text: i18nc("@action:button", "Start")
                    highlighted: true
                    enabled: !window.plan.empty && window.plan.enough !== false && (window.plan.sensitive !== true || window.confirmed)
                    onClicked: {
                        window.step = "working";
                        backend.start(window.selection());
                    }
                }
            ]
        }

        // ---- Working ----
        PageFrame {
            title: i18nc("@title", "Bringing your things…")
            subtitle: backend.stepText
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.l
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 8
                    radius: 4
                    color: Tokens.color.control
                    Accessible.role: Accessible.ProgressBar
                    Accessible.name: i18nc("@label accessible name", "Progress")
                    Accessible.description: Math.round(backend.progress * 100) + "%"
                    Rectangle {
                        width: parent.width * backend.progress
                        height: parent.height
                        radius: 4
                        color: Tokens.color.accent
                        Behavior on width { NumberAnimation { duration: 150 } }
                    }
                }
            }
            buttons: [
                Item { Layout.fillWidth: true },
                QQC2.Button {
                    text: i18nc("@action:button", "Stop")
                    onClicked: backend.cancel()
                }
            ]
        }

        // ---- Summary after ----
        PageFrame {
            title: i18nc("@title", "All done")
            subtitle: i18nc("@info", "This is what happened.")
            SettingsGroup {
                Repeater {
                    model: backend.report
                    delegate: SettingsRow {
                        required property var modelData
                        text: modelData.text
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text
                        Kirigami.Icon {
                            width: Tokens.size.icon
                            height: width
                            source: modelData.kind === "ok" ? "dialog-ok-apply" : modelData.kind === "problem" ? "dialog-warning" : "dialog-information"
                            Accessible.ignored: true
                        }
                    }
                }
            }
            buttons: [
                QQC2.Button {
                    text: i18nc("@action:button", "Bring More")
                    onClicked: window.step = "systems"
                },
                Item { Layout.fillWidth: true },
                QQC2.Button {
                    text: i18nc("@action:button", "Done")
                    highlighted: true
                    onClicked: window.close()
                }
            ]
        }
    }
}
