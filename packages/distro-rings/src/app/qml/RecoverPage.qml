// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import Qt.labs.folderlistmodel

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// Recover Files (ADR-0465): the system files of a ring, read-only. A file
// or folder is copied out ("Recovered from Rings" in the home folder unless
// another folder is chosen); an existing item is never replaced without
// asking, and a replaced one goes to the Trash.
Item {
    id: page

    property var ring: null
    property Texts texts
    // The folder shown, inside the ring.
    property string folder: ringFiles.root
    property string destination: ringFiles.defaultDestination(i18nc("@info the name of a folder in the home folder", "Recovered from Rings"))
    property string selectedPath: ""
    property bool selectedIsDir: false
    property string message: ""

    signal back()

    readonly property string shownPath: folder.length > ringFiles.root.length ? folder.substring(ringFiles.root.length) : "/"
    readonly property string suffix: ring ? i18nc("@info added to the name of a recovered file, %1 is a date", "from the ring of %1", ring.time.toLocaleDateString(Qt.locale(), Locale.ShortFormat)) : ""

    function startCopy(mode) {
        message = "";
        ringFiles.copy(selectedPath, destination, mode, suffix);
    }
    function copySelected() {
        if (selectedPath.length === 0)
            return;
        if (ringFiles.conflict(selectedPath, destination).length > 0)
            conflictDialog.open();
        else
            startCopy("new");
    }

    Connections {
        target: ringFiles
        function onCopied(files, skipped, target, error) {
            if (error === "trash")
                page.message = i18nc("@info", "The item already there could not be moved to the Trash, so nothing was copied.");
            else if (error === "exists")
                page.message = i18nc("@info", "An item with this name is already there. Nothing was copied.");
            else if (error.length > 0)
                page.message = i18nc("@info", "The copy could not be written there. Choose another folder.");
            else if (skipped > 0)
                page.message = i18ncp("@info %1 is a number of files", "Copied. %1 file only the system can read was left out.", "Copied. %1 files only the system can read were left out.", skipped);
            else
                page.message = i18nc("@info", "Copied.");
            if (error.length === 0)
                page.lastCopy = target;
        }
    }
    property string lastCopy: ""

    FolderListModel {
        id: model
        folder: page.folder.length > 0 ? "file://" + page.folder : ""
        showDirsFirst: true
        showHidden: true
        showDotAndDotDot: false
        sortCaseSensitive: false
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        spacing: Tokens.spacing.m

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s
            QQC2.Button {
                icon.name: "go-previous-symbolic"
                text: i18nc("@action:button back to the list of rings", "Rings")
                onClicked: page.back()
            }
            Text {
                Layout.fillWidth: true
                text: page.ring ? i18nc("@title %1 is a date and time", "Files of the ring of %1", page.texts.when(page.ring.time)) : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.headline
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
        }

        Text {
            Layout.fillWidth: true
            text: i18nc("@info", "Rings hold the system's files, read-only. Your home folder is not part of them.")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.footnote
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s
            QQC2.Button {
                icon.name: "go-up-symbolic"
                enabled: page.folder !== ringFiles.root
                text: i18nc("@action:button", "Up")
                onClicked: {
                    page.folder = page.folder.substring(0, page.folder.lastIndexOf("/"));
                    page.selectedPath = "";
                }
            }
            Text {
                Layout.fillWidth: true
                text: page.shownPath
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                color: Tokens.color.textSecondary
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.label
                Accessible.role: Accessible.StaticText
                Accessible.name: i18nc("@info accessible %1 is a folder", "Folder %1", text)
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Tokens.radius.panel
            color: Tokens.color.surface1
            border.width: 1
            border.color: Tokens.color.border
            clip: true

            ListView {
                id: list
                anchors.fill: parent
                anchors.margins: Tokens.spacing.xs
                model: model
                focus: true
                activeFocusOnTab: true
                keyNavigationEnabled: true
                currentIndex: -1
                Accessible.role: Accessible.List
                Accessible.name: i18nc("@label accessible", "Files of the ring")
                QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
                onCurrentIndexChanged: {
                    const item = currentItem;
                    if (item) {
                        page.selectedPath = item.path;
                        page.selectedIsDir = item.isDir;
                    }
                }
                Keys.onReturnPressed: if (currentItem) currentItem.enter()

                delegate: Rectangle {
                    id: row
                    required property int index
                    required property string fileName
                    required property string filePath
                    required property bool fileIsDir
                    required property var fileSize
                    required property var fileModified
                    readonly property string path: filePath
                    readonly property bool isDir: fileIsDir
                    readonly property bool canRead: ringFiles.readable(filePath)
                    function enter() {
                        if (fileIsDir && canRead) {
                            page.folder = filePath;
                            page.selectedPath = "";
                            list.currentIndex = -1;
                        }
                    }
                    width: ListView.view.width
                    height: Tokens.spacing.rowCompact
                    radius: Tokens.radius.row
                    color: ListView.isCurrentItem ? Tokens.color.selectionTint : area.containsMouse ? Tokens.color.controlHover : "transparent"
                    Accessible.role: Accessible.ListItem
                    Accessible.name: canRead ? fileName : i18nc("@info accessible %1 is a file name", "%1, only the system can read it", fileName)
                    Accessible.selected: ListView.isCurrentItem

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Tokens.spacing.s
                        anchors.rightMargin: Tokens.spacing.s
                        spacing: Tokens.spacing.s
                        Kirigami.Icon {
                            Layout.preferredWidth: Tokens.size.iconSmall
                            Layout.preferredHeight: Tokens.size.iconSmall
                            source: row.fileIsDir ? "folder" : "text-x-generic"
                            opacity: row.canRead ? 1 : 0.45
                        }
                        Text {
                            Layout.fillWidth: true
                            text: row.fileName
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                            color: row.canRead ? Tokens.color.text : Tokens.color.textTertiary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.body
                        }
                        Text {
                            visible: !row.canRead
                            text: i18nc("@info", "Only the system can read this")
                            textFormat: Text.PlainText
                            color: Tokens.color.textTertiary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.caption
                        }
                        Text {
                            visible: row.canRead && !row.fileIsDir
                            text: Qt.locale().formattedDataSize(row.fileSize)
                            textFormat: Text.PlainText
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.caption
                        }
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        Accessible.name: row.fileName
                        onClicked: {
                            list.currentIndex = row.index;
                            list.forceActiveFocus();
                        }
                        onDoubleClicked: row.enter()
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            visible: page.message.length > 0
            text: page.message
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
            Accessible.role: Accessible.AlertMessage
            Accessible.name: text
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s
            Text {
                Layout.fillWidth: true
                text: i18nc("@info %1 is a folder", "Copies go to %1", page.destination)
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.footnote
            }
            QQC2.Button {
                text: i18nc("@action:button", "Change Folder…")
                onClicked: folderDialog.open()
            }
            QQC2.Button {
                visible: page.lastCopy.length > 0
                text: i18nc("@action:button", "Show Copy")
                onClicked: ringFiles.showFolder(page.lastCopy)
            }
            QQC2.Button {
                highlighted: true
                enabled: page.selectedPath.length > 0 && ringFiles.readable(page.selectedPath) && !ringFiles.copying
                text: ringFiles.copying ? i18nc("@action:button", "Copying…") : i18nc("@action:button", "Copy Out")
                onClicked: page.copySelected()
            }
        }
    }

    FolderDialog {
        id: folderDialog
        title: i18nc("@title:window", "Where to Put the Copies")
        currentFolder: "file://" + page.destination
        onAccepted: page.destination = ringFiles.toLocalFile(selectedFolder)
    }

    QQC2.Dialog {
        id: conflictDialog
        anchors.centerIn: parent
        // A fixed width: wrapped text inside cannot size the dialog.
        width: Math.min(page.width - 2 * Tokens.spacing.xl, 480)
        modal: true
        title: i18nc("@title:window", "Already There")
        contentItem: ColumnLayout {
            Text {
                Layout.fillWidth: true
                text: i18nc("@info %1 is a file or folder name, %2 a folder", "“%1” is already in %2. Keep both, or replace it? A replaced item goes to the Trash.",
                            page.selectedPath.substring(page.selectedPath.lastIndexOf("/") + 1), page.destination)
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
        }
        footer: QQC2.DialogButtonBox {
            QQC2.Button {
                text: i18nc("@action:button", "Cancel")
                QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.RejectRole
            }
            QQC2.Button {
                text: i18nc("@action:button", "Replace")
                onClicked: {
                    conflictDialog.close();
                    page.startCopy("replace");
                }
            }
            QQC2.Button {
                highlighted: true
                text: i18nc("@action:button", "Keep Both")
                onClicked: {
                    conflictDialog.close();
                    page.startCopy("keep-both");
                }
            }
        }
    }
}
