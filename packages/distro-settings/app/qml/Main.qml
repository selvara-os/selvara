// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Effects

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import SettingsPrivate

// @DISTRO_NAME@ Settings (ADR-0167, ADR-0982): the home page and twelve
// sections in an opaque sidebar with a search field on top; beside it the
// section's title, its pages as tabs and the page itself, and for the KDE
// pages that need it an Apply bar at the bottom.
QQC2.ApplicationWindow {
    id: window

    // Right-to-left languages mirror the layout (docs/beta1-spec.md 15).
    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    title: page.name.length > 0 ? page.name : i18nc("@title:window", "Settings")
    // Tall enough for most of a page on the screen it opens on (the
    // dock and the top bar take about 120 pixels), never taller than a
    // page needs; a longer page shows a fade at the bottom edge.
    width: 1040
    height: Math.max(minimumHeight, Math.min(880, Screen.desktopAvailableHeight - 120))
    minimumWidth: 780
    minimumHeight: 520
    visible: true
    color: Tokens.color.background
    background: null

    // The page on show: its id, name, and loaded module (null for a page
    // written with widgets, which opens in its own window).
    QtObject {
        id: page
        property string id: ""
        property string name: ""
        property var module: null
        // The section it is in: its id, title and the pages shown as tabs.
        property var section: null
        // Opened from another page and not one of the tabs.
        property bool aside: false
        readonly property var tabs: section ? section.pages.filter(entry => !entry.hidden) : []
        // Another page arrives: its name, then its content. The first
        // page of the window is simply there.
        property string shownId: ""
        onIdChanged: {
            if (shownId.length > 0 && id.length > 0) {
                nameEntrance.play();
                pageEntrance.play();
            }
            shownId = id;
        }
    }
    Entrance {
        id: nameEntrance
        shift: Tokens.spacing.s
    }
    Entrance {
        id: pageEntrance
        order: 2
        shift: Tokens.spacing.s
    }

    // The page last open in each section: coming back to a section goes on
    // where it was left.
    property var lastPages: ({})

    function openSection(section) {
        const pages = section.pages.filter(entry => !entry.hidden);
        const last = pages.find(entry => entry.id === lastPages[section.id]);
        // A page in a window of its own is not a place to come back to.
        const first = last ?? pages.find(entry => !entry.widgets) ?? pages[0];
        if (first)
            open(first.id);
    }

    function openHome() {
        page.section = null;
        page.aside = false;
        page.module = null;
        page.name = i18nc("@title settings page, the first one", "Home");
        page.id = "home";
        stack.clear();
        stack.push(homePage);
    }

    function open(id) {
        if (id === "home") {
            openHome();
            return;
        }
        for (const section of Backend.sections) {
            for (const entry of section.pages) {
                if (entry.id !== id)
                    continue;
                if (id === "kcm_networkmanagement") {
                    page.section = section;
                    page.aside = false;
                    lastPages[section.id] = id;
                    page.name = entry.name;
                    page.module = null;
                    page.id = id;
                    stack.clear();
                    stack.push(networkPage);
                    return;
                }
                if (entry.widgets) {
                    Backend.openWidgetPage(id);
                    return;
                }
                const module = Backend.module(id);
                if (!module)
                    return;
                page.section = section;
                page.aside = entry.hidden;
                if (!entry.hidden)
                    lastPages[section.id] = id;
                page.name = entry.name;
                page.module = module;
                page.id = id;
                stack.clear();
                stack.push(module.mainUi);
                return;
            }
        }
    }

    Component {
        id: networkPage
        NetworkPage {}
    }
    Component {
        id: homePage
        HomePage {
            onOpened: id => window.open(id)
        }
    }
    // Devices come and go: the tabs follow.
    Connections {
        target: Backend
        function onSectionsChanged() {
            if (page.section)
                page.section = Backend.sections.find(section => section.id === page.section.id) ?? null;
        }
    }

    // The window draws its first frame with the sidebar, then loads the
    // start page (ADR-0283): loading a module takes longer than drawing
    // the window, and a page asked for on the command line opens at once.
    property bool started: false
    function start() {
        if (started)
            return;
        started = true;
        if (page.id.length === 0)
            Qt.callLater(window.open, Backend.startPage);
    }
    onFrameSwapped: start()
    // Should no frame be reported, the page still comes.
    Timer {
        interval: 400
        running: true
        onTriggered: window.start()
    }

    Connections {
        target: Backend
        function onPageRequested(id) {
            window.open(id);
        }
    }

    // Sub-pages of a module: pushed by the module, removed by Back.
    Connections {
        target: page.module
        ignoreUnknownSignals: true
        function onPagePushed(item) {
            stack.push(item);
        }
        function onPageRemoved() {
            if (stack.depth > 1)
                stack.pop(null, QQC2.StackView.Immediate);
        }
    }

    Shortcut {
        sequences: [StandardKey.Find]
        onActivated: search.forceActiveFocus()
    }
    // Ctrl+Q (Cmd+Q in the macOS scheme) closes the window like its close
    // button, and Settings exits with it.
    Shortcut {
        sequences: [StandardKey.Quit]
        onActivated: window.close()
    }
    Shortcut {
        sequences: [StandardKey.Back]
        enabled: stack.depth > 1
        onActivated: page.module.pop()
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Sidebar.
        Item {
            id: sidebar
            Layout.fillHeight: true
            Layout.preferredWidth: 232

            Rectangle {
                anchors.fill: parent
                color: Tokens.color.surface1
            }
            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                width: 1
                color: Tokens.color.separator
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.m
                spacing: Tokens.spacing.m

                QQC2.TextField {
                    id: search
                    Layout.fillWidth: true
                    leftPadding: Tokens.spacing.m + Tokens.size.iconSmall + Tokens.spacing.xs
                    placeholderText: i18nc("@info:placeholder", "Search")
                    Accessible.name: i18nc("@info:whatsthis accessible name", "Search settings")
                    background: Rectangle {
                        implicitHeight: 34
                        radius: Tokens.radius.control
                        color: Tokens.color.control
                        border.width: search.activeFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                        Kirigami.Icon {
                            x: Tokens.spacing.m
                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.size.iconSmall
                            height: width
                            source: "search-symbolic"
                            isMask: true
                            color: Tokens.color.textSecondary
                        }
                    }
                    Keys.onDownPressed: nextItemInFocusChain().forceActiveFocus(Qt.TabFocusReason)
                    Keys.onEscapePressed: clear()
                    onAccepted: {
                        const first = results.firstMatch();
                        if (first.length > 0)
                            window.open(first);
                    }
                }

                // The rows keep clear of the scroll bar, which lies over
                // the right edge of the list: a row is never cut by it.
                Flickable {
                    id: list
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    // Into the sidebar's margin, where the bar goes.
                    Layout.rightMargin: -Tokens.spacing.m
                    clip: true
                    contentWidth: width
                    contentHeight: results.height
                    boundsBehavior: Flickable.StopAtBounds
                    QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

                    // A short fade at the edge where more rows lie beyond:
                    // nothing is cut hard under the search field or at the
                    // bottom (Nightly 4, item 20).
                    readonly property real fade: 20
                    // The software scene graph draws no effects: without
                    // this the whole list would be missing there.
                    layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: fadeMask
                    }
                    Item {
                        id: fadeMask
                        visible: false
                        layer.enabled: true
                        width: list.width
                        height: list.height
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0; color: list.atYBeginning ? ImageTokens.black : "transparent" }
                                GradientStop { position: Math.min(0.4, list.fade / Math.max(1, list.height)); color: ImageTokens.black }
                                GradientStop { position: Math.max(0.6, 1 - list.fade / Math.max(1, list.height)); color: ImageTokens.black }
                                GradientStop { position: 1; color: list.atYEnd ? ImageTokens.black : "transparent" }
                            }
                        }
                    }

                    Column {
                        id: results
                        width: list.width - Tokens.spacing.m
                        spacing: Tokens.spacing.hair

                        readonly property string filter: search.text.trim().toLowerCase()
                        function matches(entry) {
                            return !entry.hidden && (filter.length === 0
                                || entry.name.toLowerCase().includes(filter)
                                || entry.keywords.toLowerCase().includes(filter));
                        }
                        function firstMatch() {
                            for (const section of Backend.sections)
                                for (const entry of section.pages)
                                    if (matches(entry))
                                        return entry.id;
                            return "";
                        }

                        // Home and the sections; a search shows the pages
                        // that match instead, each with its section.
                        readonly property var rows: {
                            if (filter.length === 0) {
                                return [{ id: "home", title: i18nc("@title settings page, the first one", "Home"), detail: "", picture: "home", section: null }]
                                    .concat(Backend.sections.filter(section => section.pages.some(entry => !entry.hidden))
                                        .map(section => ({ id: section.id, title: section.title, detail: "", picture: section.id, section: section })));
                            }
                            const found = [];
                            for (const section of Backend.sections)
                                for (const entry of section.pages)
                                    if (matches(entry))
                                        found.push({ id: entry.id, title: entry.name, detail: entry.name === section.title ? "" : section.title, picture: section.id, section: null });
                            return found;
                        }

                        Repeater {
                            model: results.rows
                            delegate: QQC2.AbstractButton {
                                id: entry
                                required property var modelData
                                readonly property bool current: modelData.section ? page.section !== null && page.section.id === modelData.id : page.id === modelData.id
                                width: results.width
                                // A name too long for one line takes two
                                // (docs/beta1-spec.md 6.4: never clipped).
                                height: Math.max(Tokens.spacing.row, implicitContentHeight + Tokens.spacing.s * 2)
                                hoverEnabled: true
                                focusPolicy: Qt.StrongFocus
                                Accessible.role: Accessible.ListItem
                                Accessible.name: modelData.detail.length > 0 ? modelData.title + ", " + modelData.detail : modelData.title
                                Accessible.selected: current
                                onClicked: {
                                    if (modelData.section)
                                        window.openSection(modelData.section);
                                    else
                                        window.open(modelData.id);
                                }
                                Keys.onDownPressed: nextItemInFocusChain().forceActiveFocus(Qt.TabFocusReason)
                                Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)

                                background: Rectangle {
                                    radius: Tokens.radius.control
                                    color: entry.current ? Tokens.color.selectionTint
                                        : entry.hovered || entry.visualFocus ? Tokens.color.control : "transparent"
                                    border.width: entry.visualFocus ? 2 : 0
                                    border.color: Tokens.color.focusRing
                                }
                                contentItem: RowLayout {
                                    spacing: Tokens.spacing.m
                                    Image {
                                        Layout.leftMargin: Tokens.spacing.s
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        source: Qt.resolvedUrl("../icons/" + entry.modelData.picture + ".svg")
                                        sourceSize: Qt.size(22, 22)
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        // Plain text: "Keyboard & mouse" must
                                        // not turn "&" into a mnemonic.
                                        Text {
                                            Layout.fillWidth: true
                                            text: entry.modelData.title
                                            textFormat: Text.PlainText
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                            color: Tokens.color.text
                                            font.family: Tokens.font.family
                                            font.pixelSize: Tokens.font.label
                                            font.weight: entry.current ? Tokens.font.semibold : Tokens.font.regular
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            visible: text.length > 0
                                            text: entry.modelData.detail
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            color: Tokens.color.textSecondary
                                            font.family: Tokens.font.family
                                            font.pixelSize: Tokens.font.caption
                                        }
                                    }
                                }
                            }
                        }
                        Text {
                            width: results.width
                            visible: results.filter.length > 0 && results.firstMatch().length === 0
                            text: i18nc("@info", "No settings match “%1”.", search.text)
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.body
                            padding: Tokens.spacing.s
                        }
                    }
                }
            }
        }

        // The page, on an opaque ground.
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Tokens.color.background

            ColumnLayout {
                id: content
                anchors.fill: parent
                spacing: 0

                // The page's name, and the way back from a sub-page. It starts
                // where the page's column does (SettingsColumn centres the
                // column in the same width, ADR-0449).
                RowLayout {
                    id: header
                    readonly property real columnWidth: Math.min(Tokens.size.settingsPageWidth, content.width - Tokens.spacing.ml * 2)
                    Layout.fillWidth: true
                    // In line with the words of the rows, which stand a step in.
                    Layout.leftMargin: Math.round((content.width - columnWidth) / 2) + Tokens.spacing.l
                    Layout.rightMargin: Layout.leftMargin
                    Layout.topMargin: Tokens.spacing.xl
                    Layout.bottomMargin: tabRow.visible ? Tokens.spacing.s : Tokens.spacing.m
                    spacing: Tokens.spacing.m

                    QQC2.Button {
                        visible: stack.depth > 1
                        Layout.minimumWidth: implicitHeight
                        Layout.maximumWidth: implicitHeight
                        icon.name: "go-previous-symbolic"
                        display: QQC2.AbstractButton.IconOnly
                        text: i18nc("@action:button back to the previous page", "Back")
                        leftPadding: Tokens.spacing.s
                        rightPadding: Tokens.spacing.s
                        Accessible.name: text
                        onClicked: page.module.pop()
                    }
                    Text {
                        Layout.fillWidth: true
                        opacity: nameEntrance.opacity
                        transform: Translate {
                            y: nameEntrance.offset
                        }
                        // The tabs name the page.
                        text: page.section && !page.aside ? page.section.title : page.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.title
                        font.weight: Tokens.font.semibold
                        Accessible.role: Accessible.Heading
                        Accessible.name: text
                    }
                }

                SectionTabs {
                    id: tabRow
                    Layout.fillWidth: true
                    Layout.leftMargin: header.Layout.leftMargin
                    Layout.rightMargin: header.Layout.leftMargin
                    Layout.bottomMargin: Tokens.spacing.s
                    visible: page.tabs.length > 1 && stack.depth < 2
                    pages: page.tabs
                    currentId: page.aside ? "" : page.id
                    onChosen: id => window.open(id)
                }

                QQC2.StackView {
                    id: stack
                    // KDE's pages fill the width they get: they stand in the
                    // same column as ours.
                    readonly property bool ours: page.id === "home" || page.id === "kcm_landingpage"
                        || page.id === "kcm_networkmanagement" || page.id.startsWith("kcm_@DISTRO_ID@_")
                    Layout.leftMargin: ours ? 0 : header.Layout.leftMargin - Tokens.spacing.s
                    Layout.rightMargin: Layout.leftMargin
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    opacity: pageEntrance.opacity
                    transform: Translate {
                        y: pageEntrance.offset
                    }

                    // The page the stack shows, and the list it scrolls, if
                    // it has one (the pages of Kirigami have a flickable).
                    readonly property Flickable scrolled: currentItem && currentItem.flickable ? currentItem.flickable : null
                    readonly property bool moreBelow: scrolled !== null && scrolled.contentHeight - scrolled.contentY - scrolled.height + scrolled.bottomMargin > 2

                    // A page longer than the window fades out at the bottom
                    // edge, so a row is never cut without a hint that the
                    // page goes on (docs/beta1-spec.md 10.1). It never takes
                    // a click.
                    Rectangle {
                        objectName: "scrollHint"
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Tokens.spacing.xxxl
                        visible: opacity > 0
                        opacity: stack.moreBelow ? 1 : 0
                        enabled: false
                        gradient: Gradient {
                            GradientStop { position: 0; color: Qt.alpha(Tokens.color.background, 0) }
                            GradientStop { position: 1; color: Tokens.color.background }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: Tokens.motion.fast }
                        }
                    }
                }

                // Apply, Reset and Defaults, for the KDE pages that save on
                // request; our own pages apply every change at once.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.margins: Tokens.spacing.l
                    Layout.leftMargin: header.Layout.leftMargin
                    Layout.rightMargin: header.Layout.leftMargin
                    visible: page.module !== null && (page.module.buttons & 4) !== 0
                    spacing: Tokens.spacing.s

                    QQC2.Button {
                        visible: page.module !== null && (page.module.buttons & 2) !== 0
                        enabled: page.module !== null && !page.module.representsDefaults
                        text: i18nc("@action:button", "Defaults")
                        onClicked: Backend.restoreDefaults(page.id)
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    QQC2.Button {
                        enabled: page.module !== null && page.module.needsSave
                        text: i18nc("@action:button undo the changes not applied yet", "Reset")
                        onClicked: Backend.reset(page.id)
                    }
                    QQC2.Button {
                        enabled: page.module !== null && page.module.needsSave
                        text: i18nc("@action:button", "Apply")
                        highlighted: true
                        onClicked: Backend.apply(page.id)
                    }
                }
            }
        }
    }
}
