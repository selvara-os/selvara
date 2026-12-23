/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The emoji panel (Super+.): search in the user's language or in English, the
// categories, the ones used last, and the skin tone. Choosing one copies it.
ShellPopup {
    id: emojiPanel

    readonly property int columns: 9
    readonly property int cell: sized(44)
    readonly property bool searching: search.text.length > 0
    // Named, not left to the fallback: the interface font has a plain heart
    // of its own, which broke the joined emoji into pieces.
    readonly property string emojiFont: "Noto Color Emoji"

    // The variation mark inside a joined emoji or a keycap stops the font from
    // joining it. Only what is drawn leaves it out; what is copied keeps it.
    function shown(text) {
        return text.replace(/\ufe0f/g, "");
    }
    function choose(row) {
        if (row < 0 || row >= grid.count)
            return;
        EmojiModel.copy(row);
        close();
    }
    function show(category) {
        search.text = "";
        EmojiModel.category = category;
        grid.currentIndex = 0;
        grid.positionViewAtBeginning();
    }

    title: i18nc("@title:window", "Emoji")
    panelWidth: Math.min(columns * cell + Tokens.spacing.m * 2, maxPanelWidth)
    panelHeight: Math.min(sized(460), besideHeight)
    besideBar: true
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    onOpenedChanged: if (opened) {
        EmojiModel.load();
        pointerMoves.last = Qt.point(-1, -1);
        show(EmojiModel.hasRecent ? 0 : 1);
        search.forceActiveFocus();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s

        SearchField {
            id: search
            Layout.fillWidth: true
            placeholderText: i18nc("@info:placeholder", "Search emoji")
            onTextChanged: {
                EmojiModel.query = text;
                grid.currentIndex = 0;
                grid.positionViewAtBeginning();
            }
            Keys.onDownPressed: grid.moveCurrentIndexDown()
            Keys.onUpPressed: grid.moveCurrentIndexUp()
            Keys.onReturnPressed: emojiPanel.choose(grid.currentIndex)
            Keys.onEnterPressed: emojiPanel.choose(grid.currentIndex)
            Keys.onPressed: event => {
                // Left and Right move in the text only when there is some.
                if (event.key === Qt.Key_Right && cursorPosition === length) {
                    grid.moveCurrentIndexRight();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Left && length === 0) {
                    grid.moveCurrentIndexLeft();
                    event.accepted = true;
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            Accessible.role: Accessible.PageTabList
            Accessible.name: i18nc("@info accessible", "Categories")

            Repeater {
                model: [
                    { "id": 0, "sign": "🕒", "name": i18nc("@title:tab emoji used last", "Recent") },
                    { "id": 1, "sign": "😀", "name": i18nc("@title:tab emoji", "Smileys") },
                    { "id": 2, "sign": "👋", "name": i18nc("@title:tab emoji", "People") },
                    { "id": 4, "sign": "🌿", "name": i18nc("@title:tab emoji", "Animals and nature") },
                    { "id": 5, "sign": "🍎", "name": i18nc("@title:tab emoji", "Food and drink") },
                    { "id": 6, "sign": "🚲", "name": i18nc("@title:tab emoji", "Travel and places") },
                    { "id": 7, "sign": "⚽", "name": i18nc("@title:tab emoji", "Activities") },
                    { "id": 8, "sign": "💡", "name": i18nc("@title:tab emoji", "Objects") },
                    { "id": 9, "sign": "❤️", "name": i18nc("@title:tab emoji", "Symbols") },
                    { "id": 10, "sign": "🏁", "name": i18nc("@title:tab emoji", "Flags") }
                ]
                delegate: Item {
                    id: tab
                    required property var modelData
                    readonly property bool chosen: !emojiPanel.searching && EmojiModel.category === modelData.id

                    Layout.fillWidth: true
                    Layout.preferredHeight: emojiPanel.sized(36)
                    Accessible.role: Accessible.PageTab
                    Accessible.name: modelData.name
                    Accessible.selected: chosen
                    Accessible.onPressAction: emojiPanel.show(modelData.id)

                    Text {
                        anchors.centerIn: parent
                        text: emojiPanel.shown(tab.modelData.sign)
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: emojiPanel.emojiFont
                        font.pixelSize: Tokens.font.headline
                        opacity: tab.chosen || tabHover.hovered ? 1 : 0.55
                        Behavior on opacity { NumberAnimation { duration: Tokens.motion.fast } }
                    }
                    // The same line under the chosen word as in every tab row.
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: emojiPanel.sized(20)
                        height: 2
                        radius: 1
                        color: Tokens.color.accent
                        visible: tab.chosen
                    }
                    HoverHandler { id: tabHover }
                    TapHandler { onTapped: emojiPanel.show(tab.modelData.id) }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Only a pointer that moves chooses: at rest over the panel it
            // took the place of the first result, and Enter copied that one.
            HoverHandler {
                id: pointerMoves
                property point last: Qt.point(-1, -1)
                onPointChanged: {
                    if (!hovered)
                        return;
                    const p = point.position;
                    const first = last.x < 0;
                    if (!first && Math.abs(p.x - last.x) + Math.abs(p.y - last.y) < 2)
                        return;
                    last = p;
                    const row = first ? -1 : grid.indexAt(p.x + grid.contentX, p.y + grid.contentY);
                    if (row >= 0)
                        grid.currentIndex = row;
                }
            }

            Text {
                anchors.centerIn: parent
                visible: grid.count === 0
                text: emojiPanel.searching ? i18nc("@info no emoji matches", "Nothing found") : i18nc("@info", "The emoji you use will be here")
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }

            GridView {
                id: grid
                anchors.fill: parent
                clip: true
                model: EmojiModel
                cellWidth: Math.floor(width / emojiPanel.columns)
                cellHeight: cellWidth
                boundsBehavior: Flickable.StopAtBounds
                highlightFollowsCurrentItem: true
                highlightMoveDuration: 0
                reuseItems: true
                highlight: Rectangle {
                    radius: Tokens.radius.row
                    color: Tokens.color.selectionTint
                }
                Accessible.role: Accessible.List
                Accessible.name: i18nc("@info accessible", "Emoji")

                delegate: Item {
                    id: sign
                    required property int index
                    required property string emoji
                    required property string name

                    width: grid.cellWidth
                    height: grid.cellHeight
                    Accessible.role: Accessible.Button
                    Accessible.name: name
                    Accessible.onPressAction: emojiPanel.choose(index)

                    Text {
                        anchors.centerIn: parent
                        text: emojiPanel.shown(sign.emoji)
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: emojiPanel.emojiFont
                        font.pixelSize: Math.round(grid.cellWidth * 0.6)
                        scale: signTap.pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: Tokens.motion.fast } }
                    }
                    TapHandler {
                        id: signTap
                        onTapped: emojiPanel.choose(sign.index)
                    }
                }
            }
        }

        // What the chosen one is called, and the skin tone.
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    Layout.fillWidth: true
                    text: grid.currentItem ? grid.currentItem.name.charAt(0).toUpperCase() + grid.currentItem.name.slice(1) : " "
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Tokens.color.text
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.body
                }
                Text {
                    Layout.fillWidth: true
                    text: i18nc("@info", "Click to copy, then paste with Ctrl+V")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
            }
            Repeater {
                model: ["✋", "✋🏻", "✋🏼", "✋🏽", "✋🏾", "✋🏿"]
                delegate: Item {
                    id: toneItem
                    required property int index
                    required property string modelData
                    readonly property bool chosen: EmojiModel.tone === index
                    implicitWidth: emojiPanel.sized(26)
                    implicitHeight: emojiPanel.sized(30)
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: i18nc("@option:radio accessible, %1 is a number from 1 to 6", "Skin tone %1", index + 1)
                    Accessible.checked: chosen
                    Accessible.onPressAction: EmojiModel.tone = index
                    Text {
                        anchors.centerIn: parent
                        text: emojiPanel.shown(toneItem.modelData)
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: emojiPanel.emojiFont
                        font.pixelSize: Tokens.font.body
                        opacity: toneItem.chosen || toneHover.hovered ? 1 : 0.55
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: emojiPanel.sized(12)
                        height: 2
                        radius: 1
                        color: Tokens.color.accent
                        visible: toneItem.chosen
                    }
                    HoverHandler { id: toneHover }
                    TapHandler { onTapped: EmojiModel.tone = toneItem.index }
                }
            }
        }
    }
}
