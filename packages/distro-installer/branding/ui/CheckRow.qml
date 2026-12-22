// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// A row with a checkbox or radio mark, a title and an explanation; the
// whole row is the click target.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

QQC2.AbstractButton {
    id: row
    property string title
    property string detail
    property bool radio: false
    property color detailColor: Style.textSecondary
    property string iconName

    checkable: true
    topPadding: 10
    bottomPadding: 10
    implicitHeight: content.implicitHeight + topPadding + bottomPadding
    focusPolicy: Qt.StrongFocus
    Accessible.role: radio ? Accessible.RadioButton : Accessible.CheckBox
    Accessible.name: title
    Accessible.description: detail
    Accessible.checked: checked
    // A row that is not checkable (the page keeps the choice and binds
    // `checked` to it) is chosen through its clicked signal; the accessible
    // Toggle and Press actions of assistive technology do the same, and not
    // the toggle the control would otherwise do on its own.
    Accessible.onToggleAction: if (!row.checkable) row.clicked()
    Accessible.onPressAction: if (!row.checkable) row.clicked()

    background: Rectangle {
        radius: Style.radiusM
        color: row.checked ? Qt.alpha(Style.accent, 0.14) : (row.hovered ? Style.surfaceHover : Style.surface)
        border.width: row.visualFocus ? 2 : 1
        border.color: row.checked || row.visualFocus ? Qt.alpha(Style.accent, 0.8) : Style.border
        Behavior on color { ColorAnimation { duration: Style.fast } }
    }
    contentItem: RowLayout {
        id: content
        spacing: Style.spacingM
        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            Layout.leftMargin: 12
            width: 20
            height: 20
            radius: row.radio ? 10 : 6
            color: row.checked ? Style.accent : "transparent"
            border.width: row.checked ? 0 : 1.5
            border.color: Style.textSecondary
            Text {
                anchors.centerIn: parent
                visible: row.checked && !row.radio
                text: "✓"
                color: Style.textOnAccent
                font.pixelSize: Style.body
                font.weight: Font.Bold
            }
            Rectangle {
                anchors.centerIn: parent
                visible: row.checked && row.radio
                width: 8
                height: 8
                radius: 4
                color: Style.textOnAccent
            }
        }
        Kirigami.Icon {
            visible: row.iconName.length > 0
            source: row.iconName
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: visible ? 32 : 0
            Layout.preferredHeight: visible ? 32 : 0
            Accessible.ignored: true
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.rightMargin: 12
            spacing: 2
            Text {
                Layout.fillWidth: true
                text: row.title
                color: Style.text
                font.family: Style.font
                font.pixelSize: Style.body
                font.weight: Font.Medium
                wrapMode: Text.WordWrap
            }
            Text {
                Layout.fillWidth: true
                visible: row.detail.length > 0
                text: row.detail
                color: row.detailColor
                font.family: Style.font
                font.pixelSize: Style.body - 1
                wrapMode: Text.WordWrap
            }
        }
    }
}
