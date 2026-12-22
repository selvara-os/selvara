// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import StorePrivate

// The one action of an app in a list: Install, Open or Update; while the
// app is being worked on, its progress instead.
Item {
    id: action

    required property App app

    implicitWidth: Math.max(button.implicitWidth, progressColumn.implicitWidth)
    implicitHeight: Math.max(button.implicitHeight, progressColumn.implicitHeight)

    QQC2.Button {
        id: button
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        // The button and the progress cross over instead of switching.
        opacity: action.app.busy ? 0 : 1
        visible: opacity > 0.01 && text.length > 0
        Behavior on opacity {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.fast
                easing.type: Tokens.motion.easing
            }
        }
        text: action.app.updatable ? i18nc("@action:button", "Update")
            : action.app.installed ? (action.app.canOpen ? i18nc("@action:button", "Open") : "")
            : i18nc("@action:button", "Install")
        Accessible.name: i18nc("@action:button accessible name, %1 the action, %2 the app", "%1 %2", text, action.app.name)
        onClicked: {
            if (action.app.updatable)
                Store.update(action.app);
            else if (action.app.installed)
                Store.open(action.app);
            else
                Store.install(action.app);
        }
    }

    ColumnLayout {
        id: progressColumn
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 96
        opacity: action.app.busy ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.normal
                easing.type: Tokens.motion.easing
            }
        }
        spacing: Tokens.spacing.xs
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            text: action.app.progress >= 0 ? i18nc("@info progress, %1 percent", "%1%", action.app.progress)
                : action.app.state === App.Removing ? i18nc("@info", "Removing…")
                : action.app.state === App.Updating ? i18nc("@info", "Updating…")
                : i18nc("@info", "Installing…")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
            font.weight: Tokens.font.medium
        }
        ProgressLine {
            Layout.fillWidth: true
            value: action.app.progress
        }
    }
}
