/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kde.layershell as LayerShell

import org.@DISTRO_ID@.design

import ShellPrivate

// The thumbnail in the bottom right corner after a screenshot, with Copy
// and Delete. It leaves by itself after a few seconds, unless the pointer
// is on it.
Window {
    id: preview

    Component.onCompleted: ScreenGuard.keepRole(preview)

    property url file
    readonly property int gap: Tokens.size.panelGap
    readonly property int thumbnailWidth: 220

    function show(newFile) {
        file = newFile;
        copied = false;
        born = 0;
        visible = true;
        leaving = false;
        born = 1;
        hideTimer.restart();
    }

    property bool copied: false
    property real born: 0
    property bool leaving: false
    Spring on born {
        preset: Motion.snappy
        reduced: Spring.Fade
    }
    onBornChanged: if (leaving && born <= 0.02) visible = false

    function dismiss() {
        hideTimer.stop();
        leaving = true;
        born = 0;
        Qt.callLater(() => { if (born <= 0.02) visible = false; });
    }

    LayerShell.Window.scope: "notification"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: 0
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone

    title: i18nc("@title:window", "Screenshot")
    color: "transparent"
    width: thumbnailWidth + Tokens.spacing.m * 2 + gap * 2
    height: card.implicitHeight + gap * 2
    visible: false

    Timer {
        id: hideTimer
        interval: 8000
        onTriggered: if (hover.hovered) restart(); else preview.dismiss()
    }

    GlassBackground {
        id: card

        x: gap
        y: gap
        width: preview.thumbnailWidth + Tokens.spacing.m * 2
        implicitHeight: column.implicitHeight + Tokens.spacing.m * 2
        height: implicitHeight
        radius: Tokens.radius.panel
        color: Tokens.color.panel
        opacity: Math.max(0, Math.min(1, preview.born))
        transform: Translate {
            x: Motion.reduced ? 0 : (1 - preview.born) * Tokens.spacing.xxl * 2
        }

        Accessible.role: Accessible.Pane
        Accessible.name: i18nc("@title:window", "Screenshot")

        HoverHandler {
            id: hover
        }

        ColumnLayout {
            id: column
            anchors.fill: parent
            anchors.margins: Tokens.spacing.m
            spacing: Tokens.spacing.s

            Image {
                id: picture
                Layout.fillWidth: true
                Layout.preferredHeight: Math.round(preview.thumbnailWidth * 9 / 16)
                source: preview.file
                sourceSize.width: preview.thumbnailWidth * 2
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                Accessible.role: Accessible.Graphic
                Accessible.name: i18nc("@info", "Screenshot preview")

                TapHandler {
                    onTapped: {
                        SessionControl.openUrl(preview.file);
                        preview.dismiss();
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.s
                QQC2.Button {
                    Layout.fillWidth: true
                    text: preview.copied ? i18nc("@action:button the picture is on the clipboard", "Copied") : i18nc("@action:button", "Copy")
                    icon.name: "edit-copy"
                    onClicked: {
                        preview.copied = ClipboardHistory.copyImageFile(preview.file);
                        hideTimer.restart();
                    }
                }
                QQC2.Button {
                    Layout.fillWidth: true
                    text: i18nc("@action:button", "Delete")
                    icon.name: "edit-delete"
                    onClicked: {
                        Screenshot.remove(preview.file);
                        preview.dismiss();
                    }
                }
            }
        }
    }
}
