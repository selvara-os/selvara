/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects

import org.kde.kirigami as Kirigami

// A glass surface (docs/beta1-spec.md, section 6.6): what is behind,
// blurred; the neutral fill; a rim of light all around, strongest at the
// top; the glow of the glass's thickness inside the edge; a sheen from the
// top and a slight shade at the bottom; a fine still grain. Inside a
// window, backdrop is the item whose picture shows through; the glass must
// not be inside that item (it would be its own backdrop). A surface of the
// shell leaves it unset: the compositor blurs what is behind the surface.
Item {
    id: glass

    property real radius: Tokens.radius.panel
    property Item backdrop: null
    // The light of the edge and the sheen; off for glass inside glass.
    property bool highlight: true
    // A pane that is dark whatever the theme takes the light of dark glass.
    property bool dark: Tokens.dark
    readonly property QtObject look: dark ? Tokens.glassOnDark : Tokens.glass
    property color fill: Tokens.color.glass
    default property alias content: holder.data

    // Where the surface lies on the backdrop. Call place() when a scale
    // or another transform of a parent changes it; moves are followed.
    property rect area: Qt.rect(0, 0, 0, 0)
    function place() {
        area = backdrop ? glass.mapToItem(backdrop, 0, 0, width, height) : Qt.rect(0, 0, 0, 0);
    }
    // The position in the window, which also changes when a parent moves.
    readonly property real sceneX: Kirigami.ScenePosition.x
    readonly property real sceneY: Kirigami.ScenePosition.y
    onSceneXChanged: place()
    onSceneYChanged: place()
    onWidthChanged: place()
    onHeightChanged: place()
    onBackdropChanged: place()
    Component.onCompleted: place()

    readonly property bool blurred: backdrop !== null && Tokens.glass.blur
    // Without a graphics card a plain surface: Qt's software renderer has
    // no shaders, and OpenGL drawn by the processor would spend each frame
    // on this one (ADR-0370).
    readonly property bool plain: GraphicsInfo.api === GraphicsInfo.Software || !Appearance.hardwareGraphics
    readonly property color shownFill: backdrop !== null && !blurred ? Qt.alpha(fill, 1) : fill

    ShaderEffectSource {
        id: behind
        anchors.fill: parent
        sourceItem: glass.blurred ? glass.backdrop : null
        sourceRect: glass.area
        visible: false
    }

    Rectangle {
        id: shape
        anchors.fill: parent
        radius: glass.radius
        visible: false
        layer.enabled: glass.blurred
    }

    MultiEffect {
        anchors.fill: parent
        visible: glass.blurred
        source: behind
        blurEnabled: true
        blur: Tokens.glass.depth
        blurMax: Tokens.blur.glass * 2
        // Glass gathers a little of the colour behind it.
        saturation: Tokens.glass.saturation
        autoPaddingEnabled: false
        maskEnabled: true
        maskSource: shape
    }

    Image {
        id: grainTile
        source: "qrc:/@DISTRO_ID@/design/grain.png"
        visible: false
    }
    ShaderEffectSource {
        id: grainSource
        sourceItem: grainTile
        wrapMode: ShaderEffectSource.Repeat
        textureSize: Qt.size(128, 128)
        smooth: false
        visible: false
    }

    ShaderEffect {
        anchors.fill: parent
        visible: !glass.plain
        property vector2d size: Qt.vector2d(width, height)
        property real radius: glass.radius
        property vector4d fill: Qt.vector4d(glass.shownFill.r, glass.shownFill.g, glass.shownFill.b, glass.shownFill.a)
        property vector4d light: Qt.vector4d(1, 1, 1, 1)
        property real rimTop: glass.highlight ? glass.look.rimTop : 0
        property real rimSide: glass.highlight ? glass.look.rimSide : 0
        property real rimBottom: glass.highlight ? glass.look.rimBottom : 0
        property real glow: glass.highlight ? glass.look.glow : 0
        property real sheen: glass.highlight ? glass.look.sheen : 0
        property real shade: glass.highlight ? glass.look.shade : 0
        property real veil: glass.highlight ? glass.look.veil : 0
        property real grain: Tokens.glass.grain
        property var noise: grainSource
        fragmentShader: "qrc:/@DISTRO_ID@/design/shaders/glass.frag.qsb"
    }

    Rectangle {
        anchors.fill: parent
        visible: glass.plain
        radius: glass.radius
        color: glass.shownFill
        border.width: glass.highlight ? 1 : 0
        border.color: Tokens.color.border
    }

    Item {
        id: holder
        anchors.fill: parent
    }
}
