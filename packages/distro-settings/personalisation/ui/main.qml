// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_personalisation"

    SettingsColumn {
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Taskbar")
            footer: i18ndc(root.domain, "@info", "Position, size, hiding, the status area and the launcher are in the Taskbar page. Color, window buttons, glass and motion are in Appearance.")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Taskbar")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open Taskbar Settings")
                    onClicked: kcm.openPage("kcm_@DISTRO_ID@_taskbar")
                }
            }
        }

        SettingsGroup {
            id: tilesGroup
            title: i18ndc(root.domain, "@title:group", "Control Center")
            footer: i18ndc(root.domain, "@info", "Drag a control to move it. With the keyboard, choose a control and press Alt with the Up or Down arrow, or use the arrow buttons. To resize controls, choose Edit Controls in the Control Center.")

            // The shown tiles in order, each with a handle to drag it, arrow
            // buttons and a switch to hide it.
            Column {
                id: tiles
                Layout.fillWidth: true
                readonly property real rowHeight: Tokens.spacing.rowLarge

                Repeater {
                    id: shownRepeater
                    model: kcm.shownTiles
                    delegate: Item {
                        id: tileRow
                        required property var modelData
                        required property int index
                        width: tiles.width
                        height: tiles.rowHeight
                        z: dragHandler.active ? 2 : 1
                        activeFocusOnTab: true
                        Accessible.role: Accessible.ListItem
                        Accessible.name: tileRow.modelData.name
                        Accessible.description: i18ndc(root.domain, "@info accessible description", "Position %1 of %2", tileRow.index + 1, kcm.shownTiles.length)

                        Keys.onPressed: event => {
                            if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Up) {
                                kcm.moveTile(index, index - 1);
                                event.accepted = true;
                            } else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Down) {
                                kcm.moveTile(index, index + 1);
                                event.accepted = true;
                            }
                        }

                        Rectangle {
                            id: card
                            width: parent.width
                            height: parent.height
                            color: dragHandler.active ? Tokens.color.controlHover : tileRow.activeFocus ? Tokens.color.control : "transparent"
                            radius: Tokens.radius.s
                            border.width: tileRow.activeFocus ? 2 : 0
                            border.color: Appearance.accentColor
                            y: 0

                            DragHandler {
                                id: dragHandler
                                target: card
                                xAxis.enabled: false
                                yAxis.minimum: -tileRow.index * tiles.rowHeight
                                yAxis.maximum: (kcm.shownTiles.length - 1 - tileRow.index) * tiles.rowHeight
                                onActiveChanged: {
                                    if (!active) {
                                        const target = Math.max(0, Math.min(kcm.shownTiles.length - 1, tileRow.index + Math.round(card.y / tiles.rowHeight)));
                                        card.y = 0;
                                        kcm.moveTile(tileRow.index, target);
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.spacing.l
                                anchors.rightMargin: Tokens.spacing.l
                                spacing: Tokens.spacing.m
                                Kirigami.Icon {
                                    source: "handle-sort"
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                    opacity: 0.6
                                }
                                Kirigami.Icon {
                                    source: tileRow.modelData.icon
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                }
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: tileRow.modelData.name
                                    color: Tokens.color.text
                                    elide: Text.ElideRight
                                }
                                QQC2.ToolButton {
                                    icon.name: "go-up"
                                    enabled: tileRow.index > 0
                                    onClicked: kcm.moveTile(tileRow.index, tileRow.index - 1)
                                    Accessible.name: i18ndc(root.domain, "@action:button accessible name", "Move %1 up", tileRow.modelData.name)
                                }
                                QQC2.ToolButton {
                                    icon.name: "go-down"
                                    enabled: tileRow.index < kcm.shownTiles.length - 1
                                    onClicked: kcm.moveTile(tileRow.index, tileRow.index + 1)
                                    Accessible.name: i18ndc(root.domain, "@action:button accessible name", "Move %1 down", tileRow.modelData.name)
                                }
                                QQC2.Switch {
                                    checked: true
                                    onToggled: kcm.setTileShown(tileRow.modelData.id, false)
                                    Accessible.name: i18ndc(root.domain, "@option:check accessible name", "Show %1", tileRow.modelData.name)
                                }
                            }
                        }
                    }
                }

                Repeater {
                    model: kcm.hiddenTiles
                    delegate: Item {
                        id: hiddenRow
                        required property var modelData
                        width: tiles.width
                        height: tiles.rowHeight
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Tokens.spacing.l
                            anchors.rightMargin: Tokens.spacing.l
                            spacing: Tokens.spacing.m
                            Item {
                                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                            }
                            Kirigami.Icon {
                                source: hiddenRow.modelData.icon
                                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                opacity: 0.5
                            }
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: hiddenRow.modelData.name
                                color: Tokens.color.textSecondary
                                elide: Text.ElideRight
                            }
                            QQC2.Switch {
                                checked: false
                                onToggled: kcm.setTileShown(hiddenRow.modelData.id, true)
                                Accessible.name: i18ndc(root.domain, "@option:check accessible name", "Show %1", hiddenRow.modelData.name)
                            }
                        }
                    }
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Original controls")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Restore Defaults")
                    onClicked: kcm.resetTiles()
                }
            }
        }

        LockClockSettings {
            config: kcm.lockClock
            domain: root.domain
        }
    }
}
