// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_datetime"

    property date now: new Date()
    Timer {
        interval: 1000 - root.now.getMilliseconds()
        running: root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    // The region shown: the zone's, until another is chosen to find a place.
    property string region: kcm.region
    Connections {
        target: kcm
        function onChanged() {
            root.region = kcm.region;
        }
    }

    // A figure of the clock with its zeros ("07").
    component Figure: QQC2.SpinBox {
        property int digits: 2
        editable: true
        textFromValue: value => String(value).padStart(digits, "0")
        valueFromText: text => parseInt(text, 10) || from
    }

    SettingsColumn {
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.m
            Layout.bottomMargin: Tokens.spacing.m
            spacing: Tokens.spacing.xs
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                textFormat: Text.PlainText
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.title * 2
                font.weight: Tokens.font.semibold
                font.features: Tokens.font.tabular
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.now.toLocaleDateString(Qt.locale(), Locale.LongFormat)
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Date and time")
            footer: kcm.problem
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Set the time from the internet")
                description: i18ndc(root.domain, "@info", "Asks a time server for the exact time now and then. The server sees your IP address.")
                enabled: kcm.networkTimeAvailable && !kcm.busy
                QQC2.Switch {
                    objectName: "networkTime"
                    checked: kcm.networkTime
                    onToggled: {
                        kcm.networkTime = checked;
                        checked = Qt.binding(() => kcm.networkTime);
                    }
                    Accessible.name: i18ndc(root.domain, "@option:check", "Set the time from the internet")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Date")
                visible: !kcm.networkTime
                RowLayout {
                    spacing: Tokens.spacing.s
                    Figure {
                        id: day
                        from: 1
                        to: kcm.daysIn(year.value, month.currentIndex + 1)
                        digits: 1
                        value: new Date().getDate()
                        Accessible.name: i18ndc(root.domain, "@label", "Day")
                    }
                    QQC2.ComboBox {
                        id: month
                        model: Array.from({ length: 12 }, (_, i) => Qt.locale().standaloneMonthName(i, Locale.LongFormat))
                        currentIndex: new Date().getMonth()
                        Accessible.name: i18ndc(root.domain, "@label", "Month")
                    }
                    Figure {
                        id: year
                        from: 2020
                        to: 2099
                        value: new Date().getFullYear()
                        Accessible.name: i18ndc(root.domain, "@label", "Year")
                    }
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Time")
                visible: !kcm.networkTime
                RowLayout {
                    spacing: Tokens.spacing.s
                    Figure {
                        id: hour
                        from: 0
                        to: 23
                        wrap: true
                        value: new Date().getHours()
                        Accessible.name: i18ndc(root.domain, "@label", "Hour")
                    }
                    Figure {
                        id: minute
                        from: 0
                        to: 59
                        wrap: true
                        value: new Date().getMinutes()
                        Accessible.name: i18ndc(root.domain, "@label", "Minutes")
                    }
                    QQC2.Button {
                        enabled: !kcm.busy
                        text: i18ndc(root.domain, "@action:button sets the computer's clock", "Set")
                        onClicked: kcm.setClock(year.value, month.currentIndex + 1, day.value, hour.value, minute.value)
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Time zone")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Region")
                QQC2.ComboBox {
                    objectName: "region"
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    textRole: "name"
                    valueRole: "value"
                    model: kcm.regions
                    enabled: !kcm.busy
                    currentIndex: kcm.regions.findIndex(item => item.value === root.region)
                    onActivated: root.region = currentValue
                    Accessible.name: i18ndc(root.domain, "@label", "Region")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "City")
                description: i18ndc(root.domain, "@info", "Choose the nearest city in your country.")
                QQC2.ComboBox {
                    id: city
                    objectName: "city"
                    readonly property var places: kcm.places(root.region)
                    textRole: "name"
                    valueRole: "value"
                    model: places
                    enabled: !kcm.busy
                    currentIndex: places.findIndex(item => item.value === kcm.zone)
                    displayText: currentIndex < 0 ? i18ndc(root.domain, "@item:inlistbox no city chosen yet", "Choose…") : currentText
                    onActivated: kcm.setZone(currentValue)
                    Accessible.name: i18ndc(root.domain, "@label", "City")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "On the taskbar")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Date and seconds next to the clock")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open Taskbar")
                    onClicked: kcm.openPage("kcm_@DISTRO_ID@_taskbar")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "12 or 24 hours")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open Language & Region")
                    onClicked: kcm.openPage("kcm_regionandlang")
                }
            }
        }
    }
}
