// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Users: the person who is signed in: name, picture, password,
// account type and automatic login. Other accounts are not listed here.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_users"

    Component.onCompleted: kcm.refresh()

    SettingsColumn {
        // The result of the last change, or what went wrong, in place.
        Text {
            Layout.fillWidth: true
            visible: kcm.message.length > 0
            text: kcm.message
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: kcm.messageIsError ? Tokens.color.destructiveText : Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.label
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }

        SettingsGroup {
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: Tokens.spacing.l
                spacing: Tokens.spacing.l

                // The picture is a button: it opens the choice.
                QQC2.AbstractButton {
                    id: pictureButton
                    implicitWidth: 88
                    implicitHeight: 88
                    hoverEnabled: true
                    Accessible.role: Accessible.Button
                    Accessible.name: i18ndc(root.domain, "@action:button accessible name", "Change picture")
                    onClicked: picker.open()
                    contentItem: Avatar {
                        source: kcm.pictureUrl
                        initial: kcm.initial
                        colorA: kcm.colorA
                        colorB: kcm.colorB
                    }
                    background: Rectangle {
                        radius: width / 2
                        color: "transparent"
                        border.width: pictureButton.visualFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.xs
                    Text {
                        text: i18ndc(root.domain, "@label", "Name")
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                        Accessible.ignored: true
                    }
                    QQC2.TextField {
                        id: nameField
                        Layout.fillWidth: true
                        text: kcm.realName
                        maximumLength: 128
                        Accessible.name: i18ndc(root.domain, "@label accessible name", "Your name")
                        onAccepted: kcm.saveRealName(text)
                        onEditingFinished: kcm.saveRealName(text)
                    }
                    Text {
                        Layout.fillWidth: true
                        text: i18ndc(root.domain, "@info %1 is the login name", "Account name: %1", kcm.userName)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text
                    }
                }

                QQC2.Button {
                    Layout.alignment: Qt.AlignTop
                    text: i18ndc(root.domain, "@action:button", "Change Picture…")
                    onClicked: picker.open()
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Account")

            SettingsRow {
                text: i18ndc(root.domain, "@label", "Password")
                description: i18ndc(root.domain, "@info", "You need your current password to set a new one.")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Change Password…")
                    onClicked: passwordDialog.open()
                }
            }

            SettingsRow {
                text: i18ndc(root.domain, "@label", "Account type")
                description: kcm.canChangeType || !kcm.administrator
                    ? i18ndc(root.domain, "@info", "Administrators can install apps and change settings for everyone who uses this computer.")
                    : i18ndc(root.domain, "@info", "You are the only administrator, so your account cannot become a standard one.")
                SegmentedControl {
                    accessibleName: i18ndc(root.domain, "@label accessible name", "Account type")
                    model: [i18ndc(root.domain, "@option:radio", "Standard"), i18ndc(root.domain, "@option:radio", "Administrator")]
                    currentIndex: kcm.administrator ? 1 : 0
                    enabled: kcm.canChangeType && !kcm.busy
                    onActivated: index => kcm.setAdministrator(index === 1)
                }
            }

            SettingsRow {
                text: i18ndc(root.domain, "@label", "Use this computer without a password")
                description: i18ndc(root.domain, "@info", "Signs you in when the computer starts and never asks for your password on the lock screen or after sleep. You will still be asked for your password to install apps or change system settings.")
                    + (kcm.diskEncrypted ? " " + i18ndc(root.domain, "@info", "The disk is encrypted, so its passphrase is still asked when the computer starts.") : "")
                QQC2.Switch {
                    id: noPasswordSwitch
                    checked: kcm.noPassword
                    enabled: !kcm.busy
                    Accessible.name: i18ndc(root.domain, "@label accessible name", "Use this computer without a password")
                    onToggled: {
                        if (checked) {
                            noPasswordPrompt.open();
                        } else {
                            kcm.setNoPassword(false);
                        }
                    }
                }
            }

            SettingsRow {
                text: i18ndc(root.domain, "@label", "Log in automatically")
                description: i18ndc(root.domain, "@info", "Skips the password when the computer starts. Anyone who turns it on can use your files, so only use it on a computer that stays with you.")
                QQC2.Switch {
                    checked: kcm.autoLogin
                    enabled: !kcm.busy && !kcm.noPassword
                    Accessible.name: i18ndc(root.domain, "@label accessible name", "Log in automatically")
                    onToggled: kcm.setAutoLogin(checked)
                }
            }
        }
    }

    AvatarPicker {
        id: picker
        onPhotoRequested: photoDialog.open()
    }

    Kirigami.PromptDialog {
        id: noPasswordPrompt
        title: i18ndc(root.domain, "@title:window", "Use This Computer Without a Password?")
        subtitle: i18ndc(root.domain, "@info", "Anyone who has this computer will be able to use it and see your files. Turn this on only if the computer stays with you.")
            + (kcm.diskEncrypted ? " " + i18ndc(root.domain, "@info", "The disk is encrypted, so its passphrase is still asked when the computer starts.") : "")
        standardButtons: Kirigami.Dialog.NoButton
        // A closed or cancelled question leaves the switch as the setting is.
        onClosed: noPasswordSwitch.checked = Qt.binding(() => kcm.noPassword)
        customFooterActions: [
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Turn On")
                icon.name: "dialog-ok"
                onTriggered: {
                    noPasswordPrompt.close();
                    kcm.setNoPassword(true);
                }
            },
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Cancel")
                icon.name: "dialog-cancel"
                onTriggered: noPasswordPrompt.close()
            }
        ]
    }

    FileDialog {
        id: photoDialog
        title: i18ndc(root.domain, "@title:window", "Choose a Photo")
        fileMode: FileDialog.OpenFile
        nameFilters: [i18ndc(root.domain, "@item:inlistbox file type filter", "Images (*.png *.jpg *.jpeg *.webp)")]
        onAccepted: kcm.choosePhoto(selectedFile)
    }

    Kirigami.Dialog {
        id: passwordDialog
        title: i18ndc(root.domain, "@title:window", "Change Password")
        preferredWidth: Kirigami.Units.gridUnit * 22
        standardButtons: Kirigami.Dialog.NoButton
        readonly property bool mismatch: newField.text.length > 0 && repeatField.text.length > 0 && newField.text !== repeatField.text
        readonly property bool ready: currentField.text.length > 0 && newField.text.length > 0 && !mismatch && !kcm.busy
        function submit() {
            if (ready)
                kcm.changePassword(currentField.text, newField.text);
        }
        function clear() {
            currentField.text = "";
            newField.text = "";
            repeatField.text = "";
        }
        onOpened: {
            clear();
            currentField.forceActiveFocus();
        }
        onClosed: clear()
        customFooterActions: [
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Change Password")
                icon.name: "dialog-ok"
                enabled: passwordDialog.ready
                onTriggered: passwordDialog.submit()
            },
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Cancel")
                icon.name: "dialog-cancel"
                onTriggered: passwordDialog.close()
            }
        ]

        Connections {
            target: kcm
            function onPasswordFinished(changed) {
                if (changed) {
                    passwordDialog.close();
                } else {
                    passwordDialog.clear();
                    currentField.forceActiveFocus();
                }
            }
        }

        ColumnLayout {
            spacing: Tokens.spacing.m
            Text {
                Layout.fillWidth: true
                visible: kcm.messageIsError && kcm.message.length > 0
                text: kcm.message
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.destructiveText
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.label
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
            QQC2.TextField {
                id: currentField
                Layout.fillWidth: true
                echoMode: TextInput.Password
                placeholderText: i18ndc(root.domain, "@info:placeholder", "Current password")
                Accessible.name: i18ndc(root.domain, "@label accessible name", "Current password")
                KeyNavigation.tab: newField
                onAccepted: newField.forceActiveFocus()
            }
            QQC2.TextField {
                id: newField
                Layout.fillWidth: true
                echoMode: TextInput.Password
                placeholderText: i18ndc(root.domain, "@info:placeholder", "New password")
                Accessible.name: i18ndc(root.domain, "@label accessible name", "New password")
                KeyNavigation.tab: repeatField
                onAccepted: repeatField.forceActiveFocus()
            }
            QQC2.TextField {
                id: repeatField
                Layout.fillWidth: true
                echoMode: TextInput.Password
                placeholderText: i18ndc(root.domain, "@info:placeholder", "Type the new password again")
                Accessible.name: i18ndc(root.domain, "@label accessible name", "New password, again")
                onAccepted: passwordDialog.submit()
            }
            Text {
                Layout.fillWidth: true
                visible: passwordDialog.mismatch
                text: i18ndc(root.domain, "@info", "The two new passwords are not the same.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.destructiveText
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }
    }
}
