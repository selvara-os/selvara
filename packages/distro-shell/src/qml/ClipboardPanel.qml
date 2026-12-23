/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The clipboard panel from the top bar (docs/brief.md 5.6), in the style of
// Maccy: search, history with Ctrl+1..9 for the first nine items, pin,
// delete, a side preview and "Clear all".
ShellPopup {
    id: clipboard

    property bool showPreview: false
    // While Ctrl is held, the first nine rows show their number.
    property bool ctrlHeld: false

    // How long ago, in as few letters as possible.
    function age(used) {
        const minutes = Math.floor((Date.now() - used.getTime()) / 60000);
        if (minutes < 1)
            return i18nc("@info just copied", "Now");
        if (minutes < 60)
            return i18nc("@info %1 minutes ago, very short", "%1 min", minutes);
        if (minutes < 60 * 24)
            return i18nc("@info %1 hours ago, very short", "%1 h", Math.floor(minutes / 60));
        return i18ncp("@info %1 days ago, very short", "%1 day", "%1 days", Math.floor(minutes / (60 * 24)));
    }

    function copyAndClose(row) {
        ClipboardHistory.copy(row);
        close();
    }

    // The history is read anew after every change, so its rows are rebuilt:
    // the motion of a removal is played by the rows that come after the
    // removed one, which rise into its place.
    property int healFrom: -1
    Timer {
        id: healing
        interval: 120
        onTriggered: clipboard.healFrom = -1
    }
    function removeRow(row) {
        if (row < 0 || row >= list.count)
            return;
        healFrom = row;
        healing.restart();
        ClipboardHistory.remove(row);
    }
    // Clear All: the rows leave one after another, then the history goes.
    property bool clearing: false
    Timer {
        id: clearTimer
        interval: Motion.arriveDuration
        onTriggered: {
            ClipboardHistory.clearAll();
            clipboard.clearing = false;
        }
    }
    function clearAll() {
        if (clearing || list.count === 0)
            return;
        if (!Tokens.motion.enabled || Motion.reduced) {
            ClipboardHistory.clearAll();
            return;
        }
        clearing = true;
        clearTimer.restart();
    }
    // The selection slides only when the user moves it.
    property bool userMoved: false

    title: i18nc("@title:window", "Clipboard")
    // A row of the list as this screen wants it, so the panel and its rows
    // stay in step.
    readonly property int rowHeight: sized(Tokens.size.rowHeight)
    easesHeight: true
    panelWidth: Math.min(sized(Tokens.size.clipboardWidth) + (showPreview ? sized(Tokens.size.clipboardPreviewWidth) + Tokens.spacing.m : 0),
                          maxPanelWidth)
    // As tall as its rows, between a compact empty state and the full list,
    // and never taller than the room the screen leaves under the bar.
    readonly property int chrome: sized(Tokens.size.fieldHeight + Tokens.spacing.rowCompact) + kinds.implicitHeight + Tokens.spacing.s * 3 + Tokens.spacing.m * 2
    panelHeight: Math.min(sized(Tokens.size.clipboardHeight), besideHeight,
                          chrome + Math.max(3, list.count) * rowHeight)
    besideBar: true
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    onOpenedChanged: {
        userMoved = false;
        ctrlHeld = false;
        if (opened) {
            ClipboardHistory.filterKind = -1;
            search.text = "";
            list.currentIndex = 0;
            search.forceActiveFocus();
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.m

        ColumnLayout {
            Layout.fillHeight: true
            Layout.fillWidth: !clipboard.showPreview
            Layout.preferredWidth: sized(Tokens.size.clipboardWidth) - Tokens.spacing.m * 2
            spacing: Tokens.spacing.s

            SearchField {
                id: search

                Layout.fillWidth: true
                placeholderText: i18nc("@info:placeholder", "Search clipboard")
                onTextChanged: {
                    clipboard.userMoved = false;
                    ClipboardHistory.filterText = text;
                    list.currentIndex = 0;
                }
                Keys.onDownPressed: {
                    clipboard.userMoved = true;
                    list.incrementCurrentIndex();
                }
                Keys.onUpPressed: {
                    clipboard.userMoved = true;
                    list.decrementCurrentIndex();
                }
                Keys.onReturnPressed: clipboard.copyAndClose(list.currentIndex)
                Keys.onEnterPressed: clipboard.copyAndClose(list.currentIndex)
                Keys.onReleased: event => {
                    if (event.key === Qt.Key_Control)
                        clipboard.ctrlHeld = false;
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Control)
                        clipboard.ctrlHeld = true;
                    const ctrl = event.modifiers & Qt.ControlModifier;
                    if (ctrl && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                        clipboard.copyAndClose(event.key - Qt.Key_1);
                        event.accepted = true;
                    } else if (ctrl && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_Delete) {
                        clipboard.clearAll();
                        event.accepted = true;
                    } else if (ctrl && event.key === Qt.Key_P) {
                        ClipboardHistory.togglePin(list.currentIndex);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Delete && search.text.length === 0) {
                        clipboard.removeRow(list.currentIndex);
                        event.accepted = true;
                    }
                }
            }

            // What kind of thing was copied.
            SegmentedControl {
                id: kinds
                Layout.leftMargin: Tokens.spacing.m - wordInset
                accessibleName: i18nc("@info accessible", "What to show")
                model: [i18nc("@option:radio every copied item", "All"), i18nc("@option:radio copied text", "Text"),
                        i18nc("@option:radio copied pictures", "Pictures"), i18nc("@option:radio copied files", "Files")]
                currentIndex: ClipboardHistory.filterKind + 1
                onActivated: index => {
                    clipboard.userMoved = false;
                    ClipboardHistory.filterKind = index - 1;
                    list.currentIndex = 0;
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: list.count === 0
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: search.text.length > 0 || ClipboardHistory.filterKind >= 0 ? i18nc("@info no copied item matches", "Nothing found") : i18nc("@info", "Nothing copied yet")
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }

            ListView {
                id: list

                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: count > 0
                clip: true
                model: ClipboardHistory
                highlightFollowsCurrentItem: false
                // The tint of the accent under the current row (6.3), one for
                // the list, sliding to the row the user goes to.
                highlight: SlidingHighlight {
                    target: list.currentItem
                    glide: clipboard.userMoved
                    radius: Tokens.radius.row
                    color: Tokens.color.selectionTint
                    opacity: clipboard.clearing ? 0 : 1
                }
                boundsBehavior: Flickable.StopAtBounds
                Accessible.role: Accessible.List
                Accessible.name: i18nc("@title", "Clipboard history")

                delegate: Rectangle {
                    id: row

                    required property int index
                    required property string preview
                    required property bool pinned
                    required property int kind
                    required property string thumbnail
                    required property string iconName
                    required property string detail
                    required property date used
                    // A copied colour (#2F6B4F) shows itself.
                    readonly property bool isColor: kind === 0 && /^#([0-9a-f]{6}|[0-9a-f]{3})$/i.test(preview)
                    readonly property bool current: ListView.isCurrentItem
                    readonly property color textColor: Tokens.color.text

                    width: list.width
                    height: clipboard.rowHeight
                    radius: Tokens.radius.row
                    color: "transparent"

                    Entrance {
                        id: entrance
                        trigger: clipboard.openings
                        order: row.index + 1
                    }
                    // Rising into the place of a removed row.
                    property real heal: 0
                    NumberAnimation {
                        id: healAnimation
                        target: row
                        property: "heal"
                        from: 1
                        to: 0
                        duration: Tokens.motion.normal
                        easing.type: Tokens.motion.easing
                    }
                    Component.onCompleted: if (clipboard.healFrom >= 0 && index >= clipboard.healFrom && Tokens.motion.enabled && !Motion.reduced) healAnimation.start()
                    // Leaving with Clear All.
                    property real gone: clipboard.clearing ? 1 : 0
                    Behavior on gone {
                        SequentialAnimation {
                            PauseAnimation { duration: Math.max(0, Math.min(row.index, 6)) * Motion.arriveStagger }
                            NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
                        }
                    }
                    Give {
                        id: give
                        pressed: rowTap.pressed
                        press: 0.98
                    }

                    Accessible.role: Accessible.ListItem
                    Accessible.name: preview

                    HoverHandler {
                        id: rowHover
                        onHoveredChanged: if (hovered) {
                            clipboard.userMoved = true;
                            list.currentIndex = row.index;
                        }
                    }
                    TapHandler {
                        id: rowTap
                        onTapped: clipboard.copyAndClose(row.index)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Tokens.spacing.m
                        anchors.rightMargin: Tokens.spacing.s
                        spacing: Tokens.spacing.s
                        opacity: entrance.opacity * (1 - row.gone)
                        scale: give.value
                        transform: Translate {
                            x: row.gone * list.width * 0.3
                            y: entrance.offset + row.heal * row.height
                        }

                        Rectangle {
                            Layout.preferredWidth: Tokens.size.iconSmall
                            Layout.preferredHeight: Tokens.size.iconSmall
                            visible: row.isColor
                            radius: Tokens.radius.row
                            color: row.isColor ? row.preview : "transparent"
                            border.width: 1
                            border.color: Tokens.color.border
                            Accessible.ignored: true
                        }
                        // Pictures and files: the thumbnail, or the icon of the type.
                        Image {
                            Layout.preferredWidth: Tokens.size.iconMedium
                            Layout.preferredHeight: Tokens.size.iconMedium
                            visible: row.kind !== 0 && row.thumbnail.length > 0
                            source: row.thumbnail
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            sourceSize.width: Tokens.size.iconMedium * 2
                            sourceSize.height: Tokens.size.iconMedium * 2
                        }
                        Kirigami.Icon {
                            Layout.preferredWidth: Tokens.size.iconMedium
                            Layout.preferredHeight: Tokens.size.iconMedium
                            visible: row.kind !== 0 && row.thumbnail.length === 0
                            source: row.iconName
                        }
                        Text {
                            Layout.fillWidth: true
                            text: row.preview
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                            color: row.textColor
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.body
                        }
                        Kirigami.Icon {
                            Layout.preferredWidth: Tokens.size.iconSmall
                            Layout.preferredHeight: Tokens.size.iconSmall
                            visible: row.pinned && !rowHover.hovered
                            source: "pin-symbolic"
                            isMask: true
                            color: row.textColor
                        }
                        QQC2.ToolButton {
                            visible: rowHover.hovered
                            icon.name: row.pinned ? "window-unpin-symbolic" : "window-pin-symbolic"
                            Accessible.name: row.pinned ? i18nc("@action:button", "Unpin") : i18nc("@action:button", "Pin")
                            onClicked: ClipboardHistory.togglePin(row.index)
                        }
                        QQC2.ToolButton {
                            visible: rowHover.hovered
                            icon.name: "edit-delete-symbolic"
                            Accessible.name: i18nc("@action:button", "Delete")
                            onClicked: clipboard.removeRow(row.index)
                        }
                        Text {
                            visible: row.detail.length > 0
                            text: row.detail
                            textFormat: Text.PlainText
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.caption
                        }
                        Text {
                            visible: !rowHover.hovered || clipboard.ctrlHeld
                            text: clipboard.ctrlHeld && row.index < 9 ? "Ctrl+" + (row.index + 1) : clipboard.age(row.used)
                            textFormat: Text.PlainText
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.caption
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true

                // Plain text buttons, like Clear All: the text says the state, and no
                // full-colour icon sits in a monochrome panel.
                QQC2.Button {
                    flat: true
                    text: clipboard.showPreview ? i18nc("@action:button", "Hide Preview") : i18nc("@action:button", "Show Preview")
                    Accessible.checkable: true
                    Accessible.checked: clipboard.showPreview
                    onClicked: clipboard.showPreview = !clipboard.showPreview
                }
                Item {
                    Layout.fillWidth: true
                }
                QQC2.Button {
                    flat: true
                    text: i18nc("@action:button", "Clear All")
                    enabled: list.count > 0 && !clipboard.clearing
                    Accessible.description: i18nc("@info:whatsthis", "Deletes the whole history from disk (Ctrl+Shift+Delete)")
                    onClicked: clipboard.clearAll()
                }
            }
        }

        // Side preview of the current item.
        Entrance {
            id: previewEntrance
        }
        Rectangle {
            onVisibleChanged: if (visible) previewEntrance.play()
            opacity: previewEntrance.opacity
            transform: Translate {
                y: previewEntrance.offset
            }
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: sized(Tokens.size.clipboardPreviewWidth)
            visible: clipboard.showPreview
            radius: Tokens.radius.tile
            color: Tokens.color.control

            // Pictures and files show their thumbnail, text its content.
            Image {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.m
                visible: list.currentItem && list.currentItem.kind !== 0 && list.currentItem.thumbnail.length > 0
                source: visible ? list.currentItem.thumbnail : ""
                fillMode: Image.PreserveAspectFit
                cache: false
            }

            QQC2.ScrollView {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.m
                visible: !(list.currentItem && list.currentItem.kind !== 0 && list.currentItem.thumbnail.length > 0)

                Text {
                    width: parent.width
                    text: list.currentItem ? ClipboardHistory.data(ClipboardHistory.index(list.currentIndex, 0), Qt.UserRole + 1) : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Tokens.color.text
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.footnote
                }
            }
        }
    }
}
