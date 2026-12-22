// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The corner gallery: every control of the design system on each surface
// it is put on (the window background, a card, a pane of glass as in the
// shell's popups), for the corner check (tests/design/corners), and the
// controls our style leaves to KDE's desktop style, which the widget style
// (Kvantum) draws. One panel per run: "window", "card", "glass" or
// "desktop".
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.selvara.design

Window {
    id: root

    required property string panel

    width: 900
    height: 620
    visible: true
    color: "transparent"
    title: "Corner gallery"

    component Controls: GridLayout {
        columns: 3
        columnSpacing: Tokens.spacing.l
        rowSpacing: Tokens.spacing.l
        QQC2.Button { text: "Button" }
        QQC2.Button { text: "Main"; highlighted: true }
        QQC2.Button { text: "Flat"; flat: true }
        QQC2.Button { text: "Checked"; checkable: true; checked: true }
        QQC2.Button { text: "Disabled"; enabled: false }
        QQC2.Switch { text: "Switch" }
        QQC2.Switch { text: "On"; checked: true }
        QQC2.ComboBox { model: ["First", "Second"] }
        QQC2.SpinBox { value: 4 }
        QQC2.TextField { placeholderText: "Text" }
        QQC2.CheckBox { text: "Check"; checked: true }
        QQC2.RadioButton { text: "Radio"; checked: true }
        QQC2.Slider { value: 0.4 }
        SegmentedControl { model: ["Light", "Dark"]; currentIndex: 0; accessibleName: "Theme" }
        SearchField { Layout.preferredWidth: 200 }
    }

    // The controls of KDE's desktop style, as Settings, its dialogs and
    // Screenshot show them.
    component DesktopControls: ColumnLayout {
        spacing: Tokens.spacing.l
        RowLayout {
            spacing: Tokens.spacing.l
            QQC2.ToolButton { text: "Tool"; icon.name: "edit-copy" }
            QQC2.ToolButton { text: "Checked"; checkable: true; checked: true }
            QQC2.RoundButton { text: "R" }
            QQC2.DelayButton { text: "Delay" }
        }
        QQC2.DialogButtonBox {
            standardButtons: QQC2.DialogButtonBox.Ok | QQC2.DialogButtonBox.Cancel | QQC2.DialogButtonBox.Help
        }
        QQC2.TabBar {
            QQC2.TabButton { text: "First" }
            QQC2.TabButton { text: "Second" }
        }
        QQC2.ItemDelegate { text: "Row"; highlighted: true; Layout.preferredWidth: 240 }
        QQC2.ProgressBar { value: 0.5; Layout.preferredWidth: 240 }
        QQC2.TextArea { text: "Text area"; Layout.preferredWidth: 240 }
        // A menu, open from the start (menus of Settings and of the apps).
        Item {
            Layout.preferredWidth: 240
            Layout.preferredHeight: 1
            QQC2.Menu {
                id: menu
                x: 300
                y: -200
                QQC2.MenuItem { text: "Open" }
                QQC2.MenuItem { text: "Copy"; checkable: true; checked: true }
                QQC2.MenuItem { text: "Delete" }
            }
            Component.onCompleted: if (root.panel === "desktop") menu.open()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Tokens.color.background
        visible: root.panel !== "glass"
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 24
        radius: Tokens.radius.panel
        color: Tokens.color.surface1
        visible: root.panel === "card"
    }
    Glass {
        anchors.fill: parent
        anchors.margins: 24
        visible: root.panel === "glass"
    }
    Controls {
        anchors.centerIn: parent
        visible: root.panel !== "desktop"
    }
    DesktopControls {
        anchors.centerIn: parent
        visible: root.panel === "desktop"
    }
}
