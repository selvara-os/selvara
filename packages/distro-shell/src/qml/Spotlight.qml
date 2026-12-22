/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// Search (docs/brief.md 5.4): a pill-shaped search bar and a separate
// results panel below it, over KRunner. With nothing typed the panel shows
// every application in the shared grid; typing filters that grid and lists
// the other results (files, settings, calculations) below it (ADR-0220). Modes: all results, Applications
// (the shared grid), Files (Baloo) and Actions, plus Ask once it is set up
// in Settings (ADR-0156), switched with Ctrl+1..4 or with the chips at the
// end of the bar.
ShellPopup {
    id: spotlight

    property string mode: ""
    readonly property var modeNames: ({
        applications: i18nc("@item search mode", "Applications"),
        files: i18nc("@item search mode", "Files"),
        actions: i18nc("@item search mode", "Actions"),
        ask: i18nc("@item search mode", "Ask"),
    })
    readonly property string query: field.text
    readonly property var results: mode === "files" ? fileResults : mode === "actions" ? actionResults : shownResults
    readonly property bool querying: mode === "files" ? fileResults.querying : mode === "actions" ? actionResults.querying : allResults.querying
    readonly property var askClient: ShellAskClient
    readonly property bool askAvailable: askClient !== null && askClient.enabled
    readonly property bool asking: askAvailable && mode === "ask"
    readonly property bool showResults: asking ? (spotlight.askClient.busy || spotlight.askClient.answer.length > 0 || spotlight.askClient.error.length > 0 || askDisclosure)
                                               : (query.length > 0 || mode === "applications" || mode === "")
    // The application grid with nothing typed, in the default mode too.
    readonly property bool fullGrid: mode === "applications" || (mode === "" && appFilter.length === 0 && !answerShown)
    // A sum, a conversion, a date or a clock worked out from what is typed,
    // shown first and what Return copies until the arrows leave it.
    readonly property var answers: SpotlightEngine.answers
    readonly property bool answerShown: (mode === "" || mode === "actions") && answers.valid
    property bool answerLeft: false
    readonly property bool answerChosen: answerShown && !answerLeft && !listChosen
    // Typing in the default mode: the matching applications above the list.
    readonly property bool appRow: mode === "" && appFilter.length > 0 && AppsModel.count > 0
    // The user moved into the list with the arrow keys.
    property bool listChosen: false
    // Ask mode before the user accepted what it sends where (docs/brief.md 3.2).
    property bool askDisclosure: false
    // The results panel stops above the bottom of the screen.
    readonly property int resultsMaxHeight: Math.min(Tokens.size.spotlightResultsHeight,
        screenHeight - panelY - Tokens.size.spotlightBarHeight - Tokens.size.panelGap - Tokens.spacing.xxl)

    // Applications show the names the launcher shows (ADR-0159); the
    // services runner gives them an applications: URL.
    function resultDesktopId(result) {
        const urls = result.urls || [];
        return urls.length > 0 ? AppsModel.desktopIdForUrl(urls[0]) : "";
    }

    function resultName(result) {
        const desktopId = resultDesktopId(result);
        return desktopId.length > 0 ? AppsModel.appName(desktopId, result.display) : result.display;
    }

    // An application result shows the icon the launcher and the dock show.
    function resultIcon(result) {
        const desktopId = resultDesktopId(result);
        return desktopId.length > 0 ? AppsModel.appIcon(desktopId, "") || result.decoration : result.decoration;
    }

    // The file or folder of a result on this computer, or null.
    function resultFile(result) {
        const urls = result.urls || [];
        return urls.length > 0 && String(urls[0]).startsWith("file:") ? urls[0] : null;
    }

    // The right-click menu of a result in the list: an application's, or a
    // file's; other results (settings pages, calculations) have none. At a
    // point of the row, or at its middle for the keyboard.
    function openResultMenu(item, result, position) {
        const desktopId = resultDesktopId(result);
        const file = resultFile(result);
        let menu = null;
        if (desktopId.length > 0)
            menu = appResultMenuComponent.createObject(item, { parent: item, desktopId: desktopId });
        else if (file !== null)
            menu = fileResultMenuComponent.createObject(item, { parent: item, file: file });
        else
            return;
        menu.launched.connect(spotlight.close);
        menu.closed.connect(() => Qt.callLater(menu.destroy));
        menu.openAt(position);
    }
    Component {
        id: appResultMenuComponent
        AppMenu {}
    }
    Component {
        id: fileResultMenuComponent
        FileResultMenu {}
    }

    // The Menu key or Shift+F10 in the search field: the menu of what Return
    // would act on.
    function openCurrentMenu() {
        if (asking || answerChosen)
            return;
        if (fullGrid) {
            appGrid.openCurrentMenu();
        } else if (appRow && (!listChosen || list.count === 0)) {
            const item = appMatches.currentItem || appMatches.itemAtIndex(0);
            if (item)
                item.openMenu();
        } else if (list.currentItem) {
            list.currentItem.openMenu();
        }
    }

    function setMode(newMode) {
        if (newMode === "ask" && !spotlight.askAvailable)
            return;
        mode = mode === newMode ? "" : newMode;
        list.currentIndex = 0;
        spotlight.askClient?.cancel();
        spotlight.askClient?.clear();
        askDisclosure = mode === "ask" && !spotlight.askClient.disclosureAccepted;
    }

    function runCurrent() {
        if (asking) {
            if (!spotlight.askClient.disclosureAccepted) {
                askDisclosure = true;
            } else if (query.trim().length > 0) {
                spotlight.askClient.ask(query);
            }
            return;
        }
        if (answerChosen) {
            answerCard.copy(answerCard.selected);
            return;
        }
        if (fullGrid) {
            appGrid.launchCurrent();
            return;
        }
        if (appRow && (!listChosen || list.count === 0)) {
            const item = appMatches.currentItem || appMatches.itemAtIndex(0);
            if (item) {
                AppsModel.launch(item.desktopId);
                close();
            }
            return;
        }
        // Settings pages open in @DISTRO_BRAND@ Settings, not in KDE's System
        // Settings, which the runner would start (ADR-0167).
        const current = list.currentItem;
        const urls = current && current.model ? (current.model.urls || []) : [];
        if (urls.length > 0 && String(urls[0]).startsWith("applications://kcm")) {
            SessionControl.openSettings(String(urls[0]).slice("applications://".length));
            close();
            return;
        }
        if (list.count > 0 && results.run(results.index(Math.max(0, list.currentIndex), 0))) {
            close();
        }
    }

    title: i18nc("@title:window", "Search")
    panelBackground: false
    // The grid of applications may be taller than a list of results: room
    // for the categories, the favorites and whole rows under them.
    readonly property int gridMaxHeight: Math.min(660,
        screenHeight - panelY - Tokens.size.spotlightBarHeight - Tokens.size.panelGap - Tokens.spacing.xxl)
    panelWidth: Math.min(screenWidth - Tokens.spacing.xxl * 2, Tokens.size.spotlightWidth)
    panelHeight: bar.height + (showResults ? Tokens.size.panelGap + resultsPanel.height : 0)
    panelX: (screenWidth - panelWidth) / 2
    panelY: Math.round(screenHeight * 0.2)
    // The bar and the tallest results panel: the surface keeps its size
    // while results come and go.
    reservedHeight: bar.height + Tokens.size.panelGap + Math.max(resultsMaxHeight, gridMaxHeight)

    // Opens with a text already typed (the search field of the taskbar's
    // App menu hands over what was typed there).
    property string pendingText: ""
    function openWith(text) {
        if (opened) {
            field.text = text;
            field.cursorPosition = text.length;
            return;
        }
        pendingText = text;
        open();
    }

    onOpenedChanged: {
        if (opened) {
            mode = "";
            askDisclosure = false;
            spotlight.askClient?.cancel();
            spotlight.askClient?.clear();
            AppsModel.filterCategory = "";
            field.text = pendingText;
            field.cursorPosition = pendingText.length;
            pendingText = "";
            listChosen = false;
            answerLeft = false;
            answerCard.selected = -1;
            field.forceActiveFocus();
            Qt.callLater(() => appGrid.arrive());
        }
    }

    ResultsModel {
        id: allResults
        queryString: spotlight.mode === "" ? spotlight.query : ""
        limit: 30
    }

    // The same applications as the launcher (ADR-0159).
    SpotlightFilter {
        id: shownResults
        sourceModel: allResults
        apps: AppsModel
        excludeApplications: true
        hideCalculations: spotlight.answerShown
    }

    ResultsModel {
        id: fileResults
        singleRunner: SpotlightEngine.filesRunner
        queryString: spotlight.mode === "files" ? spotlight.query : ""
        limit: 30
    }

    ResultsModel {
        id: actionResults
        runnerManager: SpotlightEngine.actionsManager
        queryString: spotlight.mode === "actions" ? spotlight.query : ""
        limit: 30
    }

    // The grid of applications filters a moment after the last key: the
    // typed letter shows in the next frame, and the grid's new tiles come
    // in the frames after (keypress to frame within budget, ADR-0307).
    property string appFilter: ""
    onQueryChanged: query.length === 0 ? (appFilterDelay.stop(), appFilter = "") : appFilterDelay.restart()
    Timer {
        id: appFilterDelay
        interval: 60
        onTriggered: spotlight.appFilter = spotlight.query
    }
    Binding {
        target: AppsModel
        property: "filterText"
        value: spotlight.appFilter
        when: spotlight.mode === "applications" || spotlight.mode === ""
    }

    Binding {
        target: spotlight.answers
        property: "query"
        value: spotlight.opened && (spotlight.mode === "" || spotlight.mode === "actions") ? spotlight.query : ""
    }

    // The search bar.
    GlassBackground {
        id: bar

        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false

        width: parent.width
        height: Tokens.size.spotlightBarHeight
        radius: Tokens.radius.pill
        color: Tokens.color.panel

        // A line of the accent around the bar, stronger while typing.
        Rectangle {
            anchors.fill: parent
            radius: Tokens.radius.pill
            color: "transparent"
            border.width: 1.5
            border.color: Tokens.color.accent
            opacity: field.text.length > 0 ? 0.75 : 0.28
            Behavior on opacity {
                NumberAnimation { duration: Motion.reduced ? 0 : 200 }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.spacing.xl
            anchors.rightMargin: Tokens.spacing.xl
            spacing: Tokens.spacing.m

            // The magnifier takes the accent once something is typed, with
            // a small bounce.
            Kirigami.Icon {
                id: magnifier
                Layout.preferredWidth: Tokens.size.icon
                Layout.preferredHeight: Tokens.size.icon
                source: "search-symbolic"
                isMask: true
                readonly property bool typing: field.text.length > 0
                color: typing ? Tokens.color.accent : Tokens.color.textSecondary
                Behavior on color {
                    ColorAnimation { duration: Tokens.motion.fast }
                }
                onTypingChanged: if (typing && !Motion.reduced) bounce.restart()
                SequentialAnimation {
                    id: bounce
                    NumberAnimation { target: magnifier; property: "scale"; to: 1.28; duration: 110; easing.type: Easing.OutQuad }
                    NumberAnimation { target: magnifier; property: "scale"; to: 1; duration: 220; easing.type: Easing.OutBack }
                }
            }

            QQC2.TextField {
                id: field

                Layout.fillWidth: true
                background: null
                color: Tokens.color.text
                placeholderTextColor: Tokens.color.textSecondary
                font.family: Tokens.font.displayFamily
                font.pixelSize: Tokens.font.title
                // "Search or Ask" only once Ask is set up (docs/brief.md 5.4).
                placeholderText: spotlight.asking ? i18nc("@info:placeholder", "Ask anything")
                    : spotlight.askAvailable ? i18nc("@info:placeholder", "Search or Ask")
                    : i18nc("@info:placeholder", "Search anything")
                Accessible.name: i18nc("@info:whatsthis", "Search")

                // Text cursor with a soft warm glow.
                cursorDelegate: Item {
                    width: Tokens.spacing.xxs
                    visible: field.cursorVisible

                    Rectangle {
                        anchors.centerIn: parent
                        width: Tokens.spacing.m
                        height: parent.height + Tokens.spacing.s
                        radius: Tokens.radius.s
                        color: Tokens.color.cursorGlow
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Tokens.color.cursor
                    }
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                        spotlight.openCurrentMenu();
                        event.accepted = true;
                    } else if (event.modifiers & Qt.ControlModifier) {
                        const modes = { [Qt.Key_1]: "applications", [Qt.Key_2]: "files", [Qt.Key_3]: "actions" };
                        if (spotlight.askAvailable)
                            modes[Qt.Key_4] = "ask";
                        if (modes[event.key] !== undefined) {
                            spotlight.setMode(modes[event.key]);
                            event.accepted = true;
                        }
                    } else if (event.key === Qt.Key_Backspace && text.length === 0 && spotlight.mode.length > 0) {
                        spotlight.mode = "";
                        event.accepted = true;
                    }
                }
                Keys.onDownPressed: {
                    if (spotlight.answerChosen) {
                        if (spotlight.appRow || list.count > 0) {
                            spotlight.answerLeft = true;
                            spotlight.listChosen = !spotlight.appRow;
                            list.currentIndex = 0;
                        }
                    } else if (spotlight.fullGrid) {
                        appGrid.grid.forceActiveFocus();
                    } else if (spotlight.appRow && !spotlight.listChosen) {
                        spotlight.listChosen = true;
                        list.currentIndex = 0;
                    } else {
                        list.incrementCurrentIndex();
                    }
                }
                Keys.onUpPressed: {
                    const atTop = spotlight.appRow ? !spotlight.listChosen : list.currentIndex <= 0;
                    if (spotlight.answerShown && atTop) {
                        spotlight.answerLeft = false;
                        spotlight.listChosen = false;
                    } else if (spotlight.appRow && list.currentIndex <= 0) {
                        spotlight.listChosen = false;
                    } else {
                        list.decrementCurrentIndex();
                    }
                }
                Keys.onLeftPressed: event => {
                    if (spotlight.answerChosen && answerCard.selected >= 0) {
                        answerCard.selected--;
                    } else if (!spotlight.answerChosen && spotlight.appRow && !spotlight.listChosen && cursorPosition === length) {
                        appMatches.moveCurrentIndexLeft();
                    } else {
                        event.accepted = false;
                    }
                }
                Keys.onRightPressed: event => {
                    if (spotlight.answerChosen && cursorPosition === length && spotlight.answers.alternatives.length > 0) {
                        answerCard.selected = Math.min(answerCard.selected + 1, spotlight.answers.alternatives.length - 1);
                    } else if (!spotlight.answerChosen && spotlight.appRow && !spotlight.listChosen && cursorPosition === length) {
                        appMatches.moveCurrentIndexRight();
                    } else {
                        event.accepted = false;
                    }
                }
                Keys.onReturnPressed: spotlight.runCurrent()
                Keys.onEnterPressed: spotlight.runCurrent()
                onTextChanged: {
                    list.currentIndex = 0;
                    appMatches.currentIndex = 0;
                    spotlight.listChosen = false;
                    spotlight.answerLeft = false;
                    answerCard.selected = -1;
                }
            }

            // The modes, always in view (Nightly 4, item 53): a click or
            // Ctrl+1 to 4; Ask only once it is set up. The chip of the
            // mode that is on is filled.
            Row {
                spacing: Tokens.spacing.xs
                Accessible.role: Accessible.RadioButton
                Accessible.name: i18nc("@title search modes", "Search modes")
                Repeater {
                    model: spotlight.askAvailable ? ["applications", "files", "actions", "ask"] : ["applications", "files", "actions"]
                    delegate: Rectangle {
                        id: modeChip
                        required property string modelData
                        readonly property bool on: spotlight.mode === modelData
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: chipLabel.implicitWidth + Tokens.spacing.l * 2
                        implicitHeight: chipLabel.implicitHeight + Tokens.spacing.xs * 2
                        width: implicitWidth
                        height: implicitHeight
                        radius: Tokens.radius.pill
                        color: on ? Tokens.color.controlPressed : chipHover.hovered ? Tokens.color.controlHover : "transparent"
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: spotlight.modeNames[modelData]
                        Accessible.checked: on
                        Accessible.onPressAction: spotlight.setMode(modelData)
                        HoverHandler {
                            id: chipHover
                        }
                        TapHandler {
                            onTapped: {
                                spotlight.setMode(modeChip.modelData);
                                field.forceActiveFocus();
                            }
                        }
                        Text {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: spotlight.modeNames[modeChip.modelData]
                            textFormat: Text.PlainText
                            color: modeChip.on ? Tokens.color.text : Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                            font.weight: modeChip.on ? Tokens.font.semibold : Tokens.font.medium
                        }
                    }
                }
            }
        }
    }

    // The results panel, a separate surface under the bar.
    GlassBackground {
        id: resultsPanel

        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false

        visible: spotlight.showResults
        y: bar.height + Tokens.size.panelGap
        width: parent.width
        height: spotlight.asking ? Math.min(spotlight.resultsMaxHeight, (askPane.item?.contentHeight ?? 0) + Tokens.spacing.l * 2)
            : spotlight.fullGrid ? Math.min(spotlight.gridMaxHeight, appGrid.fittedHeight + Tokens.spacing.l * 2)
            : Math.min(spotlight.resultsMaxHeight, Math.max(Tokens.size.spotlightRowHeight + Tokens.spacing.s * 2,
                (spotlight.answerShown ? answerCard.targetRoom + Tokens.spacing.s : 0) + appMatchesArea.height + list.contentHeight + Tokens.spacing.s * 2))
        radius: Tokens.radius.panel
        color: Tokens.color.panel
        // The panel grows and shrinks to what it shows.
        Behavior on height {
            enabled: spotlight.opened && !Motion.reduced
            NumberAnimation {
                duration: 220
                easing.type: Easing.OutCubic
            }
        }
        clip: true

        // Ask mode: the disclosure before first use, then the answer as it
        // arrives.
        Loader {
            id: askPane
            anchors.fill: parent
            anchors.margins: Tokens.spacing.l
            active: spotlight.asking
            sourceComponent: Flickable {
                id: askView
                clip: true
                contentWidth: width
                contentHeight: askColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

                ColumnLayout {
                    id: askColumn
                    width: askView.width
                    spacing: Tokens.spacing.m

                    Text {
                        Layout.fillWidth: true
                        visible: spotlight.askDisclosure
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.body
                        text: i18nc("@info %1 is the provider's host name", "Ask sends what you type here to %1, the provider you set up in Settings. @DISTRO_NAME@ collects nothing, but the provider receives every question you ask.", spotlight.askClient.providerHost)
                    }
                    QQC2.Button {
                        visible: spotlight.askDisclosure
                        text: i18nc("@action:button", "I Understand")
                        onClicked: {
                            spotlight.askClient.disclosureAccepted = true;
                            spotlight.askDisclosure = false;
                            field.forceActiveFocus();
                        }
                    }
                    QQC2.BusyIndicator {
                        visible: spotlight.askClient.busy && spotlight.askClient.answer.length === 0
                        running: visible
                        Layout.alignment: Qt.AlignHCenter
                    }
                    QQC2.TextArea {
                        Layout.fillWidth: true
                        visible: spotlight.askClient.answer.length > 0
                        readOnly: true
                        selectByMouse: true
                        wrapMode: Text.WordWrap
                        textFormat: TextEdit.PlainText
                        background: null
                        padding: 0
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.body
                        text: spotlight.askClient.answer
                        Accessible.name: i18nc("@info:whatsthis", "Answer")
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: spotlight.askClient.error.length > 0
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.body
                        text: spotlight.askClient.error
                        Accessible.role: Accessible.AlertMessage
                        Accessible.name: text
                    }
                }
            }
        }

        AppGrid {
            id: appGrid
            x: Tokens.spacing.l
            y: Tokens.spacing.l
            width: parent.width - Tokens.spacing.l * 2
            height: fittedHeight
            roomHeight: spotlight.gridMaxHeight - Tokens.spacing.l * 2
            cellSize: 116
            iconSize: 60
            visible: spotlight.fullGrid
            appsModel: AppsModel
            onLaunched: spotlight.close()
            onDraggingChanged: spotlight.draggingOut = dragging
        }

        Text {
            anchors.centerIn: parent
            visible: !spotlight.asking && !spotlight.fullGrid && !spotlight.appRow && !spotlight.answerShown && list.count === 0 && spotlight.query.length > 0 && !spotlight.querying
            text: i18nc("@info", "No results")
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.body
        }

        SpotlightAnswerCard {
            id: answerCard
            x: Tokens.spacing.s
            y: Tokens.spacing.s
            width: parent.width - Tokens.spacing.s * 2
            answers: spotlight.answers
            shown: spotlight.answerShown && !spotlight.asking
            current: spotlight.answerChosen
            onUsed: field.forceActiveFocus()
        }
        // Where the other results start, under the card.
        readonly property real answerSpace: answerCard.room > 0 ? answerCard.room + Tokens.spacing.s : 0

        // The applications that match what is typed, at most two rows.
        Item {
            id: appMatchesArea
            x: Tokens.spacing.s
            y: Tokens.spacing.s + resultsPanel.answerSpace
            width: parent.width - Tokens.spacing.s * 2
            visible: spotlight.appRow
            height: visible ? Math.min(2, Math.ceil(appMatches.count / appMatches.columns)) * appMatches.cellHeight : 0

            GridView {
                id: appMatches
                readonly property int columns: Math.max(1, Math.floor(width / Tokens.size.appGridCell))
                anchors.fill: parent
                clip: true
                interactive: contentHeight > height
                cellWidth: Math.floor(width / columns)
                cellHeight: Tokens.size.appGridCell
                model: spotlight.appRow ? AppsModel : null
                highlightMoveDuration: 0
                boundsBehavior: Flickable.StopAtBounds
                Accessible.role: Accessible.List
                Accessible.name: i18nc("@title the applications that match the search", "Matching Applications")

                delegate: AppTile {
                    required property var model
                    required property int index
                    width: appMatches.cellWidth
                    height: appMatches.cellHeight
                    name: model.name
                    iconName: model.iconName
                    desktopId: model.desktopId
                    current: !spotlight.listChosen && !spotlight.answerChosen && GridView.isCurrentItem
                    onLaunchedFromMenu: spotlight.close()
                    onDraggingChanged: spotlight.draggingOut = dragging
                    onActivated: {
                        AppsModel.launch(desktopId);
                        spotlight.close();
                    }
                }
            }
        }

        ListView {
            id: list

            // Rows reach close to the edge, as in macOS; their content is
            // inset by the row padding.
            anchors.fill: parent
            anchors.margins: Tokens.spacing.s
            anchors.topMargin: Tokens.spacing.s + resultsPanel.answerSpace + appMatchesArea.height
            visible: !spotlight.asking && !spotlight.fullGrid
            clip: true
            model: spotlight.results
            // Down and Up keep the chosen row in view: the view glides by the
            // few pixels that bring it back (the chosen row's own highlight
            // is drawn here, so the view does not follow it by itself).
            onCurrentIndexChanged: Qt.callLater(list.keepCurrentInView)
            function keepCurrentInView() {
                const row = list.currentItem;
                if (!row || list.currentIndex < 0)
                    return;
                const margin = Tokens.spacing.s;
                let target = list.contentY;
                if (list.currentIndex === 0)
                    target = list.originY;
                else if (row.y < list.contentY + margin)
                    target = row.y - margin;
                else if (row.y + row.height > list.contentY + list.height - margin)
                    target = row.y + row.height - list.height + margin;
                else
                    return;
                target = Math.max(list.originY, Math.min(target, list.originY + list.contentHeight - list.height));
                keepAnimation.stop();
                keepAnimation.to = target;
                keepAnimation.duration = Motion.reduced ? 0 : 140;
                keepAnimation.start();
            }
            NumberAnimation {
                id: keepAnimation
                target: list
                property: "contentY"
                easing.type: Easing.OutCubic
            }
            // The chosen row's tint glides from row to row.
            highlightFollowsCurrentItem: false
            highlight: Rectangle {
                readonly property Item chosen: list.currentItem
                visible: chosen !== null && chosen.current === true
                y: chosen ? chosen.y : 0
                width: list.width
                height: Tokens.size.spotlightRowHeight
                radius: Tokens.radius.row
                color: Tokens.color.selectionTint
                Rectangle {
                    width: 3
                    height: parent.height - Tokens.spacing.m * 2
                    anchors.verticalCenter: parent.verticalCenter
                    radius: width / 2
                    color: Tokens.color.accent
                }
                Behavior on y {
                    enabled: !Motion.reduced && spotlight.listChosen
                    NumberAnimation {
                        duration: 140
                        easing.type: Easing.OutCubic
                    }
                }
            }
            boundsBehavior: Flickable.StopAtBounds
            Accessible.role: Accessible.List
            Accessible.name: i18nc("@title", "Results")

            section.property: "category"
            section.delegate: Text {
                required property string section
                width: list.width
                leftPadding: Tokens.spacing.m
                topPadding: Tokens.spacing.s
                bottomPadding: Tokens.spacing.xs
                // KDE's runner calls its group "System Settings"; the pages
                // open in @DISTRO_BRAND@ Settings (ADR-0167).
                text: section === i18nd("systemsettings", "System Settings") ? i18nc("@title:group search results", "Settings") : section
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.caption
                font.weight: Tokens.font.medium
            }

            delegate: Rectangle {
                id: row

                required property int index
                required property var model
                readonly property bool current: ListView.isCurrentItem && !spotlight.answerChosen && (!spotlight.appRow || spotlight.listChosen)

                width: list.width
                height: Tokens.size.spotlightRowHeight
                radius: Tokens.radius.row
                // The chosen row: the tint of the accent under normal text
                // (6.3), not a bar of full colour.
                color: !current && rowHover.hovered ? Tokens.color.controlHover : "transparent"

                Accessible.role: Accessible.ListItem
                Accessible.name: spotlight.resultName(model)

                // The row becomes the chosen one, so the menu's row shows.
                function openMenu(position) {
                    list.currentIndex = row.index;
                    spotlight.listChosen = true;
                    spotlight.openResultMenu(row, row.model, position);
                }

                HoverHandler {
                    id: rowHover
                }
                TapHandler {
                    onTapped: {
                        list.currentIndex = row.index;
                        spotlight.listChosen = true;
                        spotlight.runCurrent();
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: eventPoint => row.openMenu(eventPoint.position)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.spacing.m
                    anchors.rightMargin: Tokens.spacing.m
                    spacing: Tokens.spacing.m

                    // A page of Settings: its monochrome symbol, in the text
                    // colour; everything else: the full-colour icon.
                    readonly property var icon: spotlight.resultIcon(row.model)
                    readonly property bool symbolic: typeof icon === "string" && icon.endsWith("-symbolic")
                    AsyncIcon {
                        visible: !parent.symbolic
                        Layout.preferredWidth: Tokens.size.iconMedium
                        Layout.preferredHeight: Tokens.size.iconMedium
                        source: spotlight.resultIcon(row.model)
                    }
                    Kirigami.Icon {
                        visible: parent.symbolic
                        Layout.preferredWidth: Tokens.size.iconMedium
                        Layout.preferredHeight: Tokens.size.iconMedium
                        source: parent.symbolic ? parent.icon : ""
                        isMask: true
                        color: Tokens.color.text
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.xxs
                        Text {
                            Layout.fillWidth: true
                            text: spotlight.resultName(row.model)
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                            font.weight: Tokens.font.medium
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: row.model.subtext || ""
                            elide: Text.ElideMiddle
                            textFormat: Text.PlainText
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.caption
                        }
                    }
                }
            }
        }
    }
}
