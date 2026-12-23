// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Mouse: pointing, scrolling and buttons of each mouse, applied
// at once by KWin, and the double-click time.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_mouse"
    // Scrolling speeds offered, as on the Trackpad page.
    readonly property var scrollFactors: [0.3, 0.5, 0.75, 1, 1.5, 2, 3]

    // A group that fades in when there is something for it to show.
    component Appearing: SettingsGroup {
        property bool shown: true
        visible: shown
        opacity: shown ? 1 : 0
        Behavior on opacity {
            enabled: Tokens.motion.enabled
            NumberAnimation { duration: Motion.fade }
        }
    }

    SettingsColumn {
        Appearing {
            shown: !kcm.present
            SettingsRow {
                text: i18ndc(root.domain, "@info", "No mouse is connected.")
                description: i18ndc(root.domain, "@info", "Its settings appear here when you connect one.")
            }
        }

        Appearing {
            shown: kcm.devices.length > 1
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Settings for")
                QQC2.ComboBox {
                    objectName: "device"
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    model: kcm.devices
                    currentIndex: kcm.current
                    onActivated: index => kcm.current = index
                    Accessible.name: i18ndc(root.domain, "@label", "Settings for")
                }
            }
        }

        Appearing {
            shown: kcm.present && (kcm.speedAvailable || kcm.accelerationAvailable)
            title: i18ndc(root.domain, "@title:group", "Pointer")
            footer: kcm.devices.length === 1 ? kcm.devices[0] : ""
            SettingsRow {
                visible: kcm.speedAvailable
                text: i18ndc(root.domain, "@label:slider", "Pointer speed")
                QQC2.Slider {
                    objectName: "speed"
                    from: -1
                    to: 1
                    stepSize: 0.1
                    value: kcm.speed
                    onMoved: kcm.speed = value
                    Accessible.name: i18ndc(root.domain, "@label:slider", "Pointer speed")
                }
            }
            SettingsRow {
                visible: kcm.accelerationAvailable
                text: i18ndc(root.domain, "@option:check", "Pointer acceleration")
                description: i18ndc(root.domain, "@info", "The pointer travels farther when you move the mouse quickly.")
                QQC2.Switch {
                    objectName: "acceleration"
                    checked: kcm.acceleration
                    onToggled: kcm.acceleration = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Pointer acceleration")
                }
            }
        }

        Appearing {
            shown: kcm.present
            title: i18ndc(root.domain, "@title:group", "Scrolling")
            SettingsRow {
                visible: kcm.naturalScrollAvailable
                text: i18ndc(root.domain, "@option:check", "Natural scrolling")
                description: i18ndc(root.domain, "@info", "The content moves the same way as the wheel under your finger.")
                QQC2.Switch {
                    objectName: "naturalScroll"
                    checked: kcm.naturalScroll
                    onToggled: kcm.naturalScroll = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Natural scrolling")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:slider", "Scrolling speed")
                QQC2.Slider {
                    objectName: "scrollSpeed"
                    from: 0
                    to: root.scrollFactors.length - 1
                    stepSize: 1
                    snapMode: QQC2.Slider.SnapAlways
                    value: {
                        let best = 0;
                        for (let i = 0; i < root.scrollFactors.length; ++i)
                            if (Math.abs(root.scrollFactors[i] - kcm.scrollFactor) < Math.abs(root.scrollFactors[best] - kcm.scrollFactor))
                                best = i;
                        return best;
                    }
                    onMoved: kcm.scrollFactor = root.scrollFactors[value]
                    Accessible.name: i18ndc(root.domain, "@label:slider", "Scrolling speed")
                }
            }
        }

        Appearing {
            shown: kcm.present && (kcm.leftHandedAvailable || kcm.middleClickAvailable)
            title: i18ndc(root.domain, "@title:group", "Buttons")
            SettingsRow {
                visible: kcm.leftHandedAvailable
                text: i18ndc(root.domain, "@option:check", "Left-handed")
                description: i18ndc(root.domain, "@info", "Swaps the left and right buttons.")
                QQC2.Switch {
                    objectName: "leftHanded"
                    checked: kcm.leftHanded
                    onToggled: kcm.leftHanded = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Left-handed")
                }
            }
            SettingsRow {
                visible: kcm.middleClickAvailable
                text: i18ndc(root.domain, "@option:check", "Middle click with both buttons")
                description: i18ndc(root.domain, "@info", "Press the left and right buttons together to click the middle one.")
                QQC2.Switch {
                    objectName: "middleClick"
                    checked: kcm.middleClick
                    onToggled: kcm.middleClick = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Middle click with both buttons")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Double-click")
            footer: i18ndc(root.domain, "@info", "Applications use a new time the next time you open them.")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Time between the two clicks")
                SegmentedControl {
                    objectName: "doubleClick"
                    readonly property var times: [600, 400, 250]
                    model: [i18ndc(root.domain, "@option:radio double-click time", "Long"),
                            i18ndc(root.domain, "@option:radio double-click time", "Normal"),
                            i18ndc(root.domain, "@option:radio double-click time", "Short")]
                    currentIndex: times.indexOf(kcm.doubleClick)
                    accessibleName: i18ndc(root.domain, "@label", "Time between the two clicks")
                    onActivated: index => kcm.doubleClick = times[index]
                }
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Pointer size and look")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open Pointer Style")
                    onClicked: kcm.openPage("kcm_@DISTRO_ID@_cursors")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Original mouse settings")
                QQC2.Button {
                    objectName: "defaults"
                    text: i18ndc(root.domain, "@action:button", "Restore Defaults")
                    onClicked: kcm.restoreDefaults()
                }
            }
        }
    }
}
