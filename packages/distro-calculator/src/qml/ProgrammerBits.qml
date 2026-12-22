/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.selvara.controls as SelvaraControls
import org.selvara.design

GridLayout {
    id: root

    required property var calculator
    columns: 8
    uniformCellWidths: true
    rowSpacing: Tokens.spacing.xxs
    columnSpacing: Tokens.spacing.xxs

    Repeater {
        model: 32
        delegate: SelvaraControls.Button {
            required property int index
            readonly property int bit: 31 - index
            readonly property bool bitOn: {
                root.calculator.answer
                root.calculator.previewValue
                root.calculator.base
                return root.calculator.bitIsSet(bit)
            }
            Layout.fillWidth: true
            Layout.preferredWidth: Tokens.spacing.xxl
            Layout.preferredHeight: Tokens.spacing.xl
            padding: 0
            text: bit.toString(16).toUpperCase()
            highlighted: bitOn
            Accessible.name: i18n("Bit %1, %2", bit, bitOn ? i18n("on") : i18n("off"))
            onClicked: root.calculator.toggleBit(bit)
        }
    }
}
