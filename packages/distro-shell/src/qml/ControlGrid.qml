/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2

import org.@DISTRO_ID@.design

import ShellPrivate

// The controls of the control center on their four-column grid, in the order
// and sizes of Settings.controlCenterLayout, and their arranging.
Item {
    id: grid

    // The ControlCenter: names, symbols, states and contents of the controls.
    required property var host
    property bool editing: false

    readonly property real spacing: Tokens.spacing.s
    readonly property real columnWidth: Math.max(0, (width - 3 * spacing) / 4)
    readonly property bool animate: editing && Tokens.motion.enabled && !Motion.reduced

    // While a control is dragged: the order as it would be if dropped now.
    property var draft: null
    property string dragId: ""
    property point grab
    property string lastOver: ""

    readonly property var arrangement: draft ?? Settings.controlCenterLayout
    readonly property var visibleControls: {
        const shown = arrangement.filter(control => host.controlShown(control.id, editing));
        // Without Bluetooth hardware, a network pill that shared its row
        // with it takes the row. Arranging shows the stored sizes.
        const wifi = indexIn(arrangement, "wifi");
        const bluetooth = indexIn(arrangement, "bluetooth");
        if (editing || host.bluetoothAvailable || wifi < 0 || bluetooth < 0 || Math.abs(wifi - bluetooth) !== 1
                || arrangement[wifi].size !== "wide" || arrangement[bluetooth].size !== "wide")
            return shown;
        return shown.map(control => control.id === "wifi" ? Object.assign({}, control, { size: "full" }) : control);
    }
    readonly property var placements: Settings.packControls(visibleControls, !editing)
    readonly property var visualIds: placements.map(place => place.id)
    readonly property var placeOf: {
        const sizes = {};
        for (const control of visibleControls)
            sizes[control.id] = control.sizes;
        const places = {};
        for (const place of placements)
            places[place.id] = Object.assign({ sizes: sizes[place.id] }, place);
        return places;
    }
    // Where the dragged control is, for the panel to scroll along.
    property real dragPointerY: 0

    signal tabbedOut(int direction)

    // Every control has its place item for good, so a reorder slides it.
    readonly property var controlIds: ["wifi", "bluetooth", "airplane", "donotdisturb", "darkmode", "nightlight", "showdesktop",
        "tiling", "timer", "keepawake", "keyboard", "battery", "powermode", "brightness", "sound", "media"]

    function slotOf(id) {
        return slots.itemAt(controlIds.indexOf(id));
    }

    property bool layoutPending: false
    function scheduleLayout() {
        if (!layoutPending) {
            layoutPending = true;
            Qt.callLater(relayout);
        }
    }
    function relayout() {
        layoutPending = false;
        let y = 0;
        let at = 0;
        let timerAt = -1;
        while (at < placements.length) {
            const row = placements.filter(place => place.row === placements[at].row);
            let height = 0;
            for (const place of row)
                height = Math.max(height, slotOf(place.id)?.naturalHeight ?? 0);
            for (const place of row) {
                const slot = slotOf(place.id);
                if (!slot)
                    continue;
                slot.targetX = place.column * (columnWidth + spacing);
                slot.targetY = y;
                slot.height = height;
            }
            y += height + spacing;
            // The choice of a timer's length opens under the timer's row.
            // It grows with lengthsRow.reveal, so the rows below slide down
            // as it opens instead of jumping.
            if (lengthsRow.visible && row.some(place => place.id === "timer")) {
                timerAt = y;
                y += (lengthsRow.height + spacing) * lengthsRow.reveal;
            }
            at += row.length;
        }
        if (timerAt >= 0)
            lengthsRow.y = timerAt;
        implicitHeight = Math.max(0, y - spacing);
    }
    onPlacementsChanged: scheduleLayout()
    onWidthChanged: scheduleLayout()
    Component.onCompleted: relayout()

    // Arranging by keyboard.
    function indexIn(list, id) {
        return list.findIndex(control => control.id === id);
    }
    function moveOnto(id, other) {
        Settings.moveControl(id, indexIn(Settings.controlCenterLayout, other));
    }
    function step(id, direction) {
        const other = visualIds[visualIds.indexOf(id) + direction];
        if (other)
            moveOnto(id, other);
    }
    function stepRow(id, direction) {
        const row = placeOf[id].row + direction;
        const there = placements.filter(place => place.row === row);
        if (there.length > 0)
            moveOnto(id, there[direction < 0 ? 0 : there.length - 1].id);
    }
    function cycleSize(id) {
        const place = placeOf[id];
        if (place && place.sizes.length > 1)
            Settings.setControlSize(id, place.sizes[(place.sizes.indexOf(place.size) + 1) % place.sizes.length]);
    }
    // One step wider (1) or narrower (-1), as far as the control goes.
    function resize(id, direction) {
        const place = placeOf[id];
        if (!place)
            return;
        const order = ["small", "wide", "full"].filter(size => place.sizes.indexOf(size) >= 0);
        const size = order[order.indexOf(place.size) + direction];
        if (size)
            Settings.setControlSize(id, size);
    }
    function removeControl(id) {
        const at = visualIds.indexOf(id);
        const next = visualIds[at + 1] ?? visualIds[at - 1];
        Settings.removeControl(id);
        if (next)
            focusControl(next);
        else
            tabbedOut(1);
    }
    function focusControl(id) {
        Qt.callLater(() => grid.slotOf(id)?.forceActiveFocus(Qt.TabFocusReason));
    }
    // Tab follows the order on screen, not the order of creation.
    function focusBeside(id, direction) {
        const other = visualIds[visualIds.indexOf(id) + direction];
        if (other)
            slotOf(other).forceActiveFocus(Qt.TabFocusReason);
        else
            tabbedOut(direction);
    }
    function focusEnd(direction) {
        const id = visualIds[direction > 0 ? 0 : visualIds.length - 1];
        if (id)
            slotOf(id).forceActiveFocus(Qt.TabFocusReason);
    }

    // Arranging by pointer. Nothing is saved before the drop.
    function startDrag(id, at) {
        const slot = slotOf(id);
        grab = Qt.point(at.x - slot.targetX, at.y - slot.targetY);
        slot.dragX = slot.targetX;
        slot.dragY = slot.targetY;
        lastOver = "";
        draft = Settings.controlCenterLayout;
        dragId = id;
    }
    function dragTo(at) {
        if (dragId === "")
            return;
        const slot = slotOf(dragId);
        slot.dragX = at.x - grab.x;
        slot.dragY = at.y - grab.y;
        dragPointerY = at.y;
        // The control under the pointer, where it is going to rest.
        let over = visualIds.find(id => {
            const other = slotOf(id);
            return at.x >= other.targetX && at.x < other.targetX + other.width
                && at.y >= other.targetY && at.y < other.targetY + other.height;
        }) ?? "";
        if (over === "" && at.y > implicitHeight)
            over = visualIds[visualIds.length - 1];
        // Once per control entered, so a slide under a still pointer does
        // not send it back and forth.
        if (over === lastOver)
            return;
        lastOver = over;
        if (over === "" || over === dragId)
            return;
        const next = draft.slice();
        const to = indexIn(next, over);
        const moved = next.splice(indexIn(next, dragId), 1)[0];
        next.splice(to, 0, moved);
        draft = next;
    }
    function endDrag() {
        if (dragId === "")
            return;
        Settings.moveControl(dragId, indexIn(draft, dragId));
        cancelDrag();
    }
    function cancelDrag() {
        draft = null;
        dragId = "";
    }
    onEditingChanged: if (!editing) cancelDrag()

    Repeater {
        id: slots
        model: grid.controlIds
        delegate: ControlSlot {
            required property string modelData
            grid: slots.parent
            controlId: modelData
            content: slots.parent.host.controlContent(modelData)
        }
    }
    Row {
        id: lengthsRow
        width: grid.width
        readonly property bool wanted: grid.host.timerChoices && !IslandTimer.running && !grid.editing && grid.placeOf["timer"] !== undefined
        // 0 closed, 1 open: the space the row takes, its fade and the entry
        // of each length follow it.
        property real reveal: wanted ? 1 : 0
        Behavior on reveal {
            NumberAnimation { duration: Tokens.motion.normal; easing.type: Easing.OutCubic }
        }
        onRevealChanged: grid.scheduleLayout()
        visible: wanted || reveal > 0.001
        opacity: reveal
        spacing: Tokens.spacing.xs
        onWantedChanged: {
            // The keyboard goes to the first length as the choices appear.
            if (wanted)
                Qt.callLater(() => lengths.itemAt(0)?.forceActiveFocus());
        }
        onVisibleChanged: grid.scheduleLayout()
        onHeightChanged: grid.scheduleLayout()

        Accessible.role: Accessible.Grouping
        Accessible.name: i18nc("@title:group", "Timer length")

        Repeater {
            id: lengths
            model: [1, 5, 10, 15, 30]
            delegate: QQC2.Button {
                required property int modelData
                required property int index
                width: (lengthsRow.width - 4 * lengthsRow.spacing) / 5
                // Each length arrives a little after the one before it.
                readonly property real arrival: Math.max(0, Math.min(1, lengthsRow.reveal * 1.6 - index * 0.12))
                scale: 0.85 + 0.15 * arrival
                opacity: arrival
                text: i18nc("@action:button a timer's length in minutes", "%1 min", modelData)
                Accessible.name: i18ncp("@action:button accessible name", "Start a timer of %1 minute", "Start a timer of %1 minutes", modelData)
                Keys.onReturnPressed: clicked()
                onClicked: {
                    IslandTimer.start(modelData * 60);
                    grid.host.timerChoices = false;
                }
            }
        }
    }
}
