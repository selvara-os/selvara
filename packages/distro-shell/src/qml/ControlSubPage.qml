/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// A page inside the Control Center, beside its controls: the way back, the
// name with its switch, what the page shows and the way to its settings.
// Escape and the Left arrow go back. The page is made only while it shows,
// so nothing is searched for otherwise.
FocusScope {
    id: page

    // "network", "bluetooth", "keepawake", "sound", "batteries" or empty.
    property string name: ""
    property bool open: false
    property real listHeight: Tokens.size.statusMenuListHeight
    readonly property Item content: loader.item
    readonly property real wantedHeight: Tokens.spacing.m * 2 + header.implicitHeight + Tokens.spacing.s
        + (loader.item ? loader.item.implicitHeight : 0) + (footer.visible ? footer.implicitHeight + Tokens.spacing.s : 0)

    signal back()
    signal closeRequested()

    function focusBack() {
        backButton.forceActiveFocus(Qt.TabFocusReason);
    }

    Accessible.role: Accessible.Pane
    Accessible.name: content ? content.title : ""
    Keys.onEscapePressed: back()
    Keys.onLeftPressed: back()

    RowLayout {
        id: header
        x: Tokens.spacing.m
        y: Tokens.spacing.m
        width: parent.width - Tokens.spacing.m * 2
        spacing: Tokens.spacing.s

        ShellButton {
            id: backButton
            objectName: "backToControls"
            implicitWidth: implicitHeight
            iconName: "go-previous-symbolic"
            label: i18nc("@action:button back to the Control Center", "Back")
            onClicked: page.back()
        }
        Text {
            Layout.fillWidth: true
            text: page.content ? page.content.title : ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }
        QQC2.Switch {
            visible: page.content !== null && page.content.switchVisible
            enabled: page.content !== null && page.content.switchEnabled
            checked: page.content !== null && page.content.switchChecked
            focusPolicy: Qt.StrongFocus
            Accessible.name: page.content ? page.content.title : ""
            onToggled: {
                page.content.setSwitch(checked);
                // Keep Awake answers at once and may say no.
                if (page.name === "keepawake")
                    checked = Qt.binding(() => page.content !== null && page.content.switchChecked);
            }
        }
    }

    Flickable {
        id: scroll
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: footer.visible ? footer.top : parent.bottom
        anchors.margins: Tokens.spacing.s
        anchors.leftMargin: Tokens.spacing.m
        anchors.rightMargin: Tokens.spacing.m
        contentWidth: width
        contentHeight: loader.item ? loader.item.implicitHeight : 0
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height + 1

        // The row with the keyboard stays in view on a page taller than the
        // room it has (the Sound page on a small screen).
        function reveal(item) {
            if (!item || !loader.item)
                return;
            let inside = item;
            while (inside && inside !== loader.item)
                inside = inside.parent;
            if (!inside)
                return;
            const top = item.mapToItem(contentItem, 0, 0).y - Tokens.spacing.s;
            const bottom = top + item.height + Tokens.spacing.s * 2;
            if (top < contentY)
                contentY = Math.max(0, top);
            else if (bottom > contentY + height)
                contentY = Math.max(0, Math.min(contentHeight, bottom) - height);
        }
        Connections {
            target: page.Window.window
            enabled: page.activeFocus
            function onActiveFocusItemChanged() {
                scroll.reveal(page.Window.window.activeFocusItem);
            }
        }

        Loader {
            id: loader
            width: scroll.width
            sourceComponent: page.name === "network" ? network : page.name === "bluetooth" ? bluetooth : page.name === "keepawake" ? keepAwake : page.name === "sound" ? sound : page.name === "batteries" ? batteries : null
        }
    }

    MenuRow {
        id: footer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.spacing.m
        visible: page.content !== null && page.content.settingsText.length > 0
        text: page.content ? page.content.settingsText : ""
        onClicked: {
            page.content.openSettings();
            page.closeRequested();
        }
    }

    Component {
        id: network
        NetworkContent {
            open: page.open
            listHeight: page.listHeight
        }
    }
    Component {
        id: bluetooth
        BluetoothContent {
            open: page.open
            listHeight: page.listHeight
        }
    }
    Component {
        id: batteries
        BatteriesContent {
            open: page.open
            listHeight: page.listHeight
        }
    }
    Component {
        id: sound
        SoundContent {
            open: page.open
            // The apps keep to a short list of their own: the page scrolls.
            listHeight: 0
        }
    }
    Component {
        id: keepAwake
        KeepAwakeChooser {
            open: page.open
        }
    }
}
