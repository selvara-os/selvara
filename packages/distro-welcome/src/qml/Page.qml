// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// One step of the Welcome app: a title, a line of explanation, and the
// choices below, as one block in the middle of the screen. A page whose
// content scrolls (the wallpapers) fills the height instead.
Item {
    id: page

    property string title
    property string subtitle
    // What the page is, for the tests (Main.pageIds).
    property string pageId
    // One of the feature pages, which can be skipped together.
    property bool tour: false
    // The page that ends the app: always the last one.
    property bool closing: false
    // A page that draws its own heading hides this one; the title stays
    // its accessible name.
    property bool showHeader: true
    default property alias content: body.data
    // The content takes all the height left under the title.
    property bool fillBody: false
    // False leaves the step out: what it offers is not in this system.
    property bool available: true
    // Marks the steps among the pager's children.
    readonly property bool isPage: true

    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    // The pager shows one page at a time.
    visible: false

    Accessible.role: Accessible.Pane
    Accessible.name: title

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        // A little above the middle, where the eye rests.
        y: page.fillBody ? 0 : Math.max(0, Math.round((page.height - implicitHeight) * 0.42))
        height: page.fillBody ? page.height : implicitHeight
        spacing: Tokens.spacing.l

        QQC2.Label {
            Layout.fillWidth: true
            visible: page.showHeader && text.length > 0
            text: page.title
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            color: Tokens.color.text
            font.family: Tokens.font.displayFamily
            font.pixelSize: Tokens.font.largeTitle
            font.weight: Tokens.font.bold
        }
        QQC2.Label {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.l
            visible: page.showHeader && text.length > 0
            text: page.subtitle
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.headline
        }
        Item {
            id: body
            Layout.fillWidth: true
            Layout.fillHeight: page.fillBody
            Layout.preferredHeight: page.fillBody ? -1 : childrenRect.height
        }
    }
}
