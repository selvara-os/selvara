/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.selvara.controls as SelvaraControls
import org.selvara.design

QQC2.ApplicationWindow {
    id: window

    width: 416
    height: 628
    minimumWidth: 336
    minimumHeight: 360
    visible: false
    title: i18nc("@title:window", "Calculator")
    color: Tokens.color.background
    property bool historyOpen: false
    property var calcController: calculator
    readonly property bool sideHistory: historyOpen && width >= 740
    readonly property bool basicMode: calculator.mode === "Basic"
    readonly property bool shortWindow: height < 520

    onActiveFocusItemChanged: {
        let item = activeFocusItem
        while (item && item !== keypadContent)
            item = item.parent
        if (item) {
            const y = activeFocusItem.mapToItem(keypadContent, 0, 0).y
            if (y < keypadView.contentY)
                keypadView.contentY = y
            else if (y + activeFocusItem.height > keypadView.contentY + keypadView.height)
                keypadView.contentY = y + activeFocusItem.height - keypadView.height
        }
    }

    function activateKey(value) {
        if (value === "equals") calculator.calculate()
        else if (value === "clear") calculator.clear()
        else if (value === "backspace") calculator.backspace()
        else if (value === "memory-clear") calculator.memoryClear()
        else if (value === "memory-recall") calculator.memoryRecall()
        else if (value === "memory-store") calculator.memoryStore()
        else if (value === "memory-add") calculator.memoryAdd()
        else if (value === "copy") calculator.copyResult()
        else calculator.append(value)
    }

    Component.onCompleted: {
        if (calculatorTestAppearance.length > 0)
            Tokens.appearanceOverride = calculatorTestAppearance
        if (calculatorTestView.length > 0)
            calculator.setupTestView(calculatorTestView)
        historyOpen = calculatorTestView === "history"
    }

    Connections {
        target: calculator
        function onChanged() {
            if (expressionField.text !== calculator.expression)
                expressionField.text = calculator.expression
        }
    }

    Shortcut {
        sequence: "Return"
        context: Qt.ApplicationShortcut
        onActivated: calculator.calculate()
    }
    Shortcut {
        sequence: "Enter"
        context: Qt.ApplicationShortcut
        onActivated: calculator.calculate()
    }
    Shortcut {
        sequence: "Space"
        context: Qt.ApplicationShortcut
        onActivated: calculator.copyResult()
    }
    Shortcut {
        sequence: "Ctrl+C"
        context: Qt.ApplicationShortcut
        onActivated: calculator.copyResult()
    }
    Shortcut {
        sequence: "Ctrl+Z"
        context: Qt.ApplicationShortcut
        onActivated: expressionField.undo()
    }
    Shortcut { sequence: "Ctrl+1"; context: Qt.ApplicationShortcut; onActivated: calculator.setMode("Basic") }
    Shortcut { sequence: "Ctrl+2"; context: Qt.ApplicationShortcut; onActivated: calculator.setMode("Scientific") }
    Shortcut { sequence: "Ctrl+3"; context: Qt.ApplicationShortcut; onActivated: calculator.setMode("Programmer") }
    Shortcut {
        sequence: "Ctrl+H"
        context: Qt.ApplicationShortcut
        onActivated: window.historyOpen = !window.historyOpen
    }

    ColumnLayout {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Tokens.spacing.s
        anchors.bottomMargin: Tokens.spacing.m
        width: Math.min(parent.width - 2 * Tokens.spacing.m, window.sideHistory ? 872 : 560)
        spacing: Tokens.spacing.s

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Tokens.spacing.s

            SegmentedControl {
                Layout.minimumWidth: implicitWidth
                Layout.fillWidth: true
                model: [i18n("Basic"), i18n("Scientific"), i18n("Programmer")]
                currentIndex: calculator.mode === "Basic" ? 0 : calculator.mode === "Scientific" ? 1 : 2
                accessibleName: i18n("Calculator mode")
                onActivated: index => calculator.setMode(["Basic", "Scientific", "Programmer"][index])
            }

            SelvaraControls.ToolButton {
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                icon.name: "document-open-recent"
                highlighted: window.historyOpen
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: window.historyOpen ? i18n("Close history") : i18n("History")
                Accessible.name: historyOpen ? i18n("Close calculation history") : i18n("Open calculation history")
                onClicked: window.historyOpen = !window.historyOpen
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.spacing.m

            Item {
                visible: !window.historyOpen || window.sideHistory
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: Tokens.spacing.s

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: display.implicitHeight + 2 * display.anchors.margins
                        radius: Tokens.radius.panel
                        color: Tokens.color.surface1

                        ColumnLayout {
                            id: display
                            anchors.fill: parent
                            anchors.margins: window.shortWindow ? Tokens.spacing.s : Tokens.spacing.m
                            spacing: Tokens.spacing.xs

                            SelvaraControls.TextField {
                                id: expressionField
                                Layout.fillWidth: true
                                placeholderText: i18n("Type an expression")
                                text: calculator.expression
                                focus: true
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.title
                                Accessible.name: i18n("Expression")
                                Accessible.description: i18n("Type numbers and operators, then press Enter for the result.")
                                onTextEdited: calculator.expression = text
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: resultLabel.font.pixelSize
                                    + (window.shortWindow ? Tokens.spacing.s : Tokens.spacing.xl)
                                clip: true

                                QQC2.Label {
                                    id: resultLabel
                                    anchors.fill: parent
                                    text: calculator.previewValue.length > 0 ? calculator.previewValue : calculator.answer
                                    color: Tokens.color.text
                                    font.family: Tokens.font.family
                                    font.pixelSize: window.shortWindow ? Tokens.spacing.huge
                                        : window.basicMode ? Tokens.font.display : Tokens.font.display - Tokens.spacing.l
                                    font.features: Tokens.font.tabular
                                    font.weight: Tokens.font.medium
                                    minimumPixelSize: Tokens.font.title
                                    fontSizeMode: Text.HorizontalFit
                                    elide: Text.ElideLeft
                                    verticalAlignment: Text.AlignVCenter
                                    horizontalAlignment: Text.AlignRight
                                    Accessible.name: i18n("Result %1", text)

                                    transform: Translate { id: resultSlide }
                                    onTextChanged: {
                                        if (window.visible && !Motion.reduced && Tokens.motion.enabled) {
                                            resultSlide.y = -Tokens.spacing.s
                                            resultRoll.restart()
                                        }
                                    }
                                    NumberAnimation {
                                        id: resultRoll
                                        target: resultSlide
                                        property: "y"
                                        to: 0
                                        duration: Motion.fade
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            QQC2.Label {
                                Layout.fillWidth: true
                                visible: calculator.error.length > 0
                                text: calculator.error.length > 0 ? i18n(calculator.error) : ""
                                color: Tokens.color.destructiveText
                                font.family: Tokens.font.textFamily
                                font.pixelSize: Tokens.font.body
                                wrapMode: Text.Wrap
                                Accessible.role: Accessible.AlertMessage
                                Accessible.name: text
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.xs
                        SelvaraControls.ToolButton { text: "MC"; Accessible.name: i18n("Clear memory"); onClicked: calculator.memoryClear() }
                        SelvaraControls.ToolButton { text: "MR"; Accessible.name: i18n("Recall memory"); onClicked: calculator.memoryRecall() }
                        SelvaraControls.ToolButton { text: "M+"; Accessible.name: i18n("Add result to memory"); onClicked: calculator.memoryAdd() }
                        SelvaraControls.ToolButton { text: "MS"; Accessible.name: i18n("Store result in memory"); onClicked: calculator.memoryStore() }
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: calculator.memory.length > 0 ? i18n("Memory") + "  " + calculator.memory : i18n("Memory is empty")
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.caption
                            font.features: Tokens.font.tabular
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideLeft
                        }
                    }

                    Flickable {
                        id: keypadView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: Math.max(height, keypadContent.implicitHeight)
                        flickableDirection: Flickable.VerticalFlick
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

                        Connections {
                            target: calculator
                            property string lastMode: calculator.mode
                            function onChanged() {
                                if (lastMode !== calculator.mode) {
                                    lastMode = calculator.mode
                                    keypadView.contentY = 0
                                    if (window.visible && Tokens.motion.enabled && !Motion.reduced)
                                        modeFade.restart()
                                }
                            }
                        }

                        ColumnLayout {
                            id: keypadContent
                            width: keypadView.width - (keypadView.contentHeight > keypadView.height ? Tokens.spacing.m : 0)
                            height: keypadView.contentHeight
                            spacing: Tokens.spacing.xs

                            NumberAnimation on opacity {
                                id: modeFade
                                running: false
                                from: 0.65
                                to: 1
                                duration: Motion.fade
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                visible: calculator.mode === "Scientific"
                                spacing: Tokens.spacing.s
                                QQC2.Label { text: i18n("Angle"); color: Tokens.color.textSecondary }
                                SegmentedControl {
                                    model: [i18n("Degrees"), i18n("Radians")]
                                    currentIndex: calculator.angleUnit === "Degrees" ? 0 : 1
                                    accessibleName: i18n("Angle unit")
                                    onActivated: index => calculator.setAngleUnit(index === 0 ? "Degrees" : "Radians")
                                }
                                Item { Layout.fillWidth: true }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: calculator.mode === "Programmer"
                                spacing: Tokens.spacing.xs
                                SegmentedControl {
                                    model: [i18n("Hex"), i18n("Dec"), i18n("Oct"), i18n("Bin")]
                                    currentIndex: calculator.base === 16 ? 0 : calculator.base === 10 ? 1 : calculator.base === 8 ? 2 : 3
                                    accessibleName: i18n("Number base")
                                    onActivated: index => calculator.setBase([16, 10, 8, 2][index])
                                }
                                Item { Layout.fillWidth: true }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: calculator.mode === "Scientific"
                                spacing: Tokens.spacing.xs
                                Repeater {
                                    model: [
                                        { label: "sin", value: "sin(", name: i18n("Sine") },
                                        { label: "cos", value: "cos(", name: i18n("Cosine") },
                                        { label: "tan", value: "tan(", name: i18n("Tangent") },
                                        { label: "√x", value: "sqrt(", name: i18n("Radical") },
                                        { label: "ln", value: "ln(", name: i18n("Natural logarithm") },
                                        { label: "log", value: "log(", name: i18n("Base ten logarithm") },
                                        { label: "π", value: "pi", name: i18n("Pi") },
                                        { label: "e", value: "e", name: i18n("Euler's number") }
                                    ]
                                    delegate: CalculatorKey {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: Tokens.spacing.xxl
                                        label: modelData.label
                                        value: modelData.value
                                        kind: "quiet"
                                        accessibleName: modelData.name
                                        onActivated: value => window.activateKey(value)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: calculator.mode === "Scientific"
                                spacing: Tokens.spacing.xs
                                Repeater {
                                    model: [
                                        { label: "asin", value: "asin(", name: i18n("Inverse sine") },
                                        { label: "acos", value: "acos(", name: i18n("Inverse cosine") },
                                        { label: "atan", value: "atan(", name: i18n("Inverse tangent") },
                                        { label: "xʸ", value: "^", name: i18n("Power") },
                                        { label: "x!", value: "!", name: i18n("Factorial") },
                                        { label: "abs", value: "abs(", name: i18n("Absolute value") },
                                        { label: "floor", value: "floor(", name: i18n("Round down") },
                                        { label: "ceil", value: "ceil(", name: i18n("Round up") }
                                    ]
                                    delegate: CalculatorKey {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: Tokens.spacing.xxl
                                        label: modelData.label
                                        value: modelData.value
                                        kind: "quiet"
                                        accessibleName: modelData.name
                                        onActivated: value => window.activateKey(value)
                                    }
                                }
                            }

                            ProgrammerBits {
                                Layout.fillWidth: true
                                visible: calculator.mode === "Programmer"
                                calculator: window.calcController
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                columns: calculator.mode === "Programmer" ? 6 : 4
                                uniformCellWidths: true
                                uniformCellHeights: true
                                rowSpacing: Tokens.spacing.xs
                                columnSpacing: Tokens.spacing.xs

                                Repeater {
                                    model: calculator.mode === "Programmer" ? [
                                        { label: "A", value: "A", kind: "number" }, { label: "B", value: "B", kind: "number" },
                                        { label: "C", value: "C", kind: "number" }, { label: "D", value: "D", kind: "number" },
                                        { label: "E", value: "E", kind: "number" }, { label: "F", value: "F", kind: "number" },
                                        { label: "7", value: "7", kind: "number", digit: 7 }, { label: "8", value: "8", kind: "number", digit: 8 },
                                        { label: "9", value: "9", kind: "number", digit: 9 }, { label: "AND", value: " & ", kind: "quiet" },
                                        { label: "OR", value: " | ", kind: "quiet" }, { label: "XOR", value: " ^ ", kind: "quiet" },
                                        { label: "4", value: "4", kind: "number", digit: 4 }, { label: "5", value: "5", kind: "number", digit: 5 },
                                        { label: "6", value: "6", kind: "number", digit: 6 }, { label: "NOT", value: "~", kind: "quiet" },
                                        { label: "<<", value: " << ", kind: "quiet" }, { label: ">>", value: " >> ", kind: "quiet" },
                                        { label: "1", value: "1", kind: "number", digit: 1 }, { label: "2", value: "2", kind: "number", digit: 2 },
                                        { label: "3", value: "3", kind: "number", digit: 3 }, { label: "÷", value: " / ", kind: "quiet" },
                                        { label: "×", value: " * ", kind: "quiet" }, { label: "−", value: " - ", kind: "quiet" },
                                        { label: "0", value: "0", kind: "number", digit: 0 }, { label: "⌫", value: "backspace", kind: "quiet" },
                                        { label: "AC", value: "clear", kind: "quiet" }, { label: "(", value: "(", kind: "quiet" },
                                        { label: ")", value: ")", kind: "quiet" }, { label: "=", value: "equals", kind: "accent" }
                                    ] : [
                                        { label: "AC", value: "clear", kind: "quiet" }, { label: "⌫", value: "backspace", kind: "quiet" },
                                        { label: "(", value: "(", kind: "quiet" }, { label: ")", value: ")", kind: "quiet" },
                                        { label: "7", value: "7", kind: "number" }, { label: "8", value: "8", kind: "number" },
                                        { label: "9", value: "9", kind: "number" }, { label: "÷", value: " / ", kind: "quiet" },
                                        { label: "4", value: "4", kind: "number" }, { label: "5", value: "5", kind: "number" },
                                        { label: "6", value: "6", kind: "number" }, { label: "×", value: " * ", kind: "quiet" },
                                        { label: "1", value: "1", kind: "number" }, { label: "2", value: "2", kind: "number" },
                                        { label: "3", value: "3", kind: "number" }, { label: "−", value: " - ", kind: "quiet" },
                                        { label: "±", value: "-", kind: "quiet" }, { label: "0", value: "0", kind: "number" },
                                        { label: ".", value: ".", kind: "number" }, { label: "+", value: " + ", kind: "quiet" },
                                        { label: "%", value: "%", kind: "quiet" }, { label: i18n("Copy"), value: "copy", kind: "quiet" },
                                        { label: "=", value: "equals", kind: "accent", span: 2 }
                                    ]
                                    delegate: CalculatorKey {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.minimumHeight: window.shortWindow ? Tokens.spacing.rowCompact : Tokens.spacing.row
                                        Layout.preferredHeight: window.shortWindow ? Tokens.spacing.rowCompact
                                            : window.basicMode ? Tokens.spacing.huge : Tokens.spacing.row
                                        Layout.maximumHeight: window.basicMode ? Tokens.spacing.huge + Tokens.spacing.xs : Tokens.spacing.rowLarge
                                        Layout.columnSpan: modelData.span || 1
                                        label: modelData.label
                                        value: modelData.value
                                        kind: modelData.kind
                                        keyEnabled: calculator.mode !== "Programmer"
                                            || (modelData.digit === undefined
                                                ? (!/^[A-F]$/.test(modelData.label) || calculator.base === 16)
                                                : modelData.digit < calculator.base)
                                        accessibleName: modelData.label === "⌫" ? i18n("Delete last character")
                                            : modelData.label === "AC" ? i18n("Clear expression")
                                            : modelData.label === "=" ? i18n("Calculate")
                                            : modelData.value === "copy" ? i18n("Copy result") : modelData.label
                                        onActivated: value => window.activateKey(value)
                                        visible: label.length > 0
                                    }
                                }
                            }
                        }
                    }
                }
            }

            HistoryPanel {
                calculator: window.calcController
                visible: window.historyOpen
                opacity: visible ? 1 : 0
                Layout.fillWidth: !window.sideHistory
                Layout.maximumWidth: window.sideHistory ? 320 : Number.POSITIVE_INFINITY
                onCalculationSelected: {
                    if (!window.sideHistory) {
                        window.historyOpen = false
                        expressionField.forceActiveFocus()
                    }
                }
                Behavior on opacity {
                    enabled: Tokens.motion.enabled && !Motion.reduced
                    NumberAnimation { duration: Motion.fade }
                }
            }
        }
    }

}
