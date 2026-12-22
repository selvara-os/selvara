// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// Shown when Preview starts without a file.
ColumnLayout {
    signal openRequested()
    spacing: Kirigami.Units.largeSpacing
    Kirigami.Icon {
        Layout.alignment: Qt.AlignHCenter
        // The app's own icon (its desktop file's).
        source: "@DISTRO_ID@-preview"
        implicitWidth: 96
        implicitHeight: implicitWidth
    }
    QQC2.Label {
        Layout.alignment: Qt.AlignHCenter
        text: i18nc("@info", "Open an image or a PDF to see it here.")
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.headline
    }
    QQC2.Button {
        Layout.alignment: Qt.AlignHCenter
        text: i18nc("@action:button", "Open…")
        icon.name: "document-open"
        onClicked: parent.openRequested()
    }
}
