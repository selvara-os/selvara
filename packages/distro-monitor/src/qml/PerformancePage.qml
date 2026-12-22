// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import org.@DISTRO_ID@.design
import org.@DISTRO_ID@.controls as Controls

// The resources with small live graphs at the left, the chosen one large at
// the right with its numbers.
RowLayout {
    id: page

    property string current: "cpu"
    property bool perProcessor: false
    readonly property var resources: backend.resources
    readonly property var resource: resources.find(r => r.key === current) || resources[0] || null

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
        Layout.preferredWidth: page.width < 700 ? 190 : 270
        Layout.fillHeight: true
        Layout.margins: Tokens.spacing.s
        model: keys
        clip: true
        activeFocusOnTab: true
        spacing: Tokens.spacing.xs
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
            height: 64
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
                radius: Tokens.radius.tile
                color: page.current === choice.key ? Tokens.color.selectionTint : choice.hovered ? Tokens.color.controlHover : "transparent"
                border.width: page.current === choice.key && list.activeFocus ? 2 : 0
                border.color: Tokens.color.focusRing
            }
            contentItem: Item {
                Graph {
                    id: small
                    x: Tokens.spacing.s
                    anchors.verticalCenter: parent.verticalCenter
                    width: 64
                    height: 44
                    grid: false
                    series: choice.data.series
                    second: choice.data.second
                    maximum: choice.data.maximum
                }
                Column {
                    anchors.left: small.right
                    anchors.right: parent.right
                    anchors.margins: Tokens.spacing.s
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
                        font.weight: Tokens.font.semibold
                    }
                    Text {
                        width: parent.width
                        text: choice.data.summary
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.data
                        font.pixelSize: Tokens.font.small
                    }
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
                }
                Text {
                    Layout.fillWidth: true
                    text: page.resource ? page.resource.model : ""
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.body
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: page.resource ? page.resource.graphTitle : ""
                    wrapMode: Text.Wrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
                Controls.Button {
                    visible: page.resource !== null && page.resource.cores.length > 1
                    text: i18nc("@option:check", "Each processor")
                    checkable: true
                    checked: page.perProcessor
                    onToggled: page.perProcessor = checked
                }
                Text {
                    text: page.resource ? page.resource.maximumText : ""
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.data
                    font.pixelSize: Tokens.font.caption
                }
            }

            Graph {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(180, detail.height * 0.45)
                visible: !(page.perProcessor && page.resource && page.resource.cores.length > 1)
                series: page.resource ? page.resource.series : []
                second: page.resource ? page.resource.second : []
                maximum: page.resource ? page.resource.maximum : 100
                Accessible.role: Accessible.Chart
                Accessible.name: page.resource ? page.resource.title + ", " + page.resource.summary : ""
            }

            Grid {
                Layout.fillWidth: true
                visible: page.perProcessor && page.resource !== null && page.resource.cores.length > 1
                columns: Math.max(2, Math.floor(width / 100))
                spacing: Tokens.spacing.s
                Repeater {
                    model: page.resource ? page.resource.cores.length : 0
                    Rectangle {
                        required property int index
                        readonly property real value: page.resource.cores[index] || 0
                        width: (column.width - (parent.columns - 1) * parent.spacing) / parent.columns
                        height: 56
                        radius: Tokens.radius.tile
                        color: Tokens.color.surface1
                        border.width: 1
                        border.color: Tokens.color.border
                        Accessible.role: Accessible.StaticText
                        Accessible.name: label.text
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: parent.height * parent.value / 100
                            radius: Math.min(parent.radius, height / 2)
                            color: Qt.alpha(Tokens.color.accent, 0.30)
                        }
                        Text {
                            id: label
                            anchors.centerIn: parent
                            text: i18nc("@item processor number and use", "%1: %2%", parent.index, Math.round(parent.value))
                            color: Tokens.color.text
                            font.family: Tokens.font.data
                            font.pixelSize: Tokens.font.caption
                        }
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.s
                spacing: Tokens.spacing.l
                Repeater {
                    model: page.resource ? page.resource.facts.length : 0
                    Column {
                        required property int index
                        readonly property var fact: page.resource.facts[index] || ({ label: "", value: "" })
                        width: Math.max(150, value.implicitWidth)
                        spacing: Tokens.spacing.hair
                        Accessible.role: Accessible.StaticText
                        Accessible.name: fact.label + ": " + fact.value
                        Text {
                            text: parent.fact.label
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.caption
                        }
                        Text {
                            id: value
                            text: parent.fact.value
                            textFormat: Text.PlainText
                            color: Tokens.color.text
                            font.family: Tokens.font.data
                            font.pixelSize: Tokens.font.headline
                        }
                    }
                }
            }
        }
    }
}
