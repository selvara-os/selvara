// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Accessibility (ADR-0168): every switch applies at once.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_accessibility"
    // The modifier KWin's zoom shortcuts use: the Control key in the macOS
    // scheme, the Super key in the Linux scheme.
    readonly property string zoomKey: Appearance.shortcutScheme === "macos"
        ? i18ndc(domain, "@info key name", "Control") : i18ndc(domain, "@info key name", "Super")

    SettingsColumn {
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Vision")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Screen reader")
                description: kcm.screenReaderInstalled
                    ? i18ndc(root.domain, "@info", "Reads aloud what is on the screen (Orca).")
                    : i18ndc(root.domain, "@info", "The Orca screen reader is not installed.")
                QQC2.Switch {
                    enabled: kcm.screenReaderInstalled
                    checked: kcm.screenReader && kcm.screenReaderInstalled
                    onToggled: kcm.screenReader = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Screen reader")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Zoom")
                description: i18ndc(root.domain, "@info %1 is a key name", "%1 and + zooms in, %1 and − zooms out, %1 and 0 goes back.", root.zoomKey)
                QQC2.Switch {
                    checked: kcm.zoom
                    onToggled: kcm.zoom = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Zoom")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Reduce transparency")
                description: i18ndc(root.domain, "@info", "Solid backgrounds instead of glass.")
                QQC2.Switch {
                    checked: Appearance.reduceTransparency
                    onToggled: Appearance.reduceTransparency = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Reduce transparency")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Motion")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Reduce motion")
                description: i18ndc(root.domain, "@info", "No animations anywhere in the system.")
                QQC2.Switch {
                    checked: Appearance.animationLevel === Appearance.Minimal
                    // Off gives back every animation (ADR-0172).
                    onToggled: Appearance.setAnimationLevel(checked ? Appearance.Minimal : Appearance.Full)
                    Accessible.name: i18ndc(root.domain, "@option:check", "Reduce motion")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Hearing")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Flash the screen for alerts")
                description: i18ndc(root.domain, "@info", "When an application sounds the alert.")
                QQC2.Switch {
                    checked: kcm.flashScreen
                    onToggled: kcm.flashScreen = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Flash the screen for alerts")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Keyboard")
            SettingsRow {
                visible: kcm.keyboardInstalled
                text: i18ndc(root.domain, "@option:check", "Open the on-screen keyboard at login")
                description: i18ndc(root.domain, "@info", "Type with the mouse, a finger or a pen.")
                QQC2.Switch {
                    checked: kcm.keyboardAtLogin
                    onToggled: kcm.keyboardAtLogin = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Open the on-screen keyboard at login")
                }
            }
            SettingsRow {
                visible: kcm.keyboardInstalled
                text: i18ndc(root.domain, "@option:check", "On-screen keyboard")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open the keyboard")
                    onClicked: kcm.openKeyboard()
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Sticky keys")
                description: i18ndc(root.domain, "@info", "Press modifier keys one after the other instead of together.")
                QQC2.Switch {
                    checked: kcm.stickyKeys
                    onToggled: kcm.stickyKeys = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Sticky keys")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Bounce keys")
                description: i18ndc(root.domain, "@info", "Ignore a key pressed again within half a second.")
                QQC2.Switch {
                    checked: kcm.bounceKeys
                    onToggled: kcm.bounceKeys = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Bounce keys")
                }
            }
        }
    }
}
