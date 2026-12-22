// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import InstallerPrivate

// The question a file opens with (docs/features/install-file.md): what it
// is, what it does to the computer, then the button that installs it, in
// plain words. After the work, what happened and what to do next.
//
// One window for the whole story. The picture and the title stay where they
// are; the middle and the buttons cross over from one state to the next
// (asking, working, done, failed) on the shared spring, and the window keeps
// its size so that nothing jumps. Return presses the default button, Esc
// leaves (or stops the work, when it can be stopped), Done and Close close
// the window and with it the program.
Window {
    id: dialog

    readonly property int phase: Installer.phase
    readonly property bool asking: phase === Installer.Ask
    readonly property bool working: phase === Installer.Working
    readonly property bool done: phase === Installer.Done
    readonly property bool failed: phase === Installer.Failed

    title: Installer.windowTitle
    flags: Qt.Dialog
    width: 460
    // A window of one size for the whole story; it only grows when the
    // details of a failure are opened.
    readonly property int wanted: Math.ceil(content.implicitHeight) + Tokens.spacing.xl * 2
    height: wanted
    minimumWidth: 460
    maximumWidth: 460
    minimumHeight: wanted
    maximumHeight: wanted
    color: Tokens.color.background
    visible: phase !== Installer.Loading

    property bool showDetails: false
    // The program is handing over to the app it opened: the window fades.
    property bool leaving: false
    // The window comes back when the app could not be opened.
    onFailedChanged: if (failed) leaving = false

    // The button Return presses in this state: the one that looks like the main one.
    readonly property Item primary: asking ? (installButton.visible ? installButton : searchButton.visible ? searchButton : closeAskButton)
        : done ? (openButton.visible ? openButton : doneButton)
        : failed ? (retryButton.visible ? retryButton : closeFailedButton)
        : null

    function focusPrimary() {
        if (primary && primary.visible && primary.enabled)
            primary.forceActiveFocus(Qt.TabFocusReason);
    }
    onPhaseChanged: {
        if (failed)
            showDetails = false;
        Qt.callLater(focusPrimary);
    }
    onVisibleChanged: if (visible) Qt.callLater(focusPrimary)

    // Esc: leave, or stop the work when it can be stopped; work that cannot
    // be stopped is never cut off.
    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: {
            if (dialog.working) {
                if (Installer.canCancel)
                    Installer.cancel();
            } else {
                dialog.close();
            }
        }
    }

    FocusScope {
        id: scope
        anchors.fill: parent
        focus: true
        Accessible.role: Accessible.Dialog
        Accessible.name: dialog.title

        // Return anywhere but on another button presses the main one.
        Keys.onReturnPressed: event => press(event)
        Keys.onEnterPressed: event => press(event)
        function press(event) {
            if (dialog.primary && dialog.primary.visible && dialog.primary.enabled) {
                dialog.primary.clicked();
                event.accepted = true;
            }
        }

        // The content arrives on the spring at the first showing and leaves
        // on it when the program hands over to another.
        property real born: 0
        Spring on born {
            preset: Motion.snappy
            reduced: Spring.Fade
        }
        Component.onCompleted: born = 1
        property real gone: dialog.leaving ? 1 : 0
        Spring on gone {
            preset: Motion.snappy
            reduced: Spring.Fade
        }

        ColumnLayout {
            id: content
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.spacing.xl
            spacing: Tokens.spacing.m
            opacity: Math.max(0, Math.min(1, scope.born)) * (1 - Math.max(0, Math.min(1, scope.gone)))
            scale: (0.97 + 0.03 * Math.max(0, Math.min(1, scope.born))) * (1 - 0.03 * Math.max(0, Math.min(1, scope.gone)))
            transformOrigin: Item.Center

            // The app's picture; once the work is over a sign pops onto its corner.
            Item {
                id: picture
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 64
                Layout.preferredHeight: 64

                property real pulse: 1
                Spring on pulse {
                    preset: Motion.island
                }
                Connections {
                    target: dialog
                    function onPhaseChanged() {
                        picture.pulse = 0.9;
                        Qt.callLater(() => picture.pulse = 1);
                    }
                }

                Kirigami.Icon {
                    anchors.fill: parent
                    scale: picture.pulse
                    source: Installer.iconSource.length > 0 ? Installer.iconSource : Installer.fallbackIcon
                    // While the work goes on the picture is a little quieter.
                    opacity: dialog.working ? 0.85 : 1
                    Behavior on opacity {
                        enabled: Tokens.motion.enabled
                        NumberAnimation {
                            duration: Tokens.motion.normal
                            easing.type: Tokens.motion.easing
                        }
                    }
                    Accessible.ignored: true
                }
                StatusBadge {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: -8
                    anchors.bottomMargin: -6
                    kind: dialog.done ? "done" : dialog.failed ? "failed" : "none"
                    Accessible.ignored: true
                }
            }

            FadingText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wanted: dialog.working ? Installer.workingTitle : Installer.title
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.headline
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
            }

            // What the window says in each state, with its buttons; the window is as tall as the tallest.
            Item {
                id: body
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(askPage.implicitHeight, workingPage.implicitHeight, donePage.implicitHeight, failedPage.implicitHeight)

                PhasePage {
                    id: askPage
                    objectName: "askPage"
                    active: dialog.asking && !dialog.leaving
                    centered: false

                    Text {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: Installer.subtitle
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.name: text
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: Installer.summary.length > 0
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: Installer.summary
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.name: text
                    }

                    // What it does to the computer.
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: Installer.facts.length > 0 && Installer.blocked.length === 0
                        spacing: Tokens.spacing.xs
                        Repeater {
                            model: Installer.facts
                            delegate: Text {
                                required property string modelData
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                textFormat: Text.PlainText
                                text: modelData
                                color: Tokens.color.text
                                font.family: Tokens.font.textFamily
                                font.pixelSize: Tokens.font.body
                                Accessible.name: text
                            }
                        }
                    }

                    // Where the file comes from is being checked.
                    Text {
                        Layout.fillWidth: true
                        visible: Installer.checking
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: i18nc("@info", "Checking where this file comes from…")
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text
                    }

                    // A caution, with its sign.
                    Rectangle {
                        Layout.fillWidth: true
                        visible: Installer.warning.length > 0 && Installer.blocked.length === 0
                        implicitHeight: warningRow.implicitHeight + Tokens.spacing.m * 2
                        radius: Tokens.radius.panel
                        color: Qt.alpha(Tokens.color.warning, 0.14)
                        border.width: 1
                        border.color: Qt.alpha(Tokens.color.warning, 0.5)
                        RowLayout {
                            id: warningRow
                            anchors.fill: parent
                            anchors.margins: Tokens.spacing.m
                            spacing: Tokens.spacing.m
                            Kirigami.Icon {
                                implicitWidth: 22
                                implicitHeight: 22
                                Layout.alignment: Qt.AlignTop
                                source: "dialog-warning-symbolic"
                                isMask: true
                                color: Tokens.color.warning
                                Accessible.ignored: true
                            }
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                textFormat: Text.PlainText
                                text: Installer.warning
                                color: Tokens.color.text
                                font.family: Tokens.font.textFamily
                                font.pixelSize: Tokens.font.body
                                Accessible.role: Accessible.StaticText
                                Accessible.name: i18nc("@info accessible name, %1 a caution", "Caution. %1", text)
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: Installer.blocked.length > 0
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: Installer.blocked
                        color: Tokens.color.text
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.name: text
                    }
                    GridLayout {
                        Layout.topMargin: Tokens.spacing.m
                        id: askGrid
                        Layout.fillWidth: true
                        readonly property bool stacked: !installButton.visible || runButton.visible || searchButton.visible
                        columns: stacked ? 1 : 2
                        rowSpacing: Tokens.spacing.s
                        columnSpacing: Tokens.spacing.s

                        DialogButton {
                            id: closeAskButton
                            objectName: "closeAsk"
                            Layout.row: askGrid.stacked ? 3 : 0
                            Layout.column: 0
                            text: Installer.installLabel.length > 0 || Installer.searchLabel.length > 0 ? i18nc("@action:button", "Cancel") : i18nc("@action:button", "Close")
                            highlighted: dialog.primary === closeAskButton
                            onClicked: dialog.close()
                        }
                        DialogButton {
                            id: installButton
                            objectName: "install"
                            Layout.row: 0
                            Layout.column: askGrid.stacked ? 0 : 1
                            visible: Installer.installLabel.length > 0
                            enabled: !Installer.checking
                            text: Installer.installLabel
                            highlighted: dialog.primary === installButton
                            onClicked: Installer.install()
                        }
                        DialogButton {
                            id: runButton
                            objectName: "run"
                            Layout.row: 1
                            Layout.column: 0
                            visible: Installer.runLabel.length > 0
                            text: Installer.runLabel
                            onClicked: Installer.run()
                        }
                        DialogButton {
                            id: searchButton
                            objectName: "search"
                            Layout.row: askGrid.stacked ? 2 : 0
                            Layout.column: 0
                            visible: Installer.searchLabel.length > 0
                            text: Installer.searchLabel
                            highlighted: dialog.primary === searchButton
                            onClicked: Installer.searchStore()
                        }
                    }
                }

                PhasePage {
                    id: workingPage
                    objectName: "workingPage"
                    active: dialog.working
                    ProgressBar {
                        Layout.fillWidth: true
                        value: Installer.progress
                    }
                    Text {
                        Layout.fillWidth: true
                        // Always there, so that the window does not change size when the figure appears.
                        opacity: Installer.progress >= 0 ? 1 : 0
                        horizontalAlignment: Text.AlignHCenter
                        textFormat: Text.PlainText
                        text: i18nc("@info a percentage of the work done", "%1%", Math.max(0, Installer.progress))
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                        Accessible.ignored: true
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: Installer.workingHint.length > 0
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: Installer.workingHint
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.name: text
                    }
                    DialogButton {
                        Layout.topMargin: Tokens.spacing.m
                        objectName: "cancelWork"
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: false
                        Layout.preferredWidth: 200
                        enabled: Installer.canCancel
                        // Work that cannot be stopped says so instead of offering a button that does nothing.
                        text: Installer.canCancel ? i18nc("@action:button", "Cancel") : i18nc("@action:button", "Please wait…")
                        onClicked: Installer.cancel()
                    }
                }

                PhasePage {
                    id: donePage
                    objectName: "donePage"
                    active: dialog.done
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: Installer.message
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.role: Accessible.AlertMessage
                        Accessible.name: text
                    }
                    RowLayout {
                        Layout.topMargin: Tokens.spacing.m
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.s
                        DialogButton {
                            id: doneButton
                            objectName: "done"
                            text: i18nc("@action:button", "Done")
                            highlighted: dialog.primary === doneButton
                            onClicked: dialog.close()
                        }
                        DialogButton {
                            id: openButton
                            objectName: "open"
                            visible: Installer.canOpen
                            text: Installer.openLabel
                            highlighted: dialog.primary === openButton
                            onClicked: {
                                // The window fades while the app starts; the program
                                // ends when the app has been asked to open.
                                dialog.leaving = true;
                                Installer.openInstalled();
                            }
                        }
                    }
                }

                PhasePage {
                    id: failedPage
                    objectName: "failedPage"
                    active: dialog.failed
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: Installer.message
                        color: Tokens.color.text
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.role: Accessible.AlertMessage
                        Accessible.name: text
                    }
                    QQC2.Button {
                        Layout.alignment: Qt.AlignHCenter
                        visible: Installer.errorDetails.length > 0
                        flat: true
                        text: dialog.showDetails ? i18nc("@action:button", "Hide details") : i18nc("@action:button", "Show details")
                        Accessible.name: text
                        onClicked: dialog.showDetails = !dialog.showDetails
                    }
                    // What the system said, to read and to copy.
                    Rectangle {
                        Layout.fillWidth: true
                        visible: dialog.showDetails && Installer.errorDetails.length > 0
                        implicitHeight: Math.min(detailsText.contentHeight, 120) + Tokens.spacing.m * 2
                        radius: Tokens.radius.panel
                        color: Tokens.color.control
                        clip: true
                        Flickable {
                            id: detailsFlick
                            anchors.fill: parent
                            anchors.margins: Tokens.spacing.m
                            contentWidth: width
                            contentHeight: detailsText.contentHeight
                            boundsBehavior: Flickable.StopAtBounds
                            clip: true
                            QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
                            TextEdit {
                                id: detailsText
                                width: detailsFlick.width
                                readOnly: true
                                selectByMouse: true
                                wrapMode: TextEdit.Wrap
                                textFormat: TextEdit.PlainText
                                text: Installer.errorDetails
                                color: Tokens.color.textSecondary
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.caption
                                Accessible.role: Accessible.StaticText
                                Accessible.name: i18nc("@info accessible name, %1 technical details", "Details. %1", text)
                            }
                        }
                    }
                    RowLayout {
                        Layout.topMargin: Tokens.spacing.m
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.s
                        DialogButton {
                            id: closeFailedButton
                            objectName: "closeFailed"
                            text: i18nc("@action:button", "Close")
                            highlighted: dialog.primary === closeFailedButton
                            onClicked: dialog.close()
                        }
                        DialogButton {
                            id: retryButton
                            objectName: "retry"
                            visible: Installer.canRetry
                            text: i18nc("@action:button", "Try again")
                            highlighted: dialog.primary === retryButton
                            onClicked: Installer.retry()
                        }
                    }
                }
            }
        }
    }
}
