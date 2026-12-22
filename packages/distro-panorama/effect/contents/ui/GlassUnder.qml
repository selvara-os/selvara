/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects

import org.kde.kwin as KWinComponents
import org.@DISTRO_ID@.panorama

// The blur behind a window with glass (the sidebar of Files). KWin's blur
// does not reach into a scene effect, so while Panorama draws the window
// its see-through parts showed what lies under it in clear. What is under
// the tile (the wallpaper and the windows stacked below, where Panorama has
// them now) is drawn again, blurred, and cut to the window's shape; the
// window drawn over it hides all of it but the glass.
Item {
    id: under

    required property Item tile
    required property Item shape
    readonly property Item view: tile.view
    readonly property var theme: tile.theme

    Item {
        id: stage
        anchors.fill: parent
        visible: false
        clip: true

        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: under.view.wallpaperItem
            sourceRect: Qt.rect(under.tile.x, under.tile.y, under.tile.width, under.tile.height)
        }
        Repeater {
            model: under.view.windows.count
            delegate: Loader {
                required property int index
                readonly property Item other: under.view.windows.itemAt(index)
                active: other !== null && other !== under.tile
                    && other.window.stackingOrder < under.tile.window.stackingOrder
                    && other.x < under.tile.x + under.tile.width && under.tile.x < other.x + other.width
                    && other.y < under.tile.y + under.tile.height && under.tile.y < other.y + other.height
                x: active ? other.x - under.tile.x : 0
                y: active ? other.y - under.tile.y : 0
                z: active ? other.window.stackingOrder : 0
                width: active ? other.width : 0
                height: active ? other.height : 0
                sourceComponent: KWinComponents.WindowThumbnail {
                    wId: other.window.internalId
                }
            }
        }
    }

    ShaderEffectSource {
        id: cut
        sourceItem: under.shape
        visible: false
    }

    MultiEffect {
        anchors.fill: parent
        source: stage
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 64
        blur: Math.min(1, PanoramaSettings.glassBlurRadius * under.theme.glassBlurScale / blurMax)
        saturation: under.theme.glassSaturation - 1
        maskEnabled: true
        maskSource: cut
        maskThresholdMin: under.theme.glassMaskThreshold
        maskSpreadAtMin: 0.02
    }
}
