/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The App menu behind the logo of the taskbar layout
// (docs/design/taskbar-layout): a search field, eighteen pinned
// applications with All apps, the recent files, and the user with the
// power button. 540 px wide, corners of 22, beside the start of the bar;
// it opens on its own spring and follows the bar. Typing hands the search
// to Spotlight; All apps opens the launcher; the power button opens the
// system menu (sleep, restart, shut down, log out and the rest). The
// recent files are read from this computer only, and Settings > Privacy
// can hide them.
ShellPopup {
    id: menu

    signal searchRequested(string text)
    signal allAppsRequested()
    signal powerRequested(Item source)

    readonly property int columns: 6
    readonly property int pinnedCount: 18
    // Sizes follow the screen (Tokens.screenScale).
    readonly property real k: Tokens.screenScale(screenWidth, screenHeight)
    function px(value) {
        return Math.round(value * k);
    }
    readonly property int padding: px(16)
    property var pinned: []
    property var recent: []
    readonly property bool recentShown: Settings.appMenuRecentFiles

    function refresh() {
        pinned = AppsModel.appMenuApps(Settings.launchers, pinnedCount);
        recent = recentShown ? SessionControl.recentDocuments(4) : [];
    }

    onOpenedChanged: {
        if (opened) {
            refresh();
            search.text = "";
            Qt.callLater(() => search.forceActiveFocus());
        }
    }
    onRecentShownChanged: if (opened) refresh()

    function run(action) {
        close();
        action();
    }

    // "Today 11:02", "Yesterday 21:15", "Fri 18:30", "12 Nov".
    function when(date) {
        if (!date || isNaN(date.getTime()))
            return "";
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        const day = new Date(date);
        day.setHours(0, 0, 0, 0);
        const days = Math.round((today - day) / 86400000);
        const time = date.toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
        if (days === 0)
            return i18nc("@info a recent file, %1 the time", "Today %1", time);
        if (days === 1)
            return i18nc("@info a recent file, %1 the time", "Yesterday %1", time);
        if (days > 1 && days < 7)
            return date.toLocaleDateString(Qt.locale(), "ddd") + " " + time;
        return date.toLocaleDateString(Qt.locale(), "d MMM");
    }

    title: i18nc("@title:window accessible name", "App menu")
    motionPreset: Motion.appMenu
    panelRadius: Tokens.radius.appMenu
    panelWidth: Math.min(px(Tokens.size.appMenuWidth), screenWidth - Tokens.size.panelGap * 2)
    besideBar: true
    panelHeight: Math.min(column.implicitHeight + padding, besideHeight)
    // Beside the start of the bar, where the logo is.
    panelX: barStartX(panelWidth)
    panelY: barStartY(panelHeight)

    Component {
        id: appMenuComponent
        AppMenu {}
    }

    // A section's title and its button.
    component SectionHeader: RowLayout {
        id: header
        property string text
        property string buttonText
        signal activated()
        Layout.fillWidth: true
        Layout.topMargin: menu.px(14)
        Layout.leftMargin: 6
        Layout.rightMargin: 6
        Layout.bottomMargin: Tokens.spacing.xs
        Text {
            Layout.fillWidth: true
            text: header.text
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.body
            font.weight: Tokens.font.semibold
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }
        Item {
            id: pillButton
            visible: header.buttonText.length > 0
            implicitWidth: pillRow.implicitWidth + Tokens.spacing.m * 2
            implicitHeight: menu.px(28)
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: header.buttonText
            Accessible.onPressAction: header.activated()
            Keys.onReturnPressed: header.activated()
            Keys.onEnterPressed: header.activated()
            Keys.onSpacePressed: header.activated()
            HoverHandler {
                id: pillHover
            }
            TapHandler {
                id: pillTap
                onTapped: header.activated()
            }
            Give {
                id: pillGive
                pressed: pillTap.pressed
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                scale: pillGive.value
                Behavior on color {
                    enabled: Tokens.motion.enabled
                    ColorAnimation { duration: Tokens.motion.fast }
                }
                color: pillHover.hovered ? Tokens.color.controlHover : Tokens.color.control
                border.width: pillButton.activeFocus ? 2 : 0
                border.color: Tokens.color.focusRing
            }
            Row {
                id: pillRow
                anchors.centerIn: parent
                spacing: Tokens.spacing.xs
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: header.buttonText
                    textFormat: Text.PlainText
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
                Kirigami.Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: width
                    source: "go-next-symbolic"
                    isMask: true
                    color: Tokens.color.text
                }
            }
        }
    }

    ColumnLayout {
        id: column

        x: menu.padding
        y: menu.padding
        width: menu.panelWidth - menu.padding * 2
        spacing: 0

        Accessible.role: Accessible.PopupMenu
        Accessible.name: menu.title

        // The search: what is typed goes on in Spotlight, with apps, files
        // and settings.
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: menu.px(38)
            radius: height / 2
            color: Tokens.color.control
            border.width: search.activeFocus ? 2 : 1
            border.color: search.activeFocus ? Tokens.color.focusRing : Tokens.color.separator

            Kirigami.Icon {
                id: searchIcon
                x: Tokens.spacing.l
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.size.iconSmall
                height: width
                source: "search-symbolic"
                isMask: true
                color: Tokens.color.textSecondary
            }
            TextInput {
                id: search
                anchors.left: searchIcon.right
                anchors.leftMargin: Tokens.spacing.m - 2
                anchors.right: parent.right
                anchors.rightMargin: Tokens.spacing.l
                anchors.verticalCenter: parent.verticalCenter
                color: Tokens.color.text
                selectionColor: Tokens.color.selection
                selectedTextColor: Tokens.color.textOnAccent
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
                clip: true
                Accessible.role: Accessible.EditableText
                Accessible.name: i18nc("@info:placeholder the App menu's search", "Search apps, files and settings")
                onTextChanged: if (text.length > 0) {
                    const typed = text;
                    menu.run(() => menu.searchRequested(typed));
                }
                Keys.onDownPressed: pinnedGrid.focusAt(0)
                Keys.onTabPressed: pinnedGrid.focusAt(0)
                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: search.text.length === 0
                    text: i18nc("@info:placeholder the App menu's search", "Search apps, files and settings")
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font: search.font
                    elide: Text.ElideRight
                }
            }
        }

        SectionHeader {
            text: i18nc("@title the App menu's pinned applications", "Pinned")
            buttonText: i18nc("@action:button the App menu, the whole application grid", "All apps")
            onActivated: menu.run(() => menu.allAppsRequested())
        }

        GridLayout {
            id: pinnedGrid
            Layout.fillWidth: true
            columns: menu.columns
            columnSpacing: Tokens.spacing.xs
            rowSpacing: Tokens.spacing.xs

            function focusAt(i) {
                const item = pinnedTiles.itemAt(Math.max(0, Math.min(pinnedTiles.count - 1, i)));
                if (item)
                    item.forceActiveFocus();
            }

            Repeater {
                id: pinnedTiles
                model: menu.pinned
                delegate: Item {
                    id: tile
                    required property string modelData
                    required property int index
                    readonly property var app: AppsModel.application(modelData)
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: tileColumn.implicitHeight + menu.px(Tokens.spacing.xs * 2 + Tokens.spacing.xxs * 2)
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: app.name || modelData
                    Accessible.onPressAction: open()
                    function open() {
                        const id = modelData;
                        menu.run(() => AppsModel.launch(id));
                    }
                    // The application's right-click menu, at a point of the
                    // tile, or at its middle for the keyboard.
                    function openMenu(position) {
                        const appMenu = appMenuComponent.createObject(tile, { parent: tile, desktopId: modelData });
                        appMenu.launched.connect(menu.close);
                        appMenu.closed.connect(() => Qt.callLater(appMenu.destroy));
                        appMenu.openAt(position);
                    }
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                            tile.openMenu();
                            event.accepted = true;
                        }
                    }
                    Keys.onReturnPressed: open()
                    Keys.onEnterPressed: open()
                    Keys.onSpacePressed: open()
                    Keys.onLeftPressed: pinnedGrid.focusAt(index - 1)
                    Keys.onRightPressed: pinnedGrid.focusAt(index + 1)
                    Keys.onUpPressed: index < menu.columns ? search.forceActiveFocus() : pinnedGrid.focusAt(index - menu.columns)
                    Keys.onDownPressed: index + menu.columns < pinnedTiles.count ? pinnedGrid.focusAt(index + menu.columns) : recentGrid.focusAt(0)
                    HoverHandler {
                        id: tileHover
                    }
                    TapHandler {
                        id: tileTap
                        onTapped: tile.open()
                    }
                    Entrance {
                        id: tileEntrance
                        trigger: menu.openings
                        order: 1 + Math.floor(tile.index / menu.columns) * 2 + tile.index % menu.columns
                    }
                    Give {
                        id: tileGive
                        pressed: tileTap.pressed
                    }
                    Give {
                        id: iconGive
                        pressed: tileTap.pressed
                        hovered: tileHover.hovered || tile.activeFocus
                        press: Motion.iconPressGive
                        lift: Motion.iconLift
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: eventPoint => tile.openMenu(eventPoint.position)
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Tokens.radius.taskbarButton
                        scale: tileGive.value
                        color: tileHover.hovered || tile.activeFocus ? Qt.alpha(Tokens.color.text, Tokens.dark ? 0.08 : 0.06) : "transparent"
                        Behavior on color {
                            enabled: Tokens.motion.enabled
                            ColorAnimation { duration: Tokens.motion.fast }
                        }
                        border.width: tile.activeFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                    }
                    Column {
                        id: tileColumn
                        anchors.centerIn: parent
                        opacity: tileEntrance.opacity
                        transform: Translate {
                            y: tileEntrance.offset
                        }
                        width: parent.width - Tokens.spacing.xxs * 2
                        spacing: 5
                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: menu.px(Tokens.size.appMenuIcon)
                            height: width
                            readonly property var iconSource: tile.app.iconName || "application-x-executable"
                            scale: iconGive.value
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: parent.width
                                height: width
                                readonly property url original: AppsModel.iconTheme >= 0 ? AppsModel.originalIconUrl(parent.iconSource, width) : ""
                                source: original.toString().length > 0 ? original : parent.iconSource
                                fallback: "application-x-executable"
                            }
                        }
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: tile.app.name || tile.modelData
                            textFormat: Text.PlainText
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.caption
                        }
                    }
                }
            }
        }

        SectionHeader {
            visible: menu.recentShown
            text: i18nc("@title the App menu's recent files", "Recent")
            buttonText: i18nc("@action:button the App menu, more recent files", "More")
            onActivated: menu.run(() => SessionControl.openRecentFiles())
        }

        GridLayout {
            id: recentGrid
            visible: menu.recentShown && menu.recent.length > 0
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Tokens.spacing.xs
            rowSpacing: Tokens.spacing.xs

            function focusAt(i) {
                const item = recentTiles.itemAt(Math.max(0, Math.min(recentTiles.count - 1, i)));
                if (item)
                    item.forceActiveFocus();
                else
                    powerButton.forceActiveFocus();
            }

            Repeater {
                id: recentTiles
                model: menu.recent
                delegate: Item {
                    id: rec
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: recRow.implicitHeight + menu.px(10)
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.name
                    Accessible.description: menu.when(modelData.modified)
                    Accessible.onPressAction: open()
                    function open() {
                        const url = modelData.url;
                        menu.run(() => SessionControl.openUrl(url));
                    }
                    Keys.onReturnPressed: open()
                    Keys.onEnterPressed: open()
                    Keys.onSpacePressed: open()
                    Keys.onLeftPressed: recentGrid.focusAt(index - 1)
                    Keys.onRightPressed: recentGrid.focusAt(index + 1)
                    Keys.onUpPressed: index < 2 ? pinnedGrid.focusAt(pinnedTiles.count - 1) : recentGrid.focusAt(index - 2)
                    Keys.onDownPressed: index + 2 < recentTiles.count ? recentGrid.focusAt(index + 2) : powerButton.forceActiveFocus()
                    HoverHandler {
                        id: recHover
                    }
                    QQC2.ToolTip.visible: recHover.hovered && recentName.truncated
                    QQC2.ToolTip.text: rec.modelData.name
                    QQC2.ToolTip.delay: 700
                    TapHandler {
                        id: recTap
                        onTapped: rec.open()
                    }
                    Entrance {
                        id: recEntrance
                        trigger: menu.openings
                        order: 6 + rec.index
                    }
                    Give {
                        id: recGive
                        pressed: recTap.pressed
                        press: 0.97
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Tokens.radius.taskbarButton
                        scale: recGive.value
                        color: recHover.hovered || rec.activeFocus ? Qt.alpha(Tokens.color.text, Tokens.dark ? 0.08 : 0.06) : "transparent"
                        Behavior on color {
                            enabled: Tokens.motion.enabled
                            ColorAnimation { duration: Tokens.motion.fast }
                        }
                        border.width: rec.activeFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                    }
                    Row {
                        id: recRow
                        opacity: recEntrance.opacity
                        scale: recGive.value
                        transform: Translate {
                            y: recEntrance.offset
                        }
                        x: Tokens.spacing.s + Tokens.spacing.xxs
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x * 2
                        spacing: Tokens.spacing.m
                        // A small page in the colour of the file's kind, its
                        // extension at the bottom, as in the design.
                        Rectangle {
                            id: page
                            readonly property var tones: Tokens.color.docTiles[Tokens.docKind(rec.modelData.suffix)]
                            anchors.verticalCenter: parent.verticalCenter
                            width: menu.px(Tokens.size.iconMedium)
                            height: menu.px(34)
                            radius: menu.px(Tokens.radius.s)
                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop { position: 0; color: page.tones[0] }
                                GradientStop { position: 1; color: page.tones[1] }
                            }
                            Accessible.ignored: true
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: menu.px(Tokens.spacing.xs)
                                text: rec.modelData.suffix || ""
                                textFormat: Text.PlainText
                                color: ImageTokens.text
                                font.family: Tokens.font.data
                                font.pixelSize: Tokens.font.docTile
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - menu.px(Tokens.size.iconMedium) - parent.spacing
                            spacing: Tokens.spacing.xxs
                            Text {
                                id: recentName
                                width: parent.width
                                elide: Text.ElideMiddle
                                text: rec.modelData.name
                                textFormat: Text.PlainText
                                color: Tokens.color.text
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.label
                                font.weight: Tokens.font.medium
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: menu.when(rec.modelData.modified)
                                textFormat: Text.PlainText
                                color: Tokens.color.textSecondary
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.small
                                font.features: Tokens.font.tabular
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: menu.recentShown && menu.recent.length === 0
            Layout.fillWidth: true
            Layout.leftMargin: 6
            Layout.topMargin: Tokens.spacing.xs
            Layout.bottomMargin: Tokens.spacing.xs
            text: i18nc("@info the App menu", "Files you open show here.")
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
        }

        // The user and the power button, on a darker strip to the edges.
        Item {
            Layout.fillWidth: true
            Layout.topMargin: menu.px(10)
            implicitHeight: footRow.implicitHeight + menu.px(Tokens.spacing.s * 2)

            Item {
                x: -menu.padding
                width: parent.width + menu.padding * 2
                height: parent.height
                clip: true
                Rectangle {
                    width: parent.width
                    height: parent.height + Tokens.radius.appMenu
                    y: -Tokens.radius.appMenu
                    radius: Tokens.radius.appMenu
                    color: Qt.alpha(ImageTokens.black, Tokens.dark ? 0.14 : 0.03)
                }
                Rectangle {
                    width: parent.width
                    height: 1
                    color: Tokens.color.separator
                }
            }

            RowLayout {
                id: footRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    Layout.preferredWidth: menu.px(Tokens.size.iconMedium)
                    Layout.preferredHeight: menu.px(Tokens.size.iconMedium)
                    radius: width / 2
                    color: Tokens.color.brand
                    Accessible.ignored: true
                    Text {
                        anchors.centerIn: parent
                        visible: picture.status !== Image.Ready
                        text: SessionControl.userName.length > 0 ? SessionControl.userName.charAt(0).toUpperCase() : ""
                        textFormat: Text.PlainText
                        color: Tokens.textOn(Tokens.color.brand)
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.semibold
                    }
                    Kirigami.ShadowedImage {
                        id: picture
                        anchors.fill: parent
                        radius: width / 2
                        source: SessionControl.userPicture
                        sourceSize.width: width * 2
                        sourceSize.height: height * 2
                        asynchronous: true
                        color: "transparent"
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }
                }
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.spacing.s + Tokens.spacing.xxs
                    elide: Text.ElideRight
                    text: SessionControl.userName
                    textFormat: Text.PlainText
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.label
                    font.weight: Tokens.font.medium
                }
                StatusButton {
                    id: powerButton
                    Layout.preferredHeight: Tokens.size.taskbarStatusHeight
                    minimumWidth: Tokens.size.taskbarStatusMinWidth
                    itemPadding: Tokens.size.taskbarStatusPadding
                    iconSize: Tokens.size.taskbarStatusIcon
                    backgroundInset: 0
                    backgroundRadius: Tokens.radius.taskbarStatus
                    hoverAlpha: 0.10
                    contentColor: Tokens.color.text
                    iconName: "system-shutdown-symbolic"
                    accessibleName: i18nc("@action:button the App menu", "Power options")
                    Keys.onUpPressed: menu.recentShown && recentTiles.count > 0 ? recentGrid.focusAt(recentTiles.count - 1) : pinnedGrid.focusAt(pinnedTiles.count - 1)
                    // The Start menu stays open under the power menu.
                    onActivated: menu.powerRequested(this)
                }
            }
        }
    }
}
