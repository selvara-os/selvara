/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// The words beside a hovered indicator of the taskbar. They stand on a
// surface of their own (BarBubble): drawn on the bar's surface they lie
// outside the area KWin blurs, and the glass is only a thin tint over
// whatever is behind.
Loader {
    id: hint

    required property Item target
    property bool shown: false
    property string text
    property string edge: "bottom"

    active: shown && text.length > 0 && target.Window.window !== null

    sourceComponent: Item {
        property Window bubble: BarBubble {
            id: pill

            readonly property point at: {
                // Where the target is now; read again when the words change.
                const p = hint.target.mapToItem(null, 0, 0);
                const gap = Tokens.spacing.m;
                const along = Math.max(gap, Math.min(p.x + (hint.target.width - pillWidth) / 2, host.width - pillWidth - gap));
                if (hint.edge === "left") {
                    return Qt.point(p.x + hint.target.width + Tokens.spacing.l, p.y + (hint.target.height - pillHeight) / 2);
                }
                if (hint.edge === "right") {
                    return Qt.point(p.x - pillWidth - Tokens.spacing.l, p.y + (hint.target.height - pillHeight) / 2);
                }
                return Qt.point(along, hint.edge === "top" ? p.y + hint.target.height + gap : p.y - pillHeight - gap);
            }

            host: hint.target.Window.window
            place: Qt.point(Math.round(at.x), Math.round(at.y))
            pillWidth: words.implicitWidth + Tokens.spacing.l * 2
            pillHeight: words.implicitHeight + Tokens.spacing.s * 2
            shownOpacity: 1

            Text {
                id: words
                anchors.centerIn: parent
                text: hint.text
                textFormat: Text.PlainText
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.caption
            }
        }
    }
}
