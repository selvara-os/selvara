/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// A pocket calculator: it works each operation out as the key is pressed
// (2, +, 3, = shows 5), with the pointer or with the keyboard, and keeps the
// last three calculations when the user asks for them ("history", and
// "log", the calculations themselves, oldest first, a "|" between them).
Item {
    id: calculator

    property string widgetId: ""
    property var settings: ({})
    signal settingChanged(string key, string value)

    // The number being typed, always with a dot; the display shows the
    // locale's decimal point in its place.
    property string entry: "0"
    // The value the waiting operation starts from, that operation, and
    // whether the next digit starts a new number.
    property real total: 0
    property string operation: ""
    property bool fresh: true
    // What the display says instead of a number when nothing can be worked
    // out: the reason.
    property bool failed: false
    property string failure: ""

    readonly property bool keepHistory: setting("history", "1") === "1"
    readonly property string decimalPoint: Qt.locale().decimalPoint
    // The last three calculations, oldest first.
    readonly property var history: {
        const lines = setting("log", "").split("|").filter(line => line !== "");
        return lines.slice(Math.max(0, lines.length - 3));
    }
    readonly property string shown: failed ? failure : withDecimalPoint(entry)

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }
    // The locale's decimal point marks where the digits of a part stop.
    function withDecimalPoint(text) {
        return text.indexOf(".") >= 0 ? text.replace(".", decimalPoint) : text;
    }
    // A number short enough for the display: decimals that only the
    // arithmetic left behind are dropped.
    function formatNumber(value) {
        if (!isFinite(value))
            return "";
        let text = String(Math.round(value * 1e10) / 1e10);
        if (text.indexOf("e") >= 0)
            text = value.toFixed(10);
        if (text.indexOf(".") >= 0)
            text = text.replace(/0+$/, "").replace(/\.$/, "");
        return text;
    }
    // How many digits a number has: no more than twelve are typed.
    function digitsIn(text) {
        return text.replace(/[-.]/g, "").length;
    }
    // What the waiting operation makes of the running value and the number
    // shown; null when it cannot be worked out.
    function compute(left, right, name) {
        if (name === "+")
            return left + right;
        if (name === "−")
            return left - right;
        if (name === "×")
            return left * right;
        if (name === "÷")
            return right === 0 ? null : left / right;
        return right;
    }

    function enterDigit(digit) {
        if (failed)
            clearAll();
        if (fresh) {
            entry = digit;
            fresh = false;
            return;
        }
        if (digitsIn(entry) >= 12)
            return;
        entry = entry === "0" ? digit : entry + digit;
    }
    function enterPoint() {
        if (failed)
            clearAll();
        if (fresh) {
            entry = "0.";
            fresh = false;
            return;
        }
        if (entry.indexOf(".") < 0 && digitsIn(entry) < 12)
            entry = entry + ".";
    }
    // Works the waiting operation out and shows it; false when it cannot be
    // done, with the reason on the display and the next key starting afresh.
    function resolve() {
        if (operation === "")
            return true;
        const result = compute(total, Number(entry), operation);
        if (result === null) {
            fail(i18nc("@info the display of the calculator when a number is divided by zero", "Cannot divide by zero"));
            return false;
        }
        if (!isFinite(result)) {
            fail(i18nc("@info the display of the calculator when the result is too large", "The number is too large"));
            return false;
        }
        total = result;
        entry = formatNumber(result);
        return true;
    }
    function setOperation(name) {
        if (failed)
            return;
        if (operation !== "" && !fresh && !resolve())
            return;
        total = Number(entry);
        operation = name;
        fresh = true;
    }
    function equals() {
        if (failed || operation === "")
            return;
        // The calculation as it reads on the display, before the result
        // takes its place.
        const line = withDecimalPoint(formatNumber(total)) + operation + withDecimalPoint(formatNumber(Number(entry))) + "=";
        if (!resolve())
            return;
        operation = "";
        fresh = true;
        remember(line + withDecimalPoint(entry));
    }
    function toggleSign() {
        if (failed || entry === "0" || entry === "0.")
            return;
        entry = entry.charAt(0) === "-" ? entry.substring(1) : "-" + entry;
        fresh = false;
    }
    function percent() {
        if (failed)
            return;
        const value = Number(entry);
        // With a sum or a difference waiting, the percent is that much of
        // the running value (200 + 10 % works out as 200 + 20); on its own
        // it is the hundredth part.
        const result = operation === "+" || operation === "−" ? total * value / 100 : value / 100;
        if (!isFinite(result)) {
            fail(i18nc("@info the display of the calculator when the result is too large", "The number is too large"));
            return;
        }
        entry = formatNumber(result);
        fresh = true;
    }
    function backspace() {
        if (failed) {
            clearAll();
            return;
        }
        if (fresh)
            return;
        let text = entry.substring(0, Math.max(0, entry.length - 1));
        if (text === "" || text === "-" || text === "-0")
            text = "0";
        entry = text;
    }
    function clearAll() {
        failed = false;
        failure = "";
        entry = "0";
        total = 0;
        operation = "";
        fresh = true;
    }
    function fail(reason) {
        failed = true;
        failure = reason;
        entry = "0";
        total = 0;
        operation = "";
        fresh = true;
    }
    function remember(line) {
        if (!keepHistory)
            return;
        const lines = history.slice();
        lines.push(line);
        while (lines.length > 3)
            lines.shift();
        settingChanged("log", lines.join("|"));
    }
    function press(action, value) {
        if (action === "digit")
            enterDigit(String(value));
        else if (action === "point")
            enterPoint();
        else if (action === "add")
            setOperation("+");
        else if (action === "subtract")
            setOperation("−");
        else if (action === "multiply")
            setOperation("×");
        else if (action === "divide")
            setOperation("÷");
        else if (action === "equals")
            equals();
        else if (action === "clear")
            clearAll();
        else if (action === "sign")
            toggleSign();
        else if (action === "percent")
            percent();
        else if (action === "backspace")
            backspace();
    }
    // The keys of a calculator, taken from the keyboard; a key this does
    // not know is left to the window.
    function handleKey(event) {
        const key = event.key;
        if (key >= Qt.Key_0 && key <= Qt.Key_9) {
            enterDigit(String(key - Qt.Key_0));
        } else if (key === Qt.Key_Plus) {
            setOperation("+");
        } else if (key === Qt.Key_Minus) {
            setOperation("−");
        } else if (key === Qt.Key_Asterisk) {
            setOperation("×");
        } else if (key === Qt.Key_Slash) {
            setOperation("÷");
        } else if (key === Qt.Key_Period || key === Qt.Key_Comma) {
            enterPoint();
        } else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Equal) {
            equals();
        } else if (key === Qt.Key_Escape) {
            clearAll();
        } else if (key === Qt.Key_Backspace) {
            backspace();
        } else {
            return;
        }
        event.accepted = true;
    }

    // The digits, and the marks of the four operations, are numerals and
    // signs, the same in every language: they are not translated.
    readonly property var keys: [
        { label: "C", name: i18nc("@action:button empty the calculator", "Clear"), action: "clear" },
        { label: "±", name: i18nc("@action:button turn the number into its negative or back", "Change Sign"), action: "sign" },
        { label: "%", name: i18nc("@action:button the hundredth part of a number", "Percent"), action: "percent" },
        { label: "÷", name: i18nc("@action:button", "Divide"), action: "divide" },
        { label: "7", name: "7", action: "digit", value: 7 },
        { label: "8", name: "8", action: "digit", value: 8 },
        { label: "9", name: "9", action: "digit", value: 9 },
        { label: "×", name: i18nc("@action:button", "Multiply"), action: "multiply" },
        { label: "4", name: "4", action: "digit", value: 4 },
        { label: "5", name: "5", action: "digit", value: 5 },
        { label: "6", name: "6", action: "digit", value: 6 },
        { label: "−", name: i18nc("@action:button", "Subtract"), action: "subtract" },
        { label: "1", name: "1", action: "digit", value: 1 },
        { label: "2", name: "2", action: "digit", value: 2 },
        { label: "3", name: "3", action: "digit", value: 3 },
        { label: "+", name: i18nc("@action:button", "Add"), action: "add" },
        { label: "0", name: "0", action: "digit", value: 0 },
        { label: calculator.decimalPoint, name: i18nc("@action:button the mark that starts the decimals", "Decimal Point"), action: "point" },
        { label: "⌫", name: i18nc("@action:button take off the last digit typed", "Delete Last Digit"), action: "backspace" },
        { label: "=", name: i18nc("@action:button work the operation out", "Equals"), action: "equals" }
    ]

    // A digit's width for every pixel of the font's size, from the figures
    // A reference size to measure with, never drawn: how wide a digit of
    // Geist Mono is, so the display's font can grow until the number no
    // longer fits.
    readonly property int measureSize: Tokens.font.largeTitle
    FontMetrics {
        id: figures
        font.family: Tokens.font.data
        font.pixelSize: calculator.measureSize
    }
    readonly property real figureShare: Math.max(0.3, figures.advanceWidth("0") / measureSize)
    readonly property int displaySize: {
        const room = Math.max(Tokens.font.label, calculator.width - Tokens.spacing.m * 2 - Tokens.spacing.s);
        const needed = calculator.shown.length * calculator.figureShare;
        return needed <= 0 ? Tokens.font.largeTitle
                           : Math.max(Tokens.font.label, Math.min(Tokens.font.largeTitle, Math.floor(room / needed)));
    }
    // The keys are 44 high where the card has room for five rows of them,
    // and smaller on a card too short for that, so that no key is cut.
    readonly property int keyHeight: {
        const margins = Tokens.spacing.m * 2;
        const history = keepHistory ? Math.round(Tokens.font.caption * 1.4) + Tokens.spacing.s : 0;
        const room = calculator.height - margins - history - Tokens.font.title - Tokens.spacing.s * 2;
        const share = (room - Tokens.spacing.xs * 4) / 5;
        return Math.max(24, Math.min(44, Math.floor(share)));
    }

    activeFocusOnTab: true
    Accessible.role: Accessible.Grouping
    Accessible.name: i18nc("@info:whatsthis accessible name", "Calculator")
    Accessible.description: i18nc("@info:whatsthis accessible description", "Type the numbers and the operation on the keyboard, Enter works it out, Escape empties it.")

    Keys.onPressed: event => calculator.handleKey(event)
    // A click anywhere on the widget puts the keyboard on the calculator
    // itself, so the digits work without reaching for Tab.
    TapHandler {
        onTapped: calculator.forceActiveFocus()
    }
    // The ring of the focus, so the keyboard user sees where the digits go.
    Rectangle {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.xs
        radius: Tokens.radius.tile
        color: "transparent"
        border.width: calculator.activeFocus ? 2 : 0
        border.color: Tokens.color.accent
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s

        // The operation that waits, or the last calculations when the user
        // keeps them.
        Text {
            Layout.fillWidth: true
            visible: calculator.operation !== "" || calculator.keepHistory && calculator.history.length > 0
            text: calculator.operation !== "" ? calculator.withDecimalPoint(calculator.formatNumber(calculator.total)) + " " + calculator.operation
                : calculator.history.join("  ·  ")
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideLeft
            color: Tokens.color.textSecondary
            font.family: Tokens.font.data
            font.features: Tokens.font.tabular
            font.pixelSize: Tokens.font.caption
            Accessible.role: Accessible.StaticText
            Accessible.name: calculator.operation !== "" ? text
                : i18nc("@info:whatsthis accessible name of the last calculations, %1 the calculations themselves", "Last calculations, %1", calculator.history.join(", "))
        }

        Text {
            id: display
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: Tokens.font.title
            text: calculator.shown
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignRight
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideLeft
            color: Tokens.color.text
            font.family: Tokens.font.data
            font.features: Tokens.font.tabular
            font.pixelSize: calculator.displaySize
            font.weight: Tokens.font.medium
            Accessible.role: Accessible.StaticText
            Accessible.name: calculator.failed
                ? calculator.failure
                : i18nc("@info:whatsthis accessible name of the number the calculator shows, %1 the number", "Result, %1", calculator.shown)
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 4
            uniformCellWidths: true
            rowSpacing: Tokens.spacing.xs
            columnSpacing: Tokens.spacing.xs

            Repeater {
                model: calculator.keys

                delegate: QQC2.Button {
                    id: key
                    required property var modelData
                    readonly property bool main: modelData.action === "equals"
                    readonly property bool sum: ["divide", "multiply", "subtract", "add"].indexOf(modelData.action) >= 0
                    Give {
                        id: give
                        pressed: key.down
                    }

                    Layout.fillWidth: true
                    Layout.minimumHeight: calculator.keyHeight
                    Layout.preferredHeight: calculator.keyHeight
                    focusPolicy: Qt.StrongFocus
                    Accessible.role: Accessible.Button
                    Accessible.name: key.modelData.name
                    onClicked: calculator.press(key.modelData.action, key.modelData.value)
                    Keys.onPressed: event => calculator.handleKey(event)

                    background: Rectangle {
                        scale: give.value
                        radius: Tokens.radius.control
                        color: key.main ? Tokens.color.accent
                             : key.hovered || key.down ? Tokens.color.controlHover
                             : key.sum ? Tokens.color.selectionTint
                             : Tokens.color.control
                        border.width: key.visualFocus ? 2 : 0
                        border.color: Tokens.color.accent
                        Behavior on color {
                            enabled: Tokens.motion.enabled
                            ColorAnimation {
                                duration: Tokens.motion.fast
                                easing.type: Tokens.motion.easing
                            }
                        }
                    }
                    contentItem: Text {
                        text: key.modelData.label
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        color: key.main ? Tokens.color.textOnAccent : Tokens.color.text
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                    }
                }
            }
        }
    }

    function settingsRows() {
        return [{
            text: i18nc("@action:inmenu keep the last calculations above the keys", "Keep History"),
            checkable: true,
            checked: keepHistory,
            run: () => calculator.settingChanged("history", calculator.keepHistory ? "0" : "1")
        }];
    }
}
