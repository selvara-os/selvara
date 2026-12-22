/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The question before a Windows program opens for the first time
// (docs/beta1-spec.md 22.2): our icon, our words, Cancel and Open. For a
// program that has a version made for @DISTRO_NAME@ (Twins, ADR-0472) the
// question is that offer instead: install the native version, or use the
// Windows one, with "Don't ask again for this app".
Window {
    id: dialog

    title: i18nc("@title:window", "Windows App")
    flags: Qt.Dialog
    width: 420
    height: column.implicitHeight + Tokens.spacing.xl * 2
    color: Tokens.color.background
    visible: true

    // Bottles is being installed from Flathub: the dialog stays open with
    // its progress; Escape and Cancel stop the download.
    readonly property bool installing: BottlesInstaller.state === "installing"
    readonly property bool asking: !WindowsApp.preparing && !dialog.installing

    Shortcut {
        sequences: [StandardKey.Cancel]
        enabled: !WindowsApp.preparing
        onActivated: dialog.installing ? BottlesInstaller.cancel() : WindowsApp.cancel()
    }

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: Tokens.spacing.xl
        spacing: Tokens.spacing.m

        // The words fade in when the dialog opens and when it changes from
        // the question to "getting ready"; at the lowest animation level
        // the duration is zero.
        NumberAnimation on opacity {
            id: fadeIn
            from: 0
            to: 1
            duration: Tokens.motion.normal
            easing.type: Tokens.motion.easing
        }
        Connections {
            target: WindowsApp
            function onPreparingChanged() {
                fadeIn.restart()
            }
        }

        Kirigami.Icon {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: 64
            implicitHeight: 64
            source: WindowsApp.hasTwin && !WindowsApp.preparing ? "@DISTRO_ID@-store" : "@DISTRO_ID@-windows-app"
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: WindowsApp.preparing ? i18nc("@title", "Getting ready for Windows apps…")
                : dialog.installing ? i18nc("@title", "Installing Bottles…")
                : WindowsApp.hasTwin ? i18nc("@title", "This app has a version made for @DISTRO_NAME@")
                : i18nc("@title", "This is a Windows app. Open it?")
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: WindowsApp.preparing
                ? i18nc("@info", "This happens once and takes a moment.")
                : dialog.installing
                ? i18nc("@info", "Keep this window open until it is finished. You can cancel at any time.")
                : WindowsApp.hasTwin
                ? i18nc("@info %1 is a file name, %2 an app name", "“%1” was made for Windows. %2 also has a version made for @DISTRO_NAME@, and the Store keeps it up to date.", WindowsApp.fileName, WindowsApp.twinName)
                : i18nc("@info %1 is a file name", "“%1” was made for Windows. Many Windows apps work on @DISTRO_NAME@, some do not work as they should.", WindowsApp.fileName)
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }

        // The installation of Bottles: the bar, the percentage, what has been
        // downloaded of how much, and the step.
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.s
            spacing: Tokens.spacing.xs
            visible: dialog.installing

            Controls.ProgressBar {
                id: bar
                Layout.fillWidth: true
                from: 0
                to: 100
                value: Math.max(0, BottlesInstaller.progress)
                indeterminate: BottlesInstaller.progress < 0
                Accessible.name: i18nc("@info accessible name", "Installation progress")
                Accessible.description: BottlesInstaller.progress >= 0 ? i18nc("@info accessible description, %1 is a number of percent", "%1 percent", BottlesInstaller.progress) : i18nc("@info", "Preparing the download…")
            }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: BottlesInstaller.progress >= 0 ? i18nc("@info %1 is a number of percent", "%1%", BottlesInstaller.progress) : i18nc("@info", "Preparing the download…")
                    color: Tokens.color.text
                    font.family: Tokens.font.data
                    font.features: Tokens.font.tabular
                    font.pixelSize: Tokens.font.caption
                    Accessible.ignored: true
                }
                Text {
                    text: BottlesInstaller.sizes
                    visible: text.length > 0
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.data
                    font.features: Tokens.font.tabular
                    font.pixelSize: Tokens.font.caption
                    Accessible.name: text
                }
            }
            Text {
                Layout.fillWidth: true
                text: BottlesInstaller.step
                visible: text.length > 0
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
                Accessible.name: text
            }
            DialogButton {
                Layout.topMargin: Tokens.spacing.s
                focus: dialog.installing
                text: i18nc("@action:button", "Cancel")
                onClicked: BottlesInstaller.cancel()
            }
        }

        Controls.CheckBox {
            id: dontAskAgain
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.spacing.xs
            visible: WindowsApp.hasTwin && dialog.asking
            text: i18nc("@option:check", "Don't ask again for this app")
            Accessible.name: text
        }

        // The offer: the two answers one above the other, the Store first.
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.s
            spacing: Tokens.spacing.s
            visible: WindowsApp.hasTwin && dialog.asking

            DialogButton {
                accent: true
                focus: true
                text: i18nc("@action:button", "Install the @DISTRO_NAME@ version")
                onClicked: WindowsApp.openTwin()
            }
            DialogButton {
                text: i18nc("@action:button", "Use the Windows version anyway")
                onClicked: WindowsApp.useWindowsVersion(dontAskAgain.checked)
            }
        }

        // The reason of a failed installation, in plain words.
        Text {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.xs
            visible: !WindowsApp.hasTwin && dialog.asking && BottlesInstaller.state === "failed"
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: BottlesInstaller.error
            color: Tokens.color.destructiveText
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }

        // Another way for a Windows app that has no version of its own
        // here: Bottles. Installed already (checked each time the dialog
        // opens): "Open with Bottles"; else "Get Bottles", which installs it
        // here; after a failure "Try Again".
        DialogButton {
            Layout.topMargin: Tokens.spacing.s
            visible: !WindowsApp.hasTwin && dialog.asking
            text: BottlesInstaller.state === "installed" ? i18nc("@action:button", "Open with Bottles")
                : BottlesInstaller.state === "failed" ? i18nc("@action:button", "Try Again")
                : i18nc("@action:button", "Get Bottles, made for Windows apps")
            onClicked: BottlesInstaller.state === "installed" ? WindowsApp.openInBottles(BottlesInstaller.openWith(WindowsApp.filePath)) : BottlesInstaller.install()
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.s
            spacing: Tokens.spacing.s
            visible: !WindowsApp.hasTwin && dialog.asking

            DialogButton {
                text: i18nc("@action:button", "Cancel")
                onClicked: WindowsApp.cancel()
            }
            DialogButton {
                accent: true
                focus: true
                text: i18nc("@action:button", "Open")
                onClicked: WindowsApp.open()
            }
        }
    }

    component DialogButton: T.Button {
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
