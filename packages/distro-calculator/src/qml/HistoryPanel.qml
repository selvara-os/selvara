/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.selvara.controls as SelvaraControls
import org.selvara.design

Rectangle {
    id: root

    required property var calculator
    property string searchText: ""
    signal calculationSelected()
    color: Tokens.color.surface1
    radius: Tokens.radius.panel
    implicitWidth: 280
    Layout.preferredWidth: 280
    Layout.minimumWidth: 220
    Layout.maximumWidth: 320
    Layout.fillHeight: true

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        spacing: Tokens.spacing.m

        RowLayout {
            Layout.fillWidth: true
            QQC2.Label {
                Layout.fillWidth: true
                text: i18n("History")
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.title
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
            }
            SelvaraControls.ToolButton {
                text: i18n("Clear")
                Accessible.name: i18n("Clear calculation history")
                onClicked: root.calculator.clearHistory()
            }
        }

        SelvaraControls.TextField {
            id: search
            Layout.fillWidth: true
            placeholderText: i18n("Search calculations")
            Accessible.name: i18n("Search history")
            onTextEdited: root.searchText = text
        }

        ListView {
            id: entries
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Tokens.spacing.xs
            model: root.calculator.history.map((entry, row) => ({ expression: entry.expression, answer: entry.answer, row: row })).filter(entry =>
                entry.expression.toLowerCase().includes(root.searchText.toLowerCase())
                || entry.answer.toLowerCase().includes(root.searchText.toLowerCase()))
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: entries.width
                height: entryColumn.implicitHeight + Tokens.spacing.m * 2
                radius: Tokens.radius.tile
                color: Tokens.color.control
                Accessible.name: modelData.expression + ", " + i18n("result") + " " + modelData.answer

                ColumnLayout {
                    id: entryColumn
                    anchors.fill: parent
                    anchors.margins: Tokens.spacing.m
                    spacing: Tokens.spacing.xs
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: modelData.expression
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: modelData.answer
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.headline
                            font.features: Tokens.font.tabular
                            elide: Text.ElideRight
                        }
                        SelvaraControls.ToolButton {
                            text: i18n("Copy")
                            Accessible.name: i18n("Copy result")
                            onClicked: root.calculator.copyText(modelData.answer)
                        }
                        SelvaraControls.ToolButton {
                            text: i18n("Use")
                            Accessible.name: i18n("Use this calculation again")
                            onClicked: {
                                root.calculator.selectHistory(modelData.row)
                                root.calculationSelected()
                            }
                        }
                    }
                }
            }
            QQC2.Label {
                anchors.centerIn: parent
                visible: entries.count === 0
                text: root.searchText.length > 0 ? i18n("No matches") : i18n("Your calculations will appear here")
                color: Tokens.color.textSecondary
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                Accessible.name: text
            }
        }
    }
}
