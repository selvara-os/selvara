// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// A rounded list of choices, one selected, used for languages, regions,
// cities and keyboards. Rows show the text in full; long lists scroll.
import QtQuick
import QtQuick.Controls as QQC2

Rectangle {
    id: card
    property alias model: list.model
    property alias currentIndex: list.currentIndex
    property alias list: list
    property string textRole: "label"
    property string accessibleName
    signal activated(int index)

    radius: Style.radiusL
    color: Style.surface
    border.color: Style.border
    clip: true

    ListView {
        id: list
        // The chosen entry starts in the middle of the list, once the list
        // has its size and its rows.
        property bool centred: false
        function centre() {
            if (!centred && height > 0 && count > 0 && currentIndex >= 0) {
                positionViewAtIndex(currentIndex, ListView.Center);
                centred = true;
            }
        }
        onHeightChanged: centre()
        onCountChanged: centre()
        onCurrentIndexChanged: centre()
        anchors.fill: parent
        anchors.margins: 6
        spacing: 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: Style.fast
        keyNavigationEnabled: true
        focus: true
        Accessible.role: Accessible.List
        Accessible.name: card.accessibleName
        QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }

        // The quiet selection of Settings' own lists, not a filled bar.
        highlight: Item {
            width: list.width - 12
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: list.currentItem && list.currentItem.separatorAbove ? 13 : 0
                radius: Style.radiusS + 2
                color: Style.selection
            }
        }
        delegate: QQC2.ItemDelegate {
            id: row
            required property int index
            required property var model
            // A line above the row that starts a new group (the languages
            // after ours), and a note after the text, given by its key in
            // the strings of i18n.js so it follows the language.
            readonly property bool separatorAbove: row.model.separatorAbove === true
            readonly property string note: row.model.note ? Style.tr(row.model.note) + qsTr("") : ""
            width: ListView.view.width - 12
            height: Math.max(36, rowText.implicitHeight + 16) + (separatorAbove ? 13 : 0)
            topInset: separatorAbove ? 13 : 0
            topPadding: separatorAbove ? 13 : 0
            bottomPadding: 0
            background: Rectangle {
                radius: Style.radiusS + 2
                color: row.hovered && !row.ListView.isCurrentItem ? Style.surfaceHover : "transparent"
            }
            Rectangle {
                visible: row.separatorAbove
                x: 6
                y: 6
                width: parent.width - 12
                height: 1
                color: Style.border
            }
            contentItem: Row {
                spacing: 8
                leftPadding: 6
                Text {
                    id: rowText
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, row.availableWidth - 6 - (noteText.visible ? noteText.implicitWidth + 8 : 0))
                    text: row.model[card.textRole] !== undefined ? row.model[card.textRole] : row.model.display
                    color: Style.text
                    font.weight: row.ListView.isCurrentItem ? Font.DemiBold : Font.Normal
                    font.family: Style.font
                    font.pixelSize: Style.body
                    wrapMode: Text.WordWrap
                }
                // The note in its own text, so a name written from right to
                // left keeps it after itself.
                Text {
                    id: noteText
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.note.length > 0
                    text: row.note
                    color: Style.textSecondary
                    font.family: Style.font
                    font.pixelSize: Style.body - 1
                }
            }
            Accessible.name: rowText.text + (row.note.length > 0 ? " " + row.note : "")
            onClicked: {
                list.currentIndex = index;
                card.activated(index);
            }
        }
        Keys.onReturnPressed: card.activated(currentIndex)
    }
}
