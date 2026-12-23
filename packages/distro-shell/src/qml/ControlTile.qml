/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A toggle of the control center: round icon, title and state. Compact, it
// is a small card for the quick toggles: the symbol with the title under it,
// and a note only where the state says more than the symbol's colour.
Rectangle {
    id: tile

    property string iconName: ""
    property string title: ""
    // The name on a small card, on one line (ControlCenter.tileShortTitle).
    property string shortTitle: title
    property string subtitle: ""
    property bool checked: false
    property string detailsLabel: ""
    property bool compact: false
    // The Control Center is being arranged: the tile shows its state and
    // takes no input; the editor over it does.
    property bool arranging: false
    // A small card with a page of its own: the symbol switches, the name
    // under it opens the page.
    readonly property bool namesPage: compact && detailsLabel.length > 0 && !arranging

    signal toggled()
    signal detailsRequested()

    // How much the tile follows the screen of its panel (ControlCenter
    // passes its screenScale): a tile shrinks with a small screen instead
    // of standing fixed while the panel around it changes.
    property real popupScale: 1

    // Never so small that the words touch the edge: they keep their size when
    // the panel shrinks.
    implicitHeight: Math.max(Math.round(Tokens.size.tileHeight * (compact ? 1.3 : 1) * popupScale), Tokens.size.tileHeight + (compact ? Tokens.spacing.m : -Tokens.spacing.xs))
    radius: Tokens.radius.tile
    // The card itself is the switch: filled with the accent when on. No
    // round button inside it (ADR-0981).
    readonly property color ink: checked ? Tokens.color.textOnAccent : Tokens.color.text
    readonly property color faintInk: checked ? Qt.alpha(Tokens.color.textOnAccent, 0.86) : Tokens.color.textSecondary
    color: checked ? (tap.pressed && enabled ? Qt.darker(Tokens.color.accent, 1.12) : hover.hovered && enabled ? Qt.lighter(Tokens.color.accent, 1.06) : Tokens.color.accent)
        : tap.pressed && enabled ? Tokens.color.controlPressed : hover.hovered && enabled ? Tokens.color.controlHover : Tokens.color.control
    Behavior on color {
        ColorAnimation { duration: Tokens.motion.fast }
    }
    // The press of 7.3: a slight give on the micro spring.
    scale: tap.pressed && enabled ? 0.97 : 1
    Spring on scale {
        preset: Motion.micro
    }

    activeFocusOnTab: !arranging
    Accessible.ignored: arranging
    Accessible.role: Accessible.CheckBox
    Accessible.name: title
    Accessible.description: subtitle
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.onToggleAction: toggled()
    Accessible.onPressAction: toggled()
    Keys.onReturnPressed: toggled()
    Keys.onSpacePressed: toggled()
    Keys.onPressed: event => {
        if (detailsLabel.length > 0 && !arranging && (event.key === Qt.Key_Menu || event.key === Qt.Key_Right)) {
            detailsRequested();
            event.accepted = true;
        }
    }

    HoverHandler {
        id: hover
    }
    // A title cut short in a compact card is read in full on hover, under
    // the card so that no neighbour is covered above it.
    QQC2.ToolTip {
        y: tile.height + Tokens.spacing.xs
        visible: hover.hovered && tile.compact && !tile.arranging && (titleText.truncated || noteText.truncated || tile.shortTitle !== tile.title)
        delay: 700
        text: tile.subtitle.length > 0 ? tile.title + " · " + tile.subtitle : tile.title
    }

    TapHandler {
        id: tap
        enabled: tile.enabled && !tile.arranging
        onTapped: point => {
            if (tile.namesPage && (point.position.y >= names.y
                    || (point.position.x > badge.x + badge.width && point.position.y < badge.y + badge.height)))
                tile.detailsRequested();
            else if (!details.visible || point.position.x < details.x || point.position.y > details.y + details.height)
                tile.toggled();
        }
    }

    Item {
        id: badge
        x: tile.compact ? Math.round((tile.width - width) / 2) : Tokens.spacing.s
        // The symbol and the name stand together in the middle of a small card.
        y: Math.round((tile.height - height - (tile.compact ? names.anchors.topMargin + names.height : 0)) / 2)
        width: tile.compact ? Tokens.size.icon : Math.round(Math.min(tile.height, tile.implicitHeight) - Tokens.spacing.s * 2)
        height: width
        opacity: tile.enabled ? 1 : 0.5

        Kirigami.Icon {
            anchors.centerIn: parent
            width: Tokens.size.icon
            height: width
            source: tile.iconName
            isMask: true
            color: tile.ink
        }
    }

    // The ground of the name, which opens the page; the keyboard stops on
    // it too.
    Rectangle {
        id: nameArea
        visible: tile.namesPage && tile.enabled
        x: Tokens.spacing.xxs
        y: names.y - 1
        width: tile.width - x * 2
        height: tile.height - y - Tokens.spacing.xxs
        radius: Tokens.radius.row
        color: hover.hovered && hover.point.position.y >= names.y ? Tokens.color.controlHover : "transparent"
        border.width: activeFocus ? 2 : 0
        border.color: Tokens.color.focusRing
        activeFocusOnTab: visible
        Accessible.role: Accessible.Button
        Accessible.name: tile.detailsLabel
        Accessible.onPressAction: tile.detailsRequested()
        Keys.onReturnPressed: tile.detailsRequested()
        Keys.onSpacePressed: tile.detailsRequested()
    }

    // A small chevron in the corner, clear of the symbol, says that the
    // card opens a page; only while the card is pointed at or has the
    // focus, so that at rest the small cards are all alike.
    Kirigami.Icon {
        id: chevron
        visible: tile.namesPage && tile.enabled
        x: tile.width - width - Tokens.spacing.s
        y: Tokens.spacing.s
        width: Tokens.size.iconSmall - Tokens.spacing.xs
        height: width
        source: "go-next-symbolic"
        isMask: true
        opacity: hover.hovered || tile.activeFocus || nameArea.activeFocus ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: Tokens.motion.fast }
        }
        color: hover.hovered && hover.point.position.x >= chevron.x - Tokens.spacing.xs ? tile.ink : tile.faintInk
    }

    Column {
        id: names
        visible: tile.compact
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Tokens.spacing.xs
        anchors.rightMargin: Tokens.spacing.xs
        anchors.top: badge.bottom
        anchors.topMargin: tile.subtitle.length > 0 ? Tokens.spacing.xxs : Tokens.spacing.xs + Tokens.spacing.xxs
        opacity: tile.enabled ? 1 : 0.5

        Text {
            id: titleText
            width: parent.width
            text: tile.shortTitle
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: tile.ink
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
            font.weight: Tokens.font.medium
        }
        Text {
            id: noteText
            width: parent.width
            visible: text.length > 0
            text: tile.subtitle
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: tile.faintInk
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
        }
    }

    Column {
        visible: !tile.compact
        anchors.left: badge.right
        anchors.leftMargin: Tokens.spacing.s
        anchors.right: parent.right
        anchors.rightMargin: tile.detailsLabel.length > 0 ? details.width + Tokens.spacing.s : Tokens.spacing.l
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0
        opacity: tile.enabled ? 1 : 0.5

        Text {
            width: parent.width
            text: tile.title
            elide: Text.ElideRight
            textFormat: Text.PlainText
            color: tile.ink
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
        Text {
            width: parent.width
            visible: text.length > 0
            text: tile.subtitle
            elide: Text.ElideRight
            textFormat: Text.PlainText
            color: tile.faintInk
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
        }
    }

    ShellButton {
        id: details
        anchors.right: parent.right
        anchors.rightMargin: Tokens.spacing.s
        y: Math.round((tile.height - height) / 2)
        // A small card opens its page from its name and corner instead.
        visible: tile.detailsLabel.length > 0 && !tile.arranging && !tile.compact
        implicitHeight: Tokens.spacing.xxl
        implicitWidth: implicitHeight
        iconName: "go-next-symbolic"
        label: tile.detailsLabel
        ink: tile.ink
        onClicked: tile.detailsRequested()
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -3
        radius: tile.radius + 3
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: tile.activeFocus
    }
}
