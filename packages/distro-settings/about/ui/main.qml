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

    readonly property string domain: "kcm_@DISTRO_ID@_about"

    // As macOS lays it out (docs/beta1-spec.md 10.1): the logo, the name
    // and the version centred at the top, the facts as label and value
    // pairs aligned on a middle line, and one button to everything else.
    SettingsColumn {
        ColumnLayout {
            Layout.fillWidth: true
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            Layout.topMargin: Tokens.spacing.l
            spacing: Tokens.spacing.xs

            Kirigami.Icon {
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: Tokens.spacing.m
                implicitWidth: 128
                implicitHeight: 128
                source: kcm.logo
                Accessible.role: Accessible.Graphic
                Accessible.name: i18nd(root.domain, "%1 logo", kcm.name)
            }
            QQC2.Label {
                // Filling the width keeps the column as wide as the page,
                // so the logo and the name sit in its middle.
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: kcm.name
                color: Tokens.color.text
                font.family: Tokens.font.displayFamily
                font.pixelSize: Tokens.font.largeTitle
                font.weight: Tokens.font.bold
                Accessible.role: Accessible.Heading
            }
            QQC2.Label {
                Layout.alignment: Qt.AlignHCenter
                text: kcm.version
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
            }
        }

        GridLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.spacing.l
            columns: 2
            columnSpacing: Tokens.spacing.m
            rowSpacing: Tokens.spacing.s

            Repeater {
                // Label, value, label, value...
                model: kcm.facts.reduce((cells, fact) => cells.concat([
                    { text: fact.label, label: true, name: fact.label },
                    { text: fact.value, label: false, name: fact.label + " " + fact.value }
                ]), [])
                delegate: QQC2.Label {
                    required property var modelData
                    Layout.alignment: (modelData.label ? Qt.AlignRight : Qt.AlignLeft) | Qt.AlignTop
                    Layout.maximumWidth: modelData.label ? -1 : Kirigami.Units.gridUnit * 20
                    horizontalAlignment: modelData.label ? Text.AlignRight : Text.AlignLeft
                    wrapMode: Text.WordWrap
                    text: modelData.text
                    color: modelData.label ? Tokens.color.textSecondary : Tokens.color.text
                    // Labels and values in the UI font; monospace is for code
                    // and terminal output (Nightly 4, item 29, ADR-0866).
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.body
                    Accessible.name: modelData.name
                    Accessible.ignored: modelData.label
                }
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.spacing.l
            spacing: Tokens.spacing.m
            QQC2.Button {
                text: i18ndc(root.domain, "@action:button", "More Info…")
                onClicked: kcm.push("MoreInfo.qml")
            }
            // The Welcome app again, from its first page (ADR-0427).
            QQC2.Button {
                text: i18ndc(root.domain, "@action:button opens the Welcome app again", "Replay Welcome")
                onClicked: kcm.replayWelcome()
            }
        }
    }
}
