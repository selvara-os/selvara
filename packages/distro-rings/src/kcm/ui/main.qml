// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Rings (ADR-0464), the system part. The home folder's rings
// come after their plan is approved (docs/features/rings.md).
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_rings"
    readonly property var core: kcm.core
    readonly property var newest: core.count > 0 ? core.rings[core.count - 1] : null
    property string message: ""

    Connections {
        target: root.core
        function onFinished(action, ok, code, output) {
            if (!ok && code !== 126 && code !== 127 && action === "set")
                root.message = i18ndc(root.domain, "@info", "The setting could not be changed.");
            else
                root.message = "";
        }
    }

    SettingsColumn {
        QQC2.Label {
            Layout.fillWidth: true
            visible: !root.core.supported
            wrapMode: Text.WordWrap
            text: root.core.unsupportedReason === "live"
                ? i18ndc(root.domain, "@info", "Rings are made on an installed system. In this trial session nothing is kept.")
                : i18ndc(root.domain, "@info", "Rings need the disk layout @DISTRO_NAME@ sets up when it is installed. This computer's disk is set up differently, so no rings can be made.")
        }

        SettingsGroup {
            enabled: root.core.supported
            footer: i18ndc(root.domain, "@info", "Before updates, drivers and apps installed or removed from the system. A ring takes a moment and little space; your home folder is not part of it.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Make rings automatically")
                description: i18ndc(root.domain, "@info", "So you can go back if a change goes wrong.")
                QQC2.Switch {
                    checked: root.core.automatic
                    enabled: !root.core.busy && root.core.helperAvailable
                    onToggled: root.core.setAutomatic(checked)
                    Accessible.name: i18ndc(root.domain, "@option:check", "Make rings automatically")
                }
            }
        }

        SettingsGroup {
            enabled: root.core.supported
            title: i18ndc(root.domain, "@title:group", "Space")
            footer: i18ndc(root.domain, "@info", "Rings are never deleted without you. The ring made before the last update is always kept.")
            SettingsRow {
                text: i18ndc(root.domain, "@label:spinbox", "Ask me when there are more rings than")
                QQC2.SpinBox {
                    id: limitBox
                    from: 1
                    to: 100
                    value: root.core.limit
                    editable: true
                    enabled: !root.core.busy && root.core.helperAvailable
                    Accessible.name: i18ndc(root.domain, "@label:spinbox", "Ask me when there are more rings than")
                    onValueModified: limitTimer.restart()
                    Timer {
                        id: limitTimer
                        interval: 800
                        onTriggered: if (limitBox.value !== root.core.limit) root.core.setLimit(limitBox.value)
                    }
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Ask me when free space is below")
                QQC2.ComboBox {
                    id: shareBox
                    readonly property var shares: [5, 10, 15, 20, 25]
                    model: shares.map(s => i18ndc(root.domain, "@item:inlistbox %1 is a percentage", "%1% of the disk", s))
                    currentIndex: Math.max(0, shares.indexOf(root.core.freeShare))
                    enabled: !root.core.busy && root.core.helperAvailable
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Ask me when free space is below")
                    onActivated: index => root.core.setFreeShare(shares[index])
                }
            }
        }

        SettingsGroup {
            enabled: root.core.supported
            title: i18ndc(root.domain, "@title:group", "Rings")
            SettingsRow {
                text: root.core.count > 0
                    ? i18ndcp(root.domain, "@info", "%1 ring", "%1 rings", root.core.count)
                    : i18ndc(root.domain, "@info", "No rings yet")
                description: root.newest
                    ? i18ndc(root.domain, "@info %1 is a date and time", "The newest from %1", root.newest.time.toLocaleString(Qt.locale(), Locale.ShortFormat))
                    : ""
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open Rings")
                    onClicked: kcm.openRings()
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Free space")
                description: root.core.size > 0
                    ? i18ndc(root.domain, "@info %1 and %2 are sizes", "%1 free of %2", Qt.locale().formattedDataSize(root.core.available), Qt.locale().formattedDataSize(root.core.size))
                    : ""
            }
        }

        SettingsGroup {
            enabled: root.core.supported
            title: i18ndc(root.domain, "@title:group", "If the computer does not start")
            QQC2.Label {
                Layout.fillWidth: true
                Layout.margins: Tokens.spacing.l
                wrapMode: Text.WordWrap
                text: i18ndc(root.domain, "@info", "Hold Shift while the computer starts, then choose “Go back to a ring” in the menu. The system starts as it was in that ring; from there you can go back to it for good.")
            }
        }

        QQC2.Label {
            Layout.fillWidth: true
            visible: root.message.length > 0
            wrapMode: Text.WordWrap
            text: root.message
        }
    }
}
