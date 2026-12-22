// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils

KCMUtils.ScrollViewKCM {
    id: page

    readonly property string domain: "kcm_@DISTRO_ID@_about"

    title: i18ndc(domain, "@title", "Acknowledgements & Licenses")

    Component.onCompleted: kcm.loadLicenses()

    header: ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        QQC2.Label {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.largeSpacing
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            wrapMode: Text.WordWrap
            text: i18ndc(page.domain, "@info",
                         "%1 is built on Debian GNU/Linux and on KDE technologies, together with thousands of other free and open source projects. Thank you to everyone who makes them.",
                         kcm.name)
        }

        QQC2.Label {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            wrapMode: Text.WordWrap
            text: i18ndc(page.domain, "@info",
                         "Every component keeps its own license. This list is generated from the software installed on this computer; select one to read its full copyright and license file. The components of %1 itself are licensed under the GNU General Public License, version 3 or later.",
                         kcm.name)
        }

        QQC2.Label {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            text: i18ndc(page.domain, "@title:group", "Wallpapers of the Forests folder")
            font.weight: Font.DemiBold
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }

        Repeater {
            model: [["Bruma", "Dejan Zakic"], ["Sentiero di luce", "John Towner"], ["Valle", "Marita Kavelashvili"],
                    ["Torrente", "Pine Watt"], ["Radura", "Rafi Ahamed"], ["Orizzonte", "Roberto Shumski"]]
            QQC2.Label {
                required property var modelData
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                wrapMode: Text.WordWrap
                text: i18ndc(page.domain, "@info photo credit: wallpaper name, photographer", "%1: photo by %2 on Unsplash", modelData[0], modelData[1])
            }
        }

        Kirigami.SearchField {
            id: search
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            placeholderText: i18ndc(page.domain, "@info:placeholder", "Search software")
            Accessible.name: i18ndc(page.domain, "@info accessible name", "Search software")
            onTextChanged: kcm.licenses.setFilterFixedString(text)
        }
    }

    view: ListView {
        id: list
        model: kcm.licenses
        reuseItems: true
        Accessible.name: i18ndc(page.domain, "@info accessible name", "Installed software and its licenses")

        delegate: QQC2.ItemDelegate {
            id: entry
            required property string packageName
            required property string version
            required property string licenses
            required property string copyrightPath

            width: ListView.view.width
            enabled: copyrightPath.length > 0
            Accessible.name: i18ndc(page.domain, "@info accessible description of a package row", "%1, version %2, license %3", packageName, version, licenses)
            onClicked: kcm.openCopyright(copyrightPath)

            contentItem: RowLayout {
                spacing: Kirigami.Units.largeSpacing
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: entry.packageName
                        elide: Text.ElideRight
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: entry.version
                        elide: Text.ElideRight
                        font: Kirigami.Theme.smallFont
                        color: Kirigami.Theme.disabledTextColor
                    }
                }
                QQC2.Label {
                    Layout.maximumWidth: entry.width * 0.5
                    text: entry.licenses
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                }
            }
        }

        Kirigami.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 4
            visible: list.count === 0
            text: kcm.licensesLoading
                  ? i18ndc(page.domain, "@info", "Reading the installed software…")
                  : i18ndc(page.domain, "@info", "No software matches the search")
        }
    }
}
