/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.plasma.private.sessions

import org.@DISTRO_ID@.design

// The confirmation Plasma's session manager shows before logging out,
// restarting or shutting down (ksmserver-logout-greeter, for example after
// Ctrl+Alt+Delete), in the look of the shell's own confirmation dialog
// (ADR-0350). The session manager gives sdtype, spdMethods, maysd,
// canLogout and softwareUpdatePending, and listens to the signals below.
// The texts are the shell's, in its translation domain.
Item {
    id: root

    signal logoutRequested()
    signal haltRequested()
    signal haltUpdateRequested()
    signal suspendRequested(int spdMethod)
    signal rebootRequested()
    signal rebootRequested2(int opt)
    signal rebootUpdateRequested()
    signal cancelRequested()
    signal lockScreenRequested()
    signal cancelSoftwareUpdateRequested()

    property alias backgroundColor: scrim.color

    readonly property string domain: "@DISTRO_ID@-shell"
    readonly property bool showAll: sdtype === ShutdownType.ShutdownTypeDefault
    readonly property string kind: sdtype === ShutdownType.ShutdownTypeReboot ? "restart"
        : sdtype === ShutdownType.ShutdownTypeNone ? "logout" : "shutdown"

    function sleepRequested() {
        root.suspendRequested(spdMethods.SuspendState);
    }
    function run(action) {
        if (action === "restart")
            softwareUpdatePending ? root.rebootUpdateRequested() : root.rebootRequested();
        else if (action === "shutdown")
            softwareUpdatePending ? root.haltUpdateRequested() : root.haltRequested();
        else if (action === "logout")
            root.logoutRequested();
        else if (action === "sleep")
            root.sleepRequested();
    }

    Keys.onEscapePressed: root.cancelRequested()

    // The screen behind goes dark; a click on it cancels.
    Rectangle {
        id: scrim
        anchors.fill: parent
        color: ImageTokens.scrimStrong
        TapHandler {
            onTapped: root.cancelRequested()
        }
    }

    // Born small and blurred, like every dialog (docs/beta1-spec.md 7.3).
    property real progress: 0
    Spring on progress {
        preset: Motion.snappy
        reduced: Spring.Fade
    }
    Component.onCompleted: progress = 1

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - Tokens.spacing.xxl * 2, 380)
        height: column.implicitHeight + Tokens.spacing.xl * 2
        radius: Tokens.radius.panel
        color: Tokens.color.surface1
        border.width: 1
        border.color: Tokens.color.border
        opacity: Math.min(1, Math.max(0, root.progress) / Motion.bornOpaqueAt)
        scale: Motion.reduced ? 1 : Motion.bornScale + (1 - Motion.bornScale) * root.progress
        // Clicks on the card do not cancel.
        TapHandler {}

        ColumnLayout {
            id: column
            anchors.fill: parent
            anchors.margins: Tokens.spacing.xl
            spacing: Tokens.spacing.m

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.kind === "restart" ? i18ndc(root.domain, "@title", "Restart now?")
                    : root.kind === "logout" ? i18ndc(root.domain, "@title", "Log out now?")
                    : i18ndc(root.domain, "@title", "Shut down now?")
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.title
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: i18ndc(root.domain, "@info", "Open applications will be closed. Unsaved work may be lost.")
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }

            // The actions: all of them when the session manager asked for
            // a choice, otherwise the one it asked for; the main one last,
            // in the accent.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.s
                spacing: Tokens.spacing.s

                ChoiceButton {
                    visible: root.showAll && spdMethods.SuspendState
                    text: i18ndc(root.domain, "@action:inmenu", "Sleep")
                    onClicked: root.run("sleep")
                }
                ChoiceButton {
                    visible: root.showAll && canLogout
                    text: i18ndc(root.domain, "@action:button", "Log Out")
                    onClicked: root.run("logout")
                }
                ChoiceButton {
                    visible: root.showAll && maysd
                    text: i18ndc(root.domain, "@action:button", "Restart")
                    onClicked: root.run("restart")
                }
                ChoiceButton {
                    text: i18ndc(root.domain, "@action:button", "Cancel")
                    onClicked: root.cancelRequested()
                }
                ChoiceButton {
                    id: main
                    accent: true
                    focus: true
                    visible: root.kind !== "logout" ? maysd : canLogout
                    text: root.kind === "restart" ? i18ndc(root.domain, "@action:button", "Restart")
                        : root.kind === "logout" ? i18ndc(root.domain, "@action:button", "Log Out")
                        : i18ndc(root.domain, "@action:button", "Shut Down")
                    onClicked: root.run(root.kind)
                }
            }
        }
    }

    // A full-width pill; the main one in the accent.
    component ChoiceButton: T.Button {
        id: button
        property bool accent: false
        Layout.fillWidth: true
        implicitHeight: Tokens.size.fieldHeight + Tokens.spacing.xs
        hoverEnabled: true
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        Accessible.name: text
        contentItem: Text {
            text: button.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: button.accent ? Tokens.color.textOnAccent : Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
        background: Rectangle {
            radius: height / 2
            color: button.accent ? (button.down ? Qt.darker(Tokens.color.accent, 1.1) : Tokens.color.accent)
                : button.down ? Tokens.color.controlPressed : button.hovered ? Tokens.color.controlHover : Tokens.color.control
            border.width: button.visualFocus ? 2 : 0
            border.color: Tokens.color.focusRing
        }
    }
}
