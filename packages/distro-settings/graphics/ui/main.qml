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

    readonly property string domain: "kcm_@DISTRO_ID@_graphics"
    readonly property var choices: ["auto", "powersave", "performance"]

    SettingsColumn {
        SettingsGroup {
            footer: kcm.twoCards
                ? i18ndc(root.domain, "@info", "Automatic runs ordinary apps on the power-saving card and games and heavy apps on the high-performance one, which turns off when no app uses it.")
                : ""
            SettingsRow {
                text: kcm.twoCards ? i18ndc(root.domain, "@label", "Power saving") : i18ndc(root.domain, "@label", "Graphics card")
                description: kcm.twoCards ? i18ndc(root.domain, "@info", "Draws the screen; uses little energy.") : ""
                QQC2.Label {
                    text: kcm.integratedName
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.textFamily
                }
            }
            SettingsRow {
                visible: kcm.twoCards
                text: i18ndc(root.domain, "@label", "High performance")
                description: i18ndc(root.domain, "@info", "For games and heavy apps; uses more energy.")
                QQC2.Label {
                    text: kcm.dedicatedName
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.textFamily
                }
            }
        }

        QQC2.Label {
            visible: !kcm.twoCards
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: i18ndc(root.domain, "@info", "This computer has one graphics card: every app uses it.")
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
        }

        SearchField {
            id: search
            visible: kcm.twoCards
            Layout.fillWidth: true
            placeholderText: i18ndc(root.domain, "@info:placeholder", "Search apps")
        }

        SettingsGroup {
            visible: kcm.twoCards
            Repeater {
                model: kcm.apps.filter(app => search.text.length === 0 || app.name.toLowerCase().includes(search.text.toLowerCase()))
                delegate: SettingsRow {
                    required property var modelData
                    text: modelData.name
                    description: modelData.choice === "auto"
                        ? (modelData.automaticDedicated ? i18ndc(root.domain, "@info", "Automatic: high performance")
                                                        : i18ndc(root.domain, "@info", "Automatic: power saving"))
                        : ""
                    QQC2.ComboBox {
                        model: [i18ndc(root.domain, "@item:inlistbox graphics card choice", "Automatic"),
                                i18ndc(root.domain, "@item:inlistbox graphics card choice", "Power Saving"),
                                i18ndc(root.domain, "@item:inlistbox graphics card choice", "High Performance")]
                        currentIndex: Math.max(0, root.choices.indexOf(modelData.choice))
                        onActivated: index => kcm.setChoice(modelData.id, root.choices[index])
                        Accessible.name: i18ndc(root.domain, "@label accessible name, %1 is an app", "Graphics card for %1", modelData.name)
                    }
                }
            }
        }
    }
}
