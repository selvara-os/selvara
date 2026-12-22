// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Appearance (ADR-0154, ADR-0155): light or dark, the accent
// (ADR-0175), Selvara Glass and the animation level, in grouped rows.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_appearance"

    SettingsColumn {
        // Set up on its own for weak graphics (ADR-0234): why, and one click
        // back to every effect.
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.autoReduced
            type: Kirigami.MessageType.Information
            text: kcm.autoReducedReason.length > 0
                  ? i18ndc(root.domain, "@info %1 is the reason", "Motion and glass are reduced to keep this computer smooth. %1", kcm.autoReducedReason)
                  : i18ndc(root.domain, "@info", "Motion and glass are reduced to keep this computer smooth.")
            actions: [
                Kirigami.Action {
                    text: i18ndc(root.domain, "@action:button", "Use Full Effects")
                    onTriggered: {
                        Appearance.setAnimationLevel(Appearance.Full);
                        Appearance.reduceTransparency = false;
                        kcm.keepFullEffects();
                    }
                }
            ]
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Color")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Light or dark")
                SegmentedControl {
                    model: [i18ndc(root.domain, "@option:radio appearance", "Light"),
                            i18ndc(root.domain, "@option:radio appearance", "Dark")]
                    currentIndex: Appearance.darkTheme ? 1 : 0
                    accessibleName: i18ndc(root.domain, "@label", "Light or dark")
                    onActivated: index => Appearance.setDarkTheme(index === 1)
                }
            }
            SettingsRow {
                id: accentRow
                text: i18ndc(root.domain, "@label", "Accent color")
                // In the order of Tokens.accents.
                readonly property var names: [i18ndc(root.domain, "@option:radio accent color", "Selvara Green"),
                                              i18ndc(root.domain, "@option:radio accent color", "Blue"),
                                              i18ndc(root.domain, "@option:radio accent color", "Purple"),
                                              i18ndc(root.domain, "@option:radio accent color", "Pink"),
                                              i18ndc(root.domain, "@option:radio accent color", "Red"),
                                              i18ndc(root.domain, "@option:radio accent color", "Orange"),
                                              i18ndc(root.domain, "@option:radio accent color", "Yellow"),
                                              i18ndc(root.domain, "@option:radio accent color", "Graphite")]
                Row {
                    spacing: Kirigami.Units.largeSpacing
                    rightPadding: 5
                    Accessible.role: Accessible.Grouping
                    Accessible.name: accentRow.text
                    Repeater {
                        model: Tokens.accents
                        delegate: QQC2.AbstractButton {
                            id: swatch
                            required property string modelData
                            required property int index
                            readonly property bool selected: Qt.colorEqual(Appearance.accentColor, modelData)
                            width: Kirigami.Units.iconSizes.medium
                            height: width
                            checkable: true
                            checked: selected
                            focusPolicy: Qt.StrongFocus
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: accentRow.names[index]
                            QQC2.ToolTip.text: accentRow.names[index]
                            QQC2.ToolTip.visible: hovered
                            QQC2.ToolTip.delay: Tokens.motion.revealDelay
                            onClicked: Appearance.accentColor = modelData
                            contentItem: Item {}
                            background: Rectangle {
                                radius: width / 2
                                color: swatch.modelData
                                border.width: 1
                                border.color: Qt.alpha(Tokens.color.text, 0.35)
                                // The selection: a ring outside the color, in the text color against
                                // the card, so it shows on every color in light and dark.
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: -5
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: 2
                                    border.color: Tokens.color.text
                                    visible: swatch.selected || swatch.visualFocus
                                    opacity: swatch.selected ? 1 : 0.6
                                }
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width * 0.32
                                    height: width
                                    radius: width / 2
                                    visible: swatch.selected
                                    color: Tokens.textOn(swatch.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }

        // The window buttons' side, the same choice as in the Welcome
        // (docs/beta1-signature-features.md 3).
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Windows")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Window buttons")
                description: i18ndc(root.domain, "@info", "Where close, minimize and zoom sit in every window.")
                SegmentedControl {
                    model: [i18ndc(root.domain, "@option:radio window buttons", "Left"),
                            i18ndc(root.domain, "@option:radio window buttons", "Right")]
                    currentIndex: Appearance.buttonsOnLeft ? 0 : 1
                    accessibleName: i18ndc(root.domain, "@label", "Window buttons")
                    onActivated: index => Appearance.buttonsOnLeft = index === 0
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Window button style")
                description: i18ndc(root.domain, "@info", "How close, minimize and zoom look in every window.")
                SegmentedControl {
                    readonly property var styles: ["selvara", "circles", "classic"]
                    model: [i18ndc(root.domain, "@option:radio window button style", "@DISTRO_BRAND@"),
                            i18ndc(root.domain, "@option:radio window button style", "Circles"),
                            i18ndc(root.domain, "@option:radio window button style", "Classic")]
                    currentIndex: Math.max(0, styles.indexOf(Appearance.windowButtonStyle))
                    accessibleName: i18ndc(root.domain, "@label", "Window button style")
                    onActivated: index => Appearance.windowButtonStyle = styles[index]
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Glass")
            footer: !Appearance.blurAvailable && !Appearance.reduceTransparency
                    ? i18ndc(root.domain, "@info", "The window manager is not blurring on this computer (blur is off in Desktop Effects, or the graphics run in software), so surfaces are shown solid.")
                    : ""

            // Live preview: a panel of the shell over the current wallpaper,
            // drawn with the same tokens the shell uses.
            Item {
                id: preview
                Layout.fillWidth: true
                Layout.margins: Tokens.spacing.m
                Layout.preferredHeight: width * 9 / 16
                Accessible.role: Accessible.Graphic
                Accessible.name: i18ndc(root.domain, "@info accessible name", "Preview of a panel over the wallpaper")

                Kirigami.ShadowedImage {
                    id: wallpaper
                    anchors.fill: parent
                    radius: Tokens.radius.l
                    source: kcm.previewImage(Tokens.dark)
                    sourceSize: Qt.size(960, 540)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }

                Glass {
                    x: parent.width * 0.38
                    y: parent.height * 0.14
                    width: parent.width * 0.54
                    height: parent.height * 0.72
                    radius: Tokens.radius.panel
                    backdrop: wallpaper

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Tokens.spacing.l
                        spacing: Tokens.spacing.s
                        QQC2.Label {
                            text: i18ndc(root.domain, "@info sample title in the preview", "Control Center")
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.headline
                            font.weight: Tokens.font.semibold
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: i18ndc(root.domain, "@info sample text in the preview", "Text stays readable over any wallpaper.")
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.body
                        }
                        Item { Layout.fillHeight: true }
                    }
                }
            }

            SettingsRow {
                text: i18ndc(root.domain, "@label:slider", "Glass tint")
                RowLayout {
                    enabled: !Appearance.reduceTransparency
                    spacing: Kirigami.Units.smallSpacing
                    QQC2.Label {
                        text: i18ndc(root.domain, "@item:inrange the clear end of the glass tint slider", "Clear")
                    }
                    QQC2.Slider {
                        Layout.preferredWidth: 200
                        from: 0
                        to: 1
                        stepSize: 0.05
                        value: Appearance.glassTint
                        onMoved: Appearance.glassTint = value
                        Accessible.name: i18ndc(root.domain, "@label accessible name", "Glass tint, from clear to tinted")
                    }
                    QQC2.Label {
                        text: i18ndc(root.domain, "@item:inrange the tinted end of the glass tint slider", "Tinted")
                    }
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Reduce transparency")
                QQC2.Switch {
                    checked: Appearance.reduceTransparency
                    onToggled: Appearance.reduceTransparency = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Reduce transparency")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Motion")
            footer: [i18ndc(root.domain, "@info", "Every animation and effect."),
                     i18ndc(root.domain, "@info", "Shorter animations without bounce."),
                     i18ndc(root.domain, "@info", "No animations.")][Math.max(0, levelBox.levels.indexOf(Appearance.animationLevel))]

            SettingsRow {
                text: i18ndc(root.domain, "@label", "Animations")
                SegmentedControl {
                    id: levelBox
                    readonly property var levels: [Appearance.Full, Appearance.Reduced, Appearance.Minimal]
                    model: [i18ndc(root.domain, "@option:radio animation level", "Full"),
                            i18ndc(root.domain, "@option:radio animation level", "Reduced"),
                            i18ndc(root.domain, "@option:radio animation level", "Minimal")]
                    currentIndex: levels.indexOf(Appearance.animationLevel)
                    accessibleName: i18ndc(root.domain, "@label", "Animations")
                    onActivated: index => Appearance.setAnimationLevel(levels[index])
                }
            }
        }

        // "Lagging?" (CLAUDE.md 5.10, ADR-0172): the two things the user
        // can turn down when the screen stutters. Nothing changes until the
        // user picks one; each is undone above.
        SettingsGroup {
            visible: Appearance.animationLevel !== Appearance.Minimal || Tokens.glass.blur
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Lagging?")
                description: i18ndc(root.domain, "@info", "Animations and see-through glass both ask work of the graphics card. Turning one off makes an older computer smoother.")
                RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    QQC2.Button {
                        visible: Appearance.animationLevel !== Appearance.Minimal
                        text: i18ndc(root.domain, "@action:button", "Turn Off Animations")
                        onClicked: Appearance.setAnimationLevel(Appearance.Minimal)
                    }
                    QQC2.Button {
                        visible: Tokens.glass.blur
                        text: i18ndc(root.domain, "@action:button", "Reduce Transparency")
                        onClicked: Appearance.reduceTransparency = true
                    }
                }
            }
        }
    }
}
