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

    readonly property string domain: "kcm_@DISTRO_ID@_spotlight"
    readonly property string host: {
        const match = /^[a-z]+:\/\/(\[[^\]]+\]|[^\/:]+)/i.exec(kcm.baseUrl);
        return match ? match[1] : kcm.baseUrl;
    }

    SettingsColumn {
        // The disclosure docs/brief.md requires, stated before anything else.
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: true
            type: Kirigami.MessageType.Warning
            text: kcm.localEndpoint
                ? i18ndc(root.domain, "@info", "<b>@DISTRO_NAME@ collects nothing.</b> Questions go only to the local server at %1; no API key is sent. Relevant built-in SelvaraOS help notes may also be sent with some questions. Ask is off until you turn it on here.", root.host)
                : i18ndc(root.domain, "@info", "<b>@DISTRO_NAME@ collects nothing, but the provider you choose receives everything you type in Ask mode.</b> Your questions go straight from this computer to %1 with your API key, under that provider's terms and privacy policy. Relevant built-in SelvaraOS help notes may also be sent with some questions. Ask is off until you turn it on here.", root.host)
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Ask")
            footer: kcm.hasKey ? "" : i18ndc(root.domain, "@info", "Hosted providers need an API key; local loopback servers do not.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Ask from Search")
                description: i18ndc(root.domain, "@info", "Ctrl+4 in Search, or Command+4 with the macOS shortcut scheme.")
                QQC2.Switch {
                    enabled: kcm.hasKey || kcm.localEndpoint
                    checked: kcm.askEnabled && (kcm.hasKey || kcm.localEndpoint)
                    onToggled: kcm.askEnabled = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Ask from Search")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Provider")
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Request format")
                description: i18ndc(root.domain, "@info", "Choose the request format supported by your provider.")
                QQC2.ComboBox {
                    readonly property var formats: ["anthropic", "openai", "gemini", "deepseek"]
                    model: [
                        i18ndc(root.domain, "@item:inlistbox request format", "Anthropic Messages"),
                        i18ndc(root.domain, "@item:inlistbox request format", "OpenAI-compatible"),
                        i18ndc(root.domain, "@item:inlistbox request format", "Gemini Interactions"),
                        i18ndc(root.domain, "@item:inlistbox request format", "DeepSeek Chat Completions")
                    ]
                    currentIndex: Math.max(0, formats.indexOf(kcm.format))
                    onActivated: index => kcm.format = formats[index]
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Request format")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:textbox", "Address")
                QQC2.TextField {
                    implicitWidth: Kirigami.Units.gridUnit * 16
                    text: kcm.baseUrl
                    onEditingFinished: kcm.baseUrl = text
                    Accessible.name: i18ndc(root.domain, "@label:textbox", "Address")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:textbox", "Model")
                QQC2.TextField {
                    implicitWidth: Kirigami.Units.gridUnit * 16
                    text: kcm.model
                    onEditingFinished: kcm.model = text
                    Accessible.name: i18ndc(root.domain, "@label:textbox", "Model")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "API key")
            footer: kcm.walletFailed ? i18ndc(root.domain, "@info", "The wallet could not be opened, so the key cannot be stored.")
                                     : i18ndc(root.domain, "@info", "Kept in your wallet, never shown again and never written to a log.")
            SettingsRow {
                visible: !kcm.hasKey
                text: i18ndc(root.domain, "@label:textbox", "Key")
                RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Kirigami.PasswordField {
                        id: keyField
                        implicitWidth: Kirigami.Units.gridUnit * 13
                        Accessible.name: i18ndc(root.domain, "@label:textbox", "Key")
                        onAccepted: storeButton.clicked()
                    }
                    QQC2.Button {
                        id: storeButton
                        text: i18ndc(root.domain, "@action:button", "Store")
                        enabled: keyField.text.length > 0 && !kcm.walletBusy
                        onClicked: {
                            kcm.storeKey(keyField.text);
                            keyField.text = "";
                        }
                    }
                }
            }
            SettingsRow {
                visible: kcm.hasKey
                text: i18ndc(root.domain, "@info", "A key is stored.")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Remove Key")
                    icon.name: "edit-delete"
                    enabled: !kcm.walletBusy
                    onClicked: kcm.removeKey()
                }
            }
        }
    }
}
