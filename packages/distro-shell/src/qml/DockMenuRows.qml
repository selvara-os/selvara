/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// The rows of the dock menu (DockMenu.qml), apart from its surface so that
// the pictures of the tests draw the real rows. The list shown is the
// entries of DockMenu with the opened group's rows in place. Besides the
// plain row and the separator, a row can be a slider (kind "slider": text,
// iconName, value from 0 to 100, setValue: function) and a row that does
// its work and stays open (keepOpen: true, for a switch such as Mute).
ColumnLayout {
    id: rows

    // The rows of the menu, and the one whose children are shown in place
    // under it (-1 for none).
    property var entries: []
    property int expandedIndex: -1
    // Groups opened in place by path ("2", "2.1": the row's position at each
    // level), for menus whose groups hold groups (the application menus of
    // the top bar). expandedIndex stays the way to open one top-level group.
    property var expandedKeys: []
    function isExpanded(path) {
        return expandedKeys.indexOf(path) >= 0 || (expandedIndex >= 0 && path === String(expandedIndex));
    }
    readonly property var shown: {
        const out = [];
        const add = (list, prefix, depth, position) => {
            for (let i = 0; i < list.length; ++i) {
                const entry = list[i];
                if (entry.visible === false)
                    continue;
                const path = prefix + i;
                const top = depth === 0 ? i : position;
                out.push(Object.assign({ position: top, path: path, depth: depth, child: depth > 0 }, entry));
                if (entry.children && isExpanded(path))
                    add(entry.children, path + ".", depth + 1, top);
            }
        };
        add(entries, "", 0, -1);
        return out;
    }
    // A row that closes the menu was chosen (it is not run yet), and a row
    // that opens or closes its group.
    signal chosen(var entry)
    signal groupToggled(int position)
    // The same, with the row's path (see expandedKeys).
    signal pathToggled(string path)
    // The title for screen readers.
    property string title: ""

    spacing: 0

    Accessible.role: Accessible.PopupMenu
    Accessible.name: title

    function firstRow() {
        for (let i = 0; i < children.length; ++i) {
            const row = children[i].item;
            if (row && row.enabled && row.focusPolicy !== undefined && children[i].visible)
                return row;
        }
        return null;
    }
    // The row after (or before) the one that has the focus, not the one
    // after the column itself, which is always the first (or the last).
    function moveFocus(forward) {
        const current = Window.window ? Window.window.activeFocusItem : null;
        (current || rows).nextItemInFocusChain(forward).forceActiveFocus();
    }
    Keys.onUpPressed: moveFocus(false)
    Keys.onDownPressed: moveFocus(true)

    Repeater {
        model: rows.shown

        delegate: Loader {
            id: slot
            required property var modelData
            Layout.fillWidth: true
            sourceComponent: modelData.kind === "separator" ? separator : modelData.kind === "slider" ? slider : row
            readonly property var entry: modelData
        }
    }

    // A line between groups; the shared MenuSeparator takes its margins
    // from a layout, which a Loader hides.
    Component {
        id: separator
        Item {
            implicitHeight: 1 + Tokens.spacing.xs * 2
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: Tokens.spacing.xs
                anchors.bottomMargin: Tokens.spacing.xs
                anchors.leftMargin: Tokens.spacing.s
                anchors.rightMargin: Tokens.spacing.s
                color: Tokens.color.separator
            }
        }
    }

    // A level, set by dragging or with Left and Right (Whisper, ADR-0475).
    // Up and Down belong to the menu's rows, so they leave the slider.
    Component {
        id: slider
        Item {
            readonly property var entry: parent.entry
            // The keyboard reaches the slider through the menu's focus
            // chain like a row.
            readonly property alias focusPolicy: control.focusPolicy
            implicitHeight: control.implicitHeight + Tokens.spacing.xs * 2
            implicitWidth: control.implicitWidth + Tokens.spacing.s * 2
            enabled: entry.enabled !== false
            onActiveFocusChanged: if (activeFocus) control.forceActiveFocus()

            PanelSlider {
                id: control
                anchors.fill: parent
                anchors.margins: Tokens.spacing.xs
                anchors.leftMargin: Tokens.spacing.s
                anchors.rightMargin: Tokens.spacing.s
                focusPolicy: Qt.StrongFocus
                from: 0
                to: 100
                stepSize: 5
                value: entry.value
                iconName: entry.iconName || ""
                Accessible.name: entry.text
                // A slider takes Up and Down for itself unless told not to.
                Keys.onUpPressed: event => { event.accepted = true; control.nextItemInFocusChain(false).forceActiveFocus(); }
                Keys.onDownPressed: event => { event.accepted = true; control.nextItemInFocusChain(true).forceActiveFocus(); }
                onMoved: if (entry.setValue) entry.setValue(Math.round(value))
            }
        }
    }

    Component {
        id: row
        MenuRow {
            readonly property var entry: parent.entry
            // A switch that stays open shows its own new state.
            property bool on: entry.checked === true
            text: entry.text
            enabled: entry.enabled !== false
            indent: entry.depth * Tokens.spacing.m
            iconName: entry.iconName || ""
            hint: entry.hint || ""
            checkable: entry.checkable === true
            checked: on
            expandable: !!entry.children
            expanded: rows.isExpanded(entry.path)
            onClicked: {
                if (entry.children) {
                    rows.groupToggled(entry.position);
                    rows.pathToggled(entry.path);
                    return;
                }
                if (entry.keepOpen === true) {
                    on = !on;
                    entry.run();
                    return;
                }
                rows.chosen(entry);
            }
        }
    }
}
