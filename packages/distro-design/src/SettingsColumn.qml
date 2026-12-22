// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts

// The content of a settings page (ADR-0155, ADR-0449): one centred column
// of Tokens.size.settingsPageWidth holding SettingsGroups, with the same
// inset from the window's edge on every page, so every page lines up the
// same way, under a title that starts at the column's left edge. The
// column is centred in the whole pane, as wide as the title is: not in
// what is left of it when the page shows a scroll bar.
Item {
    id: page

    default property alias content: column.data

    // The page that holds this one when it scrolls (a Kirigami page, whose
    // paddings and scroll bar narrow what its content sees).
    readonly property Item pane: {
        let item = page.parent;
        while (item && !(item.hasOwnProperty("flickable") && item.hasOwnProperty("leftPadding"))) {
            item = item.parent;
        }
        return item;
    }
    // The width the title above also centres its column in.
    readonly property real paneWidth: pane ? pane.width : page.width
    readonly property real paneInset: pane ? pane.leftPadding : 0

    implicitHeight: column.implicitHeight + Tokens.spacing.ml * 2

    ColumnLayout {
        id: column
        objectName: "settingsColumn"
        width: Math.min(Tokens.size.settingsPageWidth, page.paneWidth - Tokens.spacing.ml * 2)
        x: Math.round((page.paneWidth - width) / 2) - page.paneInset
        y: Tokens.spacing.ml
        spacing: Tokens.spacing.xl
    }
}
