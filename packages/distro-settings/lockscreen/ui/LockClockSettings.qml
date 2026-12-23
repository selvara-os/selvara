// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import org.@DISTRO_ID@.design

// The clock of the login and lock screens (Nightly 2.2): style, colour,
// position and format, in one group. Self-contained: a settings page puts it
// where it fits with
//
//     LockClockSettings { config: kcm.lockClock; domain: root.domain }
//
// where kcm.lockClock is a LockClockConfig (lockclock/lockclockconfig.h),
// which keeps the choice and gives it to both screens.
SettingsGroup {
    id: group

    // The LockClockConfig this group shows and changes.
    property QtObject config
    // The translation domain of the page that hosts the group.
    property string domain: "kcm_@DISTRO_ID@_lockscreen"

    readonly property var styles: ["tall", "thin", "bold", "mono", "outline"]
    readonly property var colors: ["white", "accent", "wallpaper"]
    readonly property var positions: ["centre", "left"]
    readonly property var hours: ["auto", "12", "24"]

    title: i18ndc(group.domain, "@title:group", "Clock")
    footer: i18ndc(group.domain, "@info", "The login screen and the lock screen always show the same clock.")

    SettingsRow {
        text: i18ndc(group.domain, "@label", "Style")
        SegmentedControl {
            model: [i18ndc(group.domain, "@option:radio clock style", "Large"),
                    i18ndc(group.domain, "@option:radio clock style", "Thin"),
                    i18ndc(group.domain, "@option:radio clock style", "Bold"),
                    i18ndc(group.domain, "@option:radio clock style", "Mono"),
                    i18ndc(group.domain, "@option:radio clock style", "Outline")]
            currentIndex: group.styles.indexOf(group.config.style)
            accessibleName: i18ndc(group.domain, "@label", "Clock style")
            onActivated: index => group.config.style = group.styles[index]
        }
    }
    SettingsRow {
        text: i18ndc(group.domain, "@label", "Color")
        SegmentedControl {
            model: [i18ndc(group.domain, "@option:radio clock color", "White"),
                    i18ndc(group.domain, "@option:radio clock color", "Accent"),
                    i18ndc(group.domain, "@option:radio clock color", "From the picture")]
            currentIndex: group.colors.indexOf(group.config.color)
            accessibleName: i18ndc(group.domain, "@label", "Clock color")
            onActivated: index => group.config.color = group.colors[index]
        }
    }
    SettingsRow {
        text: i18ndc(group.domain, "@label", "Position")
        SegmentedControl {
            model: [i18ndc(group.domain, "@option:radio clock position", "Centered"),
                    i18ndc(group.domain, "@option:radio clock position", "Left")]
            currentIndex: group.positions.indexOf(group.config.position)
            accessibleName: i18ndc(group.domain, "@label", "Clock position")
            onActivated: index => group.config.position = group.positions[index]
        }
    }
    SettingsRow {
        text: i18ndc(group.domain, "@label", "Hours")
        SegmentedControl {
            model: [i18ndc(group.domain, "@option:radio clock hours", "Automatic"),
                    i18ndc(group.domain, "@option:radio clock hours", "12-hour"),
                    i18ndc(group.domain, "@option:radio clock hours", "24-hour")]
            currentIndex: group.hours.indexOf(group.config.hour12)
            accessibleName: i18ndc(group.domain, "@label", "Clock hours")
            onActivated: index => group.config.hour12 = group.hours[index]
        }
    }
    SettingsRow {
        text: i18ndc(group.domain, "@option:check", "Show seconds")
        QQC2.Switch {
            checked: group.config.seconds
            onToggled: group.config.seconds = checked
            Accessible.name: i18ndc(group.domain, "@option:check", "Show seconds")
        }
    }
    SettingsRow {
        text: i18ndc(group.domain, "@option:check", "Show the date below the time")
        QQC2.Switch {
            checked: group.config.dateBelow
            onToggled: group.config.dateBelow = checked
            Accessible.name: i18ndc(group.domain, "@option:check", "Show the date below the time")
        }
    }
}
