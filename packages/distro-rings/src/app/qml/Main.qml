// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtCore
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// @DISTRO_BRAND@ Rings (ADR-0464): the system's rings drawn as the rings
// of a tree, the selected ring's story beside them, and the ways back:
// going back to a ring at the next restart, and copying files out of it.
QQC2.ApplicationWindow {
    id: window

    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    width: 1040
    height: 700
    minimumWidth: 760
    minimumHeight: 520
    visible: true
    title: i18nc("@title:window", "Rings")
    color: Tokens.color.background

    Texts {
        id: texts
    }

    Settings {
        id: settings
        category: "Rings"
        // The going back already told about (its time, in seconds).
        property real seenResult: 0
    }

    property int selected: rings.count - 1
    readonly property var ring: selected >= 0 && selected < rings.count ? rings.rings[selected] : null
    readonly property var pendingRing: rings.pending.length > 0 ? rings.ring(rings.pending) : null
    readonly property var bootedRing: rings.booted.length > 0 ? rings.ring(rings.booted) : null
    property bool recovering: false
    property string toast: ""

    function indexOf(name) {
        for (let i = 0; i < rings.count; ++i) {
            if (rings.rings[i].name === name)
                return i;
        }
        return -1;
    }
    // The sentence for the last going back, or for a request that was not
    // carried out (ADR-0949).
    function resultText() {
        const ring = rings.resultRing.length > 0 ? rings.ring(rings.resultRing) : null;
        const when = ring && ring.time ? texts.when(ring.time) : "";
        if (rings.resultKind === "refused" || rings.resultKind === "failed") {
            let why;
            switch (rings.resultReason) {
            case "too-old":
                why = i18nc("@info", "it was asked more than a day ago");
                break;
            case "other-start":
                why = i18nc("@info", "it was asked before the computer was last started");
                break;
            case "gone":
                why = i18nc("@info", "that ring no longer exists");
                break;
            case "no-record":
            case "unknown-source":
            case "from-the-future":
                why = i18nc("@info", "it could not be checked");
                break;
            default:
                why = i18nc("@info", "the computer could not do it");
            }
            return i18nc("@info %1 is a date and time, %2 a reason", "The system did not go back to %1 when the computer shut down, because %2. Nothing was changed.", when, why);
        }
        const wayBack = rings.ring(rings.resultWayBack);
        return i18nc("@info %1 is a date and time, %2 a date and time", "The system went back to %1 when the computer shut down. How it was before is saved as the ring of %2.",
            when, wayBack && wayBack.time ? texts.when(wayBack.time) : "");
    }
    function askToOffer() {
        const i = indexOf(rings.offer);
        if (i >= 0) {
            selected = i;
            goBackDialog.open();
        }
    }
    function askToUndo() {
        const i = indexOf(rings.resultWayBack);
        if (i >= 0) {
            selected = i;
            goBackDialog.open();
        }
    }
    function showToast(text) {
        toast = text;
        toastTimer.restart();
    }
    function oldestDeletable() {
        for (let i = 0; i < rings.count; ++i) {
            const r = rings.rings[i];
            if (!r.protected && r.name !== rings.pending && r.name !== rings.booted)
                return i;
        }
        return -1;
    }

    Connections {
        target: rings
        function onFinished(action, ok, code, output) {
            if (!ok && (code === 126 || code === 127))
                return;
            if (action === "take") {
                if (ok) {
                    window.selected = rings.count - 1;
                    window.showToast(i18nc("@info", "Ring made."));
                } else {
                    window.showToast(i18nc("@info", "The ring could not be made."));
                }
            } else if (action === "schedule") {
                if (ok)
                    rings.restartNow();
                else
                    window.showToast(i18nc("@info", "Going back could not be prepared. The system stays as it is."));
            } else if (action === "cancel") {
                if (ok)
                    window.showToast(i18nc("@info", "The system stays as it is."));
            } else if (action === "delete") {
                window.showToast(ok ? i18nc("@info", "Ring deleted.") : i18nc("@info", "The ring could not be deleted."));
            } else if (action === "set" && !ok) {
                window.showToast(i18nc("@info", "The setting could not be changed."));
            }
        }
    }
    Connections {
        target: rings
        function onChanged() {
            if (window.selected >= rings.count || window.selected < 0)
                window.selected = rings.count - 1;
        }
    }

    // "undo" (from the notice after a going back): the question for the way
    // back opens at once; the going back itself still needs the answer.
    Component.onCompleted: {
        if (typeof startupAction !== "undefined" && startupAction === "undo")
            Qt.callLater(askToUndo);
        else if (typeof startupAction !== "undefined" && startupAction === "offer")
            Qt.callLater(askToOffer);
    }

    Shortcut {
        sequences: [StandardKey.New]
        enabled: rings.supported && !rings.busy && !window.recovering
        onActivated: newRingDialog.open()
    }
    Shortcut {
        sequences: [StandardKey.Back, "Escape"]
        enabled: window.recovering
        onActivated: window.closeRecovery()
    }

    function openRecovery() {
        if (!window.ring)
            return;
        if (ringFiles.open(window.ring.name)) {
            recoverPage.ring = window.ring;
            recoverPage.folder = ringFiles.root;
            recovering = true;
        } else {
            showToast(i18nc("@info", "The ring could not be opened."));
        }
    }
    function closeRecovery() {
        recovering = false;
        ringFiles.close();
    }

    // The two pages slide on the page spring.
    property real page: recovering ? 1 : 0
    Spring on page {
        preset: Motion.page
    }

    Item {
        id: mainPage
        anchors.fill: parent
        opacity: 1 - window.page
        visible: opacity > 0
        x: -window.page * Tokens.spacing.huge
        enabled: !window.recovering

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.spacing.xl
            spacing: Tokens.spacing.l

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.m
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.hair
                    Text {
                        text: i18nc("@title", "Rings")
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.displayFamily
                        font.pixelSize: Tokens.font.largeTitle
                        font.weight: Tokens.font.semibold
                        Accessible.role: Accessible.Heading
                        Accessible.name: text
                    }
                    Text {
                        Layout.fillWidth: true
                        text: rings.count > 0
                            ? i18ncp("@info", "%1 ring of the system, the newest outside", "%1 rings of the system, the newest outside", rings.count)
                            : i18nc("@info", "Points in time the system can go back to.")
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                    }
                }
                QQC2.Button {
                    icon.name: "list-add-symbolic"
                    text: i18nc("@action:button", "New Ring…")
                    enabled: rings.supported && rings.helperAvailable && !rings.busy
                    onClicked: newRingDialog.open()
                }
            }

            Banner {
                visible: !rings.supported
                icon: "dialog-information-symbolic"
                text: rings.unsupportedReason === "live"
                    ? i18nc("@info", "Rings are made on an installed system. In this trial session nothing is kept.")
                    : i18nc("@info", "Rings need the disk layout @DISTRO_NAME@ sets up when it is installed. This computer's disk is set up differently, so no rings can be made.")
            }
            Banner {
                visible: window.pendingRing !== null
                icon: "view-refresh-symbolic"
                text: window.pendingRing ? i18nc("@info %1 is a date and time", "The system will go back to %1 when you shut down. The files in your home folder stay as they are.", texts.when(window.pendingRing.time)) : ""
                QQC2.Button {
                    text: i18nc("@action:button", "Cancel Going Back")
                    enabled: !rings.busy
                    onClicked: rings.cancelGoBack()
                }
                QQC2.Button {
                    text: i18nc("@action:button", "Restart Now")
                    onClicked: rings.restartNow()
                }
            }
            Banner {
                visible: rings.offer.length > 0 && window.pendingRing === null
                icon: "dialog-warning-symbolic"
                text: i18nc("@info %1 is a date and time", "A driver change did not finish and the computer could not be put back as it was. You can go back to how it was on %1. Nothing happens unless you confirm.", rings.ring(rings.offer).time ? texts.when(rings.ring(rings.offer).time) : "")
                QQC2.Button {
                    text: i18nc("@action:button", "Go Back to How It Was…")
                    onClicked: window.askToOffer()
                }
            }
            Banner {
                visible: rings.stale.length > 0 && window.pendingRing === null
                icon: "dialog-warning-symbolic"
                text: i18nc("@info %1 is a date and time", "A request to go back to %1 was not carried out: it is too old or was made before this start. The system stays as it is.", rings.ring(rings.stale).time ? texts.when(rings.ring(rings.stale).time) : "")
                QQC2.Button {
                    text: i18nc("@action:button", "Remove the Request")
                    enabled: !rings.busy
                    onClicked: rings.cancelGoBack()
                }
            }
            Banner {
                visible: window.bootedRing !== null && window.pendingRing === null
                icon: "dialog-information-symbolic"
                text: window.bootedRing ? i18nc("@info %1 is a date and time", "The computer started from the ring of %1. Changes to the system made now are not kept. To keep this ring, go back to it.", texts.when(window.bootedRing.time)) : ""
                QQC2.Button {
                    highlighted: true
                    text: i18nc("@action:button", "Go Back to This Ring…")
                    onClicked: {
                        window.selected = window.indexOf(rings.booted);
                        goBackDialog.open();
                    }
                }
            }
            Banner {
                visible: rings.resultRing.length > 0 && rings.resultTime.getTime() / 1000 !== settings.seenResult && window.bootedRing === null
                icon: rings.resultKind === "went-back" || rings.resultKind === "" ? "dialog-ok-symbolic" : "dialog-information-symbolic"
                text: window.resultText()
                QQC2.Button {
                    text: i18nc("@action:button", "Undo, Go Back to How It Was…")
                    visible: (rings.resultKind === "went-back" || rings.resultKind === "") && window.indexOf(rings.resultWayBack) >= 0
                    onClicked: window.askToUndo()
                }
                QQC2.Button {
                    text: i18nc("@action:button", "OK")
                    onClicked: settings.seenResult = rings.resultTime.getTime() / 1000
                }
            }
            Banner {
                visible: rings.supported && rings.attention !== "none"
                icon: "dialog-warning-symbolic"
                text: rings.attention === "space"
                    ? i18nc("@info %1 is a percentage", "Free space on the disk is below %1%. Rings take part of it. Nothing is deleted without you: choose what to do.", rings.freeShare)
                    : i18nc("@info %1 and %2 are numbers", "There are %1 rings, more than the %2 you chose. Nothing is deleted without you: choose what to do.", rings.count, rings.limit)
                QQC2.Button {
                    text: i18nc("@action:button", "Delete the Oldest…")
                    enabled: window.oldestDeletable() >= 0 && !rings.busy
                    onClicked: {
                        window.selected = window.oldestDeletable();
                        deleteDialog.open();
                    }
                }
                QQC2.Button {
                    text: rings.attention === "space" ? i18nc("@action:button", "Allow Less Free Space") : i18nc("@action:button", "Allow More Rings")
                    enabled: !rings.busy && (rings.attention !== "space" || rings.freeShare > 1)
                    onClicked: {
                        if (rings.attention === "space")
                            rings.setFreeShare(Math.max(1, rings.freeShare - 5));
                        else
                            rings.setLimit(rings.count + 5);
                    }
                }
                QQC2.Button {
                    text: i18nc("@action:button", "Pause Automatic Rings")
                    visible: rings.automatic
                    enabled: !rings.busy
                    onClicked: rings.setAutomatic(false)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Tokens.spacing.xl
                visible: rings.count > 0

                RingsView {
                    id: trunk
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ringList: rings.rings
                    currentIndex: window.selected
                    describe: function (r) { return texts.describe(r); }
                    focus: true
                    onActivated: index => window.selected = index
                }

                Rectangle {
                    Layout.preferredWidth: 360
                    Layout.fillHeight: true
                    radius: Tokens.radius.panel
                    color: Tokens.color.surface1
                    border.width: 1
                    border.color: Tokens.color.border

                    RingDetails {
                        anchors.fill: parent
                        anchors.margins: Tokens.spacing.l
                        ring: window.ring
                        texts: texts
                        busy: rings.busy
                        onGoBack: goBackDialog.open()
                        onRecover: window.openRecovery()
                        onRemove: deleteDialog.open()
                    }
                }
            }

            // No rings yet.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: rings.count === 0 && rings.supported
                spacing: Tokens.spacing.m
                Item {
                    Layout.fillHeight: true
                }
                Kirigami.Icon {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Tokens.size.iconLarge * 2
                    Layout.preferredHeight: Tokens.size.iconLarge * 2
                    source: "@DISTRO_ID@-rings"
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: i18nc("@info", "No rings yet")
                    textFormat: Text.PlainText
                    color: Tokens.color.text
                    font.family: Tokens.font.displayFamily
                    font.pixelSize: Tokens.font.title
                    font.weight: Tokens.font.semibold
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: i18nc("@info", "A ring is made before every update and before important changes to the system. You can make one now, too.")
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.body
                }
                Item {
                    Layout.fillHeight: true
                }
            }
        }
    }

    RecoverPage {
        id: recoverPage
        anchors.fill: parent
        texts: texts
        opacity: window.page
        visible: opacity > 0
        x: (1 - window.page) * Tokens.spacing.huge
        enabled: window.recovering
        onBack: window.closeRecovery()
    }

    // A short line at the bottom after an action.
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.spacing.xl
        width: toastText.implicitWidth + 2 * Tokens.spacing.l
        height: toastText.implicitHeight + 2 * Tokens.spacing.s
        radius: height / 2
        color: Tokens.color.surface2
        border.width: 1
        border.color: Tokens.color.border
        property real shown: window.toast.length > 0 && toastTimer.running ? 1 : 0
        Spring on shown {
            preset: Motion.snappy
        }
        opacity: shown
        visible: shown > 0
        Accessible.role: Accessible.AlertMessage
        Accessible.name: window.toast
        Text {
            id: toastText
            anchors.centerIn: parent
            text: window.toast
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
        Timer {
            id: toastTimer
            interval: 3500
        }
    }

    QQC2.Dialog {
        id: newRingDialog
        anchors.centerIn: parent
        // A fixed width: wrapped text inside cannot size the dialog.
        width: Math.min(window.width - 2 * Tokens.spacing.xl, 480)
        modal: true
        title: i18nc("@title:window", "New Ring")
        onOpened: note.forceActiveFocus()
        onAccepted: {
            rings.newRing(note.text);
            note.text = "";
        }
        contentItem: ColumnLayout {
            spacing: Tokens.spacing.s
            Text {
                Layout.fillWidth: true
                text: i18nc("@info", "A ring keeps the system as it is now, so you can go back to it. It takes a moment and little space. Your home folder is not part of it.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
            QQC2.TextField {
                id: note
                Layout.fillWidth: true
                maximumLength: 200
                placeholderText: i18nc("@info:placeholder", "A note, for example: before trying a new printer")
                Accessible.name: i18nc("@label accessible", "Note")
                onAccepted: newRingDialog.accept()
            }
        }
        footer: QQC2.DialogButtonBox {
            QQC2.Button {
                text: i18nc("@action:button", "Cancel")
                QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.RejectRole
            }
            QQC2.Button {
                highlighted: true
                text: i18nc("@action:button", "Make Ring")
                QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.AcceptRole
            }
        }
    }

    QQC2.Dialog {
        id: goBackDialog
        anchors.centerIn: parent
        // A fixed width: wrapped text inside cannot size the dialog.
        width: Math.min(window.width - 2 * Tokens.spacing.xl, 480)
        modal: true
        title: window.ring ? i18nc("@title:window %1 is a date and time", "Go back to the ring of %1?", texts.when(window.ring.time)) : ""
        readonly property var undone: window.ring ? rings.changesSince(window.ring.name) : ({})
        // The button that goes back waits a moment after the question opens:
        // a key held down or a double click cannot answer it.
        property bool armed: false
        onOpened: {
            armed = false;
            armTimer.restart();
            cancelGoBack.forceActiveFocus();
        }
        onClosed: armTimer.stop()
        Timer {
            id: armTimer
            interval: 1500
            onTriggered: goBackDialog.armed = true
        }
        contentItem: ColumnLayout {
            spacing: Tokens.spacing.s
            component Point: Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
                visible: text.length > 0
            }
            Point {
                text: window.ring ? i18nc("@info %1 is a ring's name, %2 why it was made, %3 a date and time", "The next time the computer shuts down, the system goes back to the ring “%1” (%2, %3).", window.ring.name, texts.kind(window.ring.kind), texts.when(window.ring.time)) : ""
            }
            Point {
                font.weight: Tokens.font.medium
                text: i18nc("@info", "Whatever the system changed after that is lost, such as:")
            }
            Point {
                text: goBackDialog.undone.appsAdded && goBackDialog.undone.appsAdded.length > 0
                    ? i18nc("@info %1 is a list of apps", "Apps installed after this ring will be gone: %1.", texts.list(goBackDialog.undone.appsAdded)) : ""
            }
            Point {
                text: goBackDialog.undone.appsRemoved && goBackDialog.undone.appsRemoved.length > 0
                    ? i18nc("@info %1 is a list of apps", "Apps removed after this ring will be back: %1.", texts.list(goBackDialog.undone.appsRemoved)) : ""
            }
            Point {
                text: goBackDialog.undone.updates > 0 ? i18ncp("@info", "%1 update made after this ring will be undone.", "%1 updates made after this ring will be undone.", goBackDialog.undone.updates) : ""
            }
            Point {
                text: goBackDialog.undone.packagesAdded > 0 || goBackDialog.undone.packagesRemoved > 0
                    ? i18nc("@info %1 and %2 are numbers", "%1 system parts added and %2 removed since then go back too.", goBackDialog.undone.packagesAdded, goBackDialog.undone.packagesRemoved) : ""
            }
            Point {
                text: goBackDialog.undone.settings && goBackDialog.undone.settings.length > 0
                    ? i18ncp("@info", "%1 system setting file changed since then will be as it was.", "%1 system setting files changed since then will be as they were.", goBackDialog.undone.settings.length) : ""
            }
            Point {
                text: i18nc("@info", "Anything else the system keeps for itself goes back as well, for example paired Bluetooth devices, saved Wi-Fi passwords and printers.")
            }
            Point {
                text: i18nc("@info", "The files in your home folder stay exactly as they are.")
            }
            Point {
                text: i18nc("@info", "First a ring of the system as it is now is made, so you can come back to it. The computer restarts to do it: apps ask you to save your work first.")
            }
        }
        footer: QQC2.DialogButtonBox {
            QQC2.Button {
                id: cancelGoBack
                text: i18nc("@action:button", "Cancel")
                highlighted: true
                QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.RejectRole
            }
            DestructiveButton {
                id: confirmGoBack
                objectName: "confirmGoBack"
                text: i18nc("@action:button", "Restart and Go Back")
                enabled: goBackDialog.armed && !rings.busy
                onClicked: {
                    goBackDialog.close();
                    rings.goBack(window.ring.name);
                }
            }
        }
    }

    QQC2.Dialog {
        id: deleteDialog
        anchors.centerIn: parent
        // A fixed width: wrapped text inside cannot size the dialog.
        width: Math.min(window.width - 2 * Tokens.spacing.xl, 480)
        modal: true
        title: window.ring ? i18nc("@title:window %1 is a date and time", "Delete the ring of %1?", texts.when(window.ring.time)) : ""
        onOpened: cancelDelete.forceActiveFocus()
        contentItem: ColumnLayout {
            Text {
                Layout.fillWidth: true
                text: i18nc("@info", "You can't go back to this ring afterwards. This can't be undone. The other rings stay.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
        }
        footer: QQC2.DialogButtonBox {
            QQC2.Button {
                id: cancelDelete
                text: i18nc("@action:button", "Cancel")
                QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.RejectRole
            }
            DestructiveButton {
                text: i18nc("@action:button", "Delete Ring")
                onClicked: {
                    deleteDialog.close();
                    rings.deleteRing(window.ring.name);
                }
            }
        }
    }
}
