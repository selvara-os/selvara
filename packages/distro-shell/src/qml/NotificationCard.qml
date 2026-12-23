/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// One notification: application, summary, body, actions. Used by the popups
// and by the history.
GlassBackground {
    id: card

    required property var notification
    // Inside another panel (the history): it stands on the panel, with a ground
    // only under the pointer.
    property bool embedded: false
    readonly property bool hovered: hover.hovered

    // The icon next to the application's name: the application's own, or
    // the notification's when the application gave none. The notification's
    // icon is shown large only when it says something more.
    readonly property string appIcon: notification.applicationIconName || notification.iconName || "preferences-desktop-notification"
    readonly property string extraIcon: notification.iconName && notification.iconName !== appIcon ? notification.iconName : ""

    signal defaultActionRequested()
    signal actionRequested(string action)
    signal closeRequested()

    implicitHeight: content.implicitHeight + Tokens.spacing.m * 2
    radius: embedded ? Tokens.radius.tile : Tokens.radius.panel
    glass: !embedded
    color: embedded ? (hovered ? Tokens.color.control : "transparent") : Tokens.color.panel

    Accessible.role: Accessible.Notification
    Accessible.name: notification.summary || ""
    Accessible.description: notification.body || ""

    HoverHandler {
        id: hover
    }

    TapHandler {
        enabled: card.notification.hasDefaultAction === true || (card.notification.desktopEntry || "") !== ""
        onTapped: card.defaultActionRequested()
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s

            // The application's icon, which is a squircle already when it
            // is one of ours.
            Kirigami.Icon {
                Layout.preferredWidth: Tokens.size.icon
                Layout.preferredHeight: Tokens.size.icon
                source: card.appIcon
                isMask: card.appIcon.endsWith("-symbolic")
                color: Tokens.color.text
            }
            Text {
                Layout.fillWidth: true
                text: card.notification.applicationName || ""
                elide: Text.ElideRight
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.caption
                font.weight: Tokens.font.medium
            }
            Text {
                text: card.notification.created ? card.notification.created.toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : ""
                textFormat: Text.PlainText
                // The time gives its place to the close button under the
                // pointer.
                visible: !closeButton.shown
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.caption
            }
            // Close: a small round button with a cross of two strokes.
            QQC2.AbstractButton {
                id: closeButton

                readonly property bool shown: card.hovered || activeFocus

                Layout.preferredWidth: Tokens.size.icon
                Layout.preferredHeight: Tokens.size.icon
                visible: shown
                hoverEnabled: true
                // Pops in when the pointer comes to the card.
                Entrance {
                    id: closeEntrance
                    shift: 0
                }
                onShownChanged: if (shown) closeEntrance.play()
                Give {
                    id: closeGive
                    pressed: closeButton.down
                    hovered: closeButton.hovered
                    press: Motion.iconPressGive
                    lift: Motion.iconLift
                }
                opacity: closeEntrance.opacity
                scale: closeGive.value * (0.6 + 0.4 * closeEntrance.shown)
                Accessible.name: i18nc("@action:button", "Close")
                onClicked: card.closeRequested()

                background: Rectangle {
                    radius: width / 2
                    color: closeButton.down ? Tokens.color.controlPressed : closeButton.hovered ? Tokens.color.controlHover : Tokens.color.control
                    border.width: closeButton.visualFocus ? 2 : 0
                    border.color: Tokens.color.focusRing
                }
                contentItem: Item {
                    Repeater {
                        model: [45, -45]
                        delegate: Rectangle {
                            required property int modelData
                            anchors.centerIn: parent
                            width: 9
                            height: Tokens.size.symbolStroke
                            radius: height / 2
                            rotation: modelData
                            antialiasing: true
                            color: Tokens.color.text
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.m

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.xxs

                Text {
                    Layout.fillWidth: true
                    text: card.notification.summary || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.label
                    font.weight: Tokens.font.semibold
                }
                Text {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    // libnotificationmanager sanitizes the markup.
                    text: card.notification.body || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 5
                    elide: Text.ElideRight
                    textFormat: Text.StyledText
                    color: Tokens.color.textSecondary
                    lineHeight: 1.15
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.body
                }
            }

            Kirigami.Icon {
                Layout.preferredWidth: Tokens.size.iconLarge - Tokens.spacing.s
                Layout.preferredHeight: Tokens.size.iconLarge - Tokens.spacing.s
                Layout.alignment: Qt.AlignTop
                visible: !!card.notification.image || card.extraIcon.length > 0
                source: card.notification.image || card.extraIcon
            }
        }

        Flow {
            Layout.fillWidth: true
            visible: (card.notification.actionNames || []).length > 0
            spacing: Tokens.spacing.s

            Repeater {
                model: card.notification.actionNames || []
                delegate: QQC2.Button {
                    required property string modelData
                    required property int index
                    text: card.notification.actionLabels[index]
                    onClicked: card.actionRequested(modelData)
                }
            }
        }
    }
}
