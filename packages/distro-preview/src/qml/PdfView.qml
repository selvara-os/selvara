// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// The pages of the PDF one under the other. With a tool active, a drag
// highlights or places the signature, a click places text.
ListView {
    id: pages
    property real zoom: 1
    property bool fit: true
    property string tool: "none"
    property var signature: []
    signal signed()

    readonly property real pageWidth: fit ? Math.min(width - 48, 1000) : 800 * zoom

    clip: true
    spacing: Kirigami.Units.largeSpacing
    topMargin: Kirigami.Units.largeSpacing
    bottomMargin: Kirigami.Units.largeSpacing * 4
    model: preview.kind === "pdf" ? preview.pageCount : 0
    interactive: tool === "none"
    cacheBuffer: 1200
    QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
    Accessible.role: Accessible.List
    Accessible.name: i18nc("@info:whatsthis", "Pages")

    delegate: Item {
        id: pageItem
        required property int index
        readonly property size pageSize: preview.pageSizes[index] || Qt.size(595, 842)
        width: pages.width
        height: pages.pageWidth * pageSize.height / pageSize.width

        Rectangle {
            id: paper
            anchors.horizontalCenter: parent.horizontalCenter
            width: pages.pageWidth
            height: parent.height
            color: "white"
            border.color: Qt.rgba(0, 0, 0, 0.15)
            Accessible.role: Accessible.Graphic
            Accessible.name: i18nc("@info page number", "Page %1", pageItem.index + 1)

            Image {
                anchors.fill: parent
                source: "image://preview/page/" + pageItem.index + "/" + preview.revision
                sourceSize.width: Math.ceil(pages.pageWidth * Screen.devicePixelRatio)
                asynchronous: true
                cache: false
                smooth: true
            }

            Rectangle {
                id: drag
                visible: false
                color: pages.tool === "highlight" ? Qt.rgba(1, 0.84, 0.04, 0.4) : "transparent"
                border.color: pages.tool === "signature" ? Tokens.color.accent : "transparent"
                border.width: 1
            }

            MouseArea {
                anchors.fill: parent
                enabled: pages.tool !== "none"
                cursorShape: pages.tool === "text" ? Qt.IBeamCursor : Qt.CrossCursor
                property point start
                onPressed: function(mouse) {
                    start = Qt.point(mouse.x, mouse.y);
                    if (pages.tool === "text") {
                        textPopup.page = pageItem.index;
                        textPopup.point = Qt.point(mouse.x / paper.width, mouse.y / paper.height);
                        textPopup.x = mouse.x;
                        textPopup.y = mouse.y;
                        textPopup.parent = paper;
                        textPopup.open();
                        return;
                    }
                    drag.x = mouse.x; drag.y = mouse.y; drag.width = 0; drag.height = 0; drag.visible = true;
                }
                onPositionChanged: function(mouse) {
                    if (!drag.visible)
                        return;
                    drag.x = Math.min(start.x, mouse.x);
                    drag.y = Math.min(start.y, mouse.y);
                    drag.width = Math.abs(mouse.x - start.x);
                    drag.height = Math.abs(mouse.y - start.y);
                }
                onReleased: {
                    if (!drag.visible)
                        return;
                    drag.visible = false;
                    if (drag.width < 4 || drag.height < 4)
                        return;
                    const r = Qt.rect(drag.x / paper.width, drag.y / paper.height, drag.width / paper.width, drag.height / paper.height);
                    if (pages.tool === "highlight") {
                        preview.addHighlight(pageItem.index, r);
                    } else if (pages.tool === "signature") {
                        preview.addSignature(pageItem.index, r, pages.signature);
                        pages.signed();
                    }
                }
            }
        }
    }

    QQC2.Popup {
        id: textPopup
        property int page: 0
        property point point
        modal: true
        focus: true
        padding: Kirigami.Units.smallSpacing
        onOpened: { field.text = ""; field.forceActiveFocus(); }
        contentItem: Column {
            spacing: Kirigami.Units.smallSpacing
            QQC2.TextArea {
                id: field
                width: 280
                placeholderText: i18nc("@info:placeholder", "Type the text")
                wrapMode: TextEdit.Wrap
                Accessible.name: i18nc("@info:whatsthis", "Text to add")
            }
            Row {
                spacing: Kirigami.Units.smallSpacing
                anchors.right: parent.right
                QQC2.Button { text: i18nc("@action:button", "Cancel"); onClicked: textPopup.close() }
                QQC2.Button {
                    text: i18nc("@action:button", "Add")
                    highlighted: true
                    enabled: field.text.trim().length > 0
                    onClicked: { preview.addText(textPopup.page, textPopup.point, field.text); textPopup.close(); }
                }
            }
        }
    }
}
