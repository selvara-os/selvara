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

    readonly property string domain: "kcm_@DISTRO_ID@_cursors"
    readonly property bool usingOwn: kcm.current === "@DISTRO_ID@-cursors"
    readonly property bool usingDownloaded: kcm.current === "macOS" || kcm.current === "macOS-White"

    QQC2.ButtonGroup {
        id: pointers
    }

    SettingsColumn {
        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@option:radio", "@DISTRO_NAME@ pointer")
                QQC2.RadioButton {
                    QQC2.ButtonGroup.group: pointers
                    checked: root.usingOwn
                    enabled: !kcm.busy
                    onToggled: if (checked) kcm.use("@DISTRO_ID@-cursors")
                    Accessible.name: i18ndc(root.domain, "@option:radio", "@DISTRO_NAME@ pointer")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:radio", "Rounded black pointer (downloaded)")
                description: i18ndc(root.domain, "@info %1 is a link", "A third-party theme, free software under the GPL-3.0, by ful1e5 (%1). It is not part of @DISTRO_NAME@: pressing Download fetches about 5.5 MB from GitHub, which sees your IP address. The file is checked before use and installed only for you.", kcm.sourceUrl)
                // The button until it is on the computer, then the choice.
                Row {
                    spacing: Tokens.spacing.m
                    QQC2.ProgressBar {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: kcm.busy
                        width: 96
                        from: 0
                        to: 1
                        value: kcm.progress
                        indeterminate: kcm.progress <= 0 || kcm.progress >= 1
                    }
                    QQC2.Button {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !kcm.installed && !kcm.busy
                        text: i18ndc(root.domain, "@action:button", "Download and Use")
                        onClicked: kcm.download()
                    }
                    QQC2.Button {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: kcm.installed
                        enabled: !kcm.busy
                        text: i18ndc(root.domain, "@action:button", "Remove")
                        onClicked: kcm.remove()
                    }
                    QQC2.RadioButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: kcm.installed
                        QQC2.ButtonGroup.group: pointers
                        checked: root.usingDownloaded
                        enabled: !kcm.busy
                        onToggled: if (checked) kcm.use("macOS")
                        Accessible.name: i18ndc(root.domain, "@option:radio", "Rounded black pointer (downloaded)")
                    }
                }
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.error.length > 0
            type: Kirigami.MessageType.Error
            text: kcm.error
        }
    }
}
