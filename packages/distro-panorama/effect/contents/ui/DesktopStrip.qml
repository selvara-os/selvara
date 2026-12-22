/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects

import org.kde.kwin as KWinComponents

// The strip of desktops at the top of Panorama: a small picture of every
// desktop, its name under it, and "+" at the end. Click a desktop to go to
// it, drop a window on it to move the window there, drag it sideways to
// put it in another place, remove it with the button on its corner.
Item {
    id: strip

    required property QtObject effect
    required property QtObject theme
    property rect screenGeometry
    property string outputName

    readonly property real thumbHeight: 72
    readonly property real thumbWidth: screenGeometry.height > 0 ? Math.round(thumbHeight * screenGeometry.width / screenGeometry.height) : thumbHeight * 16 / 9
    readonly property real labelHeight: theme.fontCaption + theme.spacingS * 2
    readonly property int count: KWinComponents.Workspace.desktops.length
    // The place a dragged desktop would take, -1 when none is dragged.
    property int dropIndex: -1
    property int dragIndex: -1

    height: thumbHeight + labelHeight

    // A click on the strip's empty space does not close Panorama.
    TapHandler {
        gesturePolicy: TapHandler.ReleaseWithinBounds
    }

    Row {
        id: row
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: strip.theme.spacingL

        Repeater {
            model: KWinComponents.Workspace.desktops

            Item {
                id: thumb

                required property QtObject modelData
                required property int index
                readonly property QtObject desktop: modelData
                readonly property bool current: KWinComponents.Workspace.currentDesktop === desktop
                readonly property bool hovered: thumbHover.hovered || drop.containsDrag

                width: strip.thumbWidth
                height: strip.height
                // A dragged desktop follows the pointer; the others make room.
                z: reorder.active ? 10 : 0

                Accessible.role: Accessible.Button
                Accessible.name: desktop.name
                Accessible.description: current
                    ? i18ndc("@DISTRO_ID@-panorama", "@info:whatsthis", "The desktop you are on")
                    : i18ndc("@DISTRO_ID@-panorama", "@info:whatsthis", "Go to this desktop")
                Accessible.onPressAction: strip.go(desktop)

                Item {
                    id: picture
                    width: strip.thumbWidth
                    height: strip.thumbHeight
                    // Hovering a desktop shows it a little larger.
                    scale: thumb.hovered && !reorder.active ? 1.08 : 1
                    transformOrigin: Item.Top

                    Behavior on scale {
                        enabled: !strip.effect.instant
                        NumberAnimation { duration: strip.theme.microDuration; easing.type: Easing.OutCubic }
                    }

                    Rectangle {
                        id: frame
                        anchors.fill: parent
                        anchors.margins: -3
                        radius: strip.theme.radiusTile + 3
                        color: "transparent"
                        border.width: thumb.current || thumb.hovered ? 3 : 1
                        border.color: thumb.current || drop.containsDrag ? strip.theme.focusRing : strip.theme.border
                    }

                    // The picture's corners follow its frame: clipping alone
                    // cuts a rectangle, and the wallpaper's sharp corners
                    // stood out of the rounded ring.
                    Rectangle {
                        id: corners
                        anchors.fill: parent
                        radius: strip.theme.radiusTile
                        visible: false
                        layer.enabled: true
                    }

                    Item {
                        anchors.fill: parent
                        clip: true
                        layer.enabled: true
                        layer.smooth: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: corners
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }

                        KWinComponents.DesktopBackground {
                            anchors.fill: parent
                            activity: KWinComponents.Workspace.currentActivity
                            desktop: thumb.desktop
                            outputName: strip.outputName
                        }

                        // The windows of that desktop, small, in their places.
                        Repeater {
                            model: KWinComponents.WindowFilterModel {
                                activity: KWinComponents.Workspace.currentActivity
                                desktop: thumb.desktop
                                screenName: strip.outputName
                                windowModel: stripWindows
                                minimizedWindows: false
                                windowType: KWinComponents.WindowFilterModel.Normal | KWinComponents.WindowFilterModel.Dialog
                            }
                            KWinComponents.WindowThumbnail {
                                readonly property real ratio: strip.thumbWidth / Math.max(1, strip.screenGeometry.width)
                                wId: model.window.internalId
                                x: (model.window.x - strip.screenGeometry.x) * ratio
                                y: (model.window.y - strip.screenGeometry.y) * ratio
                                z: model.window.stackingOrder
                                width: model.window.width * ratio
                                height: model.window.height * ratio
                            }
                        }
                    }

                    // Remove this desktop; its windows go to the one next to it.
                    Rectangle {
                        id: remove
                        width: 22
                        height: 22
                        radius: width / 2
                        x: -width / 3
                        y: -height / 3
                        visible: strip.count > 1 && thumbHover.hovered && !reorder.active
                        color: removeHover.hovered ? strip.theme.controlPressed : strip.theme.glassSurface
                        border.width: 1
                        border.color: strip.theme.border

                        Accessible.role: Accessible.Button
                        Accessible.name: i18ndc("@DISTRO_ID@-panorama", "@action:button", "Remove this desktop")
                        Accessible.onPressAction: KWinComponents.Workspace.removeDesktop(thumb.desktop)

                        // A cross of two strokes.
                        Repeater {
                            model: [45, -45]
                            Rectangle {
                                required property int modelData
                                anchors.centerIn: parent
                                width: 10
                                height: 1.5
                                radius: 1
                                rotation: modelData
                                color: strip.theme.text
                            }
                        }

                        HoverHandler {
                            id: removeHover
                        }
                        TapHandler {
                            gesturePolicy: TapHandler.ReleaseWithinBounds
                            onTapped: KWinComponents.Workspace.removeDesktop(thumb.desktop)
                        }
                    }

                    // A window dropped here moves to this desktop.
                    DropArea {
                        id: drop
                        anchors.fill: parent
                        keys: ["@DISTRO_ID@-panorama-window"]
                        onDropped: dropEvent => {
                            const window = dropEvent.source ? dropEvent.source.window : null;
                            if (window) {
                                window.desktops = [thumb.desktop];
                                dropEvent.accept(Qt.MoveAction);
                            }
                        }
                    }
                }

                Text {
                    anchors.top: picture.bottom
                    anchors.topMargin: strip.theme.spacingS
                    anchors.horizontalCenter: picture.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: thumb.desktop.name
                    color: thumb.current ? strip.theme.text : strip.theme.textSecondary
                    font.pixelSize: strip.theme.fontCaption
                    font.weight: thumb.current ? Font.DemiBold : Font.Normal
                }

                HoverHandler {
                    id: thumbHover
                }
                TapHandler {
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: strip.go(thumb.desktop)
                }
                DragHandler {
                    id: reorder
                    target: picture
                    yAxis.enabled: false
                    enabled: strip.count > 1
                    onActiveChanged: {
                        if (active) {
                            strip.dragIndex = thumb.index;
                            return;
                        }
                        const step = strip.thumbWidth + row.spacing;
                        const to = Math.max(0, Math.min(strip.count - 1, thumb.index + Math.round(picture.x / step)));
                        picture.x = 0;
                        strip.dragIndex = -1;
                        if (to !== thumb.index) {
                            strip.effect.moveDesktop(thumb.index, to);
                        }
                    }
                }
            }
        }

        // Add a desktop at the end.
        Rectangle {
            id: add
            width: Math.round(strip.thumbHeight * 0.75)
            height: strip.thumbHeight
            radius: strip.theme.radiusTile
            color: addHover.hovered ? strip.theme.controlHover : strip.theme.control
            border.width: 1
            border.color: strip.theme.border

            Accessible.role: Accessible.Button
            Accessible.name: i18ndc("@DISTRO_ID@-panorama", "@action:button", "Add a desktop")
            Accessible.onPressAction: KWinComponents.Workspace.createDesktop(strip.count, "")

            Repeater {
                model: [0, 90]
                Rectangle {
                    required property int modelData
                    anchors.centerIn: parent
                    width: 18
                    height: 2
                    radius: 1
                    rotation: modelData
                    color: strip.theme.text
                }
            }

            HoverHandler {
                id: addHover
            }
            TapHandler {
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: KWinComponents.Workspace.createDesktop(strip.count, "")
            }
        }
    }

    function go(desktop) {
        KWinComponents.Workspace.currentDesktop = desktop;
        effect.close();
    }

    KWinComponents.WindowModel {
        id: stripWindows
    }
}
