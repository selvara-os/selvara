// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_general"

    SettingsColumn {
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Clicking")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Open files and folders with")
                QQC2.ComboBox {
                    model: [
                        i18ndc(root.domain, "@item:inlistbox", "A double click"),
                        i18ndc(root.domain, "@item:inlistbox", "A single click")
                    ]
                    currentIndex: kcm.singleClick ? 1 : 0
                    onActivated: index => kcm.singleClick = index === 1
                    Accessible.name: i18ndc(root.domain, "@label", "Open files and folders with")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Paste the selected text with a middle click")
                description: i18ndc(root.domain, "@info", "Applies to applications started afterwards.")
                QQC2.Switch {
                    checked: kcm.middleClickPaste
                    onToggled: kcm.middleClickPaste = checked
                    Accessible.name: i18ndc(root.domain, "@label", "Paste the selected text with a middle click")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Scrolling")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Click in the scroll bar to")
                QQC2.ComboBox {
                    model: [
                        i18ndc(root.domain, "@item:inlistbox", "Jump to the spot that's clicked"),
                        i18ndc(root.domain, "@item:inlistbox", "Jump to the next page")
                    ]
                    currentIndex: kcm.scrollByPage ? 1 : 0
                    onActivated: index => kcm.scrollByPage = index === 1
                    Accessible.name: i18ndc(root.domain, "@label", "Click in the scroll bar to")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Smooth scrolling")
                QQC2.Switch {
                    checked: kcm.smoothScroll
                    onToggled: kcm.smoothScroll = checked
                    Accessible.name: i18ndc(root.domain, "@label", "Smooth scrolling")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Windows")
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Double-click a window's title bar to")
                QQC2.ComboBox {
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var commands: ["Maximize", "Minimize", "Nothing"]
                    model: [i18ndc(root.domain, "@item:inlistbox title bar double click", "Zoom"),
                            i18ndc(root.domain, "@item:inlistbox title bar double click", "Minimize"),
                            i18ndc(root.domain, "@item:inlistbox title bar double click", "Do Nothing")]
                    currentIndex: Math.max(0, commands.indexOf(kcm.titleBarDoubleClick))
                    onActivated: index => kcm.titleBarDoubleClick = commands[index]
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Double-click a window's title bar to")
                }
            }
            SettingsRow {
                visible: kcm.tilingAvailable
                text: i18ndc(root.domain, "@label", "Tiled windows")
                description: i18ndc(root.domain, "@info", "Arranges the windows of each screen and desktop side by side. Super+Shift+T turns this on and off. The keys, with Hyprland's set, are in Keyboard Shortcuts.")
                QQC2.Switch {
                    checked: kcm.tiling
                    onToggled: kcm.tiling = checked
                    Accessible.name: i18ndc(root.domain, "@label", "Tiled windows")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Hot Corners")
            footer: i18ndc(root.domain, "@info", "Move the pointer into a corner of the screen to do this.")
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Top left corner")
                QQC2.ComboBox {
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var actions: ["off", "overview", "desktop", "lock"]
                    model: [i18ndc(root.domain, "@item:inlistbox screen corner action", "Off"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Panorama"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Show Desktop"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Lock Screen")]
                    currentIndex: Math.max(0, actions.indexOf(kcm.hotCorners["topleft"]))
                    onActivated: index => kcm.setHotCorner("topleft", actions[index])
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Top left corner")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Top right corner")
                QQC2.ComboBox {
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var actions: ["off", "overview", "desktop", "lock"]
                    model: [i18ndc(root.domain, "@item:inlistbox screen corner action", "Off"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Panorama"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Show Desktop"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Lock Screen")]
                    currentIndex: Math.max(0, actions.indexOf(kcm.hotCorners["topright"]))
                    onActivated: index => kcm.setHotCorner("topright", actions[index])
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Top right corner")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Bottom left corner")
                QQC2.ComboBox {
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var actions: ["off", "overview", "desktop", "lock"]
                    model: [i18ndc(root.domain, "@item:inlistbox screen corner action", "Off"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Panorama"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Show Desktop"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Lock Screen")]
                    currentIndex: Math.max(0, actions.indexOf(kcm.hotCorners["bottomleft"]))
                    onActivated: index => kcm.setHotCorner("bottomleft", actions[index])
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Bottom left corner")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Bottom right corner")
                QQC2.ComboBox {
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var actions: ["off", "overview", "desktop", "lock"]
                    model: [i18ndc(root.domain, "@item:inlistbox screen corner action", "Off"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Panorama"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Show Desktop"),
                            i18ndc(root.domain, "@item:inlistbox screen corner action", "Lock Screen")]
                    currentIndex: Math.max(0, actions.indexOf(kcm.hotCorners["bottomright"]))
                    onActivated: index => kcm.setHotCorner("bottomright", actions[index])
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Bottom right corner")
                }
            }
        }
    }
}
