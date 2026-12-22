// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// @DISTRO_BRAND@ Preview (ADR-0262): images and PDFs. The arrow keys move
// through the files of the folder; changes are kept until "Save" or
// until another file is opened, which saves them. Glass under the menus
// and the toolbar and in the pages sidebar, the picture on an opaque
// ground (docs/beta1-spec.md 10.8).
QQC2.ApplicationWindow {
    id: window

    // Right-to-left languages mirror the layout (docs/beta1-spec.md 15).
    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    width: 1100
    height: 760
    visible: true
    title: preview.fileName.length > 0 ? preview.fileName : i18nc("@title the app's full name", "@DISTRO_BRAND@ Preview")
    // See-through under the glass, where the compositor blurs what is
    // behind the window.
    color: "transparent"

    // The menus and the toolbar, from the top of the window.
    readonly property real chromeHeight: (menuBar && menuBar.visible ? menuBar.height : 0) + (header ? header.height : 0)

    WindowBlur {
        window: window
        area: Qt.rect(0, 0, window.width, window.chromeHeight)
        areas: sidebar.visible && preview.kind.length > 0 ? [Qt.rect(0, window.chromeHeight, sidebar.width, window.height - window.chromeHeight)] : []
        active: Tokens.glass.blur
    }

    background: Item {
        Glass {
            width: parent.width
            height: window.chromeHeight
            radius: 0
            highlight: false
            fill: Qt.alpha(Tokens.glass.surface, Tokens.glass.opacity(Tokens.glass.windowPane))
        }
        Rectangle {
            y: window.chromeHeight - 1
            width: parent.width
            height: 1
            color: Tokens.color.separator
        }
    }

    property real zoom: 1
    property bool fit: true
    // "none", "crop", "highlight", "text", "signature"
    property string tool: "none"
    property var signature: []
    readonly property bool isPdf: preview.kind === "pdf"
    readonly property bool isImage: preview.kind === "image"

    function zoomBy(factor) {
        fit = false;
        zoom = Math.max(0.1, Math.min(8, zoom * factor));
    }
    function setTool(name) {
        tool = tool === name ? "none" : name;
    }

    onClosing: preview.save()

    Shortcut { sequences: [StandardKey.Open]; onActivated: openDialog.open() }
    Shortcut { sequences: [StandardKey.Save]; onActivated: preview.save() }
    Shortcut { sequences: [StandardKey.ZoomIn, "Ctrl+="]; onActivated: window.zoomBy(1.25) }
    Shortcut { sequences: [StandardKey.ZoomOut]; onActivated: window.zoomBy(0.8) }
    Shortcut { sequence: "Ctrl+0"; onActivated: { window.fit = true; window.zoom = 1; } }
    Shortcut { sequence: "Left"; enabled: window.tool === "none"; onActivated: preview.previous() }
    Shortcut { sequence: "Right"; enabled: window.tool === "none"; onActivated: preview.next() }
    Shortcut { sequence: "Escape"; onActivated: window.tool = "none" }
    // Opened by the space bar in Files, the space bar closes it again.
    Shortcut { sequence: "Space"; enabled: quickLook && window.tool === "none"; onActivated: window.close() }
    Shortcut { sequences: ["Meta+,", "Ctrl+,"]; onActivated: settingsDialog.open() }

    // The menus, written once as actions.
    QQC2.Action { id: openAction; text: i18nc("@action:inmenu", "Open…"); icon.name: "document-open"; onTriggered: openDialog.open() }
    QQC2.Action { id: saveAction; text: i18nc("@action:inmenu", "Save"); icon.name: "document-save"; enabled: preview.modified; onTriggered: preview.save() }
    QQC2.Action { id: exportAction; text: i18nc("@action:inmenu", "Export…"); icon.name: "document-export"; enabled: preview.kind.length > 0; onTriggered: exportDialog.open() }
    QQC2.Action { id: quitAction; text: i18nc("@action:inmenu", "Quit"); icon.name: "application-exit"; onTriggered: window.close() }
    QQC2.Action { id: zoomInAction; text: i18nc("@action:inmenu", "Zoom In"); icon.name: "zoom-in"; onTriggered: window.zoomBy(1.25) }
    QQC2.Action { id: zoomOutAction; text: i18nc("@action:inmenu", "Zoom Out"); icon.name: "zoom-out"; onTriggered: window.zoomBy(0.8) }
    QQC2.Action { id: fitAction; text: i18nc("@action:inmenu", "Fit to Window"); icon.name: "zoom-fit-best"; onTriggered: { window.fit = true; window.zoom = 1; } }
    QQC2.Action { id: pagesAction; text: i18nc("@action:inmenu", "Pages"); checkable: true; checked: sidebar.visible; enabled: window.isPdf; onTriggered: sidebar.visible = !sidebar.visible }
    QQC2.Action { id: settingsAction; text: i18nc("@action:inmenu", "Settings…"); icon.name: "configure"; onTriggered: settingsDialog.open() }

    menuBar: QQC2.MenuBar {
        objectName: "windowMenuBar"
        background: null
        QQC2.Menu {
            title: i18nc("@title:menu", "File")
            QQC2.MenuItem { action: openAction }
            QQC2.MenuItem { action: saveAction }
            QQC2.MenuItem { action: exportAction }
            QQC2.MenuSeparator {}
            QQC2.MenuItem { action: quitAction }
        }
        QQC2.Menu {
            title: i18nc("@title:menu", "View")
            QQC2.MenuItem { action: zoomInAction }
            QQC2.MenuItem { action: zoomOutAction }
            QQC2.MenuItem { action: fitAction }
            QQC2.MenuSeparator {}
            QQC2.MenuItem { action: pagesAction }
            QQC2.MenuItem { action: settingsAction }
        }
    }

    header: Item {
        implicitHeight: 48
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.spacing.m
            anchors.rightMargin: Tokens.spacing.m
            spacing: Tokens.spacing.xs
            ToolbarButton {
                icon.name: "go-previous"
                tip: i18nc("@info:tooltip", "Previous file")
                enabled: preview.folderIndex > 0
                onClicked: preview.previous()
            }
            ToolbarButton {
                icon.name: "go-next"
                tip: i18nc("@info:tooltip", "Next file")
                enabled: preview.folderIndex >= 0 && preview.folderIndex + 1 < preview.folderCount
                onClicked: preview.next()
            }
            QQC2.Label {
                Layout.fillWidth: true
                text: preview.folderCount > 1 ? i18nc("@info file 3 of 12", "%1 of %2", preview.folderIndex + 1, preview.folderCount) : ""
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
            }
            ToolbarButton { icon.name: "zoom-out"; tip: i18nc("@info:tooltip", "Zoom out"); onClicked: window.zoomBy(0.8) }
            ToolbarButton { icon.name: "zoom-in"; tip: i18nc("@info:tooltip", "Zoom in"); onClicked: window.zoomBy(1.25) }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 20; Layout.leftMargin: Tokens.spacing.xs; Layout.rightMargin: Tokens.spacing.xs; color: Tokens.color.separator }
            // Images.
            ToolbarButton { visible: window.isImage; icon.name: "object-rotate-left"; tip: i18nc("@info:tooltip", "Rotate left"); onClicked: preview.rotate(false) }
            ToolbarButton { visible: window.isImage; icon.name: "object-rotate-right"; tip: i18nc("@info:tooltip", "Rotate right"); onClicked: preview.rotate(true) }
            ToolbarButton { visible: window.isImage; icon.name: "transform-crop"; tip: i18nc("@info:tooltip", "Crop"); checkable: true; checked: window.tool === "crop"; onClicked: window.setTool("crop") }
            ToolbarButton { visible: window.isImage; icon.name: "transform-scale"; tip: i18nc("@info:tooltip", "Resize"); onClicked: resizeDialog.open() }
            // PDFs.
            ToolbarButton { visible: window.isPdf; icon.name: "view-pages-overview"; tip: i18nc("@info:tooltip", "Pages"); checkable: true; checked: sidebar.visible; onClicked: sidebar.visible = !sidebar.visible }
            ToolbarButton { visible: window.isPdf; icon.name: "draw-highlight"; tip: i18nc("@info:tooltip", "Highlight"); checkable: true; checked: window.tool === "highlight"; onClicked: window.setTool("highlight") }
            ToolbarButton { visible: window.isPdf; icon.name: "draw-text"; tip: i18nc("@info:tooltip", "Add text"); checkable: true; checked: window.tool === "text"; onClicked: window.setTool("text") }
            ToolbarButton { visible: window.isPdf; icon.name: "document-sign"; tip: i18nc("@info:tooltip", "Sign"); checkable: true; checked: window.tool === "signature"; onClicked: window.tool === "signature" ? window.tool = "none" : signatureDialog.open() }
            ToolbarButton { visible: window.isPdf; icon.name: "list-add"; tip: i18nc("@info:tooltip", "Add the pages of another PDF"); onClicked: insertDialog.open() }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 20; Layout.leftMargin: Tokens.spacing.xs; Layout.rightMargin: Tokens.spacing.xs; color: Tokens.color.separator }
            ToolbarButton { icon.name: "document-export"; tip: i18nc("@info:tooltip", "Export"); enabled: preview.kind.length > 0; onClicked: exportDialog.open() }
            QQC2.Button { text: i18nc("@action:button", "Save"); enabled: preview.modified; highlighted: preview.modified; onClicked: preview.save() }
        }
    }

    Kirigami.InlineMessage {
        id: errorBanner
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: Kirigami.Units.largeSpacing }
        z: 10
        type: Kirigami.MessageType.Error
        text: preview.error
        visible: preview.error.length > 0
        showCloseButton: true
    }

    // Hint for the active tool.
    QQC2.Label {
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: Kirigami.Units.largeSpacing }
        z: 10
        visible: window.tool !== "none"
        padding: Kirigami.Units.smallSpacing * 2
        background: Rectangle { radius: height / 2; color: Qt.alpha(Tokens.color.background, 0.92); border.color: Tokens.color.separator }
        color: Tokens.color.text
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.body
        text: window.tool === "crop" ? i18nc("@info", "Drag over the part to keep, then choose Crop. Esc cancels.")
            : window.tool === "highlight" ? i18nc("@info", "Drag over the text to highlight. Esc stops.")
            : window.tool === "text" ? i18nc("@info", "Click where the text goes. Esc stops.")
            : i18nc("@info", "Drag where the signature goes. Esc stops.")
    }

    // The picture or the pages on an opaque ground; the sidebar is glass.
    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: sidebar.visible && preview.kind.length > 0 ? sidebar.width : 0
        color: Tokens.color.background
    }

    Item {
        anchors.fill: parent

        Placeholder {
            anchors.centerIn: parent
            visible: preview.kind.length === 0
            onOpenRequested: openDialog.open()
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0
            visible: preview.kind.length > 0

            PageSidebar {
                id: sidebar
                Layout.fillHeight: true
                Layout.preferredWidth: 180
                visible: window.isPdf
            }

            ImageView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: window.isImage
                zoom: window.zoom
                fit: window.fit
                tool: window.tool
                onCropped: window.tool = "none"
            }

            PdfView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: window.isPdf
                zoom: window.zoom
                fit: window.fit
                tool: window.tool
                signature: window.signature
                onSigned: window.tool = "none"
            }
        }
    }

    FileDialog {
        id: openDialog
        nameFilters: [i18nc("@item:inlistbox", "Images and PDFs (*.png *.jpg *.jpeg *.webp *.gif *.bmp *.tiff *.tif *.heic *.avif *.pdf)")]
        onAccepted: preview.open(selectedFile)
    }
    FileDialog {
        id: insertDialog
        nameFilters: [i18nc("@item:inlistbox", "PDF documents (*.pdf)")]
        onAccepted: preview.insertPdf(selectedFile)
    }
    ExportDialog { id: exportDialog }
    ResizeDialog { id: resizeDialog }
    SignatureDialog {
        id: signatureDialog
        onSigned: function(strokes) {
            window.signature = strokes;
            window.tool = "signature";
        }
    }
    QQC2.Dialog {
        id: settingsDialog
        title: i18nc("@title:window", "Preview Settings")
        anchors.centerIn: parent
        width: Math.min(window.width - 48, 460)
        modal: true
        standardButtons: QQC2.Dialog.Close
        contentItem: ColumnLayout {
            QQC2.CheckBox {
                text: i18nc("@option:check", "Show pictures at their real size when they fit")
                checked: !window.fit
                onToggled: { window.fit = !checked; window.zoom = 1; }
            }
        }
    }
}
