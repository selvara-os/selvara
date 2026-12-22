// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_shortcuts"
    // The key Qt calls Meta, by the name on the keyboard (as Accessibility
    // writes it).
    readonly property string metaName: Appearance.shortcutScheme === "macos"
        ? i18ndc(root.domain, "@info key name", "Control") : i18ndc(root.domain, "@info key name", "Super")

    QQC2.ButtonGroup {
        id: schemes
    }

    SettingsColumn {
        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@option:radio", "macOS")
                description: i18ndc(root.domain, "@info", "The key next to the space bar works as Command: Command+C, Command+V, Command+Z, Command+W, Command+Q and Command+Space for Search. The Ctrl key works as Option, and Option+Tab switches windows. Command+Tab and Command+Left/Right do not do what they do on a Mac yet: they act as Ctrl+Tab and Ctrl+Left/Right.")
                QQC2.RadioButton {
                    QQC2.ButtonGroup.group: schemes
                    checked: Appearance.shortcutScheme === "macos"
                    onToggled: if (checked) Appearance.shortcutScheme = "macos"
                    Accessible.name: i18ndc(root.domain, "@option:radio", "macOS")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:radio", "Linux")
                description: i18ndc(root.domain, "@info", "Ctrl for application shortcuts (Ctrl+C, Ctrl+V), the Super key for the desktop (Super+Space opens Search), Alt+Tab to switch windows.")
                QQC2.RadioButton {
                    QQC2.ButtonGroup.group: schemes
                    checked: Appearance.shortcutScheme === "linux"
                    onToggled: if (checked) Appearance.shortcutScheme = "linux"
                    Accessible.name: i18ndc(root.domain, "@option:radio", "Linux")
                }
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Press the Super key to open")
                description: i18ndc(root.domain, "@info", "The key with the logo of your computer or a window, pressed and let go on its own.")
                QQC2.ComboBox {
                    id: superKeyChoice
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var choices: ["search", "startmenu", "applications", "panorama", "app", "none"]
                    model: [i18ndc(root.domain, "@item:inlistbox what the Super key opens", "Search"),
                            i18ndc(root.domain, "@item:inlistbox what the Super key opens", "Start Menu"),
                            i18ndc(root.domain, "@item:inlistbox what the Super key opens", "Applications"),
                            i18ndc(root.domain, "@item:inlistbox what the Super key opens", "Panorama"),
                            i18ndc(root.domain, "@item:inlistbox what the Super key opens", "An application of my choice"),
                            i18ndc(root.domain, "@item:inlistbox what the Super key opens", "Nothing")]
                    currentIndex: Math.max(0, choices.indexOf(kcm.superKey))
                    onActivated: index => {
                        // An application is always chosen: the first of the list until the user picks one.
                        if (choices[index] === "app" && kcm.superKeyApp.length === 0 && kcm.apps.length > 0) {
                            kcm.superKeyApp = kcm.apps[0].id;
                        }
                        kcm.superKey = choices[index];
                    }
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Press the Super key to open")
                }
            }
            SettingsRow {
                visible: kcm.superKey === "app"
                text: i18ndc(root.domain, "@label:listbox", "Application")
                QQC2.ComboBox {
                    id: appChoice
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    textRole: "name"
                    valueRole: "id"
                    model: kcm.apps
                    currentIndex: Math.max(0, indexOfValue(kcm.superKeyApp))
                    onActivated: index => kcm.superKeyApp = valueAt(index)
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Application")
                }
            }
        }

        // Tiled windows (ADR-0795, ADR-0906): the set of keys.
        SettingsGroup {
            visible: kcm.tilingShortcuts.length > 0
            title: i18ndc(root.domain, "@title:group", "Keys for Tiled Windows")
            footer: i18ndc(root.domain, "@info", "Hyprland's keys apply only while tiled windows are on. Keys they borrow come back when you turn them off.")
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Shortcut set")
                description: Appearance.shortcutScheme === "macos"
                    ? i18ndc(root.domain, "@info", "With the macOS keys, Hyprland's set uses the Control key and takes over some of its shortcuts.") : ""
                QQC2.ComboBox {
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var sets: ["selvara", "hyprland"]
                    model: [i18ndc(root.domain, "@item:inlistbox shortcut set", "@DISTRO_NAME@ only"),
                            i18ndc(root.domain, "@item:inlistbox shortcut set", "Hyprland")]
                    currentIndex: sets.indexOf(kcm.tilingSet)
                    onActivated: index => kcm.tilingSet = sets[index]
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Shortcut set")
                }
            }
            Repeater {
                model: kcm.tilingSet === "hyprland" ? kcm.hyprland : []
                delegate: SettingsRow {
                    required property var modelData
                    text: modelData.text
                    QQC2.Label {
                        width: Math.min(implicitWidth, 260)
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignRight
                        text: modelData.keys.replace(/Meta/g, root.metaName)
                    }
                }
            }
        }

        SettingsGroup {
            visible: kcm.tilingShortcuts.length > 0 && kcm.movedAside.length > 0
            title: i18ndc(root.domain, "@title:group", "Moved Aside While Tiled Windows Are On")
            Repeater {
                model: kcm.movedAside
                delegate: SettingsRow {
                    required property var modelData
                    text: modelData.action
                    QQC2.Label {
                        text: modelData.key.replace(/Meta/g, root.metaName)
                    }
                }
            }
        }

        // The keys of tiled windows: Settings > General turns them on.
        SettingsGroup {
            visible: kcm.tilingShortcuts.length > 0
            title: i18ndc(root.domain, "@title:group", "Tiled Windows")
            footer: i18ndc(root.domain, "@info", "These keys work while tiled windows are on, in Settings > General or in the Control Center.")

            Repeater {
                model: kcm.tilingShortcuts
                delegate: SettingsRow {
                    required property var modelData
                    text: modelData.text
                    Row {
                        spacing: Tokens.spacing.s
                        ShortcutField {
                            metaName: root.metaName
                            keySequence: modelData.shortcut
                            // The clear button sat under the card's edge in
                            // the first row (Nightly 4, item 24): Reset
                            // brings the default back.
                            showClearButton: false
                            modifierlessAllowed: false
                            onKeySequenceModified: kcm.setTilingShortcut(modelData.index, keySequence)
                            Accessible.name: modelData.text
                        }
                        QQC2.Button {
                            visible: !modelData.isDefault
                            text: i18ndc(root.domain, "@action:button", "Reset")
                            onClicked: kcm.resetTilingShortcut(modelData.index)
                            Accessible.name: i18ndc(root.domain, "@action:button %1 is a shortcut's name", "Reset %1", modelData.text)
                        }
                    }
                }
            }
        }
    }
}
