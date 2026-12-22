/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// One card of the taskbar's activity popover: the activity's picture and
// words, and under them its controls while it is the large one. A compact
// card keeps the activity's one action beside its figure; a click, Return or
// Space makes it the large one. It comes in after the card above it and
// folds away when its activity ends.
Item {
    id: card

    property Item pill: null
    property string key
    property bool large: false
    // A card with its own heading in place of the activity's picture.
    property string heading
    // Its activity ended: it folds away, then says it has gone.
    property bool leaving: false
    // On screen: nothing moves otherwise.
    property bool live: false
    // The place it entered at, for the sequence.
    property int order: 0
    property bool keyboardNav: false
    // The controls under the heading while large.
    property alias body: slot.sourceComponent

    signal promoted()
    signal gone()

    readonly property string kind: pill ? pill.kindOf(key) : ""
    readonly property bool plain: heading.length > 0
    readonly property bool promotable: !large && !leaving
    readonly property int inset: Tokens.spacing.m

    // 0 not there, 1 in place.
    property real presence: 0

    // The words of an activity that has ended stay while it folds away.
    property string title: ""
    property string subtitle: ""
    property string figure: ""
    property string actionIcon: ""
    Binding {
        target: card
        property: "title"
        value: card.pill ? card.pill.titleOf(card.key) : ""
        when: !card.leaving
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: card
        property: "subtitle"
        // The large card of the music names the player too.
        value: !card.pill ? "" : card.large && card.kind === "media" && MediaPlayer.artist.length > 0 && MediaPlayer.identity.length > 0
            ? i18nc("@info %1 artist, %2 player", "%1 · %2", MediaPlayer.artist, MediaPlayer.identity)
            : card.large && card.kind === "media" && MediaPlayer.artist.length === 0 ? MediaPlayer.identity : card.pill.subtitleOf(card.key)
        when: !card.leaving
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: card
        property: "figure"
        value: card.pill ? card.pill.figureOf(card.key) : ""
        when: !card.leaving && !card.plain
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: card
        property: "actionIcon"
        value: card.pill ? card.pill.actionIconOf(card.key) : ""
        when: !card.leaving && !card.plain
        restoreMode: Binding.RestoreNone
    }

    implicitHeight: Math.round((column.implicitHeight + inset * 2) * (leaving ? Math.max(0, presence) : 1))
    height: implicitHeight
    clip: leaving
    opacity: Math.min(1, Math.max(0, presence))
    transform: Translate {
        y: Motion.reduced || card.leaving ? 0 : (1 - card.presence) * Tokens.spacing.l
    }

    SequentialAnimation {
        id: entrance
        PauseAnimation {
            duration: Motion.reduced ? 0 : Math.max(0, card.order) * Motion.cascade * 3
        }
        NumberAnimation {
            target: card
            property: "presence"
            to: 1
            duration: Motion.reduced ? Motion.fade : Tokens.motion.slow
            easing.type: Tokens.motion.easing
        }
    }
    NumberAnimation {
        id: exit
        target: card
        property: "presence"
        to: 0
        duration: Motion.reduced ? Motion.fade : Tokens.motion.normal
        easing.type: Tokens.motion.easing
        onFinished: card.gone()
    }
    onLeavingChanged: {
        entrance.stop();
        exit.stop();
        if (!leaving) {
            if (Tokens.motion.enabled && live)
                entrance.start();
            else
                presence = 1;
        } else if (Tokens.motion.enabled && live) {
            exit.start();
        } else {
            Qt.callLater(card.gone);
        }
    }
    Component.onCompleted: {
        if (Tokens.motion.enabled && live)
            entrance.start();
        else
            presence = 1;
    }

    activeFocusOnTab: promotable
    Accessible.role: Accessible.Grouping
    Accessible.name: plain ? heading : [title, subtitle, figure].filter(words => words.length > 0).join(", ")
    Accessible.onPressAction: if (promotable) promoted()
    Keys.onReturnPressed: if (promotable) promoted()
    Keys.onEnterPressed: if (promotable) promoted()
    Keys.onSpacePressed: if (promotable) promoted()

    HoverHandler {
        id: hover
    }
    TapHandler {
        id: tap
        enabled: card.promotable
        onTapped: card.promoted()
    }

    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.l
        color: Qt.alpha(Tokens.color.text, card.large ? 0.07 : tap.pressed ? 0.11 : hover.hovered ? 0.08 : 0.045)
        scale: card.promotable && tap.pressed && Tokens.motion.enabled && !Motion.reduced ? 0.98 : 1
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation {
                duration: Tokens.motion.normal
            }
        }
        Behavior on scale {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.fast
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.l
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: card.activeFocus && card.keyboardNav
    }

    Column {
        id: column
        x: card.inset
        y: card.inset
        width: card.width - card.inset * 2
        spacing: Tokens.spacing.m

        // A heading of its own.
        Text {
            visible: card.plain
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: card.heading
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
            font.weight: Tokens.font.medium
        }

        Item {
            id: header
            visible: !card.plain
            width: parent.width
            height: Math.max(picture.height, words.implicitHeight)

            ActivityGlyph {
                id: picture
                anchors.verticalCenter: parent.verticalCenter
                width: !card.large ? Tokens.size.activityArt + Tokens.spacing.xs
                    : card.kind === "media" ? Tokens.size.activityArtLarge + Tokens.spacing.l : Tokens.size.activityArtLarge - Tokens.spacing.s
                height: width
                pill: card.pill
                key: card.key
                live: card.live && !card.leaving
                Component.onCompleted: Qt.callLater(arrive)
            }
            Column {
                id: words
                anchors.left: picture.right
                anchors.leftMargin: Tokens.spacing.m
                anchors.right: side.left
                anchors.rightMargin: side.width > 0 ? Tokens.spacing.s : 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.spacing.xxs
                ActivityLine {
                    width: parent.width
                    text: card.title
                    animate: card.live
                    elide: card.kind === "download" ? Text.ElideMiddle : Text.ElideRight
                    font.family: Tokens.font.family
                    font.pixelSize: card.large ? Tokens.font.headline : Tokens.font.label
                    font.weight: Tokens.font.semibold
                }
                ActivityLine {
                    visible: card.subtitle.length > 0
                    width: parent.width
                    text: card.subtitle
                    animate: card.live
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    font.features: Tokens.font.tabular
                }
            }
            Row {
                id: side
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.spacing.s
                width: card.large ? 0 : implicitWidth
                visible: !card.large
                RollingText {
                    visible: card.figure.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.figure
                    widest: card.pill ? card.pill.widestFigureOf(card.key) : ""
                    pixelSize: Tokens.font.headline
                    animate: card.live
                }
                PillButton {
                    visible: card.actionIcon.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: card.actionIcon
                    label: card.pill && card.actionIcon.length > 0 ? card.pill.actionLabelOf(card.key) : ""
                    filled: card.kind === "recording"
                    tint: Tokens.color.destructive
                    showFocus: card.keyboardNav
                    onActivated: card.pill.runAction(card.key)
                }
            }
        }

        Loader {
            id: slot
            readonly property string cardKey: card.key
            readonly property bool cardLeaving: card.leaving
            width: parent.width
            active: card.large
            visible: active
            onLoaded: if (Tokens.motion.enabled && card.live) unfold.restart()
            NumberAnimation {
                id: unfold
                target: slot
                property: "opacity"
                from: 0
                to: 1
                duration: Tokens.motion.slow
                easing.type: Tokens.motion.easing
            }
        }
    }
}
