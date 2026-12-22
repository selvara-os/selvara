// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Draw a signature with the mouse or touchpad; it is then placed on the
// page by dragging where it goes.
QQC2.Dialog {
    id: dialog
    title: i18nc("@title:window", "Signature")
    anchors.centerIn: parent
    modal: true
    signal signed(var strokes)
    property var strokes: []
    property var current: []

    onOpened: { strokes = []; pad.requestPaint(); }

    contentItem: ColumnLayout {
        QQC2.Label { text: i18nc("@info", "Sign in the box below."); }
        Rectangle {
            Layout.preferredWidth: 480
            Layout.preferredHeight: 180
            color: "white"
            radius: Kirigami.Units.cornerRadius
            border.color: Qt.rgba(0, 0, 0, 0.2)
            Canvas {
                id: pad
                anchors.fill: parent
                Accessible.role: Accessible.Canvas
                Accessible.name: i18nc("@info:whatsthis", "Signature area")
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    ctx.strokeStyle = "#14286E";
                    ctx.lineWidth = 2.4;
                    ctx.lineCap = "round";
                    ctx.lineJoin = "round";
                    const all = dialog.strokes.concat(dialog.current.length ? [dialog.current] : []);
                    for (const stroke of all) {
                        ctx.beginPath();
                        for (let i = 0; i < stroke.length; ++i) {
                            const x = stroke[i].x * width, y = stroke[i].y * height;
                            i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y);
                        }
                        ctx.stroke();
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.CrossCursor
                    onPressed: function(mouse) { dialog.current = [Qt.point(mouse.x / width, mouse.y / height)]; }
                    onPositionChanged: function(mouse) {
                        dialog.current.push(Qt.point(Math.max(0, Math.min(1, mouse.x / width)), Math.max(0, Math.min(1, mouse.y / height))));
                        pad.requestPaint();
                    }
                    onReleased: { dialog.strokes.push(dialog.current); dialog.current = []; pad.requestPaint(); }
                }
            }
        }
    }
    footer: QQC2.DialogButtonBox {
        QQC2.Button { text: i18nc("@action:button", "Clear"); QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.ResetRole; onClicked: { dialog.strokes = []; pad.requestPaint(); } }
        QQC2.Button { text: i18nc("@action:button", "Cancel"); QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.RejectRole }
        QQC2.Button { text: i18nc("@action:button", "Place on Page"); highlighted: true; enabled: dialog.strokes.length > 0; QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.AcceptRole }
    }
    onAccepted: signed(strokes.map(function(s) { return s.map(function(p) { return Qt.point(p.x, p.y); }); }))
}
