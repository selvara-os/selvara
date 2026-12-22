/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// The sound devices of one kind (outputs or inputs) in the Control Center's
// Sound page (ADR-0946): a row each (MenuItemRow, like the devices of the
// Bluetooth page), with a symbol for what it is, its name as people say it,
// a word when it is muted or very quiet, and the accent on the one in use.
// A click, or Return, chooses a device; Up and Down move between the rows.
//
// The rows follow the devices by their id, so a device whose level changes
// keeps its row (and the keyboard focus), and one that comes or goes is
// simply added or removed.
Item {
    id: list

    // AudioControl.outputs or AudioControl.inputs.
    property var devices: []
    // Whether the level of an input is shown on every row.
    property bool showLevel: false
    // What the list is, for screen readers.
    property string accessibleName: ""

    signal chosen(int id)

    implicitHeight: column.implicitHeight
    implicitWidth: column.implicitWidth

    Accessible.role: Accessible.Grouping
    Accessible.name: accessibleName

    ListModel {
        id: rows
    }

    // "id" cannot be a role of a model: the row calls it deviceId.
    function rowOf(device) {
        return {
            deviceId: device.id, name: device.name, symbol: device.icon, current: device.current,
            muted: device.muted, volume: device.volume, note: device.note
        };
    }
    function sync() {
        const wanted = list.devices;
        for (let i = rows.count - 1; i >= 0; --i) {
            if (!wanted.some(d => d.id === rows.get(i).deviceId))
                rows.remove(i);
        }
        wanted.forEach((device, index) => {
            let at = -1;
            for (let i = 0; i < rows.count; ++i) {
                if (rows.get(i).deviceId === device.id) {
                    at = i;
                    break;
                }
            }
            if (at < 0) {
                rows.insert(index, rowOf(device));
                return;
            }
            if (at !== index)
                rows.move(at, index, 1);
            rows.set(index, rowOf(device));
        });
    }
    onDevicesChanged: sync()
    Component.onCompleted: sync()

    Column {
        id: column
        width: parent.width
        spacing: 0

        Repeater {
            model: rows
            delegate: MenuItemRow {
                id: row

                required property int deviceId
                required property string name
                required property string symbol
                required property bool current
                required property bool muted
                required property int volume
                required property string note

                objectName: "audioDevice"
                width: column.width
                text: row.name
                iconName: row.symbol
                // The one in use has the accent, as the connected device of
                // the Bluetooth page does; the colour changes smoothly.
                active: row.current
                // Only when something is wrong with it.
                subtitle: row.note
                // The level of a microphone, on every row.
                trailingText: list.showLevel && !row.muted ? i18nc("@info:status a level in percent", "%1%", row.volume) : ""
                onClicked: list.chosen(row.deviceId)

                // One choice among a few: radio buttons for screen readers.
                Accessible.role: Accessible.RadioButton
                Accessible.checked: row.current
                Accessible.name: row.name
                Accessible.description: [row.note, row.trailingText].filter(part => part.length > 0).join(", ")
                Keys.onDownPressed: {
                    const next = row.nextItemInFocusChain(true);
                    if (next)
                        next.forceActiveFocus(Qt.TabFocusReason);
                }
                Keys.onUpPressed: {
                    const previous = row.nextItemInFocusChain(false);
                    if (previous)
                        previous.forceActiveFocus(Qt.BacktabFocusReason);
                }
            }
        }
    }
}
