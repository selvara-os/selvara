// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts
import org.@DISTRO_ID@.design

// Where the displays sit next to each other, drawn from the session's own
// arrangement. A display is dragged with the pointer, or moved with the
// arrow keys when it has the focus; it sticks to the edges of the others
// and never lands on top of one. The page's module does the arithmetic.
Item {
    id: canvas

    property var items: kcm.arrangement
    property var bounds: kcm.arrangementBounds

    readonly property string domain: "kcm_@DISTRO_ID@_displays"
    readonly property real padding: Tokens.spacing.l
    // From the pixels of the session to the pixels of the preview, the same
    // on both sides, so a display keeps its shape.
    readonly property real factor: {
        const width = Math.max(1, bounds.width);
        const height = Math.max(1, bounds.height);
        const room = canvas.width - canvas.padding * 2;
        const roomHeight = canvas.height - canvas.padding * 2;
        return Math.max(0.02, Math.min(room / width, roomHeight / height));
    }
    readonly property real originX: (canvas.width - bounds.width * canvas.factor) / 2 - bounds.x * canvas.factor
    readonly property real originY: (canvas.height - bounds.height * canvas.factor) / 2 - bounds.y * canvas.factor

    implicitHeight: 180
    activeFocusOnTab: false

    Accessible.role: Accessible.Grouping
    Accessible.name: i18ndc(canvas.domain, "@info", "Where the displays sit")

    // A soft board the displays lie on.
    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.panel
        color: Tokens.color.control
        border.width: 1
        border.color: Tokens.color.border
        Accessible.ignored: true
    }

    Repeater {
        model: canvas.items
        delegate: FocusScope {
            id: holder

            required property var modelData

            x: canvas.originX + modelData.x * canvas.factor
            y: canvas.originY + modelData.y * canvas.factor
            width: Math.max(24, modelData.width * canvas.factor)
            height: Math.max(16, modelData.height * canvas.factor)
            // The dragged display passes over the others.
            z: grabber.drag.active ? 1 : 0
            activeFocusOnTab: true

            Accessible.role: Accessible.ListItem
            Accessible.name: i18ndc(canvas.domain, "@info %1 is a display, %2 its size", "%1, %2", modelData.label, modelData.width + " × " + modelData.height)
            Accessible.description: modelData.primary ? i18ndc(canvas.domain, "@info", "Main display") : ""
            Accessible.focusable: true

            // The face of the display, which the pointer moves over the
            // board before the module takes the new place. Not anchored: an
            // anchored item cannot be dragged.
            Rectangle {
                id: face
                width: holder.width
                height: holder.height
                radius: Tokens.radius.m
                color: holder.activeFocus ? Qt.alpha(Tokens.color.accent, 0.30) : (holder.modelData.primary ? Qt.alpha(Tokens.color.accent, 0.18) : Tokens.color.surface1)
                border.width: holder.activeFocus ? 2 : 1
                border.color: holder.activeFocus ? Tokens.color.focusRing : Tokens.color.border

                // Follows the pointer exactly while dragged; glides back
                // when the drop is refused.
                Behavior on x {
                    enabled: !grabber.drag.active
                    NumberAnimation {
                        duration: Tokens.motion.normal
                        easing.type: Easing.OutCubic
                    }
                }
                Behavior on y {
                    enabled: !grabber.drag.active
                    NumberAnimation {
                        duration: Tokens.motion.normal
                        easing.type: Easing.OutCubic
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Tokens.spacing.xs
                    spacing: 0

                    Text {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignHCenter
                        text: holder.modelData.label
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        maximumLineCount: 1
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.caption
                        font.weight: Tokens.font.medium
                        Accessible.ignored: true
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignHCenter
                        text: holder.modelData.width + " × " + holder.modelData.height
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        maximumLineCount: 1
                        visible: face.height > 52
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.caption
                        Accessible.ignored: true
                    }
                }

                MouseArea {
                    id: grabber
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    // The page scrolls: without this it takes the drag.
                    preventStealing: true
                    drag.target: face
                    drag.axis: Drag.XAndYAxis
                    drag.threshold: 4
                    // Anywhere on the board.
                    drag.minimumX: -holder.x
                    drag.maximumX: canvas.width - holder.x - holder.width
                    drag.minimumY: -holder.y
                    drag.maximumY: canvas.height - holder.y - holder.height
                    onPressed: holder.forceActiveFocus()
                    onReleased: {
                        // From the pixels of the preview to the session's;
                        // the module snaps, refuses an overlap and asks to
                        // keep or revert, as with the arrow keys.
                        const stepX = Math.round(face.x / canvas.factor);
                        const stepY = Math.round(face.y / canvas.factor);
                        const tolerance = Math.round(Tokens.spacing.m / canvas.factor);
                        // Taken: the tile stays where it was let go until
                        // the new arrangement draws it in its place.
                        // Refused: it glides back.
                        if ((stepX === 0 && stepY === 0) || !kcm.dragOutput(holder.modelData.id, stepX, stepY, tolerance)) {
                            face.x = 0;
                            face.y = 0;
                        }
                    }
                }
            }

            Keys.onLeftPressed: kcm.moveOutput(modelData.id, -20, 0)
            Keys.onRightPressed: kcm.moveOutput(modelData.id, 20, 0)
            Keys.onUpPressed: kcm.moveOutput(modelData.id, 0, -20)
            Keys.onDownPressed: kcm.moveOutput(modelData.id, 0, 20)
        }
    }
}
