// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.@DISTRO_ID@.design

// One display of the Displays page: its name, then what can be set on it.
// Every change goes to the page's module, which applies it and keeps the
// countdown for the changes that can leave the screen unreadable.
SettingsGroup {
    id: card

    required property var display
    // More than one display: the switches that turn one off and choose the
    // main one only make sense then.
    required property bool many

    readonly property string domain: "kcm_@DISTRO_ID@_displays"
    readonly property int scaleIndex: Math.max(0, kcm.scaleChoices.indexOf(display.scale))

    title: display.model
    // The connector only tells displays apart.
    footer: many ? display.name : ""

    // A choice of values that are numbers (a resolution, a refresh rate):
    // the value is written in Geist Mono, as every number on our pages.
    component ValueChoice: QQC2.ComboBox {
        id: choice

        property string accessibleName

        // Qt's widest-text policy requires a TextInput content item. This
        // control draws plain Text, so measure it in the font it actually uses.
        implicitWidth: {
            let widest = 0;
            for (const label of (model || []))
                widest = Math.max(widest, valueMetrics.advanceWidth(label));
            const valueWidth = Math.ceil(widest) + valueText.leftPadding + valueText.rightPadding;
            return Math.max(implicitBackgroundWidth + leftInset + rightInset, valueWidth + leftPadding + rightPadding);
        }
        Accessible.name: choice.accessibleName
        Accessible.role: Accessible.ComboBox
        FontMetrics {
            id: valueMetrics
            font: valueText.font
        }
        contentItem: Text {
            id: valueText
            leftPadding: 10
            rightPadding: choice.implicitIndicatorWidth + 4
            text: choice.displayText
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            color: choice.enabled ? Tokens.color.text : Tokens.color.textTertiary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.body
        }
        delegate: QQC2.ItemDelegate {
            id: entry
            required property int index
            required property var modelData
            width: choice.width
            text: entry.modelData
            contentItem: Text {
                text: entry.modelData
                textFormat: Text.PlainText
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
            }
            highlighted: choice.highlightedIndex === entry.index
        }
    }

    SettingsRow {
        visible: card.many
        text: i18ndc(card.domain, "@option:check", "Show this display")
        QQC2.Switch {
            checked: card.display.enabled
            onToggled: kcm.setEnabled(card.display.id, checked)
            Accessible.name: i18ndc(card.domain, "@option:check", "Show this display")
        }
    }

    SettingsRow {
        text: i18ndc(card.domain, "@label", "Resolution")
        ValueChoice {
            model: card.display.resolutions
            currentIndex: card.display.resolutionIndex
            enabled: card.display.enabled
            accessibleName: i18ndc(card.domain, "@label", "Resolution")
            onActivated: index => kcm.setResolution(card.display.id, index)
        }
    }

    SettingsRow {
        visible: card.display.refreshes.length > 1
        text: i18ndc(card.domain, "@label", "Refresh rate")
        ValueChoice {
            model: card.display.refreshes
            currentIndex: card.display.refreshIndex
            enabled: card.display.enabled
            accessibleName: i18ndc(card.domain, "@label", "Refresh rate")
            onActivated: index => kcm.setRefreshRate(card.display.id, index)
        }
    }

    SettingsRow {
        text: i18ndc(card.domain, "@label", "Scale")
        description: i18ndc(card.domain, "@info", "How large text and everything else looks.")
        SegmentedControl {
            model: kcm.scaleChoices.map(percent => i18ndc(card.domain, "@item:inlistbox scale", "%1%", percent))
            currentIndex: card.scaleIndex
            enabled: card.display.enabled
            accessibleName: i18ndc(card.domain, "@label", "Scale")
            onActivated: index => kcm.setScale(card.display.id, kcm.scaleChoices[index])
        }
    }

    SettingsRow {
        text: i18ndc(card.domain, "@label", "Orientation")
        QQC2.ComboBox {
            implicitContentWidthPolicy: QQC2.ComboBox.WidestText
            model: kcm.rotationNames
            currentIndex: card.display.rotation
            enabled: card.display.enabled
            Accessible.name: i18ndc(card.domain, "@label", "Orientation")
            onActivated: index => kcm.setRotation(card.display.id, index)
        }
    }

    SettingsRow {
        visible: card.display.brightnessAvailable
        text: i18ndc(card.domain, "@label:slider", "Brightness")
        RowLayout {
            spacing: Tokens.spacing.s
            PanelSlider {
                id: brightness
                from: 1
                to: 100
                value: card.display.brightness
                implicitWidth: 200
                enabled: card.display.enabled
                iconName: "brightness-low"
                Accessible.name: i18ndc(card.domain, "@label:slider", "Brightness")
                onMoved: kcm.setBrightness(card.display.id, Math.round(value))
            }
            Text {
                text: Math.round(brightness.value) + "%"
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
                Accessible.ignored: true
            }
        }
    }

    SettingsRow {
        visible: card.many
        text: i18ndc(card.domain, "@option:check", "Main display")
        description: i18ndc(card.domain, "@info", "The taskbar and new windows appear here.")
        QQC2.Switch {
            checked: card.display.primary
            enabled: card.display.enabled && !card.display.primary
            onToggled: if (checked) kcm.setPrimary(card.display.id)
            Accessible.name: i18ndc(card.domain, "@option:check", "Main display")
        }
    }
}
