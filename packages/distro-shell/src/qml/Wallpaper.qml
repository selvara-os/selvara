/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

import org.kde.layershell as LayerShell

import org.@DISTRO_ID@.design

import ShellPrivate

// The desktop background of one screen, on the layer-shell background layer.
Window {
    id: wallpaper

    required property var targetScreen
    // The desktop's icons and widgets stay clear of the taskbar, where it
    // is on this screen and stays in view.
    readonly property bool barHere: !Settings.dockAutoHide && (Settings.panelsOnAllScreens || targetScreen === ScreenGuard.primary)
    readonly property real barSpace: barHere ? Tokens.size.taskbarHeight + Tokens.size.taskbarEdgeGap : 0
    function reserveAt(edge) {
        return Settings.taskbarPosition === edge ? barSpace : 0;
    }
    // The dark image variant follows the colour scheme.
    readonly property bool dark: Tokens.dark

    // The type KWin gives the surface (ADR-0181).

    LayerShell.Window.scope: "desktop"
    LayerShell.Window.layer: LayerShell.Window.LayerBackground
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    // Clicking the desktop takes keyboard focus, as on Plasma's desktop,
    // so menus and popups of other surfaces close.
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand
    LayerShell.Window.screenConfiguration: LayerShell.Window.ScreenFromQWindow

    title: i18nc("@title:window", "Desktop")
    screen: targetScreen
    width: targetScreen.width
    height: targetScreen.height
    color: ImageTokens.black
    // Shown once the layer-shell properties above are in place.
    visible: false

    // The picture for this screen. Reading the properties makes the binding
    // follow every change of the settings (a new wallpaper, the light or
    // dark theme, the variant), then the image for this screen is picked.
    readonly property url picture: Settings.wallpaper.length > 0 && Settings.wallpaperMatchTheme !== undefined && Settings.wallpaperDarkVariant !== undefined
                                   ? Settings.wallpaperImage(wallpaper.width, wallpaper.height, wallpaper.dark) : ""
    readonly property int imageFillMode: Settings.wallpaperFillMode === "Fit" ? Image.PreserveAspectFit
                                       : Settings.wallpaperFillMode === "Center" ? Image.Pad
                                       : Image.PreserveAspectCrop
    readonly property size imageSize: Settings.wallpaperFillMode === "Center" ? Qt.size(0, 0)
                                    : Qt.size(wallpaper.width * wallpaper.targetScreen.devicePixelRatio,
                                              wallpaper.height * wallpaper.targetScreen.devicePixelRatio)

    CrossFadeImage {
        id: backdropImage
        anchors.fill: parent
        source: wallpaper.picture
        fillMode: wallpaper.imageFillMode
        sourceSize: wallpaper.imageSize
    }

    // Canopy light: a soft colour over the picture, worked out once a
    // minute; nothing is drawn while it is off.
    Rectangle {
        anchors.fill: parent
        visible: CanopyLight.active
        color: CanopyLight.wallpaperTint
    }

    Component.onCompleted: {
        visible = Qt.binding(() => ScreenGuard.available);
        ScreenGuard.keep(wallpaper);
    }

    // A click on the empty desktop of a screen without icons brings the
    // windows back while the desktop is shown (Block 1 item 13); on the
    // main screen the icons' own empty space does it.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        Accessible.role: Accessible.Button
        Accessible.name: i18nc("@action accessible name: a click on the empty desktop", "Show the windows again")
        onClicked: ShowDesktop.restore()
    }

    // The desktop's icons, on the main screen only (ADR-0221).
    Loader {
        id: iconsLoader
        anchors.fill: parent
        active: wallpaper.targetScreen === ScreenGuard.primary
        focus: true
        sourceComponent: DesktopIcons {
            targetScreen: wallpaper.targetScreen
            screenName: wallpaper.targetScreen.name
            topReserve: wallpaper.reserveAt("top")
            bottomReserve: wallpaper.reserveAt("bottom")
            leftReserve: wallpaper.reserveAt("left")
            rightReserve: wallpaper.reserveAt("right")
            // The Menu key on the icons with nothing selected.
            onDesktopMenuRequested: (x, y) => widgetLayer.openMenu(x, y, -1)
        }
    }

    // The desktop's widgets, on every screen, above the icons (Nightly 2.2).
    // The layer takes the right click, and passes the one on an icon on to
    // the icons.
    WidgetLayer {
        id: widgetLayer
        anchors.fill: parent
        icons: iconsLoader.item
        screenName: wallpaper.targetScreen.name
        targetScreen: wallpaper.targetScreen
        backdrop: backdropImage
        topReserve: wallpaper.reserveAt("top")
        bottomReserve: wallpaper.reserveAt("bottom")
        leftReserve: wallpaper.reserveAt("left")
        rightReserve: wallpaper.reserveAt("right")
    }
}
