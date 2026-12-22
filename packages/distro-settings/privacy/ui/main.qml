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

    readonly property string domain: "kcm_@DISTRO_ID@_privacy"

    SettingsColumn {
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.networkTimeError.length > 0
            type: Kirigami.MessageType.Warning
            text: kcm.networkTimeError
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@title", "@DISTRO_NAME@ collects nothing")
                description: i18ndc(root.domain, "@info", "There is no telemetry, no usage statistics and no automatic crash reporting. This page lists what can use the internet, and what does so from the start.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Security updates")
                description: i18ndc(root.domain, "@info", "On from the start. Once a day the computer asks the update servers of Debian and of @DISTRO_NAME@ what is new, and installs the fixes published by Debian. The servers see your IP address. You can turn this off in Software Update.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Coding assistants")
                description: i18ndc(root.domain, "@info", "If Claude or Codex is installed and in use, its usage limits are asked for while you look at them in the taskbar, or while the AI Usage widget you added shows on it. It is on by default. You can turn it off below, under Coding assistants.")
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Only if you turn it on")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Set the time from the internet")
                description: i18ndc(root.domain, "@info", "Asks a time server for the exact time now and then. The server sees your IP address. Changing this asks for the administrator password.")
                QQC2.Switch {
                    checked: kcm.networkTime
                    onToggled: {
                        kcm.networkTime = checked;
                        checked = Qt.binding(() => kcm.networkTime);
                    }
                    Accessible.name: i18ndc(root.domain, "@option:check", "Set the time from the internet")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Weather on the desktop")
                description: i18ndc(root.domain, "@info", "Only when you add the weather widget to the desktop and type a city. It then contacts Open-Meteo (open-meteo.com) to find that city and read its weather. Open-Meteo receives the name of the city and then the coordinates of that city, never your own location, and it can see your internet address. The taskbar's Weather widget shows the same weather. Removing the widget from the desktop and the taskbar turns it off.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Offer to report crashes")
                description: i18ndc(root.domain, "@info", "When an application crashes, you see the whole report first and can edit it. If you agree, it opens a report on the project's issue tracker in your browser, ready for you to submit. Nothing is ever sent on its own.")
                QQC2.Switch {
                    checked: kcm.offerCrashReports
                    onToggled: kcm.offerCrashReports = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Offer to report crashes")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "On this computer")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Notification history")
                description: i18ndc(root.domain, "@info", "The last 100 notifications of the last two weeks are kept in a file only you can read, so you can read them again. Clear All in the notification list empties it. It never leaves this computer.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Show recent files in the App menu")
                description: i18ndc(root.domain, "@info", "The App menu of the taskbar lists the files you opened last. The list is read from this computer and never leaves it.")
                QQC2.Switch {
                    checked: kcm.appMenuRecentFiles
                    onToggled: kcm.appMenuRecentFiles = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Show recent files in the App menu")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Coding assistants")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Show when a coding assistant is working")
                description: i18ndc(root.domain, "@info", "On by default. Only if Claude, Codex, OpenCode or Copilot is installed and has been used. The taskbar shows which one is working, for how long and in which folder. It reads the times, the state and the folder from the records those programs keep on this computer, never what you or they wrote. Nothing is changed in them and nothing leaves this computer.")
                QQC2.Switch {
                    checked: kcm.agentWork
                    onToggled: kcm.agentWork = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Show when a coding assistant is working")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Show usage limits")
                description: i18ndc(root.domain, "@info", "On by default, and uses the internet. For Claude and Codex only. While you look at their card in the taskbar or the AI Usage widget shows on it, every two minutes, and when you open the card if the figures are over a minute old, their own command is started and asks its company how much of your limits is used. The company sees your account and your internet address, as when you use the command yourself. Your passwords and keys are never read, and nothing you wrote is sent.")
                QQC2.Switch {
                    enabled: kcm.agentWork
                    checked: kcm.agentWork && kcm.agentUsage
                    onToggled: kcm.agentUsage = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Show usage limits")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Only while you use them")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Store")
                description: i18ndc(root.domain, "@info", "Contacts Flathub and the Debian archive to list, install and update applications, only while it is open.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Software updates")
                description: i18ndc(root.domain, "@info", "On an installed system, security fixes from Debian are looked for once a day and installed without restarting; you can turn this off in Software Update. Nothing else is installed until you choose. A trial session checks for nothing.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Album art")
                description: i18ndc(root.domain, "@info", "While music plays, the picture the player points to on the internet is downloaded once and kept on this computer for a week. Nothing is sent but the address of that picture, and nothing happens while nothing plays.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Web browser")
                description: i18ndc(root.domain, "@info", "Connects to the sites you visit. Every browser has its own privacy rules; read them in the browser's own settings.")
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Applications you install")
                description: i18ndc(root.domain, "@info", "Follow their own privacy rules.")
            }
        }
    }
}
