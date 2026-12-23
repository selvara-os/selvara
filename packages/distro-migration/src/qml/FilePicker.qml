// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// The files of the other system as a tree: folders open on request, every
// file and folder has a check box (partly checked when only a part of a
// folder is chosen) and its size, and what is chosen is added up at the
// bottom against the free space on this computer.
ColumnLayout {
    id: picker

    readonly property var model: backend.picker
    spacing: Tokens.spacing.s

    // The free space is read again whenever the picker opens.
    Component.onCompleted: picker.model.refreshFree()
    onVisibleChanged: if (visible) picker.model.refreshFree()

    Text {
        Layout.fillWidth: true
        text: i18nc("@title:group", "Files")
        color: Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.headline
        font.weight: Tokens.font.semibold
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.s
        SearchField {
            id: search
            Layout.fillWidth: true
            placeholderText: i18nc("@info:placeholder", "Search files and folders")
            Accessible.name: i18nc("@label accessible name", "Search files and folders")
            onTextChanged: {
                picker.model.query = text
                // Clearing the search shows the whole tree again, from the top.
                if (text === "") {
                    list.positionViewAtBeginning()
                    list.currentIndex = 0
                }
            }
        }
        SegmentedControl {
            model: [i18nc("@option sort by name", "Name"), i18nc("@option sort by size", "Size")]
            currentIndex: picker.model.sortBy === "size" ? 1 : 0
            accessibleName: i18nc("@label accessible name", "Sort by")
            onActivated: index => picker.model.sortBy = index === 1 ? "size" : "name"
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 340
        radius: Tokens.radius.panel
        color: Tokens.color.surface1
        border.width: 1
        border.color: list.activeFocus ? Tokens.color.focusRing : Tokens.color.border
        clip: true

        ListView {
            id: list
            anchors.fill: parent
            anchors.margins: 1
            model: picker.model
            clip: true
            activeFocusOnTab: true
            keyNavigationEnabled: true
            currentIndex: 0
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true
            QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
            Accessible.role: Accessible.Tree
            Accessible.name: i18nc("@label accessible name", "Files to bring")

            Keys.onSpacePressed: picker.model.toggle(currentIndex)
            Keys.onRightPressed: if (picker.model.query === "") picker.model.setExpanded(currentIndex, true)
            Keys.onLeftPressed: if (picker.model.query === "") picker.model.setExpanded(currentIndex, false)

            delegate: Rectangle {
                id: row
                required property int index
                required property string name
                required property string path
                required property bool isDir
                required property int depth
                required property double bytes
                required property int files
                required property int checkState
                required property bool expanded
                required property bool loading
                required property string where

                width: ListView.view.width
                height: Tokens.size.rowHeight
                radius: Tokens.radius.row
                color: ListView.isCurrentItem && list.activeFocus ? Tokens.color.selectionTint : hover.hovered ? Tokens.color.control : "transparent"

                readonly property string sizeLabel: bytes >= 0 ? backend.sizeText(bytes) : i18nc("@info size not known yet", "…")
                Accessible.role: Accessible.CheckBox
                Accessible.name: name + ", " + (isDir ? i18nc("@info accessible", "folder") : i18nc("@info accessible", "file")) + ", " + sizeLabel
                Accessible.checkable: true
                Accessible.checked: checkState === Qt.Checked
                Accessible.checkStateMixed: checkState === Qt.PartiallyChecked
                Accessible.onToggleAction: picker.model.toggle(index)

                HoverHandler { id: hover }
                TapHandler {
                    onTapped: list.currentIndex = row.index
                    onDoubleTapped: if (row.isDir && picker.model.query === "") picker.model.toggleExpanded(row.index)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.spacing.s + row.depth * Tokens.size.icon
                    anchors.rightMargin: Tokens.spacing.m
                    spacing: Tokens.spacing.s

                    Item {
                        Layout.preferredWidth: Tokens.size.iconSmall
                        Layout.preferredHeight: Tokens.size.iconSmall
                        // Opens or closes the folder; also what a screen reader presses.
                        Accessible.role: Accessible.Button
                        Accessible.ignored: !(row.isDir && picker.model.query === "")
                        Accessible.name: row.expanded ? i18nc("@action:button accessible name, %1 is a folder", "Close %1", row.name)
                                                      : i18nc("@action:button accessible name, %1 is a folder", "Open %1", row.name)
                        Accessible.onPressAction: { list.currentIndex = row.index; picker.model.toggleExpanded(row.index); }
                        Kirigami.Icon {
                            anchors.fill: parent
                            visible: row.isDir && picker.model.query === ""
                            source: "go-next-symbolic"
                            isMask: true
                            color: Tokens.color.textSecondary
                            rotation: row.expanded ? 90 : 0
                            opacity: row.loading ? 0.4 : 1
                            Behavior on rotation { NumberAnimation { duration: Tokens.motion.fast; easing.type: Easing.OutCubic } }
                            Accessible.ignored: true
                        }
                        TapHandler {
                            enabled: row.isDir && picker.model.query === ""
                            onTapped: { list.currentIndex = row.index; picker.model.toggleExpanded(row.index); }
                        }
                    }
                    QQC2.CheckBox {
                        id: box
                        focusPolicy: Qt.NoFocus
                        tristate: true
                        nextCheckState: function() { return row.checkState === Qt.Checked ? Qt.Unchecked : Qt.Checked; }
                        // "clicked" and not "toggled": a box with its own nextCheckState does not
                        // always say toggled, and then the click never reached the model.
                        onClicked: {
                            list.currentIndex = row.index;
                            picker.model.toggle(row.index);
                            // The box shows what the model holds, whatever the click did to it.
                            box.checkState = row.checkState;
                        }
                        Accessible.ignored: true
                        // A click sets the box by itself and ends a plain binding; this one
                        // keeps the box in step with the model (Clear, a new system, a reused row).
                        Binding {
                            target: box
                            property: "checkState"
                            value: row.checkState
                        }
                    }
                    Kirigami.Icon {
                        Layout.preferredWidth: Tokens.size.icon
                        Layout.preferredHeight: Tokens.size.icon
                        source: row.isDir ? "folder" : "text-x-generic"
                        Accessible.ignored: true
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: row.name
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                            color: Tokens.color.text
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.label
                            Accessible.ignored: true
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: row.where.length > 0
                            text: row.where
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.caption
                            Accessible.ignored: true
                        }
                    }
                    Text {
                        text: row.isDir && row.files >= 0 && row.bytes >= 0 ? i18ncp("@info number of files in a folder", "%1 file", "%1 files", row.files) : ""
                        visible: text.length > 0
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                        Accessible.ignored: true
                    }
                    Text {
                        Layout.minimumWidth: 64
                        horizontalAlignment: Text.AlignRight
                        text: row.sizeLabel
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.label
                        Accessible.ignored: true
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                visible: list.count === 0
                text: picker.model.searching ? i18nc("@info", "Searching…") : picker.model.query !== "" ? i18nc("@info", "Nothing found.") : i18nc("@info", "No files found in this account.")
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
        }
    }

    Text {
        Layout.fillWidth: true
        visible: picker.model.limited
        wrapMode: Text.WordWrap
        text: i18nc("@info", "Only the first matches are shown. Type more of the name to narrow them down.")
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.s
        Text {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: picker.model.selectedCount === 0 ? i18nc("@info", "Nothing is chosen. Tick the files and folders you want to bring.")
                  : picker.model.calculating ? i18nc("@info", "Adding up the sizes…")
                  : i18nc("@info, %1 and %2 are sizes", "Chosen: %1. Free on this computer: %2.", backend.sizeText(picker.model.selectedBytes), backend.sizeText(picker.model.freeBytes))
            color: Tokens.color.text
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
        QQC2.Button {
            text: i18nc("@action:button every file and folder", "Choose Everything")
            visible: picker.model.selectedCount === 0 && list.count > 0
            onClicked: picker.model.selectAll()
        }
        QQC2.Button {
            text: i18nc("@action:button", "Clear")
            visible: picker.model.selectedCount > 0
            onClicked: picker.model.clearSelection()
        }
    }
    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        visible: picker.model.selectedCount > 0 && !picker.model.calculating && !picker.model.enough
        wrapMode: Text.WordWrap
        text: i18nc("@info, %1 and %2 are sizes", "There is not enough free space on this computer for this: %1 are needed and %2 are free. Choose fewer files, or free some space.",
                    backend.sizeText(picker.model.selectedBytes), backend.sizeText(picker.model.freeBytes))
        color: Tokens.color.destructiveText
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.body
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }
}
