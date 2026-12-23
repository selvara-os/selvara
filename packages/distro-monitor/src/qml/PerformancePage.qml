// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import org.@DISTRO_ID@.design

// The resources with small live graphs at the left, the chosen one large at
// the right with its numbers.
RowLayout {
    id: page

    property string current: "cpu"
    property bool perProcessor: false
    readonly property var resources: backend.resources
    readonly property var resource: resources.find(r => r.key === current) || resources[0] || null

    readonly property bool hasCores: resource !== null && resource.cores.length > 1
    readonly property real graphHeight: Math.max(160, detail.height * 0.42)

    function move(direction) {
        const i = resources.findIndex(r => r.key === current) + direction;
        if (i >= 0 && i < resources.length) {
            current = resources[i].key;
        }
    }

    spacing: 0

    // The rows are kept while only their numbers change.
    ListModel { id: keys }
    onResourcesChanged: {
        const wanted = resources.map(r => r.key);
        let same = wanted.length === keys.count;
        for (let i = 0; same && i < wanted.length; ++i) {
            same = keys.get(i).key === wanted[i];
        }
        if (!same) {
            keys.clear();
            wanted.forEach(k => keys.append({ key: k }));
        }
    }

    ListView {
        id: list
        Layout.preferredWidth: page.width < 800 ? 190 : 250
        Layout.fillHeight: true
        Layout.margins: Tokens.spacing.l
        model: keys
        clip: true
        activeFocusOnTab: true
        spacing: Tokens.spacing.hair
        boundsBehavior: Flickable.StopAtBounds
        Accessible.role: Accessible.PageTabList
        Accessible.name: i18nc("@info accessible", "Resources")
        Keys.onUpPressed: page.move(-1)
        Keys.onDownPressed: page.move(1)

        delegate: T.AbstractButton {
            id: choice
            required property string key
            required property int index
            readonly property var data: page.resources[index] || ({ title: "", summary: "", series: [], second: [], maximum: 100 })
            width: list.width
            height: 56
            hoverEnabled: true
            focusPolicy: Qt.NoFocus
            Accessible.role: Accessible.PageTab
            Accessible.name: data.title + ", " + data.summary
            Accessible.checkable: true
            Accessible.checked: page.current === key
            onClicked: {
                page.current = key;
                list.forceActiveFocus(Qt.MouseFocusReason);
            }
            background: Rectangle {
                radius: Tokens.radius.row
                color: page.current === choice.key ? Tokens.color.selectionTint : choice.hovered ? Tokens.color.controlHover : "transparent"
                border.width: page.current === choice.key && list.activeFocus ? 2 : 0
                border.color: Tokens.color.focusRing
            }
            contentItem: Item {
                Column {
                    anchors.left: parent.left
                    anchors.right: small.left
                    anchors.margins: Tokens.spacing.m
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.spacing.hair
                    Text {
                        width: parent.width
                        text: choice.data.title
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                    }
                    Text {
                        width: parent.width
                        text: choice.data.summary
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.features: Tokens.font.tabular
                        font.pixelSize: Tokens.font.caption
                    }
                }
                Graph {
                    id: small
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.spacing.m
                    anchors.verticalCenter: parent.verticalCenter
                    width: choice.data.series.length > 0 && list.width > 200 ? 56 : 0
                    height: 24
                    grid: false
                    series: choice.data.series
                    second: choice.data.second
                    maximum: choice.data.maximum
                }
            }
        }
    }

    Rectangle {
        Layout.fillHeight: true
        Layout.preferredWidth: 1
        color: Tokens.color.separator
    }

    Flickable {
        id: detail
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentHeight: column.implicitHeight + 2 * Tokens.spacing.xl
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: column
            x: Tokens.spacing.xl
            y: Tokens.spacing.l
            width: detail.width - 2 * Tokens.spacing.xl
            spacing: Tokens.spacing.m
            visible: page.resource !== null

            // What it is, and how busy now.
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.hair
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.l
                    Text {
                        text: page.resource ? page.resource.title : ""
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.title
                        font.weight: Tokens.font.semibold
                        Accessible.role: Accessible.Heading
                    }
                    Text {
                        Layout.fillWidth: true
                        text: page.resource ? page.resource.summary : ""
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.features: Tokens.font.tabular
                        font.pixelSize: Tokens.font.title
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: page.resource ? page.resource.model : ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.label
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.s
                Text {
                    Layout.fillWidth: true
                    text: page.resource && !(page.perProcessor && page.hasCores) ? page.resource.graphTitle : ""
                    wrapMode: Text.Wrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
                SegmentedControl {
                    visible: page.hasCores
                    accessibleName: i18nc("@info accessible", "Processors")
                    model: [i18nc("@option all processors as one", "Overall"), i18nc("@option:check", "Each processor")]
                    currentIndex: page.perProcessor ? 1 : 0
                    onActivated: index => page.perProcessor = index === 1
                }
                Text {
                    visible: !page.hasCores
                    text: page.resource ? page.resource.maximumText : ""
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
            }

            Graph {
                Layout.fillWidth: true
                Layout.preferredHeight: page.graphHeight
                visible: page.resource !== null && page.resource.series.length > 0 && !(page.perProcessor && page.hasCores)
                series: page.resource ? page.resource.series : []
                second: page.resource ? page.resource.second : []
                maximum: page.resource ? page.resource.maximum : 100
                Accessible.role: Accessible.Chart
                Accessible.name: page.resource ? page.resource.title + ", " + page.resource.summary : ""
            }

            // One column for each processor, on the same line as the graph.
            Row {
                id: cores
                Layout.fillWidth: true
                Layout.preferredHeight: page.graphHeight
                visible: page.perProcessor && page.hasCores
                spacing: count > 16 ? Tokens.spacing.xs : Tokens.spacing.s
                readonly property int count: page.resource ? page.resource.cores.length : 0
                Repeater {
                    model: cores.count
                    Item {
                        id: core
                        required property int index
                        readonly property real value: page.resource.cores[index] || 0
                        width: (cores.width - (cores.count - 1) * cores.spacing) / cores.count
                        height: cores.height
                        Accessible.role: Accessible.StaticText
                        Accessible.name: i18nc("@item processor number and use", "%1: %2%", index + 1, Math.round(value))
                        Rectangle {
                            id: track
                            width: parent.width
                            height: parent.height - number.height - Tokens.spacing.xs
                            radius: Tokens.radius.s
                            color: Tokens.color.control
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: Math.max(2, parent.height * core.value / 100)
                                radius: Math.min(parent.radius, height / 2)
                                color: Tokens.color.accent
                                Behavior on height {
                                    enabled: Tokens.motion.enabled
                                    NumberAnimation { duration: Tokens.motion.normal; easing.type: Easing.OutCubic }
                                }
                            }
                        }
                        Text {
                            id: number
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: core.width > 14
                            text: core.index + 1
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.small
                        }
                    }
                }
            }

            // Its numbers, a name and a value to a line, in two columns.
            GridLayout {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.m
                columns: width > 480 ? 2 : 1
                columnSpacing: Tokens.spacing.xxl
                rowSpacing: 0
                Repeater {
                    model: page.resource ? page.resource.facts.length : 0
                    Item {
                        id: line
                        required property int index
                        readonly property var fact: page.resource.facts[index] || ({ label: "", value: "" })
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        implicitHeight: Math.max(Tokens.spacing.rowCompact, value.implicitHeight + Tokens.spacing.s * 2)
                        Accessible.role: Accessible.StaticText
                        Accessible.name: fact.label + ": " + fact.value
                        Text {
                            id: name
                            y: Tokens.spacing.s
                            text: line.fact.label
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                        }
                        Text {
                            id: value
                            anchors.left: name.right
                            anchors.leftMargin: Tokens.spacing.m
                            anchors.right: parent.right
                            y: Tokens.spacing.s
                            horizontalAlignment: Text.AlignRight
                            wrapMode: Text.WrapAnywhere
                            text: line.fact.value
                            textFormat: Text.PlainText
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.features: Tokens.font.tabular
                            font.pixelSize: Tokens.font.label
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: Tokens.color.separator
                        }
                    }
                }
            }
        }
    }
}
