// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Displays (Nightly 3, item 13): our page instead of KDE's. The
// screens that are on, where each one sits, and for each of them the
// resolution, the refresh rate, the scale, the orientation, the brightness
// and whether it is the main one; then Night Light and how older apps are
// scaled. A change that can leave the screen unreadable is applied at once
// and taken back by itself after fifteen seconds unless it is kept.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_displays"
    readonly property bool manyDisplays: kcm.arrangement.length > 1

    SettingsColumn {
        QQC2.Label {
            visible: !kcm.ready
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: kcm.errorString.length > 0
                ? kcm.errorString
                : i18ndc(root.domain, "@info", "Reading the screens of this computer…")
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
        }

        // A change that could not be applied, said where the person looks.
        Rectangle {
            id: errorBanner
            visible: kcm.ready && kcm.errorString.length > 0
            Layout.fillWidth: true
            implicitHeight: errorRow.implicitHeight + Tokens.spacing.m * 2
            radius: Tokens.radius.panel
            color: Qt.alpha(Tokens.color.destructive, 0.12)
            border.width: 1
            border.color: Qt.alpha(Tokens.color.destructive, 0.35)
            RowLayout {
                id: errorRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.spacing.m
                spacing: Tokens.spacing.s
                Text {
                    text: kcm.errorString
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    color: Tokens.color.text
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.body
                    Accessible.role: Accessible.StaticText
                    Accessible.name: text
                }
            }
        }

        SettingsGroup {
            visible: root.manyDisplays
            title: i18ndc(root.domain, "@title:group", "Arrange displays")
            footer: i18ndc(root.domain, "@info", "Drag a display to put it where it stands on your desk. With the keyboard, select a display and move it with the arrow keys.")
            ArrangementCanvas {
                Layout.fillWidth: true
                Layout.preferredHeight: 180
            }
        }

        Repeater {
            model: kcm.outputs
            delegate: DisplayCard {
                required property var modelData
                Layout.fillWidth: true
                display: modelData
                many: root.manyDisplays
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Night Light")
            footer: i18ndc(root.domain, "@info", "Warms the colours of the screen in the evening. What time it starts is on the Night Light page.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Night Light")
                description: kcm.nightLightAvailable
                    ? i18ndc(root.domain, "@info", "Warmer colours are easier on the eyes at night.")
                    : i18ndc(root.domain, "@info", "Not available on this computer.")
                QQC2.Switch {
                    enabled: kcm.nightLightAvailable
                    checked: kcm.nightLightOn
                    onToggled: kcm.nightLightOn = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Night Light")
                }
            }
            SettingsRow {
                visible: kcm.nightLightAvailable
                text: i18ndc(root.domain, "@label:slider", "Warmth")
                description: kcm.nightLightTemperature
                PanelSlider {
                    id: warmth
                    from: 0
                    to: 100
                    stepSize: 5
                    value: kcm.nightLightWarmth
                    implicitWidth: 220
                    enabled: kcm.nightLightOn
                    iconName: "night-light-symbolic"
                    Accessible.name: i18ndc(root.domain, "@label:slider", "Warmth")
                    Accessible.description: kcm.nightLightTemperature
                    onMoved: kcm.nightLightWarmth = Math.round(value)
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Older apps")
            footer: i18ndc(root.domain, "@info", "Apps written for an older kind of window run at the size the system gives them, or bring their own. The choice applies to apps started from now on.")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Older apps (X11)")
                description: kcm.legacyAppsScaledBySystem
                    ? i18ndc(root.domain, "@info", "Scaled by the system: they look as sharp as the rest of the screen.")
                    : i18ndc(root.domain, "@info", "They scale themselves: some look smaller, some blurry.")
                SegmentedControl {
                    model: [i18ndc(root.domain, "@item:inlistbox app scaling", "Scaled by the system"),
                            i18ndc(root.domain, "@item:inlistbox app scaling", "Scale themselves")]
                    currentIndex: kcm.legacyAppsScaledBySystem ? 0 : 1
                    accessibleName: i18ndc(root.domain, "@label", "Older apps (X11)")
                    onActivated: index => kcm.legacyAppsScaledBySystem = index === 0
                }
            }
        }
    }

    // The countdown of a change that could leave nothing on screen: keep it
    // or it goes back by itself. Kept is the default, so Enter keeps and
    // Escape goes back.
    Kirigami.Dialog {
        id: countdown

        property bool showing: false

        title: i18ndc(root.domain, "@title:window", "Keep these settings?")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Keep settings")
                icon.name: "dialog-ok"
                onTriggered: kcm.keep()
            },
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Go back")
                icon.name: "dialog-cancel"
                onTriggered: kcm.revert()
            }
        ]

        ColumnLayout {
            spacing: Tokens.spacing.s
            RowLayout {
                spacing: Tokens.spacing.m
                Text {
                    text: kcm.countdownSeconds
                    textFormat: Text.PlainText
                    color: Tokens.color.text
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.largeTitle
                    font.weight: Tokens.font.medium
                    Accessible.ignored: true
                }
                Text {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 260
                    text: i18ndc(root.domain, "@info", "The screen goes back to how it was when the countdown ends.")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.body
                }
            }
        }

        onClosed: if (!countdown.showing && kcm.countdownVisible)
            kcm.revert()
    }

    Connections {
        target: kcm
        function onCountdownChanged() {
            if (kcm.countdownVisible) {
                countdown.showing = true;
                countdown.open();
            } else {
                countdown.showing = false;
                countdown.close();
            }
        }
    }
}
