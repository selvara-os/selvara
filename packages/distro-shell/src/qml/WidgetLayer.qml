/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// The widgets of the desktop of one screen (Nightly 2.2; Nightly 3 Block 3
// item 5: every widget as many times as the user wants, each instance with
// its own size and its own settings), on a grid of square cells, dragged
// with the pointer, moved with the arrow keys, resized from the corner or
// with Shift and an arrow key, added from the desktop's right-click menu
// (DesktopMenu) and removed from their own. Their places, sizes and
// settings are kept per screen, by the screen's name, in the shell's
// configuration. A click that is not on a widget goes to whatever is under
// the layer (the desktop's icons); a right click on one of the icons opens
// the icon's own menu.
Item {
    id: desk

    required property string screenName
    required property var targetScreen
    // The wallpaper's picture, behind the glass.
    property Item backdrop: null
    // The desktop's icons under the layer (DesktopIcons), on the screen
    // that has them.
    property Item icons: null
    // What the taskbar takes from each side of this screen (Wallpaper.qml).
    property real topReserve: 0
    property real bottomReserve: 0
    property real leftReserve: 0
    property real rightReserve: 0

    readonly property int cell: 40
    // The space between two cards in neighbouring cells: a card is this much
    // smaller than its cells.
    readonly property int gap: Tokens.spacing.s
    readonly property int edge: Tokens.spacing.l
    readonly property int gridColumns: Math.max(1, Math.floor((width - leftReserve - rightReserve - edge * 2) / cell))
    readonly property int gridRows: Math.max(1, Math.floor((height - topReserve - bottomReserve - edge * 2) / cell))

    // The kinds, in the order of the list of widgets, with the size a new one gets and
    // the sizes it can be made: in grid cells.
    readonly property var kinds: ["worldclock", "calendar", "timer", "stopwatch", "system", "batteries",
        "disk", "photos", "calculator", "music", "visualizer", "notes", "weather"]

    function info(kind) {
        switch (kind) {
        case "worldclock":
            return { name: i18nc("@title widget name", "World Clock"), columns: 5, rows: 4, minColumns: 3, minRows: 2, maxColumns: 10, maxRows: 8 };
        case "calendar":
            return { name: i18nc("@title widget name", "Calendar"), columns: 6, rows: 8, minColumns: 5, minRows: 6, maxColumns: 10, maxRows: 12 };
        case "timer":
            return { name: i18nc("@title widget name", "Timer"), columns: 5, rows: 4, minColumns: 4, minRows: 3, maxColumns: 8, maxRows: 8 };
        case "stopwatch":
            return { name: i18nc("@title widget name", "Stopwatch"), columns: 5, rows: 4, minColumns: 4, minRows: 3, maxColumns: 8, maxRows: 8 };
        case "system":
            return { name: i18nc("@title widget name", "System Monitor"), columns: 5, rows: 5, minColumns: 4, minRows: 3, maxColumns: 10, maxRows: 10 };
        case "batteries":
            return { name: i18nc("@title widget name", "Batteries"), columns: 6, rows: 4, minColumns: 4, minRows: 3, maxColumns: 10, maxRows: 8 };
        case "disk":
            return { name: i18nc("@title widget name", "Disk Space"), columns: 6, rows: 4, minColumns: 4, minRows: 3, maxColumns: 10, maxRows: 8 };
        case "photos":
            return { name: i18nc("@title widget name", "Photos"), columns: 7, rows: 6, minColumns: 4, minRows: 3, maxColumns: 12, maxRows: 12 };
        case "calculator":
            return { name: i18nc("@title widget name", "Calculator"), columns: 5, rows: 8, minColumns: 4, minRows: 6, maxColumns: 8, maxRows: 12 };
        case "music":
            return { name: i18nc("@title widget name", "Music"), columns: 8, rows: 3, minColumns: 6, minRows: 3, maxColumns: 12, maxRows: 5 };
        case "visualizer":
            return { name: i18nc("@title widget name", "Audio Visualizer"), columns: 8, rows: 3, minColumns: 3, minRows: 2, maxColumns: 16, maxRows: 8 };
        case "notes":
            return { name: i18nc("@title widget name", "Notes"), columns: 6, rows: 5, minColumns: 3, minRows: 3, maxColumns: 12, maxRows: 12 };
        default:
            return { name: i18nc("@title widget name", "Weather"), columns: 6, rows: 3, minColumns: 4, minRows: 3, maxColumns: 8, maxRows: 5 };
        }
    }

    function cellX(column) {
        return leftReserve + edge + column * cell;
    }
    function cellY(row) {
        return topReserve + edge + row * cell;
    }

    ListModel {
        id: widgets
    }

    function countOf(kind) {
        let n = 0;
        for (let i = 0; i < widgets.count; ++i)
            if (widgets.get(i).kind === kind)
                ++n;
        return n;
    }
    // The size an instance has: its own, kept inside what the kind allows.
    function sizeOf(widget) {
        const kind = info(widget.kind);
        return { columns: Math.max(kind.minColumns, Math.min(kind.maxColumns, widget.columns > 0 ? widget.columns : kind.columns)),
            rows: Math.max(kind.minRows, Math.min(kind.maxRows, widget.rows > 0 ? widget.rows : kind.rows)) };
    }
    // Whether a block of cells is free of other widgets.
    function free(column, row, columns, rows, except) {
        if (column < 0 || row < 0 || column + columns > gridColumns || row + rows > gridRows)
            return false;
        for (let i = 0; i < widgets.count; ++i) {
            if (i === except)
                continue;
            const w = widgets.get(i);
            const size = sizeOf(w);
            if (column < w.column + size.columns && column + columns > w.column
                    && row < w.row + size.rows && row + rows > w.row)
                return false;
        }
        return true;
    }
    // The first free place, down the left side first.
    function firstFree(columns, rows, except) {
        for (let c = 0; c + columns <= gridColumns; ++c)
            for (let r = 0; r + rows <= gridRows; ++r)
                if (free(c, r, columns, rows, except === undefined ? -1 : except))
                    return Qt.point(c, r);
        return null;
    }
    function save() {
        const out = [];
        for (let i = 0; i < widgets.count; ++i) {
            const w = widgets.get(i);
            const size = sizeOf(w);
            out.push({ id: w.widgetId, type: w.kind, column: w.column, row: w.row,
                columns: size.columns, rows: size.rows, settings: w.settings || {} });
        }
        DesktopWidgets.saveLayout(screenName, out);
    }
    function load() {
        widgets.clear();
        for (const w of DesktopWidgets.layout(screenName)) {
            if (kinds.indexOf(w.type) < 0)
                continue;
            const size = sizeOf({ kind: w.type, columns: w.columns, rows: w.rows });
            widgets.append({ widgetId: w.id, kind: w.type,
                column: Math.max(0, w.column), row: Math.max(0, w.row),
                columns: size.columns, rows: size.rows,
                settings: w.settings || {} });
        }
    }
    // One more of a kind. A new instance never lands on another one: it takes
    // the first free place, or the visible corner when the desktop is full.
    function add(kind) {
        const size = info(kind);
        const spot = firstFree(size.columns, size.rows) || Qt.point(0, 0);
        widgets.append({ widgetId: kind + "-" + Date.now() + "-" + (widgets.count + 1), kind: kind,
            column: spot.x, row: spot.y, columns: size.columns, rows: size.rows, settings: {} });
        save();
        const index = widgets.count - 1;
        Qt.callLater(() => {
            const item = repeater.itemAt(index);
            if (item)
                item.forceActiveFocus();
        });
    }
    function remove(index) {
        widgets.remove(index);
        save();
    }
    // Asks first for the weather: it is the only widget that uses the
    // network.
    function request(kind) {
        if (kind === "weather" && !DesktopWidgets.weatherEnabled) {
            consent.ask(targetScreen, "");
            return;
        }
        add(kind);
    }
    // Asks again for the place of an instance that has one.
    function requestWeatherAt(index) {
        consent.ask(targetScreen, DesktopWidgets.weatherCity);
    }

    function setSetting(index, key, value) {
        const w = widgets.get(index);
        if (!w)
            return;
        const next = Object.assign({}, w.settings || {});
        next[key] = value;
        widgets.setProperty(index, "settings", next);
        save();
    }
    // A size from the pointer or the keys, kept inside what the kind allows
    // and inside the free cells of the desktop.
    function resize(index, columns, rows) {
        const w = widgets.get(index);
        if (!w)
            return;
        const allow = info(w.kind);
        const c = Math.max(allow.minColumns, Math.min(allow.maxColumns, columns));
        const r = Math.max(allow.minRows, Math.min(allow.maxRows, rows));
        if (!free(w.column, w.row, c, r, index))
            return;
        widgets.setProperty(index, "columns", c);
        widgets.setProperty(index, "rows", r);
        save();
    }

    // The saved places are read once the layer has its size: before that
    // the grid has no columns and every widget would be pushed to the corner.
    readonly property bool sized: width > 0 && height > 0
    onSizedChanged: if (sized) load()
    onScreenNameChanged: if (sized) load()
    Component.onCompleted: if (sized) load()

    // The symbol of a kind in the list of widgets.
    function iconOf(kind) {
        switch (kind) {
        case "worldclock":
            return "preferences-system-time-symbolic";
        case "calendar":
            return "x-office-calendar-symbolic";
        case "timer":
            return "timer-symbolic";
        case "stopwatch":
            return "stopwatch-symbolic";
        case "system":
            return "utilities-system-monitor-symbolic";
        case "batteries":
            return "battery-symbolic";
        case "disk":
            return "drive-harddisk-symbolic";
        case "photos":
            return "image-x-generic-symbolic";
        case "calculator":
            return "accessories-calculator-symbolic";
        case "music":
            return "audio-x-generic-symbolic";
        case "visualizer":
            return "multimedia-equalizer-symbolic";
        case "notes":
            return "document-edit-symbolic";
        default:
            return "weather-few-clouds-symbolic";
        }
    }

    // Windows of their own, held by a plain object: a window owned by an
    // item would take that item's window as its parent.
    readonly property QtObject windows: QtObject {
        property WeatherConsent consent: WeatherConsent {
            onAccepted: city => {
                DesktopWidgets.enableWeather(city);
                if (!desk.countOf("weather"))
                    desk.add("weather");
            }
        }
        // A widget's own menu, and the desktop's.
        property WidgetMenu menu: WidgetMenu {}
        property DesktopMenu desktopMenu: DesktopMenu {
            onAddWidgetRequested: (x, y) => desk.picker.openAtPoint(desk.targetScreen, x, y)
        }
        property WidgetPicker picker: WidgetPicker {
            choices: desk.kinds.map(kind => ({ kind: kind, name: desk.info(kind).name, iconName: desk.iconOf(kind) }))
            onChosen: kind => desk.request(kind)
        }
    }
    readonly property WeatherConsent consent: windows.consent
    readonly property WidgetMenu menu: windows.menu
    readonly property DesktopMenu desktopMenu: windows.desktopMenu
    readonly property WidgetPicker picker: windows.picker

    function frameAt(x, y) {
        for (let i = 0; i < repeater.count; ++i) {
            const item = repeater.itemAt(i);
            if (item && x >= item.x && x < item.x + item.width && y >= item.y && y < item.y + item.height)
                return item;
        }
        return null;
    }
    // The menu from the keyboard (the Menu key or Shift+F10): of the widget
    // that has the focus, or of the empty desktop when the layer has it.
    function openMenuFromKeys() {
        for (let i = 0; i < repeater.count; ++i) {
            const item = repeater.itemAt(i);
            if (item && (item.activeFocus || item.containsFocus)) {
                openMenu(item.x + item.width / 2, item.y + item.height / 2, item.index);
                return;
            }
        }
        openMenu(width / 2, height / 2, -1);
    }
    // The rows of the widget's own menu (its settings), then a few sizes,
    // then remove. The corner and Shift and an arrow key resize to any size
    // the kind allows.
    function widgetRows(index) {
        const item = repeater.itemAt(index);
        const rows = [];
        if (item && item.widgetRows)
            rows.push(...item.widgetRows());
        const w = widgets.get(index);
        const allow = info(w.kind);
        const natural = { columns: allow.columns, rows: allow.rows };
        const wide = { columns: Math.min(allow.maxColumns, allow.columns + 3), rows: allow.rows };
        const tall = { columns: allow.columns, rows: Math.min(allow.maxRows, allow.rows + 3) };
        const large = { columns: Math.min(allow.maxColumns, allow.columns + 3), rows: Math.min(allow.maxRows, allow.rows + 3) };
        const sizes = [];
        for (const [name, size] of [[i18nc("@action:inmenu widget size", "Default"), natural],
                                    [i18nc("@action:inmenu widget size", "Wide"), wide],
                                    [i18nc("@action:inmenu widget size", "Tall"), tall],
                                    [i18nc("@action:inmenu widget size", "Large"), large]]) {
            const current = sizeOf(w);
            if (size.columns === current.columns && size.rows === current.rows)
                continue;
            if (!free(w.column, w.row, size.columns, size.rows, index))
                continue;
            sizes.push({ text: name, run: () => resize(index, size.columns, size.rows) });
        }
        if (sizes.length)
            rows.push({ text: i18nc("@action:inmenu a widget's size in grid cells", "Size"), children: sizes });
        rows.push({ text: i18nc("@action:inmenu %1 is a widget's name", "Remove %1", allow.name), run: () => {
            const card = repeater.itemAt(index);
            if (card)
                card.leave();
            else
                remove(index);
        } });
        return rows;
    }
    // The menu of a widget, or with index -1 the desktop's.
    function openMenu(x, y, index) {
        if (index >= 0)
            menu.openAtPoint(targetScreen, x, y, widgetRows(index));
        else
            desktopMenu.openAtPoint(targetScreen, x, y);
    }

    // The layer is a stop of the Tab key, so the desktop's menu can be
    // reached without a mouse; the ring shows only while it has the focus,
    // which a click does not give it.
    activeFocusOnTab: true
    Accessible.role: Accessible.Pane
    Accessible.name: i18nc("@info:whatsthis accessible name", "Desktop widgets")
    Accessible.description: i18nc("@info:whatsthis accessible description", "Press the Menu key or Shift+F10 to open the menu of the desktop or of a widget.")
    Keys.onMenuPressed: event => {
        openMenuFromKeys();
        event.accepted = true;
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
            openMenuFromKeys();
            event.accepted = true;
        } else if (desk.activeFocus && event.matches(StandardKey.Paste)) {
            // Only with the layer itself focused: a widget keeps its keys.
            DesktopActions.paste();
            event.accepted = true;
        }
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.xs
        radius: Tokens.radius.panel
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: desk.activeFocus
    }

    // The empty desktop and the widgets: one handler, so the menu of a
    // widget and the menu of the desktop never both open.
    TapHandler {
        acceptedButtons: Qt.RightButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: point => {
            const frame = desk.frameAt(point.position.x, point.position.y);
            // Off the widgets, an icon under the pointer opens its own menu.
            if (!frame && desk.icons && desk.icons.openMenuAt(point.position.x, point.position.y))
                return;
            desk.openMenu(point.position.x, point.position.y, frame ? frame.index : -1);
        }
    }

    // Where a dragged widget will land.
    Rectangle {
        id: hint
        property int column: 0
        property int row: 0
        property int columns: 1
        property int rows: 1
        property bool good: true
        visible: false
        x: desk.cellX(column)
        y: desk.cellY(row)
        width: columns * desk.cell - desk.gap
        height: rows * desk.cell - desk.gap
        radius: Tokens.radius.panel
        color: Qt.alpha(good ? Tokens.color.accent : Tokens.color.destructive, 0.14)
        border.width: 2
        border.color: Qt.alpha(good ? Tokens.color.accent : Tokens.color.destructive, 0.8)
    }

    Repeater {
        id: repeater
        model: widgets

        delegate: WidgetFrame {
            id: frame

            required property int index
            required property string widgetId
            required property string kind
            required property int column
            required property int row
            required property int columns
            required property int rows
            required property var settings
            readonly property var size: desk.info(kind)
            readonly property var shownSize: desk.sizeOf(frame)

            backdrop: desk.backdrop
            title: size.name
            dragFromBand: kind === "notes"
            cellsWide: shownSize.columns
            cellsHigh: shownSize.rows
            minColumns: size.minColumns
            minRows: size.minRows
            maxColumns: size.maxColumns
            maxRows: size.maxRows
            roomFor: (columns, rows) => desk.free(frame.column, frame.row, columns, rows, frame.index)
            width: shownSize.columns * desk.cell - desk.gap
            height: shownSize.rows * desk.cell - desk.gap
            // Kept on the screen when it is smaller than where it was saved;
            // the saved place itself is left as it is.
            x: desk.cellX(Math.min(column, Math.max(0, desk.gridColumns - shownSize.columns)))
            y: desk.cellY(Math.min(row, Math.max(0, desk.gridRows - shownSize.rows)))
            z: dragging ? 2 : 1

            // Born small and transparent, on the shared spring; no motion at
            // the Minimal level.
            scale: 1
            opacity: 1
            Component.onCompleted: if (Tokens.motion.enabled) bornAnimation.start()
            function leave() {
                if (!Tokens.motion.enabled) {
                    desk.remove(index);
                    return;
                }
                bornAnimation.stop();
                leaveAnimation.start();
            }
            SequentialAnimation {
                id: leaveAnimation
                ParallelAnimation {
                    NumberAnimation { target: frame; property: "opacity"; to: 0; duration: Tokens.motion.fast }
                    NumberAnimation { target: frame; property: "scale"; to: 0.94; duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
                }
                ScriptAction { script: desk.remove(frame.index) }
            }
            ParallelAnimation {
                id: bornAnimation
                NumberAnimation { target: frame; property: "opacity"; from: 0; to: 1; duration: Tokens.motion.fast * 2 }
                NumberAnimation { target: frame; property: "scale"; from: 0.94; to: 1; duration: Tokens.motion.fast * 2; easing.type: Tokens.motion.easing }
            }

            Behavior on x {
                enabled: !frame.dragging && Tokens.motion.enabled
                NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
            }
            Behavior on y {
                enabled: !frame.dragging && Tokens.motion.enabled
                NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
            }
            Behavior on width {
                enabled: !dragging && !frame.resizing && Tokens.motion.enabled
                NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
            }
            Behavior on height {
                enabled: !dragging && !frame.resizing && Tokens.motion.enabled
                NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
            }

            // The cell nearest to where the card is now, kept on the grid.
            function nearest() {
                return Qt.point(Math.max(0, Math.min(desk.gridColumns - shownSize.columns, Math.round((x - desk.leftReserve - desk.edge) / desk.cell))),
                                Math.max(0, Math.min(desk.gridRows - shownSize.rows, Math.round((y - desk.topReserve - desk.edge) / desk.cell))));
            }
            onXChanged: if (dragging) showHint()
            onYChanged: if (dragging) showHint()
            function showHint() {
                const at = nearest();
                hint.column = at.x;
                hint.row = at.y;
                hint.columns = shownSize.columns;
                hint.rows = shownSize.rows;
                hint.good = desk.free(at.x, at.y, shownSize.columns, shownSize.rows, index);
                hint.visible = true;
            }
            onDragStateChanged: active => {
                if (active) {
                    showHint();
                    return;
                }
                hint.visible = false;
                const at = nearest();
                // A taken place sends the card back where it was.
                if (desk.free(at.x, at.y, shownSize.columns, shownSize.rows, index)) {
                    widgets.setProperty(index, "column", at.x);
                    widgets.setProperty(index, "row", at.y);
                    desk.save();
                }
                x = Qt.binding(() => desk.cellX(Math.min(frame.column, Math.max(0, desk.gridColumns - frame.shownSize.columns))));
                y = Qt.binding(() => desk.cellY(Math.min(frame.row, Math.max(0, desk.gridRows - frame.shownSize.rows))));
                width = Qt.binding(() => frame.shownSize.columns * desk.cell - desk.gap);
                height = Qt.binding(() => frame.shownSize.rows * desk.cell - desk.gap);
            }
            onMoveByKeys: (columns, rows) => {
                const c = frame.column + columns;
                const r = frame.row + rows;
                if (desk.free(c, r, shownSize.columns, shownSize.rows, index)) {
                    widgets.setProperty(index, "column", c);
                    widgets.setProperty(index, "row", r);
                    desk.save();
                }
            }
            onResizeRequested: (columns, rows) => desk.resize(index, columns, rows)
            onRemoveRequested: frame.leave()

            // The rows of the widget's own menu, if it has any.
            function widgetRows() {
                return loader.item && loader.item.settingsRows ? loader.item.settingsRows() : [];
            }

            Loader {
                id: loader
                anchors.fill: parent
                // Nothing a widget draws may leave its card: a list that
                // does not fit is cut at the glass, never over the next one.
                clip: true
                sourceComponent: frame.kind === "worldclock" ? worldClockComponent
                    : frame.kind === "calendar" ? calendarComponent
                    : frame.kind === "timer" ? timerComponent
                    : frame.kind === "stopwatch" ? stopwatchComponent
                    : frame.kind === "system" ? systemComponent
                    : frame.kind === "batteries" ? batteriesComponent
                    : frame.kind === "disk" ? diskComponent
                    : frame.kind === "photos" ? photosComponent
                    : frame.kind === "calculator" ? calculatorComponent
                    : frame.kind === "music" ? musicComponent
                    : frame.kind === "visualizer" ? visualizerComponent
                    : frame.kind === "notes" ? notesComponent : weatherComponent

                // What a widget may keep and change for itself.
                onLoaded: {
                    item.widgetId = Qt.binding(() => frame.widgetId);
                    item.settings = Qt.binding(() => frame.settings);
                    item.settingChanged.connect((key, value) => desk.setSetting(frame.index, key, value));
                }
            }
        }
    }

    Component {
        id: worldClockComponent
        WorldClockWidget {}
    }
    Component {
        id: calendarComponent
        CalendarWidget {}
    }
    Component {
        id: timerComponent
        TimerWidget {}
    }
    Component {
        id: stopwatchComponent
        StopwatchWidget {}
    }
    Component {
        id: systemComponent
        SystemMonitorWidget {}
    }
    Component {
        id: batteriesComponent
        BatteriesWidget {}
    }
    Component {
        id: diskComponent
        DiskSpaceWidget {}
    }
    Component {
        id: photosComponent
        PhotosWidget {}
    }
    Component {
        id: calculatorComponent
        CalculatorWidget {}
    }
    Component {
        id: musicComponent
        MusicWidget {}
    }
    Component {
        id: visualizerComponent
        AudioVisualizerWidget {}
    }
    Component {
        id: notesComponent
        NotesWidget {}
    }
    Component {
        id: weatherComponent
        WeatherWidget {
            onChangeCityRequested: consent.ask(desk.targetScreen, DesktopWidgets.weatherCity)
        }
    }
}
