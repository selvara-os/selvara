// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// Settings > Storage > Format: the one question before a drive is erased.
// It names the drive by its model and its size, says in plain words that
// every file on it goes, lists the parts that will be emptied, and lets the
// person choose what the drive will hold afterwards. Nothing happens until
// the last button is pressed; the page itself refuses the system disk.
Kirigami.Dialog {
    id: dialog

    readonly property string domain: "kcm_@DISTRO_ID@_storage"
    // The drive the question is about, as the page lists it.
    property var drive: ({})
    // What the drive will hold: an empty drive of its own on this computer,
    // or one that Windows and macOS read too.
    readonly property var types: ["exfat", "ext4"]
    property string type: "exfat"

    function openFor(info) {
        dialog.drive = info;
        dialog.type = "exfat";
        dialog.open();
    }

    title: i18ndc(dialog.domain, "@title:window %1 is the name of a drive", "Format %1?", dialog.drive.title === undefined ? "" : dialog.drive.title)
    preferredWidth: Kirigami.Units.gridUnit * 30
    standardButtons: Kirigami.Dialog.NoButton
    customFooterActions: [
        Kirigami.Action {
            text: i18ndc(dialog.domain, "@action:button", "Erase and format")
            icon.name: "edit-delete"
            onTriggered: {
                const name = dialog.drive.name;
                const chosen = dialog.type;
                dialog.close();
                kcm.formatDrive(name, chosen);
            }
        },
        Kirigami.Action {
            text: i18ndc(dialog.domain, "@action:button", "Cancel")
            icon.name: "dialog-cancel"
            onTriggered: dialog.close()
        }
    ]

    ColumnLayout {
        spacing: Tokens.spacing.m

        // The drive itself, by the name on its label and its size, with what
        // happens to it.
        Text {
            Layout.fillWidth: true
            text: i18ndc(dialog.domain, "@info %1 is the drive's model, %2 its size", "%1, %2. Every file on this drive will be deleted, and it will be empty when it is done. This cannot be undone.",
                         dialog.drive.title === undefined ? "" : dialog.drive.title,
                         dialog.drive.size === undefined ? "" : kcm.formatSize(dialog.drive.size))
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }

        // What is erased: the parts of the drive, as the computer names them.
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.hair
            Repeater {
                model: dialog.drive.volumes === undefined ? [] : dialog.drive.volumes
                delegate: Text {
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData.name + " · " + modelData.fstype + " · " + kcm.formatSize(modelData.size)
                        + (modelData.mounted ? " · " + modelData.mountpoint : "")
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    Accessible.ignored: true
                }
            }
        }

        SettingsRow {
            Layout.fillWidth: true
            text: i18ndc(dialog.domain, "@label", "It will hold")
            SegmentedControl {
                model: [i18ndc(dialog.domain, "@item:inlistbox format file system", "exFAT"),
                        i18ndc(dialog.domain, "@item:inlistbox format file system", "ext4")]
                currentIndex: Math.max(0, dialog.types.indexOf(dialog.type))
                accessibleName: i18ndc(dialog.domain, "@label accessible name", "File system the drive will hold")
                onActivated: index => dialog.type = dialog.types[index]
            }
        }

        Text {
            Layout.fillWidth: true
            text: dialog.type === "exfat"
                  ? i18ndc(dialog.domain, "@info", "Windows, macOS and this computer all read exFAT.")
                  : i18ndc(dialog.domain, "@info", "ext4 keeps the files together with what this computer needs: owners and permissions. Windows cannot read it.")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
    }
}
