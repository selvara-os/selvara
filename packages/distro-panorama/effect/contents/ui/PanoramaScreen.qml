/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects

import org.kde.kwin as KWinComponents
import org.@DISTRO_ID@.panorama

import "layout.js" as Layout

// Panorama on one screen: the wallpaper blurred behind, the strip of
// desktops at the top, the windows of the current desktop on this screen
// side by side below it. Every position is a mix of where things are on
// the desktop and where they are in Panorama, by effect.progress.
FocusScope {
    id: screenView

    required property QtObject effect
    required property QtObject theme

    readonly property QtObject targetScreen: KWinComponents.SceneView.screen
    readonly property real progress: effect.progress
    readonly property real shown: Math.max(0, Math.min(1, progress))
    // Blur needs the graphics card; with Reduce transparency or on the
    // processor the backdrop is the opaque ground instead.
    readonly property bool blur: !PanoramaSettings.reduceTransparency && GraphicsInfo.api !== GraphicsInfo.Software
    property int selectedIndex: -1
    property bool dragActive: false
    property var cells: ({})
    // For the glass under a window (GlassUnder.qml).
    readonly property alias windows: windowRepeater
    readonly property alias wallpaperItem: wallpaper
    // A full-screen window on this screen covers the dock and the taskbar:
    // they were not on screen, so they arrive with Panorama.
    readonly property bool coveredByFullScreen: {
        const window = KWinComponents.Workspace.activeWindow;
        return window !== null && window.fullScreen && window.output === targetScreen;
    }
    // The part of the screen the shell's bars leave free. Panorama keeps
    // the bars on screen, so the strip and the windows stay between them.
    readonly property rect freeArea: KWinComponents.Workspace.clientArea(KWinComponents.Workspace.MaximizeArea, targetScreen,
                                                                         KWinComponents.Workspace.currentDesktop)
    readonly property real insetTop: Math.max(0, freeArea.y - targetScreen.geometry.y)
    readonly property real insetBottom: Math.max(0, targetScreen.geometry.y + targetScreen.geometry.height - freeArea.y - freeArea.height)
    readonly property real insetLeft: Math.max(0, freeArea.x - targetScreen.geometry.x)
    readonly property real insetRight: Math.max(0, targetScreen.geometry.x + targetScreen.geometry.width - freeArea.x - freeArea.width)
    // The room a window's icon and title take under its cell, with the
    // space above them.
    readonly property real tileLabelHeight: theme.windowLabelHeight + theme.spacingS
    // Where the strip rests: under the top bar, and never under the
    // Activity Island, which reserves no room of its own.
    readonly property real stripTop: Math.max(insetTop, theme.shellTopClearance) + theme.spacingM

    focus: true
    Accessible.role: Accessible.Pane
    Accessible.name: i18ndc("@DISTRO_ID@-panorama", "@info:whatsthis accessible name of the overview", "Panorama")

    // The window chosen: it stays above the others while Panorama closes.
    property QtObject chosen: null
    function activate(window) {
        chosen = window;
        // Raised as well as activated, before the desktop is drawn again:
        // another window showed in its place for a moment as Panorama closed.
        KWinComponents.Workspace.raiseWindow(window);
        KWinComponents.Workspace.activeWindow = window;
        effect.close();
    }

    function relayout() {
        const geometry = targetScreen.geometry;
        const list = [];
        for (let i = 0; i < windowRepeater.count; ++i) {
            const tile = windowRepeater.itemAt(i);
            if (!tile) {
                continue;
            }
            const frame = tile.window.frameGeometry;
            list.push({ key: tile.key, x: frame.x - geometry.x, y: frame.y - geometry.y, width: frame.width, height: frame.height });
        }
        // Rows stand far enough apart for the title under each window.
        const arranged = Layout.arrange(list, windowArea.width, windowArea.height, tileLabelHeight + theme.spacingL);
        for (const key in arranged) {
            arranged[key].x += windowArea.x;
            arranged[key].y += windowArea.y;
        }
        cells = arranged;
    }

    Keys.onEscapePressed: effect.close()
    Keys.onPressed: event => {
        if (windowRepeater.count === 0) {
            return;
        }
        if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            selectedIndex = (selectedIndex + 1) % windowRepeater.count;
            event.accepted = true;
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            selectedIndex = selectedIndex <= 0 ? windowRepeater.count - 1 : selectedIndex - 1;
            event.accepted = true;
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) && selectedIndex >= 0) {
            const tile = windowRepeater.itemAt(selectedIndex);
            if (tile) {
                activate(tile.window);
            }
            event.accepted = true;
        }
    }

    // Everything Panorama draws under the shell's surfaces.
    Item {
        anchors.fill: parent

        // The wallpaper: sharp on the desktop, blurred and veiled in Panorama.
        KWinComponents.DesktopBackground {
            id: wallpaper
            anchors.fill: parent
            activity: KWinComponents.Workspace.currentActivity
            desktop: KWinComponents.Workspace.currentDesktop
            outputName: screenView.targetScreen.name
            visible: !screenView.blur
        }
        MultiEffect {
            anchors.fill: parent
            source: wallpaper
            visible: screenView.blur
            blurEnabled: true
            blurMax: screenView.theme.backdropBlur
            blur: screenView.shown
            autoPaddingEnabled: false
        }
        Rectangle {
            anchors.fill: parent
            color: screenView.blur ? screenView.theme.veil : screenView.theme.background
            opacity: screenView.blur ? screenView.shown : screenView.shown * 0.85
        }

        // Empty space closes Panorama, as Escape does.
        TapHandler {
            onTapped: screenView.effect.close()
        }

        DesktopStrip {
            id: strip
            effect: screenView.effect
            theme: screenView.theme
            z: 1
            anchors.left: parent.left
            anchors.right: parent.right
            y: screenView.stripTop - (1 - screenView.progress) * (height + screenView.stripTop)
            opacity: screenView.shown
            screenGeometry: screenView.targetScreen.geometry
            outputName: screenView.targetScreen.name
        }

        // Where the windows are arranged, under the strip.
        Item {
            id: windowArea
            anchors.fill: parent
            anchors.topMargin: screenView.stripTop + strip.height + screenView.theme.spacingL + screenView.theme.spacingXl
            // The titles hang below the area: they too end above the bar,
            // also while a floating taskbar stands higher than the room
            // reserved for the attached one.
            anchors.bottomMargin: Math.max(screenView.theme.spacingXxl * 2,
                                           screenView.insetBottom + screenView.tileLabelHeight + screenView.theme.spacingXl)
            anchors.leftMargin: Math.max(screenView.theme.spacingXxl * 2, screenView.insetLeft + screenView.theme.spacingXl)
            anchors.rightMargin: Math.max(screenView.theme.spacingXxl * 2, screenView.insetRight + screenView.theme.spacingXl)
            onWidthChanged: screenView.relayout()
            onHeightChanged: screenView.relayout()
        }

        Text {
            anchors.centerIn: windowArea
            visible: windowRepeater.count === 0
            opacity: screenView.shown
            text: i18ndc("@DISTRO_ID@-panorama", "@info", "No windows on this desktop")
            color: screenView.theme.textSecondary
            font.pixelSize: screenView.theme.fontBody
        }

        // The windows, above the strip while one is being dragged onto it.
        Item {
            anchors.fill: parent
            z: screenView.dragActive ? 2 : 0.5

            Repeater {
                id: windowRepeater
                model: KWinComponents.WindowFilterModel {
                    activity: KWinComponents.Workspace.currentActivity
                    desktop: KWinComponents.Workspace.currentDesktop
                    screenName: screenView.targetScreen.name
                    windowModel: windowModel
                    minimizedWindows: false
                    windowType: KWinComponents.WindowFilterModel.Normal | KWinComponents.WindowFilterModel.Dialog
                }
                onCountChanged: Qt.callLater(screenView.relayout)

                WindowTile {
                    view: screenView
                    theme: screenView.theme
                    selected: screenView.selectedIndex === index
                    cell: screenView.cells[key] ?? null
                    onActivated: screenView.activate(window)
                    onFrameChanged: Qt.callLater(screenView.relayout)
                }
            }
        }
    }

    // The top bar, the dock or taskbar, the Island and banners stay as they
    // are on the desktop while Panorama opens, is open and closes: same
    // place, full opacity, same glass. They never fade (a fade shows their
    // glass clear, and nothing at all once Panorama is open). KWin's blur
    // does not reach into a scene effect, so behind each one the wallpaper
    // as the desktop shows it (not Panorama's blurred and veiled backdrop)
    // is blurred as KWin blurs it (its strength from kwinrc, the contrast
    // effect's saturation of the shell's glass, ADR-0210) and cut to the
    // shape the surface draws. tests/shell/check-panorama-glass.py and
    // tests/vm/test-panorama-glass.sh guard this.
    Repeater {
        model: KWinComponents.WindowFilterModel {
            desktop: KWinComponents.Workspace.currentDesktop
            screenName: screenView.targetScreen.name
            windowModel: windowModel
            windowType: KWinComponents.WindowFilterModel.Dock | KWinComponents.WindowFilterModel.Notification
        }
        Item {
            id: shellSurface

            readonly property QtObject surface: model.window
            // Room for the blur to read past the surface's edges, kept on
            // the screen: past its edge there is nothing to read.
            readonly property real pad: Math.ceil(PanoramaSettings.glassBlurRadius)
            readonly property real blurLeft: Math.max(0, x - pad)
            readonly property real blurTop: Math.max(0, y - pad)
            readonly property real blurWidth: Math.max(0, Math.min(screenView.width, x + width + pad) - blurLeft)
            readonly property real blurHeight: Math.max(0, Math.min(screenView.height, y + height + pad) - blurTop)

            z: 3
            x: surface.x - screenView.targetScreen.geometry.x
            y: surface.y - screenView.targetScreen.geometry.y
            width: surface.width
            height: surface.height
            opacity: surface.dock && screenView.coveredByFullScreen ? screenView.shown : 1
            visible: !surface.hidden && opacity > 0

            ShaderEffectSource {
                id: behind
                sourceItem: wallpaper
                sourceRect: Qt.rect(shellSurface.blurLeft, shellSurface.blurTop, shellSurface.blurWidth, shellSurface.blurHeight)
                width: shellSurface.blurWidth
                height: shellSurface.blurHeight
                visible: false
            }
            ShaderEffectSource {
                id: shape
                sourceItem: thumbnail
                sourceRect: Qt.rect(shellSurface.blurLeft - shellSurface.x, shellSurface.blurTop - shellSurface.y,
                                    shellSurface.blurWidth, shellSurface.blurHeight)
                width: shellSurface.blurWidth
                height: shellSurface.blurHeight
                visible: false
            }
            MultiEffect {
                x: shellSurface.blurLeft - shellSurface.x
                y: shellSurface.blurTop - shellSurface.y
                width: shellSurface.blurWidth
                height: shellSurface.blurHeight
                visible: screenView.blur
                source: behind
                autoPaddingEnabled: false
                blurEnabled: true
                blurMax: 64
                blur: Math.min(1, PanoramaSettings.glassBlurRadius * screenView.theme.glassBlurScale / blurMax)
                saturation: screenView.theme.glassSaturation - 1
                maskEnabled: true
                maskSource: shape
                // The fill of glass is never this clear; what is clearer
                // than it is the soft edge outside the glass, where KWin
                // does not blur either.
                maskThresholdMin: screenView.theme.glassMaskThreshold
                maskSpreadAtMin: 0.02
            }
            KWinComponents.WindowThumbnail {
                id: thumbnail
                anchors.fill: parent
                wId: shellSurface.surface.internalId
            }
        }
    }

    KWinComponents.WindowModel {
        id: windowModel
    }

    Component.onCompleted: {
        forceActiveFocus();
        relayout();
    }
}
