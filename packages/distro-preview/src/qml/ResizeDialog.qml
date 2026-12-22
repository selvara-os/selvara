// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

// Resize, keeping the proportions unless asked not to.
QQC2.Dialog {
    id: dialog
    title: i18nc("@title:window", "Resize")
    anchors.centerIn: parent
    modal: true
    standardButtons: QQC2.Dialog.Ok | QQC2.Dialog.Cancel
    onOpened: { widthBox.value = preview.imageSize.width; heightBox.value = preview.imageSize.height; }
    onAccepted: preview.resize(widthBox.value, heightBox.value)

    readonly property real ratio: preview.imageSize.height > 0 ? preview.imageSize.width / preview.imageSize.height : 1

    contentItem: GridLayout {
        columns: 2
        QQC2.Label { text: i18nc("@label:spinbox", "Width:") }
        QQC2.SpinBox {
            id: widthBox
            from: 1; to: 20000; editable: true
            Accessible.name: i18nc("@label:spinbox", "Width")
            onValueModified: if (keep.checked) heightBox.value = Math.round(value / dialog.ratio)
        }
        QQC2.Label { text: i18nc("@label:spinbox", "Height:") }
        QQC2.SpinBox {
            id: heightBox
            from: 1; to: 20000; editable: true
            Accessible.name: i18nc("@label:spinbox", "Height")
            onValueModified: if (keep.checked) widthBox.value = Math.round(value * dialog.ratio)
        }
        QQC2.CheckBox {
            id: keep
            Layout.columnSpan: 2
            checked: true
            text: i18nc("@option:check", "Keep proportions")
        }
    }
}
