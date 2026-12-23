// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Desktops: the desktops and their names, and how one gives way
// to the next. Everything applies at once.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_desktops"

    SettingsColumn {
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Your desktops")
            footer: i18ndc(root.domain, "@info", "When you remove a desktop, its windows move to another one.")
            Repeater {
                // By number: a rename keeps the row and its focus.
                model: kcm.desktops.length
                delegate: SettingsRow {
                    id: desktop
                    required property int index
                    readonly property var entry: kcm.desktops[index] ?? ({ id: "", name: "" })
                    text: i18ndc(root.domain, "@label %1 is a number", "Desktop %1", index + 1)
                    RowLayout {
                        spacing: Tokens.spacing.s
                        QQC2.TextField {
                            objectName: "name" + desktop.index
                            implicitWidth: 220
                            text: desktop.entry.name
                            onEditingFinished: if (text !== desktop.entry.name) kcm.renameDesktop(desktop.entry.id, text)
                            Accessible.name: i18ndc(root.domain, "@label accessible name %1 is a number", "Name of desktop %1", desktop.index + 1)
                        }
                        QQC2.Button {
                            objectName: "remove" + desktop.index
                            enabled: kcm.desktops.length > 1
                            text: i18ndc(root.domain, "@action:button", "Remove")
                            onClicked: kcm.removeDesktop(desktop.entry.id)
                            Accessible.name: i18ndc(root.domain, "@action:button accessible name %1 is a desktop", "Remove %1", desktop.entry.name)
                        }
                    }
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "One more desktop")
                QQC2.Button {
                    objectName: "add"
                    enabled: kcm.canAdd
                    text: i18ndc(root.domain, "@action:button", "Add Desktop")
                    onClicked: kcm.addDesktop()
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Switching")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Animation")
                SegmentedControl {
                    objectName: "animation"
                    model: [i18ndc(root.domain, "@option:radio desktop animation", "Slide"),
                            i18ndc(root.domain, "@option:radio desktop animation", "Fade"),
                            i18ndc(root.domain, "@option:radio desktop animation", "None")]
                    currentIndex: kcm.animation
                    accessibleName: i18ndc(root.domain, "@label", "Animation")
                    onActivated: index => kcm.animation = index
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Go around at the ends")
                description: i18ndc(root.domain, "@info", "After the last desktop comes the first one again.")
                QQC2.Switch {
                    objectName: "wraps"
                    checked: kcm.wraps
                    onToggled: kcm.wraps = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Go around at the ends")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Original switching settings")
                QQC2.Button {
                    objectName: "defaults"
                    text: i18ndc(root.domain, "@action:button", "Restore Defaults")
                    onClicked: kcm.restoreDefaults()
                }
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Keys to switch desktops")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open Keyboard Shortcuts")
                    onClicked: kcm.openPage("kcm_@DISTRO_ID@_shortcuts")
                }
            }
        }
    }
}
