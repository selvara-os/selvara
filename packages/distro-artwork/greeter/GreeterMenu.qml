/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T
import org.@DISTRO_ID@.design

// The menu of the login and lock screens (session and keyboard layout):
// dark glass, a large radius and Geist, never the default Qt menu
// (docs/beta1-spec.md 10.5). As wide as its longest entry, so no name is
// cut. Entries are GreeterMenuItem and T.MenuSeparator.
T.Menu {
    id: menu

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset,
                            contentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset,
                             contentHeight + topPadding + bottomPadding)
    padding: 6
    margins: 8
    overlap: 0

    delegate: GreeterMenuItem {}

    contentItem: ListView {
        implicitHeight: contentHeight
        // The widest entry sets the width of every entry.
        implicitWidth: {
            let widest = 0;
            for (let i = 0; i < menu.count; ++i) {
                const item = menu.itemAt(i);
                if (item)
                    widest = Math.max(widest, item.implicitWidth);
            }
            return widest;
        }
        model: menu.contentModel
        interactive: Window.window ? contentHeight + menu.topPadding + menu.bottomPadding > Window.window.height : false
        clip: true
        currentIndex: menu.currentIndex
        keyNavigationEnabled: true
    }

    background: Rectangle {
        implicitWidth: 220
        radius: 14
        color: ImageTokens.menu
        border.width: 1
        border.color: ImageTokens.islandRim
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 180; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: 100; easing.type: Easing.InCubic }
    }
}
