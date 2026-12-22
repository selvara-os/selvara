// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Storage: the drives and what uses them, the health of a drive
// when asked, the apps with what they take, and cleanup. The system disk is
// only shown: no action is offered for it.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_storage"
    // The drive whose health is shown below it.
    property string smartDrive: kcm.smart.drive === undefined ? "" : kcm.smart.drive
    // What every app takes together, for the line that opens the list.
    readonly property real appsBytes: kcm.apps.reduce((sum, app) => sum + app.total, 0)

    function sizeText(bytes) {
        const units = ["B", "KiB", "MiB", "GiB", "TiB"]
        let value = bytes
        let unit = 0
        while (value >= 1024 && unit < units.length - 1) {
            value /= 1024
            unit++
        }
        return value.toFixed(unit === 0 || value >= 100 ? 0 : 1) + " " + units[unit]
    }

    Component.onCompleted: kcm.refresh()

    component SmallText: Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }

    SettingsColumn {
        // The result of the last action, or what went wrong, in place.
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
            title: i18ndc(root.domain, "@title:group", "Drives")
            QQC2.BusyIndicator {
                Layout.alignment: Qt.AlignHCenter
                visible: kcm.drives.length === 0 && kcm.scanning
                running: visible
                Accessible.name: i18ndc(root.domain, "@info:progress", "Looking for drives")
            }
            Repeater {
                model: kcm.drives
                delegate: ColumnLayout {
                    id: driveItem
                    required property var modelData
                    readonly property bool smartHere: root.smartDrive === modelData.name
                    readonly property bool busyHere: kcm.busyId === modelData.name
                    readonly property bool anyMounted: modelData.volumes.some(v => v.mounted)
                    Layout.fillWidth: true
                    Layout.margins: Tokens.spacing.l
                    spacing: Tokens.spacing.s
                    Accessible.role: Accessible.Grouping
                    Accessible.name: modelData.title + ", " + root.sizeText(modelData.size)
                        + (modelData.system ? ", " + i18ndc(root.domain, "@info", "System disk, read-only here") : "")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.m
                        Kirigami.Icon {
                            implicitWidth: Tokens.size.icon
                            implicitHeight: Tokens.size.icon
                            source: driveItem.modelData.optical ? "media-optical" : driveItem.modelData.removable ? "drive-removable-media" : "drive-harddisk"
                            Accessible.ignored: true
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.hair
                            Text {
                                Layout.fillWidth: true
                                text: driveItem.modelData.title
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Tokens.color.text
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.label
                                font.weight: Tokens.font.medium
                                Accessible.ignored: true
                            }
                            SmallText {
                                text: (driveItem.modelData.model.length > 0 ? driveItem.modelData.model + " · " : "")
                                    + i18ndc(root.domain, "@info %1 used, %2 total", "%1 used of %2",
                                             root.sizeText(driveItem.modelData.used), root.sizeText(driveItem.modelData.size))
                                    + (driveItem.modelData.system ? " · " + i18ndc(root.domain, "@info", "System disk, read-only here") : "")
                                Accessible.ignored: true
                            }
                        }
                    }
                    // The actions of a drive sit on their own line, right
                    // aligned, so the name of the drive keeps its room.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.s
                        Item {
                            Layout.fillWidth: true
                        }
                        QQC2.Button {
                            visible: !driveItem.modelData.readOnly
                            enabled: driveItem.anyMounted && !driveItem.busyHere
                            text: i18ndc(root.domain, "@action:button", "Open in Files")
                            onClicked: kcm.openVolume(driveItem.modelData.volumes.find(v => v.mounted).mountpoint)
                        }
                        QQC2.Button {
                            visible: !driveItem.modelData.readOnly
                            enabled: driveItem.anyMounted && !driveItem.busyHere
                            text: i18ndc(root.domain, "@action:button", "Disconnect")
                            onClicked: kcm.unmount(driveItem.modelData.name)
                        }
                        QQC2.Button {
                            visible: !driveItem.modelData.readOnly
                            enabled: !driveItem.busyHere
                            text: driveItem.modelData.optical ? i18ndc(root.domain, "@action:button", "Eject") : i18ndc(root.domain, "@action:button", "Safely remove")
                            onClicked: kcm.eject(driveItem.modelData.name)
                        }
                        QQC2.Button {
                            visible: !driveItem.modelData.readOnly && !driveItem.modelData.optical
                            enabled: !driveItem.busyHere && driveItem.modelData.volumes.length > 0
                            text: i18ndc(root.domain, "@action:button", "Format…")
                            Accessible.name: i18ndc(root.domain, "@action accessible name %1 is the name of a drive", "Format %1", driveItem.modelData.title)
                            onClicked: formatDialog.openFor(driveItem.modelData)
                        }
                        QQC2.Button {
                            text: driveItem.smartHere ? i18ndc(root.domain, "@action:button", "Hide details") : i18ndc(root.domain, "@action:button", "Details")
                            enabled: !driveItem.modelData.optical
                            onClicked: driveItem.smartHere ? kcm.clearSmart() : kcm.checkHealth(driveItem.modelData.name)
                        }
                    }
                    DriveUsageBar {
                        Layout.fillWidth: true
                        share: driveItem.modelData.size > 0 ? driveItem.modelData.used / driveItem.modelData.size : 0
                        description: i18ndc(root.domain, "@info %1 free of %2", "%1 free of %2",
                                            root.sizeText(driveItem.modelData.size - driveItem.modelData.used),
                                            root.sizeText(driveItem.modelData.size))
                    }
                    QQC2.BusyIndicator {
                        visible: driveItem.busyHere || (driveItem.smartHere && kcm.smart.state === "running")
                        running: visible
                        implicitHeight: Kirigami.Units.iconSizes.small
                        implicitWidth: implicitHeight
                        Accessible.name: i18ndc(root.domain, "@info:progress", "Working")
                    }
                    // The volumes of the drive.
                    Repeater {
                        model: driveItem.smartHere ? driveItem.modelData.volumes : []
                        delegate: SmallText {
                            required property var modelData
                            text: modelData.label + " · " + modelData.fstype + " · " + root.sizeText(modelData.size)
                                + (modelData.mounted ? " · " + modelData.mountpoint : " · " + i18ndc(root.domain, "@info", "not in use"))
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: driveItem.smartHere && kcm.smart.state !== "running" && kcm.smart.text !== undefined
                        text: kcm.smart.text === undefined ? "" : kcm.smart.text
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: kcm.smart.state === "bad" ? Tokens.color.destructiveText : Tokens.color.text
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "What uses the space on the system disk")
            footer: i18ndc(root.domain, "@info", "Sizes are worked out in the background and may take a little while.")
            QQC2.BusyIndicator {
                Layout.alignment: Qt.AlignHCenter
                visible: kcm.categories.length === 0 && kcm.scanning
                running: visible
                Accessible.name: i18ndc(root.domain, "@info:progress", "Working out sizes")
            }
            Repeater {
                model: kcm.categories
                delegate: RowLayout {
                    id: categoryRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.spacing.l
                    Layout.rightMargin: Tokens.spacing.l
                    Layout.topMargin: Tokens.spacing.s
                    Layout.bottomMargin: Tokens.spacing.s
                    spacing: Tokens.spacing.m
                    Accessible.role: Accessible.ListItem
                    Accessible.name: modelData.name + ", " + modelData.text
                    Text {
                        Layout.preferredWidth: 110
                        text: categoryRow.modelData.name
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        Accessible.ignored: true
                    }
                    DriveUsageBar {
                        Layout.fillWidth: true
                        share: categoryRow.modelData.share
                        description: categoryRow.modelData.name + ": " + categoryRow.modelData.text
                    }
                    Text {
                        Layout.preferredWidth: 90
                        text: categoryRow.modelData.text
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignRight
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                        Accessible.ignored: true
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Cleanup")
            Repeater {
                model: kcm.cleanup
                delegate: SettingsRow {
                    required property var modelData
                    text: modelData.name + " · " + modelData.text
                    description: modelData.detail
                    QQC2.Button {
                        enabled: modelData.bytes > 0
                        text: modelData.action
                        onClicked: modelData.id === "trash" ? kcm.emptyTrash() : kcm.clearUserCaches()
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Apps")
            footer: i18ndc(root.domain, "@info", "Each size includes the app itself, its data and its cache. In the list you can search the apps of this computer, clear a cache, or remove an app.")
            SettingsRow {
                text: appsPanel.summary(kcm.apps.length, root.appsBytes)
                description: kcm.apps.length === 0 && kcm.appsLoading
                             ? i18ndc(root.domain, "@info", "Reading the apps…")
                             : i18ndc(root.domain, "@info", "The largest first, with what each one takes and what can be done with it.")
                QQC2.Button {
                    enabled: kcm.apps.length > 0
                    text: i18ndc(root.domain, "@action:button", "Show all apps")
                    Accessible.name: i18ndc(root.domain, "@action accessible name", "Show all apps")
                    onClicked: appsPanel.open()
                }
            }
        }
    }

    // Every app of this computer, the largest first, with what can be done
    // with each one.
    AppsPanel {
        id: appsPanel
    }

    // The question before a drive is erased. It is never opened for a disk
    // the system needs: the page shows no such button.
    FormatDialog {
        id: formatDialog
    }
}
