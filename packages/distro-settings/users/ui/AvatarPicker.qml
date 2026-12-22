// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// The choice of a picture: the initial letter (the default), the
// Plasma's stock avatar set, or a photo of the person's own. The only pictures
// offered are these: no other set is ever listed.
Kirigami.Dialog {
    id: picker

    readonly property string domain: "kcm_@DISTRO_ID@_users"
    // Asked for a photo: the page opens its file chooser.
    signal photoRequested()

    title: i18ndc(domain, "@title:window", "Choose a Picture")
    preferredWidth: Kirigami.Units.gridUnit * 27
    standardButtons: Kirigami.Dialog.NoButton
    customFooterActions: [
        Kirigami.Action {
            text: i18ndc(picker.domain, "@action:button", "Choose a Photo…")
            icon.name: "insert-image"
            onTriggered: {
                picker.close();
                picker.photoRequested();
            }
        },
        Kirigami.Action {
            text: i18ndc(picker.domain, "@action:button", "Cancel")
            icon.name: "dialog-cancel"
            onTriggered: picker.close()
        }
    ]
    onOpened: grid.forceActiveFocus()

    // Initial letter first, then the set.
    readonly property var choices: [{ "kind": "initial", "name": i18ndc(domain, "@info picture name", "Initial letter") }]
        .concat(kcm.avatars.map(a => ({ "kind": "set", "name": a.name, "path": a.path, "url": a.url })))

    QQC2.ScrollView {
        id: avatarScroll
        implicitWidth: grid.width
        implicitHeight: Math.min(grid.contentHeight, Kirigami.Units.gridUnit * 22)
        width: implicitWidth
        height: implicitHeight
        clip: true
        contentWidth: grid.width
        contentHeight: grid.contentHeight
        QQC2.ScrollBar.vertical.policy: QQC2.ScrollBar.AsNeeded

        GridView {
            id: grid
            readonly property int columns: 5
            width: columns * cellWidth
            height: contentHeight
            cellWidth: 80
            cellHeight: 80
            interactive: true
            keyNavigationEnabled: true
            keyNavigationWraps: false
            model: picker.choices
            Accessible.role: Accessible.List
            Accessible.name: i18ndc(picker.domain, "@info accessible name", "Pictures")

        delegate: FocusScope {
            id: cell
            required property int index
            required property var modelData
            width: grid.cellWidth
            height: grid.cellHeight
            readonly property bool current: GridView.isCurrentItem && grid.activeFocus

            function choose() {
                if (modelData.kind === "initial")
                    kcm.useInitialAvatar();
                else
                    kcm.chooseAvatar(modelData.path);
                picker.close();
            }

            Accessible.role: Accessible.Button
            Accessible.name: modelData.name
            Accessible.description: i18ndc(picker.domain, "@info accessible description %1 is the number, %2 the count",
                                           "Picture %1 of %2", index + 1, picker.choices.length)
            Accessible.onPressAction: choose()

            Avatar {
                anchors.centerIn: parent
                width: 64
                height: 64
                source: cell.modelData.kind === "set" ? cell.modelData.url : ""
                initial: kcm.initial
                colorA: kcm.colorA
                colorB: kcm.colorB
            }
            Rectangle {
                anchors.centerIn: parent
                width: 72
                height: 72
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: Tokens.color.focusRing
                visible: cell.current
            }
            HoverHandler { id: hover }
            TapHandler {
                onTapped: {
                    grid.currentIndex = cell.index;
                    cell.choose();
                }
            }
            Keys.onReturnPressed: choose()
            Keys.onEnterPressed: choose()
            Keys.onSpacePressed: choose()
        }
        }
    }
}
