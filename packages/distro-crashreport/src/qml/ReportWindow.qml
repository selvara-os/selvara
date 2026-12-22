// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import CrashReportPrivate

// The whole report, editable, before anything leaves the computer
// (ADR-0140).
QQC2.ApplicationWindow {
    id: window

    width: 720
    height: 560
    minimumWidth: 520
    minimumHeight: 420
    title: i18nc("@title:window", "Crash Report")
    color: Kirigami.Theme.backgroundColor

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.xl
        spacing: Tokens.spacing.m

        QQC2.Label {
            Layout.fillWidth: true
            text: Monitor.title
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.displayFamily
            font.pixelSize: Tokens.font.title
            font.weight: Tokens.font.semibold
        }
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            text: i18nc("@info", "This is everything the report contains. Remove anything you do not want to share. Open in Browser shows it as a new issue on the project's tracker, where you can still change it before submitting; nothing is sent from here.")
        }
        QQC2.TextField {
            id: titleField
            Layout.fillWidth: true
            text: Monitor.title
            Accessible.name: i18nc("@label accessible name", "Report title")
        }
        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            QQC2.TextArea {
                id: body
                text: Monitor.report
                // The trace is still being read: typing now would be lost.
                readOnly: Monitor.busy
                wrapMode: TextEdit.Wrap
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.footnote
                Accessible.name: i18nc("@label accessible name", "Report text")
            }
        }
        QQC2.Label {
            Layout.fillWidth: true
            visible: Monitor.symbolsAvailable !== "" || Monitor.symbolsError !== ""
            wrapMode: Text.WordWrap
            color: Monitor.symbolsError !== "" ? Tokens.color.destructiveText : Tokens.color.textSecondary
            text: Monitor.symbolsError !== ""
                  ? Monitor.symbolsError
                  : i18nc("@info", "The report shows only addresses where the program has no function names. Adding them downloads a small set of files from the update site, once, and only if you press the button.")
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.s
            QQC2.Button {
                text: i18nc("@action:button", "Don't Send")
                onClicked: window.close()
            }
            QQC2.Button {
                visible: Monitor.symbolsAvailable !== ""
                enabled: !Monitor.installingSymbols && !Monitor.busy
                text: Monitor.installingSymbols ? i18nc("@action:button", "Adding Function Names…") : i18nc("@action:button", "Add Function Names")
                onClicked: Monitor.installSymbols()
            }
            QQC2.Button {
                text: i18nc("@action:button", "Open in Browser")
                enabled: !Monitor.busy && !Monitor.installingSymbols
                highlighted: true
                icon.name: "internet-services"
                onClicked: Monitor.openIssue(titleField.text, body.text)
            }
        }
    }
}
