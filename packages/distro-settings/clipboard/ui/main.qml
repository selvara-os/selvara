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

    readonly property string domain: "kcm_@DISTRO_ID@_clipboard"

    SettingsColumn {
        SettingsGroup {
            title: i18ndc(root.domain, "@label", "History:").replace(/:$/, "")
            footer: i18ndc(root.domain, "@info", "Pinned items are kept until you remove them.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Keep a history of copied text")
                QQC2.Switch {
                    checked: kcm.historyEnabled
                    onToggled: kcm.historyEnabled = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Keep a history of copied text")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:spinbox", "Keep up to:").replace(/:$/, "")
                enabled: kcm.historyEnabled
                QQC2.SpinBox {
                    from: 10
                    to: 1000
                    stepSize: 10
                    editable: true
                    value: kcm.maxItems
                    onValueModified: kcm.maxItems = value
                    textFromValue: (value, locale) => i18ndcp(root.domain, "@item:valuesuffix", "%1 item", "%1 items", value)
                    valueFromText: (text, locale) => parseInt(text) || from
                    Accessible.name: i18ndc(root.domain, "@label accessible name", "Number of items to keep")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Forget items after:").replace(/:$/, "")
                enabled: kcm.historyEnabled
                QQC2.ComboBox {
                    readonly property var days: [1, 7, 30, 90, 365]
                    model: [
                        i18ndc(root.domain, "@item:inlistbox", "1 day"),
                        i18ndc(root.domain, "@item:inlistbox", "1 week"),
                        i18ndc(root.domain, "@item:inlistbox", "1 month"),
                        i18ndc(root.domain, "@item:inlistbox", "3 months"),
                        i18ndc(root.domain, "@item:inlistbox", "1 year")
                    ]
                    currentIndex: {
                        const exact = days.indexOf(kcm.maxAgeDays);
                        if (exact >= 0)
                            return exact;
                        // A value written by hand shows as the nearest longer choice.
                        const longer = days.findIndex(d => d >= kcm.maxAgeDays);
                        return longer >= 0 ? longer : days.length - 1;
                    }
                    onActivated: index => kcm.maxAgeDays = days[index]
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Forget items after:")
                }
            }
            SettingsRow {
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Clear History…")
                    icon.name: "edit-clear-history"
                    onClicked: clearPrompt.open()
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Never record")
            SettingsRow {
                visible: kcm.excludedApps.length === 0
                description: i18ndc(root.domain, "@info", "Text copied in every application is recorded.")
            }
            Repeater {
                model: kcm.excludedApps
                delegate: SettingsRow {
                    required property var modelData
                    text: modelData.name
                    QQC2.ToolButton {
                        icon.name: "list-remove"
                        text: i18ndc(root.domain, "@action:button %1 is an application name", "Record %1 again", modelData.name)
                        display: QQC2.AbstractButton.IconOnly
                        onClicked: kcm.include(modelData.id)
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: text
                    }
                }
            }
            SettingsRow {
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Add Application…")
                    icon.name: "list-add"
                    onClicked: appDialog.open()
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Always")
            SettingsRow {
                description: i18ndc(root.domain, "@info", "Passwords copied from a password manager are never recorded. The history is stored only on this computer, in a file only you can read, and clearing it removes it from the disk.")
            }
        }
    }

    Kirigami.PromptDialog {
        id: clearPrompt
        title: i18ndc(root.domain, "@title:window", "Clear Clipboard History?")
        subtitle: i18ndc(root.domain, "@info", "Every item, pinned ones too, is deleted from the disk. This cannot be undone.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Clear History")
                icon.name: "edit-clear-history"
                onTriggered: {
                    kcm.clearHistory();
                    clearPrompt.close();
                }
            },
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Cancel")
                icon.name: "dialog-cancel"
                onTriggered: clearPrompt.close()
            }
        ]
    }

    Kirigami.Dialog {
        id: appDialog
        title: i18ndc(root.domain, "@title:window", "Never Record Copies From")
        preferredWidth: Kirigami.Units.gridUnit * 22
        preferredHeight: Kirigami.Units.gridUnit * 24
        standardButtons: Kirigami.Dialog.Cancel
        onOpened: {
            search.text = "";
            search.forceActiveFocus();
        }

        ColumnLayout {
            spacing: Tokens.spacing.s

            Kirigami.SearchField {
                id: search
                Layout.fillWidth: true
                Accessible.name: i18ndc(root.domain, "@label accessible name", "Search applications")
                Keys.onDownPressed: appList.forceActiveFocus()
            }

            ListView {
                id: appList
                Layout.fillWidth: true
                Layout.preferredHeight: Kirigami.Units.gridUnit * 18
                clip: true
                keyNavigationEnabled: true
                Accessible.role: Accessible.List
                Accessible.name: i18ndc(root.domain, "@info accessible name", "Applications")
                model: kcm.availableApps.filter(app => search.text.length === 0 || app.name.toLowerCase().includes(search.text.toLowerCase()))
                delegate: QQC2.ItemDelegate {
                    required property var modelData
                    width: ListView.view.width
                    text: modelData.name
                    icon.name: modelData.icon
                    Keys.onReturnPressed: clicked()
                    onClicked: {
                        kcm.exclude(modelData.id);
                        appDialog.close();
                    }
                }
                QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
            }
        }
    }
}
