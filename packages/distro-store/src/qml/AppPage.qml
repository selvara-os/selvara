// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import StorePrivate

// The page of one app: icon, name, who makes it, the actions; pictures of
// it when the computer is online; what it does; and the facts: where it
// comes from, its licence, its size and version.
Flickable {
    id: page
    objectName: "appPage"

    property App app: null

    signal backClicked

    contentWidth: width
    contentHeight: column.implicitHeight + Tokens.spacing.xxl * 2
    boundsBehavior: Flickable.StopAtBounds
    QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

    readonly property bool ready: app !== null
    readonly property string sizeText: {
        if (!ready)
            return "";
        if (app.installed && app.installedSize > 0)
            return i18nc("@info size of an installed app", "%1 on disk", Store.formatSize(app.installedSize));
        if (app.downloadSize > 0 && app.installedSize > 0)
            return i18nc("@info size of an app, %1 to download, %2 on disk", "%1 to download, %2 on disk", Store.formatSize(app.downloadSize), Store.formatSize(app.installedSize));
        if (app.installedSize > 0)
            return Store.formatSize(app.installedSize);
        return Store.online ? i18nc("@info the size is being asked for", "Checking…") : i18nc("@info the size needs the internet", "Known when online");
    }

    ColumnLayout {
        id: column
        width: Math.min(900, page.width - Tokens.spacing.xxl * 2)
        x: Math.round((page.width - width) / 2)
        y: Tokens.spacing.xl
        spacing: Tokens.spacing.xl
        visible: page.ready

        QQC2.Button {
            icon.name: "go-previous-symbolic"
            text: i18nc("@action:button back to the previous page", "Back")
            flat: true
            Accessible.name: text
            onClicked: page.backClicked()
        }

        // Header.
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xl

            AppIcon {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: 96
                Layout.preferredHeight: 96
                name: page.ready ? page.app.icon : ""
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: Tokens.spacing.xs
                Text {
                    Layout.fillWidth: true
                    text: page.ready ? page.app.name : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.largeTitle
                    font.weight: Tokens.font.semibold
                    Accessible.role: Accessible.Heading
                    Accessible.name: text
                }
                Text {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: page.ready ? page.app.summary : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.text
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.body
                }
                Text {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: page.ready && page.app.developer.length > 0 ? page.app.developer : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.caption
                }
            }
        }

        // Actions, or the progress of the one under way.
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s
            visible: page.ready && !page.app.busy

            QQC2.Button {
                visible: page.ready && !page.app.installed
                text: i18nc("@action:button", "Install")
                highlighted: true
                Accessible.name: i18nc("@action:button accessible name, %1 the app", "Install %1", page.ready ? page.app.name : "")
                onClicked: Store.install(page.app)
            }
            QQC2.Button {
                visible: page.ready && page.app.canOpen
                text: i18nc("@action:button", "Open")
                highlighted: !page.app.updatable
                onClicked: Store.open(page.app)
            }
            QQC2.Button {
                visible: page.ready && page.app.updatable
                text: i18nc("@action:button", "Update")
                highlighted: true
                onClicked: Store.update(page.app)
            }
            QQC2.Button {
                visible: page.ready && page.app.removable
                text: i18nc("@action:button", "Remove")
                Accessible.name: i18nc("@action:button accessible name, %1 the app", "Remove %1", page.ready ? page.app.name : "")
                onClicked: confirmRemove.open()
            }
            Item {
                Layout.fillWidth: true
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.m
            visible: page.ready && page.app.busy

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.xs
                Text {
                    Layout.fillWidth: true
                    text: {
                        if (!page.ready)
                            return "";
                        const percent = page.app.progress >= 0 ? page.app.progress : -1;
                        switch (page.app.state) {
                        case App.Removing:
                            return percent >= 0 ? i18nc("@info, %1 the app, %2 percent", "Removing %1… %2%", page.app.name, percent) : i18nc("@info, %1 the app", "Removing %1…", page.app.name);
                        case App.Updating:
                            return percent >= 0 ? i18nc("@info, %1 the app, %2 percent", "Updating %1… %2%", page.app.name, percent) : i18nc("@info, %1 the app", "Updating %1…", page.app.name);
                        default:
                            return percent >= 0 ? i18nc("@info, %1 the app, %2 percent", "Installing %1… %2%", page.app.name, percent) : i18nc("@info, %1 the app", "Installing %1…", page.app.name);
                        }
                    }
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    // The percentage changes while it shows.
                    font.features: Tokens.font.tabular
                    font.pixelSize: Tokens.font.label
                    font.weight: Tokens.font.medium
                }
                ProgressLine {
                    Layout.fillWidth: true
                    value: page.ready ? page.app.progress : -1
                }
            }
            QQC2.Button {
                visible: page.ready && page.app.canCancel
                text: i18nc("@action:button stop installing", "Cancel")
                onClicked: Store.cancel(page.app)
            }
        }

        // What went wrong, said plainly, with the way to try again.
        Rectangle {
            Layout.fillWidth: true
            visible: page.ready && page.app.error.length > 0
            implicitHeight: errorRow.implicitHeight + Tokens.spacing.m * 2
            radius: Tokens.radius.panel
            color: Tokens.color.surface1
            RowLayout {
                id: errorRow
                anchors.fill: parent
                anchors.margins: Tokens.spacing.m
                spacing: Tokens.spacing.m
                Kirigami.Icon {
                    Layout.alignment: Qt.AlignTop
                    Layout.preferredWidth: Tokens.size.icon
                    Layout.preferredHeight: Tokens.size.icon
                    source: "dialog-warning-symbolic"
                    isMask: true
                    color: Tokens.color.destructiveText
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.xs
                    Text {
                        Layout.fillWidth: true
                        text: page.ready ? page.app.error : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: Tokens.color.text
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        Accessible.role: Accessible.AlertMessage
                        Accessible.name: text
                    }
                    ErrorDetails {
                        Layout.fillWidth: true
                        details: page.ready ? page.app.errorDetails : ""
                    }
                }
            }
        }

        Screenshots {
            Layout.fillWidth: true
            visible: page.ready && page.app.screenshots.length > 0
            urls: page.ready ? page.app.screenshots : []
        }

        Text {
            Layout.fillWidth: true
            visible: text.length > 0
            text: page.ready ? page.app.description : ""
            textFormat: Text.RichText
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            linkColor: Tokens.color.focusRing
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
            lineHeight: 1.15
            onLinkActivated: link => Qt.openUrlExternally(link)
        }

        // The facts.
        SettingsGroup {
            title: i18nc("@title section of an app page", "Information")

            InfoRow {
                label: i18nc("@label where an app comes from", "Source")
                value: page.ready ? page.app.sourceName : ""
            }
            InfoRow {
                label: i18nc("@label", "Licence")
                value: !page.ready ? ""
                     : page.app.license.length > 0 ? page.app.license
                     : i18nc("@info the licence of an app is not given", "Not stated by the developer")
            }
            InfoRow {
                label: i18nc("@label", "Size")
                value: page.sizeText
                technical: true
            }
            InfoRow {
                visible: page.ready && (page.app.version.length > 0 || page.app.newVersion.length > 0)
                label: i18nc("@label", "Version")
                technical: true
                value: !page.ready ? ""
                     : page.app.updatable && page.app.newVersion.length > 0 && page.app.version.length > 0
                       ? i18nc("@info versions, %1 the installed one, %2 the new one", "%1, %2 available", page.app.version, page.app.newVersion)
                     : page.app.version.length > 0 ? page.app.version : page.app.newVersion
            }
            InfoRow {
                visible: page.ready && page.app.developer.length > 0
                label: i18nc("@label who makes an app", "Developer")
                value: page.ready ? page.app.developer : ""
            }
            InfoRow {
                visible: page.ready && page.app.homepage.toString().length > 0
                label: i18nc("@label", "Website")
                value: page.ready ? page.app.homepage.toString().replace(/^https?:\/\//, "").replace(/\/$/, "") : ""
                link: page.ready ? page.app.homepage : ""
            }
        }
    }

    component InfoRow: Item {
        id: info
        property string label
        property string value
        // A technical value, in Geist Mono (ADR-0372).
        property bool technical: false
        property url link
        Layout.fillWidth: true
        implicitHeight: Math.max(Tokens.spacing.rowLarge, infoRow.implicitHeight + Tokens.spacing.m * 2)
        Accessible.role: Accessible.StaticText
        Accessible.name: label + ": " + value

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Tokens.spacing.l
            anchors.rightMargin: Tokens.spacing.l
            height: 1
            visible: info.y > 0
            color: Tokens.color.separator
        }
        RowLayout {
            id: infoRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.spacing.l
            anchors.rightMargin: Tokens.spacing.l
            spacing: Tokens.spacing.l
            Text {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: Math.min(implicitWidth, infoRow.width * 0.4)
                text: info.label
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: info.link.toString().length > 0 ? "<a href=\"" + info.link + "\">" + info.value + "</a>" : info.value
                textFormat: info.link.toString().length > 0 ? Text.StyledText : Text.PlainText
                wrapMode: Text.Wrap
                color: Tokens.color.textSecondary
                linkColor: Tokens.color.focusRing
                font.family: info.technical ? Tokens.font.data : Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
                onLinkActivated: link => Qt.openUrlExternally(link)
                HoverHandler {
                    enabled: info.link.toString().length > 0
                    cursorShape: Qt.PointingHandCursor
                }
            }
        }
    }

    // Removing asks first: it cannot be undone from here in one click.
    QQC2.Dialog {
        id: confirmRemove
        anchors.centerIn: QQC2.Overlay.overlay
        modal: true
        width: Math.min(420, page.width - Tokens.spacing.xxl * 2)
        title: page.ready ? i18nc("@title:window, %1 the app", "Remove %1?", page.app.name) : ""
        padding: Tokens.spacing.xl
        background: Rectangle {
            radius: Tokens.radius.panel
            color: Tokens.color.surface1
            border.width: 1
            border.color: Tokens.color.border
        }
        header: Text {
            text: confirmRemove.title
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            padding: Tokens.spacing.xl
            bottomPadding: 0
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
        }
        contentItem: Text {
            text: i18nc("@info", "The app is removed from this computer. Your own files made with it stay where they are.")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
        footer: RowLayout {
            spacing: Tokens.spacing.s
            Item {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.xl
            }
            QQC2.Button {
                Layout.bottomMargin: Tokens.spacing.xl
                text: i18nc("@action:button", "Cancel")
                onClicked: confirmRemove.close()
            }
            QQC2.Button {
                Layout.bottomMargin: Tokens.spacing.xl
                Layout.rightMargin: Tokens.spacing.xl
                text: i18nc("@action:button", "Remove")
                highlighted: true
                onClicked: {
                    confirmRemove.close();
                    Store.remove(page.app);
                }
            }
        }
    }
}
