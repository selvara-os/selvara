// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.kde.notificationmanager as NotificationManager
import org.@DISTRO_ID@.design

KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_notifications"

    // The choices of every application are kept by libnotificationmanager,
    // the library the shell shows its popups and its history with.
    NotificationManager.Settings {
        id: settings
    }

    function timeText(minutes) {
        return new Date(2000, 0, 1, Math.floor(minutes / 60), minutes % 60).toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
    }

    // "allowed", "silent" or "blocked".
    function stateOf(entry) {
        const flags = settings.applicationBehavior(entry);
        if (flags & NotificationManager.Settings.ShowPopups)
            return "allowed";
        return flags & NotificationManager.Settings.ShowInHistory ? "silent" : "blocked";
    }
    function setState(entry, state) {
        const flags = settings.applicationBehavior(entry);
        // What the choice does not decide stays as it was.
        const kept = flags & NotificationManager.Settings.ShowPopupsInDoNotDisturbMode;
        const S = NotificationManager.Settings;
        if (state === "allowed")
            settings.setApplicationBehavior(entry, S.ShowPopups | S.ShowInHistory | S.ShowBadges | kept);
        else if (state === "silent")
            settings.setApplicationBehavior(entry, S.ShowInHistory | S.ShowBadges | kept);
        else
            settings.setApplicationBehavior(entry, kept);
        settings.save();
    }

    // A time of day to the quarter hour.
    component TimeBox: QQC2.SpinBox {
        from: 0
        to: 24 * 60 - 1
        stepSize: 15
        editable: false
        wrap: true
        textFromValue: value => root.timeText(value)
        valueFromText: text => {
            const parsed = Date.fromLocaleTimeString(Qt.locale(), text, Locale.ShortFormat);
            return isNaN(parsed.getTime()) ? value : parsed.getHours() * 60 + parsed.getMinutes();
        }
    }

    SettingsColumn {
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Do Not Disturb")
            footer: kcm.scheduleEnabled ? i18ndc(root.domain, "@info", "Do Not Disturb turns on and off by itself in these hours. You can still turn it off by hand in the Control Center.")
                                        : i18ndc(root.domain, "@info", "Turn it on by hand in the Control Center, or choose hours here.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Turn on at set hours")
                QQC2.Switch {
                    checked: kcm.scheduleEnabled
                    onToggled: kcm.scheduleEnabled = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Turn on at set hours")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:spinbox", "From")
                enabled: kcm.scheduleEnabled
                TimeBox {
                    objectName: "scheduleFrom"
                    value: kcm.scheduleFrom
                    onValueModified: kcm.scheduleFrom = value
                    Accessible.name: i18ndc(root.domain, "@label:spinbox", "From")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:spinbox", "To")
                enabled: kcm.scheduleEnabled
                TimeBox {
                    objectName: "scheduleTo"
                    value: kcm.scheduleTo
                    onValueModified: kcm.scheduleTo = value
                    Accessible.name: i18ndc(root.domain, "@label:spinbox", "To")
                }
            }
            SettingsRow {
                id: daysRow
                text: i18ndc(root.domain, "@label", "On these days")
                enabled: kcm.scheduleEnabled
                Row {
                    spacing: Kirigami.Units.smallSpacing
                    Accessible.role: Accessible.Grouping
                    Accessible.name: daysRow.text
                    Repeater {
                        model: 7
                        delegate: QQC2.Button {
                            required property int index
                            // Monday is 1, as in the schedule.
                            readonly property int day: index + 1
                            checkable: true
                            checked: kcm.scheduleDays.indexOf(day) >= 0
                            text: Qt.locale().dayName(day % 7, Locale.ShortFormat)
                            Accessible.name: Qt.locale().dayName(day % 7, Locale.LongFormat)
                            onToggled: kcm.setScheduleDay(day, checked)
                        }
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Applications")
            footer: i18ndc(root.domain, "@info", "Allowed shows a banner. Silent keeps the notification in the history without a banner or a sound. Blocked hides it everywhere. Applications appear here after their first notification.")

            SettingsRow {
                visible: appList.count === 0
                text: i18ndc(root.domain, "@info", "No application has sent a notification yet.")
            }

            Repeater {
                id: appList
                // By name, without what has no name of its own; the senders
                // without one share the last row.
                model: settings.knownApplications
                    .map(entry => entry === "@other"
                        ? { entry: entry, icon: "application-x-executable", name: i18ndc(root.domain, "@label", "Other applications") }
                        : Object.assign({ entry: entry }, kcm.appInfo(entry)))
                    .filter(app => app.name !== undefined)
                    .sort((a, b) => (a.entry === "@other") - (b.entry === "@other") || a.name.localeCompare(b.name))
                delegate: SettingsRow {
                    id: appRow
                    required property var modelData
                    // Read again when the library says something changed.
                    property string current: root.stateOf(modelData.entry)
                    text: modelData.name
                    iconName: modelData.icon

                    Connections {
                        target: settings
                        function onSettingsChanged() {
                            appRow.current = root.stateOf(appRow.modelData.entry);
                        }
                    }

                    QQC2.ComboBox {
                        id: stateBox
                        objectName: "state-" + appRow.modelData.entry
                        implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                        readonly property var states: ["allowed", "silent", "blocked"]
                        model: [i18ndc(root.domain, "@item:inlistbox notifications of an application", "Allowed"),
                                i18ndc(root.domain, "@item:inlistbox notifications of an application", "Silent"),
                                i18ndc(root.domain, "@item:inlistbox notifications of an application", "Blocked")]
                        currentIndex: Math.max(0, states.indexOf(appRow.current))
                        onActivated: index => {
                            root.setState(appRow.modelData.entry, states[index]);
                            appRow.current = states[index];
                        }
                        Accessible.name: i18ndc(root.domain, "@label accessible name %1 is an application", "Notifications from %1", appRow.text)
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Sounds")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "When you log in")
                QQC2.Switch {
                    checked: kcm.startupSound
                    onToggled: kcm.startupSound = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "When you log in")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Devices, charger, screenshots and the Trash")
                QQC2.Switch {
                    checked: kcm.eventSounds
                    onToggled: kcm.eventSounds = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Devices, charger, screenshots and the Trash")
                }
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Notifications on the lock screen")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Open Lock Screen")
                    onClicked: kcm.openPage("kcm_@DISTRO_ID@_lockscreen")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Banner position, sounds of single events")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "More Options")
                    onClicked: kcm.openPage("kcm_notifications")
                }
            }
        }
    }
}
