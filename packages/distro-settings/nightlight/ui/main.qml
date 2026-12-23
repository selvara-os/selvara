// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Night Light: on or off, how warm, and when.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_nightlight"

    // A figure of a time with its zeros ("07").
    component Figure: QQC2.SpinBox {
        editable: true
        wrap: true
        textFromValue: value => String(value).padStart(2, "0")
        valueFromText: text => parseInt(text, 10) || from
    }
    // A row that fades in with the choice it belongs to.
    component Appearing: SettingsRow {
        property bool shown: true
        visible: shown
        opacity: shown ? 1 : 0
        Behavior on opacity {
            enabled: Tokens.motion.enabled
            NumberAnimation { duration: Motion.fade }
        }
    }

    SettingsColumn {
        SettingsGroup {
            footer: kcm.next
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Night Light")
                description: kcm.available
                    ? i18ndc(root.domain, "@info", "Warmer colors are easier on the eyes in the evening.")
                    : i18ndc(root.domain, "@info", "Not available on this computer.")
                QQC2.Switch {
                    objectName: "on"
                    enabled: kcm.available
                    checked: kcm.on
                    onToggled: kcm.on = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Night Light")
                }
            }
            SettingsRow {
                visible: kcm.available
                enabled: kcm.on
                text: i18ndc(root.domain, "@label:slider", "Warmth")
                description: i18ndc(root.domain, "@info", "The screen shows it while you drag.")
                PanelSlider {
                    id: warmth
                    objectName: "warmth"
                    from: 0
                    to: 100
                    stepSize: 1
                    implicitWidth: 220
                    iconName: "night-light-symbolic"
                    Accessible.name: i18ndc(root.domain, "@label:slider", "Warmth")
                    // The mouse shows the warmth and keeps it on release;
                    // the keyboard keeps each step.
                    onMoved: pressed ? kcm.preview(Math.round(value)) : kcm.setWarmth(Math.round(value))
                    onPressedChanged: if (!pressed) kcm.setWarmth(Math.round(value))
                    Binding on value {
                        when: !warmth.pressed
                        value: kcm.warmth
                        restoreMode: Binding.RestoreNone
                    }
                }
            }
        }

        SettingsGroup {
            visible: kcm.available
            title: i18ndc(root.domain, "@title:group", "When")
            footer: kcm.problem.length > 0 ? kcm.problem
                : kcm.schedule === 0 ? i18ndc(root.domain, "@info", "Sunset and sunrise are worked out on this computer. Nothing is looked up on the internet.") : ""
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Schedule")
                SegmentedControl {
                    objectName: "schedule"
                    model: [i18ndc(root.domain, "@option:radio night light schedule", "Sunset to sunrise"),
                            i18ndc(root.domain, "@option:radio night light schedule", "Own hours"),
                            i18ndc(root.domain, "@option:radio night light schedule", "Always")]
                    currentIndex: kcm.schedule
                    accessibleName: i18ndc(root.domain, "@label", "Schedule")
                    onActivated: index => kcm.schedule = index
                }
            }
            Appearing {
                shown: kcm.schedule === 0
                text: i18ndc(root.domain, "@label", "Place")
                QQC2.ComboBox {
                    objectName: "place"
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    model: [i18ndc(root.domain, "@item:inlistbox %1 is a city", "Time zone city (%1)", kcm.zoneCity),
                            i18ndc(root.domain, "@item:inlistbox", "Another place")]
                    currentIndex: kcm.ownPlace ? 1 : 0
                    onActivated: index => kcm.ownPlace = index === 1
                    Accessible.name: i18ndc(root.domain, "@label", "Place")
                }
            }
            Appearing {
                shown: kcm.schedule === 0 && kcm.ownPlace
                text: i18ndc(root.domain, "@label", "Latitude and longitude")
                description: i18ndc(root.domain, "@info", "North and east are positive.")
                RowLayout {
                    spacing: Tokens.spacing.s
                    QQC2.TextField {
                        id: latitude
                        objectName: "latitude"
                        implicitWidth: 90
                        text: kcm.latitude
                        onEditingFinished: if (text !== kcm.latitude) kcm.setPlace(text, longitude.text)
                        Accessible.name: i18ndc(root.domain, "@label", "Latitude")
                    }
                    QQC2.TextField {
                        id: longitude
                        objectName: "longitude"
                        implicitWidth: 90
                        text: kcm.longitude
                        onEditingFinished: if (text !== kcm.longitude) kcm.setPlace(latitude.text, text)
                        Accessible.name: i18ndc(root.domain, "@label", "Longitude")
                    }
                }
            }
            Appearing {
                shown: kcm.schedule === 1
                text: i18ndc(root.domain, "@label", "Warm from")
                RowLayout {
                    spacing: Tokens.spacing.s
                    Figure {
                        id: eveningHour
                        from: 0
                        to: 23
                        value: kcm.eveningHour
                        onValueModified: hours.apply()
                        Accessible.name: i18ndc(root.domain, "@label", "Warm from, hour")
                    }
                    Figure {
                        id: eveningMinute
                        from: 0
                        to: 59
                        value: kcm.eveningMinute
                        onValueModified: hours.apply()
                        Accessible.name: i18ndc(root.domain, "@label", "Warm from, minutes")
                    }
                }
            }
            Appearing {
                id: hours
                function apply() {
                    kcm.setHours(eveningHour.value, eveningMinute.value, morningHour.value, morningMinute.value);
                }
                shown: kcm.schedule === 1
                text: i18ndc(root.domain, "@label", "Until")
                RowLayout {
                    spacing: Tokens.spacing.s
                    Figure {
                        id: morningHour
                        from: 0
                        to: 23
                        value: kcm.morningHour
                        onValueModified: hours.apply()
                        Accessible.name: i18ndc(root.domain, "@label", "Until, hour")
                    }
                    Figure {
                        id: morningMinute
                        from: 0
                        to: 59
                        value: kcm.morningMinute
                        onValueModified: hours.apply()
                        Accessible.name: i18ndc(root.domain, "@label", "Until, minutes")
                    }
                }
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Original Night Light settings")
                QQC2.Button {
                    objectName: "defaults"
                    text: i18ndc(root.domain, "@action:button", "Restore Defaults")
                    onClicked: kcm.restoreDefaults()
                }
            }
        }
    }
}
