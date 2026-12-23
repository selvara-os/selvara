// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// One row of a SettingsGroup: the label and an optional description on
// the left, the control on the right, a separator above every row but the
// first.
Item {
    id: row

    property string text
    property string description
    // A picture before the name, for a list of applications.
    property string iconName
    // The face of the row's name: Geist, or Geist Mono where a page keeps
    // it (About, ADR-0372).
    property string family: Tokens.font.family
    default property alias control: controlSlot.data

    Layout.fillWidth: true
    implicitHeight: Math.max(Tokens.spacing.rowLarge, content.implicitHeight + Tokens.spacing.m * 2)

    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Tokens.spacing.l
        anchors.rightMargin: Tokens.spacing.l
        height: 1
        visible: {
            // Above every row but the first one shown.
            const siblings = row.parent ? row.parent.children : [];
            for (let i = 0; i < siblings.length; ++i) {
                if (siblings[i].visible && siblings[i].height > 0)
                    return siblings[i] !== row;
            }
            return false;
        }
        color: Tokens.color.separator
    }

    RowLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Tokens.spacing.l
        anchors.rightMargin: Tokens.spacing.l
        spacing: Tokens.spacing.l

        Kirigami.Icon {
            visible: row.iconName.length > 0
            source: row.iconName
            Layout.rightMargin: -Tokens.spacing.xs
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            Accessible.ignored: true
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.hair
            Text {
                Layout.fillWidth: true
                text: row.text
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                visible: text.length > 0
                // Read by screen readers: a plain Text inside a layout is
                // not always exposed on its own.
                Accessible.role: Accessible.StaticText
                Accessible.name: text
                color: Tokens.color.text
                font.family: row.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
            Text {
                Layout.fillWidth: true
                text: row.description
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                visible: text.length > 0
                // Read by screen readers: a plain Text inside a layout is
                // not always exposed on its own.
                Accessible.role: Accessible.StaticText
                Accessible.name: text
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
            }
        }
        // Never narrower than its control: a long label wraps instead of
        // squeezing or clipping the control.
        Item {
            id: controlSlot
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
            Layout.minimumWidth: implicitWidth
            implicitWidth: childrenRect.width
            implicitHeight: childrenRect.height
        }
    }
}
