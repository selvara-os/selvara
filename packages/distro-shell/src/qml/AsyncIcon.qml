/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design
import ShellPrivate

// A full-colour icon (applications, files, results) that never decodes on
// the shell's main thread (ADR-0172): an icon of the theme or a file is
// loaded by Qt's image thread; only an icon that has no file (a generated
// picture) falls back to Kirigami.Icon. Square: set width, height follows.
Item {
    id: icon

    // An icon name, an absolute path or a QIcon.
    property var source
    // An application icon: the application's own icon when it has one,
    // drawn at the full size, with no tile behind it.
    property bool appIcon: false
    readonly property real iconSize: width
    readonly property url original: appIcon && AppsModel.iconTheme >= 0 ? AppsModel.originalIconUrl(source, iconSize) : ""
    readonly property url file: AppsModel.iconTheme < 0 ? ""
        : original.toString().length > 0 ? original : AppsModel.iconUrlFor(source, iconSize)

    implicitWidth: 32
    implicitHeight: width

    Image {
        anchors.centerIn: parent
        width: icon.iconSize
        height: icon.iconSize
        visible: icon.file.toString().length > 0
        source: icon.file
        sourceSize.width: icon.iconSize * Screen.devicePixelRatio
        sourceSize.height: icon.iconSize * Screen.devicePixelRatio
        asynchronous: true
        fillMode: Image.PreserveAspectFit
        smooth: true
    }
    Kirigami.Icon {
        anchors.centerIn: parent
        width: icon.iconSize
        height: icon.iconSize
        visible: icon.file.toString().length === 0
        source: visible ? icon.source : ""
    }
}
