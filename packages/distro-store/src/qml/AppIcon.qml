// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import StorePrivate

// The icon of an app, in our tile (docs/beta1-spec.md 9.2): the icons of
// our own apps are tiles already; every other app's icon, from its source
// or the theme, sits in the squircle with even padding, and an app with no
// icon at all gets a plain app symbol there instead of a blank page. Square:
// set the width and the height follows.
Item {
    id: icon

    property string name: ""

    readonly property bool own: name.startsWith("@DISTRO_ID@-")
    // A picture the Store downloaded (Flathub's metadata gives addresses,
    // not files): the revision changes when one arrives (item 6).
    readonly property int iconRevision: Store.iconRevision
    // The app's own file of the icon when the theme has one.
    readonly property url original: iconRevision >= 0 && !own ? Store.originalIcon(name) : ""
    // Whether there is a picture to put in the tile.
    readonly property bool shown: !own && (original.toString().length > 0 || Store.hasIcon(name))

    implicitWidth: 48
    implicitHeight: width

    Kirigami.Icon {
        anchors.fill: parent
        visible: icon.own
        source: icon.own ? icon.name : ""
        smooth: true
        roundToIconSize: false
    }
    Kirigami.Icon {
        anchors.fill: parent
        visible: !icon.own
        source: icon.own ? "" : (Tokens.dark ? "@DISTRO_ID@-tile-dark" : "@DISTRO_ID@-tile")
        smooth: true
        roundToIconSize: false
    }
    Kirigami.Icon {
        anchors.centerIn: parent
        width: Math.round(icon.width * 0.62)
        height: width
        visible: icon.shown
        source: icon.shown ? (icon.original.toString().length > 0 ? icon.original : icon.name) : ""
        smooth: true
        roundToIconSize: false
    }
    Kirigami.Icon {
        anchors.centerIn: parent
        width: Math.round(icon.width * 0.5)
        height: width
        visible: !icon.own && !icon.shown
        source: visible ? "view-app-grid-symbolic" : ""
        isMask: true
        color: Tokens.color.textSecondary
        smooth: true
    }
}
