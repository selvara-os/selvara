// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Templates as T
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// A table of rows from the backend: sortable headers, optional totals above
// them, expandable rows, one selected row, the whole of it from the keyboard.
FocusScope {
    id: table

    // { key, title, width (0 takes the room left), numeric, total }
    property var columns: []
    property string emptyText: ""
    signal menuRequested()
    signal endRequested()

    // A place for the icon, so that names stay in line where some have none.
    property bool iconSlot: true
    // The same for the arrow of rows that open.
    property bool arrowSlot: true
    // The ring shows only while the keyboard is used.
    property bool keyboard: false
    // The scroll bar has its own room beside the last column.
    readonly property real room: width - Tokens.spacing.l
    readonly property real fixedWidth: columns.reduce((sum, c) => sum + c.width, 0)
    readonly property int flexible: columns.filter(c => c.width === 0).length
    readonly property real flexWidth: Math.max(150, (room - nameMinimum - fixedWidth) / Math.max(1, flexible))
    readonly property real nameMinimum: 220
    readonly property real nameWidth: flexible > 0 ? nameMinimum : Math.max(nameMinimum, room - fixedWidth)
    readonly property real contentWidth: nameWidth + fixedWidth + flexible * flexWidth

    function columnWidth(c) {
        return c.width === 0 ? flexWidth : c.width;
    }

    function selectIndex(index) {
        if (index < 0 || index >= list.count) {
            return;
        }
        list.currentIndex = index;
        backend.select(backend.rows.get(index).key);
        list.positionViewAtIndex(index, ListView.Contain);
    }

    function step(direction) {
        keyboard = true;
        let i = backend.rows.indexOfKey(backend.selected);
        do {
            i += direction;
        } while (i >= 0 && i < list.count && backend.rows.get(i).kind === "section");
        if (i < 0 && direction > 0) {
            i = 0;
        }
        selectIndex(i);
    }

    Flickable {
        id: sideways
        anchors.fill: parent
        contentWidth: table.contentWidth
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Row {
            id: header
            height: 52

            Repeater {
                model: [{ key: "name", title: i18nc("@title:column", "Name"), width: -1, numeric: false }].concat(table.columns)

                T.AbstractButton {
                    id: head
                    required property var modelData
                    readonly property bool sorted: backend.sortKey === modelData.key
                    readonly property string total: modelData.total ? (backend.totals[modelData.key] || "") : ""
                    width: modelData.width < 0 ? table.nameWidth : table.columnWidth(modelData)
                    height: header.height
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: i18nc("@action:button accessible", "Sort by %1", modelData.title) + (total ? ", " + total : "")
                    onClicked: backend.sortBy(modelData.key)

                    background: Rectangle {
                        color: head.hovered ? Tokens.color.controlHover : "transparent"
                        border.width: head.visualFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                        radius: Tokens.radius.row
                    }
                    contentItem: Column {
                        topPadding: Tokens.spacing.xs
                        leftPadding: Tokens.spacing.m
                        rightPadding: Tokens.spacing.m
                        spacing: Tokens.spacing.hair
                        Text {
                            width: head.width - 2 * Tokens.spacing.m
                            height: 22
                            text: head.total
                            horizontalAlignment: head.modelData.numeric ? Text.AlignRight : Text.AlignLeft
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.headline
                            font.weight: Tokens.font.semibold
                        }
                        Text {
                            width: head.width - 2 * Tokens.spacing.m
                            text: head.modelData.title + (head.sorted ? (backend.sortDescending ? "  ↓" : "  ↑") : "")
                            horizontalAlignment: head.modelData.numeric ? Text.AlignRight : Text.AlignLeft
                            elide: Text.ElideRight
                            color: head.sorted ? Tokens.color.text : Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.caption
                            font.weight: Tokens.font.medium
                        }
                    }
                }
            }
        }

        Rectangle {
            y: header.height
            width: table.contentWidth
            height: 1
            color: Tokens.color.separator
        }

        ListView {
            id: list
            y: header.height + 1
            width: table.contentWidth
            height: sideways.height - y
            clip: true
            model: backend.rows
            focus: true
            activeFocusOnTab: true
            reuseItems: true
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false
            Accessible.role: Accessible.Table
            Accessible.name: i18nc("@info accessible", "List")

            T.ScrollBar.vertical: T.ScrollBar {
                id: bar
                parent: table
                anchors.right: parent.right
                y: list.y
                height: list.height
                implicitWidth: 10
                padding: 2
                contentItem: Rectangle {
                    implicitWidth: 6
                    radius: width / 2
                    color: Tokens.color.controlPressed
                    visible: bar.size < 1
                }
            }

            Keys.onUpPressed: table.step(-1)
            Keys.onDownPressed: table.step(1)
            Keys.onPressed: event => {
                const row = backend.selection;
                if (event.key === Qt.Key_Right && row.expandable && !row.expanded
                        || event.key === Qt.Key_Left && row.expandable && row.expanded
                        || (event.key === Qt.Key_Return || event.key === Qt.Key_Space) && row.expandable) {
                    backend.toggleExpanded(row.key);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Delete) {
                    table.endRequested();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Menu || event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
                    table.menuRequested();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Home) {
                    table.selectIndex(0);
                    event.accepted = true;
                } else if (event.key === Qt.Key_End) {
                    table.selectIndex(list.count - 1);
                    event.accepted = true;
                }
            }

            delegate: Item {
                id: line
                required property var row
                required property int index
                readonly property bool isSection: row.kind === "section"
                readonly property bool current: backend.selected === row.key

                width: list.width
                height: isSection ? Tokens.spacing.rowCompact + Tokens.spacing.xs : 32

                Accessible.role: isSection ? Accessible.Heading : Accessible.Row
                Accessible.selected: current
                Accessible.onPressAction: {
                    if (!isSection) {
                        table.selectIndex(index);
                    }
                }
                Accessible.name: {
                    let parts = [row.name];
                    for (const c of table.columns) {
                        const cell = row.cells[c.key];
                        if (cell) {
                            parts.push(c.title + " " + (cell.text === "—" ? i18nc("@info accessible", "not available") : cell.text));
                        }
                    }
                    if (row.expandable) {
                        parts.push(row.expanded ? i18nc("@info accessible", "expanded") : i18nc("@info accessible", "collapsed"));
                    }
                    return parts.join(", ");
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1
                    radius: Tokens.radius.row
                    visible: !line.isSection
                    color: line.current ? Tokens.color.selectionTint : mouse.containsMouse ? Tokens.color.control : "transparent"
                    border.width: line.current && list.activeFocus && table.keyboard ? 2 : 0
                    border.color: Tokens.color.focusRing
                }

                Text {
                    visible: line.isSection
                    x: Tokens.spacing.m
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Tokens.spacing.xs
                    text: line.row.name
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    font.weight: Tokens.font.medium
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    enabled: !line.isSection
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPressed: event => {
                        table.keyboard = false;
                        list.forceActiveFocus(Qt.MouseFocusReason);
                        table.selectIndex(line.index);
                        if (event.button === Qt.RightButton) {
                            table.menuRequested();
                        }
                    }
                    onDoubleClicked: if (line.row.expandable) backend.toggleExpanded(line.row.key)
                }

                Row {
                    visible: !line.isSection
                    height: parent.height

                    Item {
                        width: table.nameWidth
                        height: parent.height
                        T.AbstractButton {
                            id: arrow
                            x: (table.arrowSlot ? Tokens.spacing.xs : Tokens.spacing.m) + line.row.depth * Tokens.spacing.xl
                            anchors.verticalCenter: parent.verticalCenter
                            width: table.arrowSlot ? 22 : 0
                            height: 22
                            visible: line.row.expandable
                            focusPolicy: Qt.NoFocus
                            Accessible.name: line.row.expanded ? i18nc("@action:button", "Collapse") : i18nc("@action:button", "Expand")
                            onClicked: backend.toggleExpanded(line.row.key)
                            contentItem: Item {
                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    width: 12
                                    height: 12
                                    source: line.row.expanded ? "go-down-symbolic" : "go-next-symbolic"
                                    isMask: true
                                    color: Tokens.color.textSecondary
                                }
                            }
                        }
                        Kirigami.Icon {
                            id: icon
                            x: arrow.x + arrow.width + (table.arrowSlot ? Tokens.spacing.xs : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            width: line.row.icon || table.iconSlot ? Tokens.size.iconSmall : 0
                            height: Tokens.size.iconSmall
                            visible: line.row.icon !== ""
                            source: line.row.icon
                            fallback: "application-x-executable"
                        }
                        Text {
                            anchors.left: icon.right
                            anchors.leftMargin: icon.width > 0 ? Tokens.spacing.s : 0
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.spacing.s
                            anchors.verticalCenter: parent.verticalCenter
                            text: line.row.name
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                        }
                    }

                    Repeater {
                        model: table.columns
                        Item {
                            id: box
                            required property var modelData
                            readonly property var cell: line.row.cells[modelData.key] || ({ text: "", heat: 0 })
                            width: table.columnWidth(modelData)
                            height: line.height
                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.spacing.m
                                anchors.rightMargin: Tokens.spacing.m
                                verticalAlignment: Text.AlignVCenter
                                horizontalAlignment: box.modelData.numeric ? Text.AlignRight : Text.AlignLeft
                                text: box.cell.text
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                // What weighs on the computer stands out, the
                                // idle rest stays quiet.
                                readonly property bool usage: ["cpu", "memory", "disk"].includes(box.modelData.key)
                                color: usage && box.cell.heat < 0.02 || box.cell.text === "—" ? Tokens.color.textSecondary : Tokens.color.text
                                font.family: Tokens.font.family
                                font.features: Tokens.font.tabular
                                font.pixelSize: Tokens.font.label
                                font.weight: usage && box.cell.heat > 0.4 ? Tokens.font.semibold : Tokens.font.regular
                            }
                        }
                    }
                }
            }
        }
    }

    Text {
        anchors.centerIn: parent
        width: Math.min(360, parent.width - Tokens.spacing.xxl)
        visible: list.count === 0
        text: backend.search ? i18nc("@info", "Nothing matches your search.") : table.emptyText
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.body
    }
}
