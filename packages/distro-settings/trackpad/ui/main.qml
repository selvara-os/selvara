// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Trackpad (ADR-0169): pointing, clicking and scrolling, applied
// at once by KWin, and the system gestures with animated previews.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_trackpad"
    // Scrolling speeds offered, as in KDE's own page.
    readonly property var scrollFactors: [0.3, 0.5, 0.75, 1, 1.5, 2, 3]

    // A gesture drawn on a small trackpad: the fingers slide in the
    // gesture's direction, again and again; still with reduced motion.
    component GesturePreview: Rectangle {
        id: pad

        property int fingers: 3
        // Direction of the swipe: "left", "right", "up" or "down".
        property string direction: "left"
        readonly property bool horizontal: direction === "left" || direction === "right"
        readonly property int sign: direction === "left" || direction === "up" ? -1 : 1
        property real travel: 0

        implicitWidth: 96
        implicitHeight: 64
        radius: 10
        color: Tokens.color.controlHover
        border.color: Tokens.color.separator
        border.width: 1
        Accessible.ignored: true

        Repeater {
            model: pad.fingers
            delegate: Rectangle {
                required property int index
                width: 10
                height: 10
                radius: 5
                color: Tokens.color.accent
                // The fingers side by side across the direction of travel.
                readonly property real spread: (index - (pad.fingers - 1) / 2) * 13
                x: pad.width / 2 - width / 2 + (pad.horizontal ? pad.sign * pad.travel : spread)
                y: pad.height / 2 - height / 2 + (pad.horizontal ? spread : pad.sign * pad.travel)
                opacity: Tokens.motion.enabled ? 1 - Math.abs(pad.travel) / 40 : 1
            }
        }

        SequentialAnimation on travel {
            running: Tokens.motion.enabled && pad.visible
            loops: Animation.Infinite
            NumberAnimation { from: -18; to: 22; duration: 900; easing.type: Easing.InOutQuad }
            PauseAnimation { duration: 500 }
        }
    }

    SettingsColumn {
        SettingsGroup {
            visible: !kcm.present
            SettingsRow {
                text: i18ndc(root.domain, "@info", "No trackpad is connected.")
                description: i18ndc(root.domain, "@info", "The gestures below work with any trackpad.")
            }
        }

        SettingsGroup {
            visible: kcm.present
            title: i18ndc(root.domain, "@title:group", "Point and click")
            footer: kcm.deviceName
            SettingsRow {
                text: i18ndc(root.domain, "@label:slider", "Tracking speed")
                QQC2.Slider {
                    from: -1
                    to: 1
                    stepSize: 0.1
                    value: kcm.speed
                    onMoved: kcm.speed = value
                    Accessible.name: i18ndc(root.domain, "@label:slider", "Tracking speed")
                }
            }
            SettingsRow {
                visible: kcm.tapAvailable
                text: i18ndc(root.domain, "@option:check", "Tap to click")
                description: i18ndc(root.domain, "@info", "Tap with one finger to click.")
                QQC2.Switch {
                    checked: kcm.tapToClick
                    onToggled: kcm.tapToClick = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Tap to click")
                }
            }
            SettingsRow {
                visible: kcm.tapAvailable
                text: i18ndc(root.domain, "@option:check", "Tap and drag")
                description: i18ndc(root.domain, "@info", "Tap, then touch again and slide to drag.")
                QQC2.Switch {
                    enabled: kcm.tapToClick
                    checked: kcm.tapAndDrag
                    onToggled: kcm.tapAndDrag = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Tap and drag")
                }
            }
            SettingsRow {
                visible: kcm.twoFingerClickAvailable
                text: i18ndc(root.domain, "@label", "Secondary click")
                QQC2.ComboBox {
                    model: [i18ndc(root.domain, "@item:inlistbox secondary click", "Click with two fingers"),
                            i18ndc(root.domain, "@item:inlistbox secondary click", "Click in the bottom right corner")]
                    currentIndex: kcm.twoFingerClick ? 0 : 1
                    onActivated: index => kcm.twoFingerClick = index === 0
                    Accessible.name: i18ndc(root.domain, "@label", "Secondary click")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Ignore the trackpad while typing")
                QQC2.Switch {
                    checked: kcm.disableWhileTyping
                    onToggled: kcm.disableWhileTyping = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Ignore the trackpad while typing")
                }
            }
        }

        SettingsGroup {
            visible: kcm.present
            title: i18ndc(root.domain, "@title:group", "Scrolling")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Natural scrolling")
                description: i18ndc(root.domain, "@info", "The content follows your fingers.")
                QQC2.Switch {
                    checked: kcm.naturalScroll
                    onToggled: kcm.naturalScroll = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Natural scrolling")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:slider", "Scrolling speed")
                QQC2.Slider {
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

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Gestures")
            footer: i18ndc(root.domain, "@info", "These gestures are built into the system and cannot be changed yet.")
            SettingsRow {
                text: i18ndc(root.domain, "@info gesture", "Switch between desktops")
                description: i18ndc(root.domain, "@info gesture", "Swipe left or right with three or four fingers.")
                GesturePreview { fingers: 3; direction: "left" }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@info gesture", "Panorama")
                description: i18ndc(root.domain, "@info gesture", "Swipe up with three or four fingers to see every window; swipe down to close it.")
                GesturePreview { fingers: 3; direction: "up" }
            }
        }
    }
}
