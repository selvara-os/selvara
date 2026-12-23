// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCMUtils
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// Settings > Taskbar (docs/design/taskbar-layout, ADR-0898): where the bar
// stands, with a small picture of each edge as the bar will look there, its
// look and behaviour, what its logo opens, its status area and the
// launcher. Every change applies at once, without logging out.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_taskbar"

    // A slider between two words.
    component RangeSlider: Row {
        id: range

        property alias from: slider.from
        property alias to: slider.to
        property alias stepSize: slider.stepSize
        property alias value: slider.value
        property string lowLabel
        property string highLabel
        property string accessibleName
        signal moved(real value)

        spacing: Tokens.spacing.s
        QQC2.Label {
            anchors.verticalCenter: parent.verticalCenter
            text: range.lowLabel
        }
        QQC2.Slider {
            id: slider
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(80, Math.min(160, root.width / 6))
            snapMode: QQC2.Slider.SnapAlways
            onMoved: range.moved(value)
            Accessible.name: range.accessibleName
        }
        QQC2.Label {
            anchors.verticalCenter: parent.verticalCenter
            text: range.highLabel
        }
    }

    QQC2.ButtonGroup {
        id: styles
    }

    SettingsColumn {
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Position on screen")
            Row {
                id: positions
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.l
                Layout.rightMargin: Tokens.spacing.l
                Layout.topMargin: Tokens.spacing.s
                Layout.bottomMargin: Tokens.spacing.m
                spacing: Tokens.spacing.m
                Accessible.role: Accessible.Grouping
                Accessible.name: i18ndc(root.domain, "@title:group", "Position on screen")
                Repeater {
                    model: [
                        { id: "bottom", name: i18ndc(root.domain, "@option:radio the taskbar's position", "Bottom") },
                        { id: "top", name: i18ndc(root.domain, "@option:radio the taskbar's position", "Top") },
                        { id: "left", name: i18ndc(root.domain, "@option:radio the taskbar's position", "Left") },
                        { id: "right", name: i18ndc(root.domain, "@option:radio the taskbar's position", "Right") }
                    ]
                    delegate: PositionCard {
                        required property var modelData
                        width: Math.floor((positions.width - Tokens.spacing.m * 3) / 4)
                        edge: modelData.id
                        name: modelData.name
                        snapped: kcm.snapToEdges
                        centered: kcm.iconsCentered
                        selected: kcm.position === modelData.id
                        onPicked: kcm.position = modelData.id
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Look and behavior")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Snap to screen edges")
                description: i18ndc(root.domain, "@info", "Attach the taskbar to the screen edges instead of floating")
                QQC2.Switch {
                    checked: kcm.snapToEdges
                    onToggled: kcm.snapToEdges = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Snap to screen edges")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Attach to the edge when a window is maximized")
                QQC2.Switch {
                    checked: kcm.attachOnMaximize
                    onToggled: kcm.attachOnMaximize = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Attach to the edge when a window is maximized")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Automatically hide and show the taskbar")
                QQC2.Switch {
                    checked: kcm.autoHide
                    onToggled: kcm.autoHide = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Automatically hide and show the taskbar")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Icons")
                SegmentedControl {
                    model: [i18ndc(root.domain, "@item:inlistbox taskbar icons", "Center"), i18ndc(root.domain, "@item:inlistbox taskbar icons", "Start")]
                    currentIndex: kcm.iconsCentered ? 0 : 1
                    accessibleName: i18ndc(root.domain, "@label", "Icons")
                    onActivated: index => kcm.iconsCentered = index === 0
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:slider", "Size")
                RangeSlider {
                    from: 24
                    to: 128
                    stepSize: 4
                    value: kcm.iconSize
                    lowLabel: i18ndc(root.domain, "@item:inrange taskbar size", "Small")
                    highLabel: i18ndc(root.domain, "@item:inrange taskbar size", "Large")
                    accessibleName: i18ndc(root.domain, "@label:slider", "Size")
                    onMoved: value => kcm.iconSize = value
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:slider", "Magnification")
                description: i18ndc(root.domain, "@info", "Icons grow under the pointer. All the way to the left turns it off.")
                RangeSlider {
                    from: 1
                    to: 2
                    stepSize: 0.1
                    value: kcm.magnification
                    lowLabel: i18ndc(root.domain, "@item:inrange no magnification", "Off")
                    highLabel: i18ndc(root.domain, "@item:inrange the most magnification", "Large")
                    accessibleName: i18ndc(root.domain, "@label:slider", "Magnification")
                    onMoved: value => kcm.magnification = value
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox", "Show the taskbar on")
                QQC2.ComboBox {
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    model: [i18ndc(root.domain, "@item:inlistbox", "Every display"),
                            i18ndc(root.domain, "@item:inlistbox", "The main display only")]
                    currentIndex: kcm.panelsOnAllScreens ? 0 : 1
                    onActivated: index => kcm.panelsOnAllScreens = index === 0
                    Accessible.name: i18ndc(root.domain, "@label:listbox", "Show the taskbar on")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Applications")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Minimize windows into application icon")
                QQC2.Switch {
                    checked: kcm.minimizeIntoApp
                    onToggled: kcm.minimizeIntoApp = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Minimize windows into application icon")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Animate opening applications")
                QQC2.Switch {
                    checked: kcm.launchAnimation
                    onToggled: kcm.launchAnimation = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Animate opening applications")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Show indicators for open applications")
                QQC2.Switch {
                    checked: kcm.indicators
                    onToggled: kcm.indicators = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Show indicators for open applications")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Change an application's volume from its taskbar icon")
                description: i18ndc(root.domain, "@info", "Scroll over the icon to change the volume, click it with the middle button to mute.")
                QQC2.Switch {
                    checked: kcm.appVolume
                    onToggled: kcm.appVolume = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Change an application's volume from its taskbar icon")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Show recent applications")
                QQC2.Switch {
                    checked: kcm.recentApps
                    onToggled: kcm.recentApps = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Show recent applications")
                }
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@label", "@DISTRO_BRAND@ button opens")
                description: i18ndc(root.domain, "@info", "What happens when you click the logo at the start of the bar")
            }
            GridLayout {
                id: choices
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.l
                Layout.rightMargin: Tokens.spacing.l
                Layout.bottomMargin: Tokens.spacing.l
                columns: 3
                columnSpacing: Tokens.spacing.m
                rowSpacing: Tokens.spacing.m

                Accessible.role: Accessible.Grouping
                Accessible.name: i18ndc(root.domain, "@label", "@DISTRO_BRAND@ button opens")

                Repeater {
                    model: [
                        { id: "appmenu", title: i18ndc(root.domain, "@option:radio what the logo opens", "App menu"),
                          text: i18ndc(root.domain, "@info", "Search, pinned apps and recent files, beside the bar."), isDefault: true },
                        { id: "launcher", title: i18ndc(root.domain, "@option:radio what the logo opens", "Launcher"),
                          text: i18ndc(root.domain, "@info", "The full app grid with categories."), isDefault: false },
                        { id: "spotlight", title: i18ndc(root.domain, "@option:radio what the logo opens", "Spotlight"),
                          text: i18ndc(root.domain, "@info", "Just the search bar in the middle of the screen."), isDefault: false }
                    ]
                    delegate: QQC2.AbstractButton {
                        id: choice
                        required property var modelData
                        required property int index
                        readonly property bool chosen: kcm.logoOpens === modelData.id
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        checkable: true
                        checked: chosen
                        padding: Tokens.spacing.m
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.title
                        Accessible.description: modelData.text
                        onClicked: {
                            kcm.logoOpens = modelData.id;
                            checked = Qt.binding(() => choice.chosen);
                        }
                        Keys.onLeftPressed: if (index > 0) kcm.logoOpens = ["appmenu", "launcher", "spotlight"][index - 1]
                        Keys.onRightPressed: if (index < 2) kcm.logoOpens = ["appmenu", "launcher", "spotlight"][index + 1]

                        background: Rectangle {
                            radius: Tokens.radius.l
                            color: choice.chosen ? Tokens.color.selectionTint : choice.hovered ? Tokens.color.control : Qt.alpha(Tokens.color.text, 0.03)
                            border.width: choice.visualFocus ? 2 : 1
                            border.color: choice.visualFocus ? Tokens.color.focusRing : choice.chosen ? Tokens.color.accent : Tokens.color.border
                        }
                        contentItem: ColumnLayout {
                            spacing: 0
                            // A small picture of what opens over the bar.
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 84
                                Layout.bottomMargin: Tokens.spacing.s + Tokens.spacing.xxs
                                radius: Tokens.radius.s + 2
                                color: Tokens.mix(Tokens.color.surface2, Tokens.color.brand, 0.28)
                                clip: true
                                Accessible.ignored: true
                                // The bar.
                                Rectangle {
                                    x: 10
                                    width: parent.width - 20
                                    y: parent.height - 16
                                    height: 10
                                    radius: 4
                                    color: Qt.alpha(Tokens.color.text, 0.22)
                                }
                                // The App menu over the start of the bar.
                                Rectangle {
                                    visible: choice.modelData.id === "appmenu"
                                    x: 10
                                    y: parent.height - 76
                                    width: 70
                                    height: 56
                                    radius: 6
                                    color: Qt.alpha(Tokens.color.text, 0.18)
                                }
                                // The launcher's grid.
                                Rectangle {
                                    visible: choice.modelData.id === "launcher"
                                    x: 30
                                    y: 10
                                    width: parent.width - 60
                                    height: parent.height - 30
                                    radius: 6
                                    color: Qt.alpha(Tokens.color.text, 0.18)
                                }
                                // Spotlight's bar.
                                Rectangle {
                                    visible: choice.modelData.id === "spotlight"
                                    x: 50
                                    y: 22
                                    width: parent.width - 100
                                    height: 12
                                    radius: 6
                                    color: Qt.alpha(Tokens.color.text, 0.22)
                                }
                            }
                            RowLayout {
                                spacing: 6
                                Text {
                                    text: choice.modelData.title
                                    textFormat: Text.PlainText
                                    color: Tokens.color.text
                                    font.family: Tokens.font.family
                                    font.pixelSize: Tokens.font.label
                                    font.weight: Tokens.font.medium
                                }
                                Rectangle {
                                    visible: choice.modelData.isDefault
                                    implicitWidth: tagText.implicitWidth + 12
                                    implicitHeight: tagText.implicitHeight + 4
                                    radius: Tokens.radius.s
                                    color: Qt.alpha(Tokens.color.accent, 0.2)
                                    Text {
                                        id: tagText
                                        anchors.centerIn: parent
                                        text: i18ndc(root.domain, "@info the choice that is set at first", "Default")
                                        textFormat: Text.PlainText
                                        color: Tokens.color.text
                                        font.family: Tokens.font.family
                                        font.pixelSize: Tokens.font.tag
                                    }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.topMargin: Tokens.spacing.xs
                                text: choice.modelData.text
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                                color: Tokens.color.textSecondary
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.caption
                                lineHeight: 1.1
                            }
                        }
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Widgets")
            footer: i18ndc(root.domain, "@info", "Drag a widget to move it. With the keyboard, choose a widget and press Alt with the Up or Down arrow, or use the arrow buttons. When the applications need the room, widgets turn smaller and then gather behind one button, starting from the last.")

            Column {
                id: widgetList
                Layout.fillWidth: true
                readonly property real rowHeight: Tokens.spacing.rowLarge

                Repeater {
                    model: kcm.shownWidgets
                    delegate: Item {
                        id: widgetRow
                        required property var modelData
                        required property int index
                        width: widgetList.width
                        height: widgetList.rowHeight
                        z: dragHandler.active ? 2 : 1
                        activeFocusOnTab: true
                        Accessible.role: Accessible.ListItem
                        Accessible.name: modelData.name
                        Accessible.description: i18ndc(root.domain, "@info accessible description", "Position %1 of %2", index + 1, kcm.shownWidgets.length) + " " + modelData.note

                        Keys.onPressed: event => {
                            if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Up) {
                                kcm.moveWidget(index, index - 1);
                                event.accepted = true;
                            } else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Down) {
                                kcm.moveWidget(index, index + 1);
                                event.accepted = true;
                            }
                        }

                        Rectangle {
                            id: widgetCard
                            width: parent.width
                            height: parent.height
                            color: dragHandler.active ? Tokens.color.controlHover : widgetRow.activeFocus ? Tokens.color.control : "transparent"
                            radius: Tokens.radius.s
                            border.width: widgetRow.activeFocus ? 2 : 0
                            border.color: Appearance.accentColor

                            DragHandler {
                                id: dragHandler
                                target: widgetCard
                                xAxis.enabled: false
                                yAxis.minimum: -widgetRow.index * widgetList.rowHeight
                                yAxis.maximum: (kcm.shownWidgets.length - 1 - widgetRow.index) * widgetList.rowHeight
                                onActiveChanged: {
                                    if (!active) {
                                        const target = widgetRow.index + Math.round(widgetCard.y / widgetList.rowHeight);
                                        widgetCard.y = 0;
                                        kcm.moveWidget(widgetRow.index, target);
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.spacing.l
                                anchors.rightMargin: Tokens.spacing.l
                                spacing: Tokens.spacing.m
                                Kirigami.Icon {
                                    source: "handle-sort"
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                    opacity: 0.6
                                }
                                Kirigami.Icon {
                                    source: widgetRow.modelData.icon
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        text: widgetRow.modelData.name
                                        color: Tokens.color.text
                                        elide: Text.ElideRight
                                    }
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        visible: text.length > 0
                                        text: widgetRow.modelData.note
                                        color: Tokens.color.textSecondary
                                        font.pixelSize: Tokens.font.caption
                                        elide: Text.ElideRight
                                    }
                                }
                                QQC2.ToolButton {
                                    icon.name: "go-up"
                                    enabled: widgetRow.index > 0
                                    onClicked: kcm.moveWidget(widgetRow.index, widgetRow.index - 1)
                                    Accessible.name: i18ndc(root.domain, "@action:button accessible name", "Move %1 up", widgetRow.modelData.name)
                                }
                                QQC2.ToolButton {
                                    icon.name: "go-down"
                                    enabled: widgetRow.index < kcm.shownWidgets.length - 1
                                    onClicked: kcm.moveWidget(widgetRow.index, widgetRow.index + 1)
                                    Accessible.name: i18ndc(root.domain, "@action:button accessible name", "Move %1 down", widgetRow.modelData.name)
                                }
                                QQC2.Switch {
                                    checked: true
                                    onToggled: kcm.setWidgetShown(widgetRow.modelData.id, false)
                                    Accessible.name: i18ndc(root.domain, "@option:check accessible name", "Show %1", widgetRow.modelData.name)
                                }
                            }
                        }
                    }
                }
            }
            Repeater {
                model: kcm.hiddenWidgets
                delegate: SettingsRow {
                    required property var modelData
                    text: modelData.name
                    description: modelData.note
                    QQC2.Switch {
                        checked: false
                        onToggled: kcm.setWidgetShown(modelData.id, true)
                        Accessible.name: i18ndc(root.domain, "@option:check accessible name", "Show %1", modelData.name)
                    }
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "No widgets, as on a new computer")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Restore Defaults")
                    onClicked: kcm.resetWidgets()
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Status area")
            footer: i18ndc(root.domain, "@info", "The values are read every two seconds, only while one of them is shown.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Date next to the time")
                QQC2.Switch {
                    checked: kcm.showDate
                    onToggled: kcm.showDate = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Date next to the time")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Seconds in the clock")
                QQC2.Switch {
                    checked: kcm.showSeconds
                    onToggled: kcm.showSeconds = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Seconds in the clock")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Battery percentage")
                visible: kcm.hasBattery
                QQC2.Switch {
                    checked: kcm.showBatteryPercent
                    onToggled: kcm.showBatteryPercent = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Battery percentage")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Processor load")
                QQC2.Switch {
                    checked: kcm.showCpu
                    onToggled: kcm.showCpu = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Processor load")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Memory use")
                QQC2.Switch {
                    checked: kcm.showMemory
                    onToggled: kcm.showMemory = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Memory use")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Temperature")
                description: kcm.temperatureAvailable ? "" : i18ndc(root.domain, "@info", "This computer reports no temperature.")
                QQC2.Switch {
                    enabled: kcm.temperatureAvailable
                    checked: kcm.showTemperature && kcm.temperatureAvailable
                    onToggled: kcm.showTemperature = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Temperature")
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Launcher")
            footer: i18ndc(root.domain, "@info", "All three show the same icons and folders, in the same order.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:radio launcher style", "Full screen")
                description: i18ndc(root.domain, "@info", "Pages of large icons over the blurred wallpaper; the taskbar stays in view.")
                QQC2.RadioButton {
                    QQC2.ButtonGroup.group: styles
                    checked: kcm.launcherStyle === "fullscreen"
                    onToggled: if (checked) kcm.launcherStyle = "fullscreen"
                    Accessible.name: i18ndc(root.domain, "@option:radio launcher style", "Full screen")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:radio launcher style", "Panel on the taskbar")
                description: i18ndc(root.domain, "@info", "A panel that opens from the Launcher's icon; more icons scroll.")
                QQC2.RadioButton {
                    QQC2.ButtonGroup.group: styles
                    checked: kcm.launcherStyle === "panel"
                    onToggled: if (checked) kcm.launcherStyle = "panel"
                    Accessible.name: i18ndc(root.domain, "@option:radio launcher style", "Panel on the taskbar")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:radio launcher style", "Panel under Search")
                description: i18ndc(root.domain, "@info", "Your apps in a panel right under the Search field.")
                QQC2.RadioButton {
                    QQC2.ButtonGroup.group: styles
                    checked: kcm.launcherStyle === "search"
                    onToggled: if (checked) kcm.launcherStyle = "search"
                    Accessible.name: i18ndc(root.domain, "@option:radio launcher style", "Panel under Search")
                }
            }
        }
    }
}
