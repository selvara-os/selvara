// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// The image, zoomable, with a crop rectangle in the crop tool.
Item {
    id: view
    objectName: "viewArea"
    property real zoom: 1
    property bool fit: true
    property string tool: "none"
    signal cropped()

    // The size the picture is drawn at. When it is smaller than the window
    // in a direction, the free space is the same on both sides to the
    // pixel: the size gives up a pixel if the space was odd, instead of
    // sitting half a pixel off centre, which shows as a blurred edge and
    // bands of different height.
    function evenly(size, total) {
        // A picture that fills the window to within a pixel fills it.
        return !fit || total - size < 1 ? Math.min(Math.round(size), Math.round(total)) : total - 2 * Math.ceil((total - size) / 2);
    }

    readonly property real scaleFactor: {
        if (preview.imageSize.width <= 0)
            return 1;
        const fitScale = Math.min(flick.width / preview.imageSize.width, flick.height / preview.imageSize.height, 1);
        return fit ? fitScale : zoom;
    }

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        contentWidth: Math.max(width, picture.width)
        contentHeight: Math.max(height, picture.height)
        interactive: view.tool !== "crop"
        QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
        QQC2.ScrollBar.horizontal: QQC2.ScrollBar {}

        Image {
            id: picture
            objectName: "picture"
            x: Math.round((flick.contentWidth - width) / 2)
            y: Math.round((flick.contentHeight - height) / 2)
            width: view.evenly(preview.imageSize.width * view.scaleFactor, flick.width)
            height: view.evenly(preview.imageSize.height * view.scaleFactor, flick.height)
            source: preview.kind === "image" ? "image://preview/image/" + preview.revision : ""
            sourceSize.width: Math.min(preview.imageSize.width, Math.ceil(width * Screen.devicePixelRatio))
            cache: false
            asynchronous: true
            smooth: true
            mipmap: true
            fillMode: Image.PreserveAspectFit
            Accessible.role: Accessible.Graphic
            Accessible.name: preview.fileName

            Rectangle {
                id: selection
                visible: view.tool === "crop" && width > 4
                color: "transparent"
                border.color: Tokens.color.accent
                border.width: 2
                Rectangle { anchors.fill: parent; color: Tokens.color.accent; opacity: 0.12 }
            }
            MouseArea {
                anchors.fill: parent
                enabled: view.tool === "crop"
                cursorShape: Qt.CrossCursor
                property point start
                onPressed: function(mouse) { start = Qt.point(mouse.x, mouse.y); selection.x = mouse.x; selection.y = mouse.y; selection.width = 0; selection.height = 0; }
                onPositionChanged: function(mouse) {
                    selection.x = Math.max(0, Math.min(start.x, mouse.x));
                    selection.y = Math.max(0, Math.min(start.y, mouse.y));
                    selection.width = Math.min(picture.width, Math.max(start.x, mouse.x)) - selection.x;
                    selection.height = Math.min(picture.height, Math.max(start.y, mouse.y)) - selection.y;
                }
            }
        }
    }

    RowLayout {
        anchors { top: parent.top; right: parent.right; margins: Kirigami.Units.largeSpacing }
        visible: view.tool === "crop" && selection.width > 4
        QQC2.Button {
            text: i18nc("@action:button", "Cancel")
            onClicked: { selection.width = 0; view.cropped(); }
        }
        QQC2.Button {
            text: i18nc("@action:button", "Crop")
            highlighted: true
            onClicked: {
                preview.crop(Qt.rect(selection.x / picture.width, selection.y / picture.height,
                                     selection.width / picture.width, selection.height / picture.height));
                selection.width = 0;
                view.cropped();
            }
        }
    }
}
