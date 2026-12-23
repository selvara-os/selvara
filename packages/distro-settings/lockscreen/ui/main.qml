// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Effects
import QtQuick.Layouts
import org.kde.kcmutils as KCMUtils
import org.kde.notificationmanager as NotificationManager
import org.@DISTRO_ID@.design

KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_lockscreen"
    // The key Qt calls Meta, by the name the Keyboard Shortcuts page gives it.
    readonly property string metaName: Appearance.shortcutScheme === "macos"
        ? i18ndc(root.domain, "@info key name", "Control") : i18ndc(root.domain, "@info key name", "Super")

    // The choices of every application are kept by libnotificationmanager.
    NotificationManager.Settings {
        id: notifications
    }
    // Installed applications by name; what else the library lists (the
    // place of senders without a name) has no row.
    readonly property var applications: notifications.knownApplications
        .map(entry => Object.assign({ entry: entry }, kcm.appInfo(entry)))
        .filter(app => app.name !== undefined)
        .sort((a, b) => a.name.localeCompare(b.name))

    function minutesText(minutes) {
        return minutes === 0 ? i18ndc(root.domain, "@item:inlistbox the screen locks by itself", "Never")
            : i18ndcp(root.domain, "@item:inlistbox the screen locks by itself", "After %1 minute", "After %1 minutes", minutes);
    }
    function graceText(seconds) {
        return seconds === 0 ? i18ndc(root.domain, "@item:inlistbox when the password is asked for", "Immediately")
            : seconds < 60 ? i18ndcp(root.domain, "@item:inlistbox when the password is asked for", "After %1 second", "After %1 seconds", seconds)
            : i18ndcp(root.domain, "@item:inlistbox when the password is asked for", "After %1 minute", "After %1 minutes", Math.round(seconds / 60));
    }
    // The usual steps, and the one in use when it is another.
    function steps(usual, current) {
        return usual.indexOf(current) >= 0 ? usual : usual.concat([current]).sort((a, b) => a - b);
    }

    component ClockValue: Binding {
        when: clock.item !== null
    }

    SettingsColumn {
        // The lock screen as it looks, drawn by its own clock.
        Item {
            id: preview
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.l
            Layout.rightMargin: Tokens.spacing.l
            implicitHeight: Math.round(width * 9 / 16)
            Accessible.role: Accessible.Graphic
            Accessible.name: i18ndc(root.domain, "@info accessible name", "Preview of the lock screen")

            Rectangle {
                id: corners
                anchors.fill: parent
                radius: Tokens.radius.l
                visible: false
                layer.enabled: true
            }
            Item {
                anchors.fill: parent
                clip: true
                layer.enabled: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: corners
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                Item {
                    id: stage
                    width: 1920
                    height: 1080
                    scale: preview.width / width
                    transformOrigin: Item.TopLeft
                    // Drawn at its own size and made small as one picture:
                    // the thin digits break up when each is scaled alone.
                    layer.enabled: true
                    layer.smooth: true
                    layer.mipmap: true

                    Loader {
                        id: backdrop
                        anchors.fill: parent
                        source: "file:///usr/share/@DISTRO_ID@/greeter/Backdrop.qml"
                        Binding {
                            target: backdrop.item
                            property: "source"
                            value: kcm.background || "file:///usr/share/wallpapers/@DISTRO_ID@-rings/contents/greeter_dark/1920x1080.jpg"
                            when: backdrop.item !== null
                        }
                    }
                    Loader {
                        id: clock
                        readonly property bool flushLeft: kcm.lockClock.position === "left"
                        x: flushLeft ? 80 : 0
                        y: Math.round(stage.height * 0.075)
                        width: flushLeft ? stage.width - 160 : stage.width
                        source: "file:///usr/share/@DISTRO_ID@/greeter/Clock.qml"
                        ClockValue { target: clock.item; property: "room"; value: stage.height }
                        ClockValue { target: clock.item; property: "style"; value: kcm.lockClock.style }
                        ClockValue { target: clock.item; property: "colorMode"; value: kcm.lockClock.color }
                        ClockValue { target: clock.item; property: "position"; value: kcm.lockClock.position }
                        ClockValue { target: clock.item; property: "hour12"; value: kcm.lockClock.hour12 }
                        ClockValue { target: clock.item; property: "seconds"; value: kcm.lockClock.seconds ? "true" : "false" }
                        ClockValue { target: clock.item; property: "dateBelow"; value: kcm.lockClock.dateBelow ? "true" : "false" }
                        ClockValue { target: clock.item; property: "accent"; value: Appearance.accentColor }
                        ClockValue { target: clock.item; property: "backdrop"; value: backdrop.item ? backdrop.item.source : "" }
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Background")
            footer: i18ndc(root.domain, "@info", "The login screen and the lock screen always look the same.")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Picture")
                QQC2.ComboBox {
                    objectName: "picture"
                    textRole: "name"
                    valueRole: "value"
                    model: kcm.pictures
                    currentIndex: Math.max(0, kcm.pictures.findIndex(choice => choice.value === kcm.picture))
                    onActivated: kcm.picture = currentValue
                    Accessible.name: i18ndc(root.domain, "@label accessible name", "Login and lock screen picture")
                }
            }
        }

        LockClockSettings {
            config: kcm.lockClock
            domain: root.domain
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Locking")
            footer: kcm.asksPassword ? "" : i18ndc(root.domain, "@info", "This computer is used without a password, so the lock screen does not ask for one. You can change this in Users.")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Lock the screen when the computer is not used")
                QQC2.ComboBox {
                    objectName: "lockAfter"
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var minutes: root.steps([0, 1, 2, 5, 10, 15, 30, 60], kcm.lockAfter)
                    model: minutes.map(root.minutesText)
                    currentIndex: minutes.indexOf(kcm.lockAfter)
                    onActivated: index => kcm.lockAfter = minutes[index]
                    Accessible.name: i18ndc(root.domain, "@label", "Lock the screen when the computer is not used")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Lock the screen after sleep")
                QQC2.Switch {
                    objectName: "lockOnResume"
                    checked: kcm.lockOnResume
                    onToggled: kcm.lockOnResume = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Lock the screen after sleep")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Ask for the password")
                description: i18ndc(root.domain, "@info", "How long after the screen locks by itself you can still come back without typing it.")
                enabled: kcm.asksPassword && kcm.lockAfter > 0
                QQC2.ComboBox {
                    objectName: "grace"
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var seconds: root.steps([0, 5, 30, 60, 300, 900], kcm.grace)
                    model: seconds.map(root.graceText)
                    currentIndex: seconds.indexOf(kcm.grace)
                    onActivated: index => kcm.grace = seconds[index]
                    Accessible.name: i18ndc(root.domain, "@label", "Ask for the password")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Lock the screen now with")
                RowLayout {
                    spacing: Tokens.spacing.s
                    ShortcutField {
                        metaName: root.metaName
                        keySequence: kcm.shortcut
                        showClearButton: false
                        modifierlessAllowed: false
                        onKeySequenceModified: kcm.shortcut = keySequence
                        Accessible.name: i18ndc(root.domain, "@label", "Lock the screen now with")
                    }
                    QQC2.Button {
                        visible: !kcm.defaultShortcut
                        text: i18ndc(root.domain, "@action:button", "Reset")
                        onClicked: kcm.resetShortcut()
                    }
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Your password")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open Users")
                    onClicked: kcm.openPage("kcm_@DISTRO_ID@_users")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Notifications on the lock screen")
            footer: root.applications.length === 0 ? "" : i18ndc(root.domain, "@info", "Applications appear here after their first notification.")

            SettingsRow {
                visible: root.applications.length === 0
                text: i18ndc(root.domain, "@info", "No application has sent a notification yet.")
            }
            Repeater {
                model: root.applications
                delegate: SettingsRow {
                    id: appRow
                    required property var modelData
                    text: modelData.name
                    iconName: modelData.icon
                    QQC2.Switch {
                        objectName: "lock-" + appRow.modelData.entry
                        checked: kcm.hiddenApplications.indexOf(appRow.modelData.entry) < 0
                        onToggled: kcm.setApplicationShown(appRow.modelData.entry, checked)
                        Accessible.name: i18ndc(root.domain, "@option:check accessible name %1 is an application", "Show notifications from %1 on the lock screen", appRow.modelData.name)
                    }
                }
            }
        }
    }
}
