// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// Page thumbnails: drag one to move it, right-click to rotate or remove.
Item {
    id: sidebar

    Glass {
        anchors.fill: parent
        radius: 0
        highlight: false
        fill: Qt.alpha(Tokens.glass.surface, Tokens.glass.opacity(Tokens.glass.windowPane))
    }
    Rectangle {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 1
        color: Tokens.color.separator
    }

    ListView {
        id: thumbs
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing
        clip: true
        spacing: Kirigami.Units.smallSpacing
        model: preview.kind === "pdf" ? preview.pageCount : 0
        QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
        Accessible.role: Accessible.List
        Accessible.name: i18nc("@info:whatsthis", "Pages")

        delegate: Item {
            id: thumb
            required property int index
            readonly property size pageSize: preview.pageSizes[index] || Qt.size(595, 842)
            width: thumbs.width - 8
            height: column.implicitHeight + 8

            DropArea {
                anchors.fill: parent
                keys: ["page"]
                onDropped: function(drop) { preview.movePage(drop.source.pageIndex, thumb.index); }
            }

            ColumnLayout {
                id: column
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2
                Rectangle {
                    id: card
                    property int pageIndex: thumb.index
                    Layout.alignment: Qt.AlignHCenter
                    width: Math.min(thumb.width - 16, 130)
                    height: width * thumb.pageSize.height / thumb.pageSize.width
                    color: "white"
                    border.color: dragArea.drag.active ? Tokens.color.accent : Qt.rgba(0, 0, 0, 0.2)
                    border.width: dragArea.drag.active ? 2 : 1
                    Drag.active: dragArea.drag.active
                    Drag.keys: ["page"]
                    Drag.source: card
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2
                    Accessible.role: Accessible.Graphic
                    Accessible.name: i18nc("@info:whatsthis a page of the PDF", "Page %1", thumb.index + 1)
                    Image {
                        anchors.fill: parent
                        anchors.margins: 1
                        source: "image://preview/page/" + thumb.index + "/" + preview.revision
                        sourceSize.width: 260
                        asynchronous: true
                        cache: false
                    }
                    MouseArea {
                        id: dragArea
                        anchors.fill: parent
                        drag.target: card
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: function(mouse) { if (mouse.button === Qt.RightButton) menu.popup(); }
                        onReleased: { card.Drag.drop(); card.x = 0; card.y = 0; }
                    }
                    QQC2.Menu {
                        id: menu
                        QQC2.MenuItem { text: i18nc("@action:inmenu", "Rotate"); icon.name: "object-rotate-right"; onTriggered: preview.rotatePage(thumb.index) }
                        QQC2.MenuItem { text: i18nc("@action:inmenu", "Remove Page"); icon.name: "edit-delete"; enabled: preview.pageCount > 1; onTriggered: preview.removePage(thumb.index) }
                    }
                }
                QQC2.Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: thumb.index + 1
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
            }
        }
    }
}
