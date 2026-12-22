// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The selected ring: when and why it was made, what changed after it, and
// what can be done with it.
QQC2.ScrollView {
    id: details

    property var ring: null
    property Texts texts
    property bool busy: false
    // Read again whenever the rings change (rings.rings is notified).
    readonly property var changes: ring && rings.rings ? rings.changes(ring.name) : ({})
    readonly property bool isPending: ring !== null && rings.pending === ring.name
    readonly property bool isBooted: ring !== null && rings.booted === ring.name
    readonly property bool nothingChanged: changes.known === true && changes.updates === 0 && changes.packagesAdded === 0
        && changes.packagesRemoved === 0 && changes.appsAdded.length === 0 && changes.appsRemoved.length === 0
        && changes.settings.length === 0

    signal goBack()
    signal recover()
    signal remove()

    contentWidth: availableWidth
    QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff

    // A line of what changed: a label and its value under it.
    component Fact: ColumnLayout {
        property string label
        property string value
        Layout.fillWidth: true
        spacing: Tokens.spacing.hair
        visible: value.length > 0
        Accessible.role: Accessible.StaticText
        Accessible.name: label + ": " + value
        Text {
            Layout.fillWidth: true
            text: parent.label
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.footnote
        }
        Text {
            Layout.fillWidth: true
            text: parent.value
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
    }

    ColumnLayout {
        width: details.availableWidth
        spacing: Tokens.spacing.l
        visible: details.ring !== null

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs
            Text {
                Layout.fillWidth: true
                text: details.ring ? details.texts.kind(details.ring.kind) : ""
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.displayFamily
                font.pixelSize: Tokens.font.title
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Text {
                Layout.fillWidth: true
                text: details.ring ? i18nc("@info %1 is a date, %2 a time of day", "%1 at %2", details.texts.day(details.ring.time), details.texts.clock(details.ring.time)) : ""
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
            Text {
                Layout.fillWidth: true
                visible: details.ring !== null && details.ring.note.length > 0
                text: details.ring ? "“" + details.ring.note + "”" : ""
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
                font.italic: true
            }
            Text {
                Layout.fillWidth: true
                visible: details.ring !== null && details.ring.protected
                text: i18nc("@info", "Always kept: the last ring made before an update.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.footnote
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Tokens.color.separator
        }

        Text {
            Layout.fillWidth: true
            text: details.changes.untilNow ? i18nc("@title:group", "Since this ring") : i18nc("@title:group", "Until the next ring")
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }
        Text {
            Layout.fillWidth: true
            visible: details.nothingChanged
            text: i18nc("@info", "Nothing in the system changed.")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
        Text {
            Layout.fillWidth: true
            visible: details.changes.known !== true
            text: i18nc("@info", "What changed is not known yet.")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
        Fact {
            label: i18nc("@label", "Updates")
            value: details.changes.updates > 0 ? i18ncp("@info", "%1 part of the system was updated", "%1 parts of the system were updated", details.changes.updates) : ""
        }
        Fact {
            label: i18nc("@label", "Apps installed")
            value: details.changes.appsAdded ? details.texts.list(details.changes.appsAdded) : ""
        }
        Fact {
            label: i18nc("@label", "Apps removed")
            value: details.changes.appsRemoved ? details.texts.list(details.changes.appsRemoved) : ""
        }
        Fact {
            label: i18nc("@label", "Other parts of the system")
            value: details.changes.packagesAdded > 0 || details.changes.packagesRemoved > 0
                ? i18nc("@info %1 and %2 are numbers", "%1 added, %2 removed", details.changes.packagesAdded, details.changes.packagesRemoved) : ""
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs
            visible: details.changes.settings !== undefined && details.changes.settings.length > 0
            RowLayout {
                Layout.fillWidth: true
                Fact {
                    label: i18nc("@label", "System settings")
                    value: details.changes.settings ? i18ncp("@info", "%1 settings file changed", "%1 settings files changed", details.changes.settings.length) : ""
                }
                QQC2.Button {
                    id: showSettings
                    flat: true
                    checkable: true
                    text: checked ? i18nc("@action:button", "Hide") : i18nc("@action:button", "Show")
                    Accessible.name: checked ? i18nc("@action:button", "Hide the settings files") : i18nc("@action:button", "Show the settings files")
                }
            }
            Text {
                Layout.fillWidth: true
                visible: showSettings.checked
                text: details.changes.settings ? details.changes.settings.join("\n") : ""
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                color: Tokens.color.textSecondary
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.caption
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Tokens.color.separator
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s

            QQC2.Button {
                Layout.fillWidth: true
                highlighted: true
                enabled: !details.busy && !details.isPending && rings.helperAvailable
                text: details.isPending ? i18nc("@action:button", "Going Back at the Next Restart") : i18nc("@action:button", "Go Back to This Ring…")
                onClicked: details.goBack()
            }
            QQC2.Button {
                Layout.fillWidth: true
                enabled: !details.busy && rings.helperAvailable
                text: i18nc("@action:button", "Recover Files…")
                onClicked: details.recover()
            }
            QQC2.Button {
                id: deleteButton
                Layout.fillWidth: true
                flat: true
                enabled: !details.busy && details.ring !== null && !details.ring.protected && !details.isPending && !details.isBooted && rings.helperAvailable
                text: i18nc("@action:button", "Delete Ring…")
                onClicked: details.remove()
            }
            Text {
                Layout.fillWidth: true
                visible: details.ring !== null && !deleteButton.enabled && (details.ring.protected || details.isPending || details.isBooted)
                text: details.ring && details.ring.protected ? i18nc("@info", "This ring is always kept, so you can go back if an update goes wrong.")
                    : details.isPending ? i18nc("@info", "The system goes back to this ring at the next restart.")
                    : i18nc("@info", "The computer is running from this ring.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.footnote
            }
        }
    }
}
