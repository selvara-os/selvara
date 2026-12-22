// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Everything About does not show at first: the beta notice, the display
// system, the acknowledgements and licenses, the website and the way to
// report a problem.
KCMUtils.SimpleKCM {
    id: page

    readonly property string domain: "kcm_@DISTRO_ID@_about"

    title: i18ndc(domain, "@title", "More Info")

    SettingsColumn {
        // Beta builds say so (ADR-0202).
        SettingsGroup {
            visible: "@DISTRO_CHANNEL@" !== "stable"
            SettingsRow {
                text: i18ndc(page.domain, "@info update channel", "@DISTRO_CHANNEL_NAME@")
                description: i18ndc(page.domain, "@info", "A version for testing. Not for daily use or important data.")
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(page.domain, "@label", "Display system")
                description: i18ndc(page.domain, "@info", "The modern mode, or the compatibility mode for older graphics.")
                QQC2.Button {
                    text: i18ndc(page.domain, "@action:button", "Learn More")
                    onClicked: kcm.openCompatibilityMode()
                }
            }
        }

        SettingsGroup {
            footer: i18ndc(page.domain, "@info", "Built on Debian and KDE technologies.")
            SettingsRow {
                text: i18ndc(page.domain, "@action:button", "Acknowledgements && Licenses").replace("&&", "&")
                QQC2.Button {
                    text: i18ndc(page.domain, "@action:button", "Show")
                    onClicked: kcm.push("Licenses.qml")
                    Accessible.name: i18ndc(page.domain, "@action:button", "Acknowledgements && Licenses").replace("&&", "&")
                }
            }
            SettingsRow {
                visible: kcm.homeUrl.length > 0
                text: i18ndc(page.domain, "@label", "Website")
                QQC2.Button {
                    text: i18ndc(page.domain, "@action:button", "Open")
                    onClicked: Qt.openUrlExternally(kcm.homeUrl)
                    Accessible.name: i18ndc(page.domain, "@label", "Website")
                }
            }
            SettingsRow {
                visible: kcm.bugReportUrl.length > 0
                text: i18ndc(page.domain, "@label", "Report a problem")
                description: i18ndc(page.domain, "@info", "Opens the project's page for problems in your browser.")
                QQC2.Button {
                    text: i18ndc(page.domain, "@action:button", "Open")
                    onClicked: Qt.openUrlExternally(kcm.bugReportUrl)
                    Accessible.name: i18ndc(page.domain, "@label", "Report a problem")
                }
            }
        }

        // Create Hardware Report (Nightly 3, Block 2 item 24): one file in the
        // home folder to attach to a problem report; nothing is sent.
        SettingsGroup {
            footer: i18ndc(page.domain, "@info", "Serial numbers, network addresses, the computer's name, user names and Wi-Fi names are removed. Nothing is sent: you choose whether to share the file.")
            SettingsRow {
                text: i18ndc(page.domain, "@label", "Hardware report")
                description: i18ndc(page.domain, "@info", "One file with what this computer is made of, the drivers it uses and recent problems, to attach to a problem report.")
                QQC2.Button {
                    text: kcm.reportState === "working"
                          ? i18ndc(page.domain, "@action:button", "Creating…")
                          : i18ndc(page.domain, "@action:button", "Create Hardware Report")
                    enabled: kcm.reportState !== "working"
                    onClicked: kcm.createHardwareReport()
                    Accessible.name: i18ndc(page.domain, "@action:button", "Create Hardware Report")
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: kcm.reportState === "working"
            spacing: Tokens.spacing.xs
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: i18ndc(page.domain, "@info", "Collecting the details of this computer. This takes up to a minute.")
                color: Tokens.color.textSecondary
            }
            QQC2.ProgressBar {
                Layout.fillWidth: true
                indeterminate: true
                Accessible.name: i18ndc(page.domain, "@info accessible name", "Creating the hardware report")
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.reportState === "done" || kcm.reportState === "failed"
            type: kcm.reportState === "failed" ? Kirigami.MessageType.Warning : Kirigami.MessageType.Positive
            text: kcm.reportState === "failed"
                  ? kcm.reportError
                  : i18ndc(page.domain, "@info %1 is a file name", "Saved in your home folder as “%1”. Read it before you share it.", kcm.reportFileName)
            actions: [
                Kirigami.Action {
                    visible: kcm.reportState === "done"
                    text: i18ndc(page.domain, "@action:button", "Show in Files")
                    onTriggered: kcm.showHardwareReport()
                }
            ]
        }
    }
}
