/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// One panel of the desktop menu (DesktopMenu.qml): the menu itself, drawn
// in the popup's own glass, or a flyout with glass of its own beside the
// row that opens it. A flyout opens on the right of its menu, or on the
// left when there is no room, and its own flyout keeps to the same side.
//
// The pointer opens a flyout by resting on its row; on its way to an open
// flyout it may cross other rows without closing it. Up and Down move
// inside the panel, Right and Return go into a flyout, Left and Escape go
// back to its row.
//
// A row is { text, iconName, checked: function, enabled: function,
// hint: function, keepOpen, submenu: a panel, run: function }, or
// { separator: true }.
Item {
    id: panel

    // The DesktopMenu the panel belongs to.
    required property var menu
    property var entries: []
    // The panel of the row that opens this one; null for the menu itself.
    property var parentPanel: null
    // The panel open beside this one; null for none.
    property var openChild: null

    readonly property bool flyout: parentPanel !== null
    readonly property bool shown: !flyout || (parentPanel.shown && parentPanel.openChild === panel)
    readonly property int parentRow: flyout ? parentPanel.entries.findIndex(entry => entry.submenu === panel) : -1
    // The name for screen readers: the row that opens it.
    readonly property string title: parentRow >= 0 ? parentPanel.entries[parentRow].text : menu.title

    readonly property int pad: Tokens.spacing.s
    readonly property int separatorHeight: 1 + Tokens.spacing.xs * 2
    // Where a row starts, from the top of the panel; the number of rows
    // gives the end of the last one.
    function rowTop(index) {
        let top = pad;
        for (let i = 0; i < index && i < entries.length; ++i)
            top += entries[i].separator ? separatorHeight : Tokens.size.menuRowHeight;
        return top;
    }
    readonly property real naturalWidth: Math.min(Math.max(menu.sized(Tokens.size.statusMenuWidth / 2),
        list.implicitWidth + pad * 2), menu.maxPanelWidth)
    readonly property real naturalHeight: Math.min(rowTop(entries.length) + pad, menu.maxPanelHeight)

    readonly property int sideGap: Tokens.spacing.xxs
    readonly property bool opensLeft: {
        if (!flyout)
            return false;
        const from = parentPanel.geometry;
        const fitsRight = from.x + from.width + sideGap + naturalWidth <= menu.screenWidth - Tokens.size.panelGap;
        const fitsLeft = from.x - sideGap - naturalWidth >= Tokens.size.panelGap;
        return parentPanel.opensLeft ? fitsLeft || !fitsRight : !fitsRight && fitsLeft;
    }
    // Where the panel stands on the screen, open or not: the popup's surface
    // is made to reach every flyout from the start.
    readonly property rect geometry: {
        if (!flyout)
            return Qt.rect(menu.panelX, menu.panelY, menu.panelWidth, menu.panelHeight);
        const from = parentPanel.geometry;
        const wanted = opensLeft ? from.x - sideGap - naturalWidth : from.x + from.width + sideGap;
        // Its first row level with the row that opens it.
        const top = from.y + parentPanel.rowTop(parentRow) - pad;
        return Qt.rect(Math.max(Tokens.size.panelGap, Math.min(wanted, menu.screenWidth - naturalWidth - Tokens.size.panelGap)),
            Math.max(Tokens.size.panelGap, Math.min(top, menu.screenHeight - naturalHeight - Tokens.size.panelGap)),
            naturalWidth, naturalHeight);
    }

    // The keyboard.

    function rowAt(index) {
        const slot = repeater.itemAt(index);
        return slot ? slot.row : null;
    }
    function usable(index) {
        const row = rowAt(index);
        return row !== null && !entries[index].separator && row.enabled;
    }
    function focusedIndex() {
        for (let i = 0; i < repeater.count; ++i) {
            const row = rowAt(i);
            if (row && row.activeFocus)
                return i;
        }
        return -1;
    }
    function focusRow(index) {
        if (usable(index))
            rowAt(index).forceActiveFocus(Qt.TabFocusReason);
    }
    function focusFirst() {
        for (let i = 0; i < repeater.count; ++i) {
            if (usable(i)) {
                focusRow(i);
                return;
            }
        }
    }
    function focusLast() {
        for (let i = repeater.count - 1; i >= 0; --i) {
            if (usable(i)) {
                focusRow(i);
                return;
            }
        }
    }
    // To the next row that can be chosen, round the ends of this panel.
    function move(step) {
        menu.stopPointer();
        openChild = null;
        const count = repeater.count;
        let index = focusedIndex();
        if (index < 0)
            index = step > 0 ? -1 : count;
        for (let i = 0; i < count; ++i) {
            index = (index + step + count) % count;
            if (usable(index)) {
                focusRow(index);
                return;
            }
        }
    }
    // Opens the flyout of a row and moves into it.
    function enter(index) {
        const child = entries[index] ? entries[index].submenu : undefined;
        if (!child)
            return;
        menu.stopPointer();
        openChild = child;
        child.openChild = null;
        child.focusFirst();
    }
    // Closes this flyout and goes back to its row.
    function back() {
        menu.stopPointer();
        const from = parentPanel;
        const row = parentRow;
        from.openChild = null;
        from.focusRow(row);
    }

    // The pointer.

    property int hoveredRow: -1
    property var pendingChild: null
    // The last places of the pointer in this panel, the oldest first.
    property var trail: []

    function stopPointer() {
        openDelay.stop();
        aimDelay.stop();
        hoveredRow = -1;
    }
    // The pointer is in this panel: nothing it crossed on the way here may
    // still close it.
    function holdPath() {
        for (let above = parentPanel; above; above = above.parentPanel)
            above.stopPointer();
    }
    function pointerAt(index, at) {
        holdPath();
        trail = trail.slice(-3).concat([at]);
        hoveredRow = index;
        if (openChild && entries[index].submenu !== openChild && aimingAt(openChild, trail[0], at)) {
            openDelay.stop();
            aimDelay.restart();
            return;
        }
        aimDelay.stop();
        point(index);
    }
    // The row under the pointer becomes the current one; the flyouts follow
    // it after a short rest.
    function point(index) {
        if (entries[index].separator)
            return;
        let child = null;
        if (usable(index)) {
            const row = rowAt(index);
            if (!row.activeFocus)
                row.forceActiveFocus(Qt.MouseFocusReason);
            child = entries[index].submenu || null;
        } else if (openChild) {
            // No row is current, and the keys stay in this panel.
            panel.forceActiveFocus(Qt.MouseFocusReason);
        }
        if (openChild === child) {
            openDelay.stop();
            return;
        }
        if (openDelay.running && pendingChild === child)
            return;
        pendingChild = child;
        openDelay.restart();
    }
    // Whether a move of the pointer heads for the open flyout: it stays in
    // the triangle between where it was and the flyout's near edge.
    function aimingAt(child, from, to) {
        const area = child.geometry;
        const edge = (child.opensLeft ? area.x + area.width : area.x) - menu.surface.x;
        const top = area.y - menu.surface.y - Tokens.spacing.m;
        const bottom = area.y + area.height - menu.surface.y + Tokens.spacing.m;
        if (child.opensLeft ? to.x >= from.x : to.x <= from.x)
            return false;
        const side = (a, b) => (to.x - b.x) * (a.y - b.y) - (a.x - b.x) * (to.y - b.y);
        const high = Qt.point(edge, top);
        const low = Qt.point(edge, bottom);
        const first = side(from, high);
        const second = side(high, low);
        const third = side(low, from);
        return !((first < 0 || second < 0 || third < 0) && (first > 0 || second > 0 || third > 0));
    }

    Timer {
        id: openDelay
        interval: Tokens.motion.revealDelay
        onTriggered: panel.openChild = panel.pendingChild
    }
    // The pointer rested on its way to the flyout: the row it is on wins.
    Timer {
        id: aimDelay
        interval: Tokens.motion.hideDelay
        onTriggered: if (panel.hoveredRow >= 0) panel.point(panel.hoveredRow)
    }

    onShownChanged: {
        if (!shown) {
            stopPointer();
            openChild = null;
            trail = [];
        }
    }

    x: flyout ? geometry.x - menu.surface.x : 0
    y: flyout ? geometry.y - menu.surface.y : 0
    width: flyout ? geometry.width : naturalWidth
    height: flyout ? geometry.height : naturalHeight
    visible: shown

    // A flyout is born at its row, on the spring of the menus.
    property real progress: shown ? 1 : 0
    Spring on progress {
        preset: Motion.snappy
        reduced: Spring.Fade
    }
    readonly property real size: !flyout || Motion.reduced ? 1 : Motion.windowOpenScale + (1 - Motion.windowOpenScale) * progress
    opacity: !flyout ? 1 : Math.max(0, Math.min(1, Motion.reduced ? progress : progress / Motion.bornOpaqueAt))
    transform: Scale {
        origin.x: panel.opensLeft ? panel.width : 0
        origin.y: panel.flyout ? panel.parentPanel.rowTop(panel.parentRow) + panel.parentPanel.geometry.y - panel.geometry.y : 0
        xScale: panel.size
        yScale: panel.size
    }

    Accessible.role: Accessible.PopupMenu
    Accessible.name: title

    Keys.onUpPressed: move(-1)
    Keys.onDownPressed: move(1)
    Keys.onTabPressed: move(1)
    Keys.onBacktabPressed: move(-1)
    Keys.onRightPressed: {
        const index = focusedIndex();
        if (index >= 0)
            enter(index);
    }
    Keys.onLeftPressed: {
        if (openChild) {
            menu.stopPointer();
            openChild = null;
        } else if (flyout) {
            back();
        }
    }
    // One level at a time; on the menu with nothing open beside it, the
    // popup takes the key and closes.
    Keys.onEscapePressed: event => {
        if (openChild) {
            menu.stopPointer();
            openChild = null;
        } else if (flyout) {
            back();
        } else {
            event.accepted = false;
        }
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Home) {
            menu.stopPointer();
            openChild = null;
            focusFirst();
            event.accepted = true;
        } else if (event.key === Qt.Key_End) {
            menu.stopPointer();
            openChild = null;
            focusLast();
            event.accepted = true;
        }
    }

    GlassBackground {
        anchors.fill: parent
        visible: panel.flyout
        radius: Tokens.radius.menu
        color: Tokens.color.panel
    }
    // Inside a flyout: keep the click (the popup does this for the menu).
    MouseArea {
        anchors.fill: parent
        enabled: panel.flyout
        acceptedButtons: Qt.AllButtons
    }
    HoverHandler {
        onHoveredChanged: {
            if (hovered)
                panel.holdPath();
            else
                panel.trail = [];
        }
    }

    ColumnLayout {
        id: list

        anchors.fill: parent
        anchors.margins: panel.pad
        spacing: 0

        Repeater {
            id: repeater
            model: panel.entries.length

            delegate: Item {
                id: slot

                required property int index
                // The row itself, from the list as it is: its functions and
                // its flyout are not copied.
                readonly property var entry: panel.entries[index]
                readonly property alias row: control

                Layout.fillWidth: true
                implicitWidth: entry.separator ? 0 : control.implicitWidth
                implicitHeight: entry.separator ? panel.separatorHeight : Tokens.size.menuRowHeight

                // The row does not take the pointer itself, so that this
                // sees every move over it, also over a row that is dimmed.
                HoverHandler {
                    id: pointer
                    onPointChanged: if (hovered) panel.pointerAt(slot.index, point.scenePosition)
                    onHoveredChanged: if (!hovered && panel.hoveredRow === slot.index) panel.hoveredRow = -1
                }

                Rectangle {
                    visible: slot.entry.separator === true
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Tokens.spacing.s
                    anchors.rightMargin: Tokens.spacing.s
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: Tokens.color.separator
                }

                MenuRow {
                    id: control

                    readonly property var entry: slot.entry
                    function isOn() {
                        return entry.checked !== undefined && entry.checked();
                    }

                    anchors.fill: parent
                    visible: !entry.separator
                    enabled: !entry.separator && (entry.enabled === undefined || entry.enabled())
                    hoverEnabled: false
                    text: entry.text || ""
                    iconName: entry.iconName || ""
                    hint: entry.hint ? entry.hint() : ""
                    checkable: entry.checked !== undefined
                    checked: isOn()
                    expandable: !!entry.submenu
                    held: !!entry.submenu && panel.openChild === entry.submenu
                    Accessible.description: entry.submenu
                        ? i18nc("@info:whatsthis accessible description of a menu row with more choices", "Opens a submenu")
                        : hint

                    onClicked: {
                        // A click flips the mark by itself; it follows the
                        // setting again.
                        if (checkable)
                            checked = Qt.binding(control.isOn);
                        if (entry.submenu) {
                            // Without the pointer on it, the row was chosen
                            // from the keys or a screen reader: go in.
                            if (pointer.hovered) {
                                panel.menu.stopPointer();
                                panel.openChild = entry.submenu;
                            } else {
                                panel.enter(slot.index);
                            }
                        } else if (entry.keepOpen === true) {
                            entry.run();
                        } else {
                            panel.menu.choose(entry);
                        }
                    }
                    Keys.onReturnPressed: if (entry.submenu) panel.enter(slot.index)
                    Keys.onEnterPressed: if (entry.submenu) panel.enter(slot.index)
                    Keys.onSpacePressed: event => {
                        if (entry.submenu)
                            panel.enter(slot.index);
                        else
                            event.accepted = false;
                    }
                }
            }
        }
    }
}
