// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Battery (ADR-0242).
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_battery"
    readonly property var health: kcm.health
    readonly property var energy: kcm.energy
    readonly property var care: kcm.care
    // The power mode in use and on offer (ADR-0945), from the daemon.
    readonly property var mode: kcm.powerProfile
    // The names of the modes; replaced only when one changes, so the choice
    // is not built again (and its highlight does not start over) at each
    // answer of the daemon.
    property var modeNames: []
    function syncModes() {
        const next = mode.profiles.map(entry => entry.name);
        if (next.join("|") !== modeNames.join("|"))
            modeNames = next;
    }

    // Ask again every time the page is opened.
    Component.onCompleted: {
        kcm.refresh();
        syncModes();
    }
    Connections {
        target: root.mode
        function onChanged() {
            root.syncModes();
        }
    }

    // A line of the list of what Power saver and the system do.
    component Point: RowLayout {
        property alias text: label.text
        Layout.fillWidth: true
        Layout.leftMargin: 14
        Layout.rightMargin: 14
        Layout.topMargin: 6
        Layout.bottomMargin: 6
        spacing: Kirigami.Units.smallSpacing
        Kirigami.Icon {
            Layout.alignment: Qt.AlignTop
            implicitWidth: Kirigami.Units.iconSizes.small
            implicitHeight: implicitWidth
            source: "checkmark"
            color: Tokens.color.accent
        }
        QQC2.Label {
            id: label
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
        }
    }

    SettingsColumn {
        QQC2.Label {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.l
            Layout.rightMargin: Tokens.spacing.l
            visible: !kcm.hasBattery
            wrapMode: Text.WordWrap
            text: i18ndc(root.domain, "@info", "This computer has no battery. These settings apply when it runs on a battery.")
        }

        // The mode the computer runs in now: the same three choices as the
        // Control Center, and the same words.
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Power mode")
            visible: root.mode.available
            footer: root.mode.failed ? i18ndc(root.domain, "@info:status the power mode could not be changed", "The power mode could not be changed. Try again.")
                : root.mode.profile === "power-saver" && !kcm.hasBattery ? i18ndc(root.domain, "@info:status Power saver on a computer with no battery", "This computer has no battery, so Power saver only makes it slower.")
                : root.mode.profile === "performance" ? root.mode.performanceNote
                : ""
            SettingsRow {
                text: i18ndc(root.domain, "@label the choice of a power mode", "Choose a mode")
                description: root.mode.currentIndex >= 0 ? root.mode.profiles[root.mode.currentIndex].effect : ""
                SegmentedControl {
                    objectName: "powerModeChoice"
                    model: root.modeNames
                    currentIndex: root.mode.currentIndex
                    accessibleName: i18ndc(root.domain, "@label the power mode of the computer", "Power mode")
                    onActivated: index => root.mode.setProfile(root.mode.profiles[index].id)
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Battery health")
            visible: root.health.available
            ColumnLayout {
                Layout.fillWidth: true
                Layout.margins: Tokens.spacing.l
                spacing: Tokens.spacing.s
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.l
                    Text {
                        text: root.health.percent + "%"
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.largeTitle
                        font.weight: Tokens.font.medium
                        Accessible.ignored: true
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.hair
                        Text {
                            Layout.fillWidth: true
                            text: root.health.summary
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                            font.weight: Tokens.font.medium
                        }
                        Text {
                            Layout.fillWidth: true
                            text: root.health.ratingTitle + ". " + root.health.ratingNote
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.caption
                        }
                    }
                }
                EnergyBar {
                    Layout.fillWidth: true
                    share: root.health.percent / 100
                    // A worn battery is not good news in green.
                    fill: root.health.rating === "weak" ? Tokens.color.warning : Tokens.color.accent
                    Accessible.ignored: true
                }
                Text {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.health.cycles
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.caption
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Charge limit")
            footer: !root.care.ready ? "" : root.care.supported
                ? i18ndc(root.domain, "@info", "Stopping before full makes the battery wear more slowly, but it lasts less on one charge. Some computers apply a higher limit only after the charger is unplugged and plugged in again.")
                : root.care.reasonText
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Stop charging at")
                description: root.care.supported && root.care.restrictionText.length > 0
                    ? root.care.restrictionText
                    : i18ndc(root.domain, "@info", "Off by default: the battery charges all the way to full.")
                enabled: root.care.supported
                LimitChoices {
                    enabled: root.care.supported
                    busy: root.care.busy
                    current: root.care.limit
                    accessibleName: i18ndc(root.domain, "@label", "Stop charging at")
                    accepts: level => root.care.allowed(level)
                    levels: [
                        { level: 60, label: i18ndc(root.domain, "@option:radio percentage of charge", "%1%", 60) },
                        { level: 80, label: i18ndc(root.domain, "@option:radio percentage of charge", "%1%", 80) },
                        { level: 85, label: i18ndc(root.domain, "@option:radio percentage of charge", "%1%", 85) },
                        { level: 90, label: i18ndc(root.domain, "@option:radio percentage of charge", "%1%", 90) },
                        { level: 95, label: i18ndc(root.domain, "@option:radio percentage of charge", "%1%", 95) },
                        { level: 100, label: i18ndc(root.domain, "@option:radio no limit", "Off") }
                    ]
                    onActivated: level => root.care.choose(level)
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.l
                Layout.rightMargin: Tokens.spacing.l
                Layout.bottomMargin: Tokens.spacing.m
                visible: root.care.message.length > 0
                text: root.care.message
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.care.failed ? Tokens.color.destructiveText : Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Used the most energy today")
            visible: kcm.hasBattery
            footer: i18ndc(root.domain, "@info", "Based on how much each app made the processor work since midnight. The screen and the graphics chip are not counted.")
            Text {
                Layout.fillWidth: true
                Layout.margins: Tokens.spacing.l
                visible: root.energy.ready && root.energy.apps.length === 0
                text: i18ndc(root.domain, "@info", "No app has used much energy today.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
            Repeater {
                model: root.energy.apps
                delegate: RowLayout {
                    id: appRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.spacing.l
                    Layout.rightMargin: Tokens.spacing.l
                    Layout.topMargin: Tokens.spacing.s
                    Layout.bottomMargin: Tokens.spacing.s
                    spacing: Tokens.spacing.m
                    Accessible.role: Accessible.ListItem
                    Accessible.name: modelData.name + ", " + modelData.levelText
                    Kirigami.Icon {
                        implicitWidth: Tokens.size.icon
                        implicitHeight: Tokens.size.icon
                        source: appRow.modelData.iconName
                        Accessible.ignored: true
                    }
                    Text {
                        Layout.fillWidth: true
                        text: appRow.modelData.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                        Accessible.ignored: true
                    }
                    EnergyBar {
                        Layout.preferredWidth: 96
                        share: appRow.modelData.share
                        Accessible.ignored: true
                    }
                    Text {
                        Layout.preferredWidth: 64
                        text: appRow.modelData.levelText
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignRight
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                        Accessible.ignored: true
                    }
                }
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Power saver on battery")
                description: i18ndc(root.domain, "@info", "Makes the battery last longer. It only acts when the computer is not plugged in.")
                QQC2.Switch {
                    checked: kcm.energySaver
                    onToggled: kcm.energySaver = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Power saver on battery")
                }
            }
        }

        // The user's own choice, next to Power saver (CLAUDE.md 5.10,
        // ADR-0172): never turned on by Power saver itself.
        SettingsGroup {
            visible: Tokens.glass.blur || Appearance.reduceTransparency
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Reduce transparency")
                description: i18ndc(root.domain, "@info", "Lagging, or want the battery to last longer? Solid surfaces instead of see-through glass ask less of the graphics card.")
                QQC2.Switch {
                    checked: Appearance.reduceTransparency
                    onToggled: Appearance.reduceTransparency = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Reduce transparency")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "What Power saver does")
            Point {
                text: i18ndc(root.domain, "@info", "Dims the screen a little while on battery.")
            }
            Point {
                text: i18ndc(root.domain, "@info", "Lets the processor work more calmly, so it uses less power and stays cooler.")
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Always")
            footer: i18ndc(root.domain, "@info", "More choices, such as when the screen turns off, are on the Power page.")
            Point {
                visible: kcm.twoGraphicsCards
                text: i18ndc(root.domain, "@info", "The second graphics card turns off when no app needs it, and turns on again when one does.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Sleep when the lid closes")
                description: i18ndc(root.domain, "@info", "Unless an external display is connected: then the computer keeps working on it.")
                QQC2.Switch {
                    checked: kcm.lidSleeps
                    onToggled: kcm.lidSleeps = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Sleep when the lid closes")
                }
            }
        }
    }
}
