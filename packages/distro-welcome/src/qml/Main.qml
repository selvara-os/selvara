// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import WelcomePrivate

// The Welcome app (ADR-0138, ADR-0230): full screen, one step per page,
// every choice applied at once, "Skip and Use Defaults" always in reach.
QQC2.ApplicationWindow {
    id: window

    // Right-to-left languages mirror the layout (docs/beta1-spec.md 15).
    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    readonly property int pageCount: pager.pages.length
    property int current: 0
    // A disk connected while the setup is open is found too.
    onCurrentChanged: if (pager.pages[current].pageId === "transfer-data") {
        Backend.lookForOtherSystem();
    }

    visibility: Window.FullScreen
    visible: true
    title: i18nc("@title:window", "Welcome to @DISTRO_NAME@")
    color: Kirigami.Theme.backgroundColor

    // The id of every page, in order: "feature:<id>" for the feature
    // pages. For the tests, through --list-pages.
    function pageIds() {
        return pager.pages.map(page => page.pageId);
    }

    function next() {
        if (current < pageCount - 1) {
            goTo(current + 1);
        } else {
            Backend.finish();
        }
    }

    // One page at a time (ADR-0231): the page on show slides a little and
    // fades away, then the next one comes in from the other side with a
    // spring. Durations and the overshoot follow the animation level; at
    // Minimal the page changes at once.
    function goTo(index) {
        if (index < 0 || index >= pageCount || index === current)
            return;
        turn.stop();
        pager.settle();
        turn.direction = index > current ? 1 : -1;
        turn.leaving = pager.pages[current];
        turn.entering = pager.pages[index];
        current = index;
        turn.start();
        nextButton.forceActiveFocus();
    }

    // Frame pacing of this window while something moves (ADR-0233): when
    // frames come late for a sustained stretch, the "turn off animations"
    // button is highlighted. Measured on the GUI thread at every animated
    // frame; idle time between animations is not counted.
    QtObject {
        id: pacing

        // The frame interval of the screen, in milliseconds.
        readonly property real frame: 1000 / Math.max(30, window.screen ? window.screen.refreshRate : 60)
        property real last: 0
        property int frames: 0
        property int late: 0
        property bool stuttering: false

        function sample() {
            const now = Date.now();
            if (!turn.running && !hello.writing) {
                last = 0;
                return;
            }
            if (last > 0) {
                frames += 1;
                if (now - last > 1.5 * frame)
                    late += 1;
            }
            last = now;
            // About a second of animation: more than a third of the frames
            // late is a stutter the user sees.
            if (frames >= 60) {
                if (late * 3 > frames)
                    stuttering = true;
                frames = 0;
                late = 0;
            }
        }
    }

    onAfterAnimating: pacing.sample()

    // Work that is not needed for the first frame starts after it.
    property bool shown: false
    function afterFirstFrame() {
        if (shown)
            return;
        shown = true;
        Qt.callLater(wallpaperPage.load);
    }
    onFrameSwapped: afterFirstFrame()
    // Should no frame be reported, the page still loads.
    Timer {
        interval: 600
        running: true
        onTriggered: window.afterFirstFrame()
    }

    SequentialAnimation {
        id: turn

        property Item leaving: null
        property Item entering: null
        property int direction: 1

        ParallelAnimation {
            NumberAnimation {
                target: turn.leaving
                property: "opacity"
                from: 1
                to: 0
                duration: Tokens.motion.fast
                easing.type: Easing.InCubic
            }
            NumberAnimation {
                target: turn.leaving
                property: "x"
                from: 0
                to: -turn.direction * Tokens.spacing.xxl
                duration: Tokens.motion.fast
                easing.type: Easing.InCubic
            }
        }
        ScriptAction {
            script: {
                turn.leaving.visible = false;
                turn.leaving.x = 0;
                turn.leaving.opacity = 1;
                turn.entering.opacity = 0;
                turn.entering.x = turn.direction * Tokens.spacing.xxl * 2;
                turn.entering.visible = true;
            }
        }
        ParallelAnimation {
            NumberAnimation {
                target: turn.entering
                property: "opacity"
                from: 0
                to: 1
                duration: Tokens.motion.normal
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: turn.entering
                property: "x"
                from: turn.direction * Tokens.spacing.xxl * 2
                to: 0
                duration: Tokens.motion.emphasized
                easing.type: Tokens.motion.easingEmphasized
                easing.overshoot: Tokens.motion.overshoot
            }
        }
    }

    // A quiet light from the top in the accent colour over the window
    // colour; drawn once, it costs nothing while pages change.
    background: Rectangle {
        color: Kirigami.Theme.backgroundColor
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Qt.tint(Kirigami.Theme.backgroundColor, Qt.alpha(Tokens.color.accent, 0.10))
            }
            GradientStop {
                position: 0.55
                color: Kirigami.Theme.backgroundColor
            }
        }
    }

    // Page Down and Page Up turn the pages from anywhere.
    Shortcut {
        sequence: StandardKey.MoveToNextPage
        onActivated: window.next()
    }
    Shortcut {
        sequence: StandardKey.MoveToPreviousPage
        onActivated: window.goTo(window.current - 1)
    }

    // Always visible: ends the Welcome app and keeps the defaults for every
    // step not taken (brief section 3.3).
    QQC2.Button {
        id: skipButton
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Tokens.spacing.xl
        flat: true
        text: i18nc("@action:button", "Skip and Use Defaults")
        onClicked: Backend.finish()
    }

    Item {
        id: stage
        anchors.top: skipButton.bottom
        anchors.bottom: navigation.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Tokens.spacing.l
        anchors.bottomMargin: Tokens.spacing.xl
        width: Math.min(parent.width - 2 * Tokens.spacing.xxl, 1040)

        Item {
            id: pager
            anchors.fill: parent

            // The steps in order: the children that are pages, the one that
            // ends the app last whatever order the feature pages were made
            // in.
            readonly property var pages: {
                const list = [];
                let closing = null;
                for (const child of children) {
                    if (!child.isPage || !child.available)
                        continue;
                    if (child.closing)
                        closing = child;
                    else
                        list.push(child);
                }
                if (closing)
                    list.push(closing);
                return list;
            }

            function settle() {
                for (let i = 0; i < pages.length; ++i) {
                    pages[i].x = 0;
                    pages[i].opacity = 1;
                    pages[i].visible = i === window.current;
                }
            }

            Component.onCompleted: settle()

            // Welcome: the animated hello (ADR-0232).
            Page {
                id: welcomePage
                pageId: "hello"

                ColumnLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    spacing: Tokens.spacing.l

                    Hello {
                        id: hello
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: true
                        Layout.maximumWidth: implicitWidth
                        Layout.preferredHeight: implicitHeight
                        running: welcomePage.visible
                        color: Tokens.color.text
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        Layout.topMargin: Tokens.spacing.xl
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: i18nc("@title", "Welcome to @DISTRO_NAME@")
                        color: Tokens.color.text
                        font.family: Tokens.font.displayFamily
                        font.pixelSize: Tokens.font.largeTitle
                        font.weight: Tokens.font.bold
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: i18nc("@info", "A few choices and you are ready. Each one applies right away, and all of them stay in Settings.")
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.headline
                    }
                }
            }

            // Bringing things from another system, right after the greeting:
            // the Migration Assistant does the work, straight from its search.
            Page {
                id: transferPage
                pageId: "transfer-data"
                readonly property var other: Backend.otherSystem
                Component.onCompleted: Backend.lookForOtherSystem()
                title: i18nc("@title", "Bring your things with you")
                subtitle: !other.found ? i18nc("@info", "Coming from another Linux? If it is still on this computer, or on a disk you connect, everything can come here.")
                        : other.label.length > 0 ? i18nc("@info, %1 is the name of a disk, %2 its size", "Another Linux disk is on this computer: %1, %2. Your things can come from there.", other.label, other.size)
                        : i18nc("@info, %1 is the size of a disk", "Another Linux disk of %1 is on this computer. Your things can come from there.", other.size)

                ColumnLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 620)
                    spacing: Tokens.spacing.l

                    SettingsGroup {
                        Layout.fillWidth: true
                        footer: i18nc("@info", "The other system is only read: nothing there is moved, changed or deleted. You choose what comes and see a summary first.")
                        SettingsRow {
                            text: i18nc("@label", "Files")
                            description: i18nc("@info", "Documents, pictures, music, videos, downloads and any other folder")
                        }
                        SettingsRow {
                            text: i18nc("@label", "Browser")
                            description: i18nc("@info", "Bookmarks, and saved passwords and extensions where possible")
                        }
                        SettingsRow {
                            text: i18nc("@label", "Wi-Fi and apps")
                            description: i18nc("@info", "Your networks with their passwords, and the apps you had")
                        }
                    }
                    QQC2.Button {
                        Layout.alignment: Qt.AlignHCenter
                        text: transferPage.other.found ? i18nc("@action:button", "Bring My Things") : i18nc("@action:button", "Look for Another System")
                        highlighted: transferPage.other.found
                        onClicked: Backend.openApp("migration")
                    }
                }
            }

            // Appearance: light or dark, the accent (ADR-0175) and the icons.
            Page {
                pageId: "appearance"
                title: i18nc("@title", "Appearance")
                subtitle: i18nc("@info", "Light or dark, your accent color and the icons you prefer.")

                ColumnLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Tokens.spacing.xl

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: Tokens.spacing.xl
                        Repeater {
                            model: [
                                { dark: false, name: i18nc("@option:radio appearance", "Light") },
                                { dark: true, name: i18nc("@option:radio appearance", "Dark") }
                            ]
                            delegate: ChoiceCard {
                                required property var modelData
                                text: modelData.name
                                chosen: Appearance.darkTheme === modelData.dark
                                onClicked: Appearance.setDarkTheme(modelData.dark)
                                // A small window in that appearance.
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Tokens.radius.m
                                    color: modelData.dark ? Tokens.preview.windowDark : Tokens.preview.windowLight
                                    border.color: modelData.dark ? Tokens.preview.borderDark : Tokens.preview.borderLight
                                    Row {
                                        x: 10
                                        y: 10
                                        spacing: 6
                                        Repeater {
                                            model: [Tokens.preview.close, Tokens.preview.minimize, Tokens.preview.zoom]
                                            delegate: Rectangle {
                                                required property string modelData
                                                width: 10
                                                height: 10
                                                radius: 5
                                                color: modelData
                                            }
                                        }
                                    }
                                    Rectangle {
                                        x: 10
                                        y: 34
                                        width: parent.width - 20
                                        height: parent.height - 44
                                        radius: Tokens.radius.s
                                        color: modelData.dark ? Tokens.preview.contentDark : Tokens.preview.contentLight
                                        Rectangle {
                                            x: 10
                                            y: 10
                                            width: parent.width * 0.4
                                            height: 8
                                            radius: 4
                                            color: Appearance.accentColor
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        Layout.preferredWidth: 520
                        Layout.alignment: Qt.AlignHCenter
                        SettingsRow {
                            id: accentRow
                            text: i18nc("@label", "Accent color")
                            // In the order of Tokens.accents.
                            readonly property var names: [i18nc("@option:radio accent color", "Selvara Green"),
                                                          i18nc("@option:radio accent color", "Blue"),
                                                          i18nc("@option:radio accent color", "Purple"),
                                                          i18nc("@option:radio accent color", "Pink"),
                                                          i18nc("@option:radio accent color", "Red"),
                                                          i18nc("@option:radio accent color", "Orange"),
                                                          i18nc("@option:radio accent color", "Yellow"),
                                                          i18nc("@option:radio accent color", "Graphite")]
                            Row {
                                spacing: Tokens.spacing.m
                                Accessible.role: Accessible.Grouping
                                Accessible.name: accentRow.text
                                Repeater {
                                    model: Tokens.accents
                                    delegate: QQC2.AbstractButton {
                                        id: swatch
                                        required property string modelData
                                        required property int index
                                        readonly property bool selected: Qt.colorEqual(Appearance.accentColor, modelData)
                                        width: 24
                                        height: 24
                                        checkable: true
                                        checked: selected
                                        focusPolicy: Qt.StrongFocus
                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: accentRow.names[index]
                                        QQC2.ToolTip.text: accentRow.names[index]
                                        QQC2.ToolTip.visible: hovered
                                        QQC2.ToolTip.delay: Tokens.motion.revealDelay
                                        onClicked: Appearance.accentColor = modelData
                                        contentItem: Item {}
                                        background: Rectangle {
                                            radius: Tokens.radius.row
                                            color: swatch.modelData
                                            Rectangle {
                                                anchors.fill: parent
                                                anchors.margins: -4
                                                radius: Tokens.radius.row + 4
                                                color: "transparent"
                                                border.width: 2
                                                border.color: Tokens.color.text
                                                visible: swatch.selected || swatch.visualFocus
                                                opacity: swatch.selected ? 1 : 0.6
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        SettingsRow {
                            text: i18nc("@label", "Icons")
                            SegmentedControl {
                                readonly property var families: ["WhiteSur", "Papirus"]
                                model: [i18nc("@option:radio icon theme, the default icons", "@DISTRO_NAME@"),
                                        i18nc("@option:radio icon theme", "Papirus")]
                                currentIndex: families.indexOf(Backend.iconFamily)
                                accessibleName: i18nc("@label", "Icons")
                                onActivated: index => Backend.iconFamily = families[index]
                            }
                        }
                    }
                }
            }

            // Wallpaper: the Wallpaper page of System Settings.
            Page {
                id: wallpaperPage
                pageId: "wallpaper"
                title: i18nc("@title", "Wallpaper")
                subtitle: i18nc("@info", "Pick a picture for the desktop. It follows light and dark mode.")

                fillBody: true

                property Item module: null
                // Loaded once the first frame is on screen (ADR-0283), long
                // before the user reaches this page.
                onVisibleChanged: if (visible) load()
                function load() {
                    if (module)
                        return;
                    module = Backend.modulePage("kcm_@DISTRO_ID@_wallpaper");
                    if (module) {
                        module.parent = wallpaperHolder;
                        module.anchors.fill = wallpaperHolder;
                        // The page draws on this window's background, not on
                        // a panel of its own.
                        module.background = null;
                    }
                }
                Item {
                    id: wallpaperHolder
                    anchors.fill: parent
                }
            }

            // Launcher: three styles (ADR-0161, ADR-0236).
            Page {
                pageId: "launcher"
                title: i18nc("@title", "Launcher")
                subtitle: i18nc("@info", "How your apps open from the taskbar.")

                RowLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Tokens.spacing.xl
                    Repeater {
                        model: [
                            { style: "fullscreen", name: i18nc("@option:radio launcher style", "Full Screen"), note: i18nc("@info", "Pages of large icons") },
                            { style: "panel", name: i18nc("@option:radio launcher style", "Panel on the taskbar"), note: i18nc("@info", "A panel that opens from its icon") },
                            { style: "search", name: i18nc("@option:radio launcher style", "Panel under Search"), note: i18nc("@info", "Your apps right under the search field") }
                        ]
                        delegate: ChoiceCard {
                            id: styleCard
                            required property var modelData
                            text: modelData.name
                            note: modelData.note
                            chosen: Backend.launcherStyle === modelData.style
                            onClicked: Backend.launcherStyle = modelData.style
                            // A small drawing of the style: the screen, the
                            // taskbar at the bottom and the launcher's icons.
                            Rectangle {
                                id: preview
                                readonly property string style: styleCard.modelData.style
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: 96
                                radius: Tokens.radius.s
                                color: Tokens.color.controlHover
                                Rectangle {
                                    id: miniDock
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 6
                                    width: parent.width * 0.5
                                    height: 10
                                    radius: 4
                                    color: Tokens.color.separator
                                }
                                // The search field of the third style.
                                Rectangle {
                                    visible: preview.style === "search"
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 8
                                    width: parent.width * 0.5
                                    height: 9
                                    radius: height / 2
                                    color: Tokens.color.separator
                                }
                                Rectangle {
                                    x: (preview.width - width) / 2
                                    y: preview.style === "fullscreen" ? 8 : preview.style === "search" ? 21 : miniDock.y - height - 4
                                    width: preview.style === "fullscreen" ? preview.width - 16 : preview.width * 0.5
                                    height: preview.style === "fullscreen" ? preview.height - 30 : preview.style === "search" ? 46 : 56
                                    radius: 6
                                    color: preview.style === "fullscreen" ? "transparent" : Tokens.color.separator
                                    Grid {
                                        anchors.centerIn: parent
                                        columns: preview.style === "fullscreen" ? 6 : 4
                                        spacing: preview.style === "fullscreen" ? 8 : 5
                                        Repeater {
                                            model: preview.style === "fullscreen" ? 18 : preview.style === "search" ? 8 : 12
                                            delegate: Rectangle {
                                                width: preview.style === "fullscreen" ? 12 : 8
                                                height: width
                                                radius: width / 4
                                                color: Tokens.color.accent
                                                opacity: 0.8
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // The taskbar (ADR-0898).
            Page {
                pageId: "taskbar"
                title: i18nc("@title", "Taskbar")
                subtitle: i18nc("@info", "The bar with your apps, the clock and the status icons. Choose where it stands.")

                ColumnLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 640)
                    spacing: Tokens.spacing.xl

                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: Tokens.spacing.m
                        Accessible.role: Accessible.Grouping
                        Accessible.name: i18nc("@title:group", "Position on screen")
                        Repeater {
                            model: [{ id: "bottom", name: i18nc("@option:radio the taskbar's position", "Bottom") },
                                    { id: "top", name: i18nc("@option:radio the taskbar's position", "Top") },
                                    { id: "left", name: i18nc("@option:radio the taskbar's position", "Left") },
                                    { id: "right", name: i18nc("@option:radio the taskbar's position", "Right") }]
                            delegate: PositionCard {
                                required property var modelData
                                width: 140
                                edge: modelData.id
                                name: modelData.name
                                selected: Backend.taskbarPosition === modelData.id
                                onPicked: Backend.taskbarPosition = modelData.id
                            }
                        }
                    }

                    SettingsGroup {
                        Layout.fillWidth: true
                        SettingsRow {
                            text: i18nc("@option:check", "Magnify icons under the pointer")
                            QQC2.Switch {
                                checked: Backend.dockMagnification
                                onToggled: Backend.dockMagnification = checked
                                Accessible.name: i18nc("@option:check", "Magnify icons under the pointer")
                            }
                        }
                        SettingsRow {
                            text: i18nc("@option:check", "Hide the taskbar until the pointer reaches its edge")
                            QQC2.Switch {
                                checked: Backend.dockAutoHide
                                onToggled: Backend.dockAutoHide = checked
                                Accessible.name: i18nc("@option:check", "Hide the taskbar until the pointer reaches its edge")
                            }
                        }
                    }
                }
            }

            // Shortcuts (ADR-0143) and where window controls sit (ADR-0166).
            Page {
                pageId: "shortcuts"
                title: i18nc("@title", "Keyboard Shortcuts")
                subtitle: i18nc("@info", "Which key copies, pastes and opens Search.")

                ColumnLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Tokens.spacing.xl

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: Tokens.spacing.xl
                        Repeater {
                            model: [
                                { id: "macos", name: i18nc("@option:radio shortcut scheme", "macOS"),
                                  keys: "⌘  C", note: i18nc("@info", "The key next to the space bar is Command") },
                                { id: "linux", name: i18nc("@option:radio shortcut scheme", "Linux"),
                                  keys: "Ctrl  C", note: i18nc("@info", "Ctrl for apps, Super for the desktop") }
                            ]
                            delegate: ChoiceCard {
                                required property var modelData
                                text: modelData.name
                                note: modelData.note
                                chosen: Appearance.shortcutScheme === modelData.id
                                onClicked: Appearance.shortcutScheme = modelData.id
                                QQC2.Label {
                                    anchors.centerIn: parent
                                    text: modelData.keys
                                    color: Tokens.color.text
                                    font.family: Tokens.font.displayFamily
                                    font.pixelSize: Tokens.font.largeTitle
                                    font.weight: Tokens.font.semibold
                                }
                            }
                        }
                    }

                    SettingsGroup {
                        Layout.preferredWidth: 560
                        Layout.alignment: Qt.AlignHCenter
                        SettingsRow {
                            text: i18nc("@label", "Window buttons")
                            description: i18nc("@info", "Where close, minimize and zoom sit in every window.")
                            SegmentedControl {
                                model: [i18nc("@option:radio window buttons", "Left"),
                                        i18nc("@option:radio window buttons", "Right")]
                                currentIndex: Appearance.buttonsOnLeft ? 0 : 1
                                accessibleName: i18nc("@label", "Window buttons")
                                onActivated: index => Appearance.buttonsOnLeft = index === 0
                            }
                        }
                    }
                }
            }

            // Motion and glass.
            Page {
                pageId: "motion"
                title: i18nc("@title", "Motion and Glass")
                subtitle: i18nc("@info", "Animations and see-through surfaces.")

                ColumnLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 600)
                    spacing: Tokens.spacing.l

                    // Set up on its own for weak graphics (ADR-0234); one
                    // click brings every effect back.
                    Kirigami.InlineMessage {
                        Layout.fillWidth: true
                        visible: Backend.autoReduced
                        type: Kirigami.MessageType.Information
                        text: Backend.autoReducedReason.length > 0
                              ? i18nc("@info %1 is the reason", "Motion and glass are reduced to keep this computer smooth. %1", Backend.autoReducedReason)
                              : i18nc("@info", "Motion and glass are reduced to keep this computer smooth.")
                        actions: [
                            Kirigami.Action {
                                text: i18nc("@action:button", "Use Full Effects")
                                onTriggered: {
                                    Appearance.setAnimationLevel(Appearance.Full);
                                    Appearance.reduceTransparency = false;
                                    Backend.keepFullEffects();
                                }
                            }
                        ]
                    }

                    SettingsGroup {
                        Layout.fillWidth: true
                        footer: [i18nc("@info", "Every animation and effect."),
                                 i18nc("@info", "Shorter animations without bounce."),
                                 i18nc("@info", "No animations.")][Math.max(0, [Appearance.Full, Appearance.Reduced, Appearance.Minimal].indexOf(Appearance.animationLevel))]
                        SettingsRow {
                            text: i18nc("@label", "Animations")
                            SegmentedControl {
                                readonly property var levels: [Appearance.Full, Appearance.Reduced, Appearance.Minimal]
                                model: [i18nc("@option:radio animation level", "Full"),
                                        i18nc("@option:radio animation level", "Reduced"),
                                        i18nc("@option:radio animation level", "Minimal")]
                                currentIndex: levels.indexOf(Appearance.animationLevel)
                                accessibleName: i18nc("@label", "Animations")
                                onActivated: index => Appearance.setAnimationLevel(levels[index])
                            }
                        }
                    }

                    SettingsGroup {
                        Layout.fillWidth: true
                        SettingsRow {
                            text: i18nc("@label:slider", "Glass")
                            RowLayout {
                                enabled: !Appearance.reduceTransparency
                                spacing: Tokens.spacing.s
                                QQC2.Label {
                                    text: i18nc("@item:inrange the clear end of the glass slider", "Clear")
                                }
                                QQC2.Slider {
                                    Layout.preferredWidth: 180
                                    from: 0
                                    to: 1
                                    stepSize: 0.05
                                    value: Appearance.glassTint
                                    onMoved: Appearance.glassTint = value
                                    Accessible.name: i18nc("@label accessible name", "Glass tint, from clear to tinted")
                                }
                                QQC2.Label {
                                    text: i18nc("@item:inrange the tinted end of the glass slider", "Tinted")
                                }
                            }
                        }
                        SettingsRow {
                            text: i18nc("@option:check", "Reduce transparency")
                            QQC2.Switch {
                                checked: Appearance.reduceTransparency
                                onToggled: Appearance.reduceTransparency = checked
                                Accessible.name: i18nc("@option:check", "Reduce transparency")
                            }
                        }
                    }
                }
            }

            // Privacy and updates (ADR-0237).
            Page {
                pageId: "privacy"
                title: i18nc("@title", "Privacy and Updates")
                subtitle: i18nc("@info", "@DISTRO_NAME@ collects nothing. These things talk to the internet only when they are on.")

                SettingsGroup {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 620)
                    SettingsRow {
                        text: i18nc("@option:check", "Install security updates automatically")
                        description: i18nc("@info", "Fixes for security problems are downloaded and installed in the background. Nothing restarts on its own.")
                        QQC2.Switch {
                            enabled: Backend.autoSecurityAvailable
                            checked: Backend.autoSecurityUpdates
                            onToggled: Backend.autoSecurityUpdates = checked
                            Accessible.name: i18nc("@option:check", "Install security updates automatically")
                        }
                    }
                    SettingsRow {
                        text: i18nc("@option:check", "Check for updates once a day")
                        description: i18nc("@info", "Downloads only the list of available updates. You choose what to install in Settings > Software Update.")
                        QQC2.Switch {
                            checked: Backend.checkUpdates
                            onToggled: Backend.checkUpdates = checked
                            Accessible.name: i18nc("@option:check", "Check for updates once a day")
                        }
                    }
                    SettingsRow {
                        text: i18nc("@option:check", "Offer to report crashes")
                        description: i18nc("@info", "When an app crashes, you see the whole report first and decide. If you agree, it opens a report on the project's issue tracker in your browser, ready for you to submit. Nothing is ever sent on its own.")
                        QQC2.Switch {
                            checked: Backend.offerCrashReports
                            onToggled: Backend.offerCrashReports = checked
                            Accessible.name: i18nc("@option:check", "Offer to report crashes")
                        }
                    }
                    SettingsRow {
                        text: i18nc("@option:check", "Set date and time automatically")
                        description: i18nc("@info", "Keeps the clock right by asking a public time server now and then. It needs the administrator password.")
                        QQC2.Switch {
                            checked: Backend.networkTime
                            onToggled: Backend.networkTime = checked
                            Accessible.name: i18nc("@option:check", "Set date and time automatically")
                        }
                    }
                }
            }

            // Accounts: added later, never during setup (brief section 2.1).
            // Only where Settings has the Accounts page.
            Page {
                pageId: "accounts"
                available: Backend.accountsPageAvailable
                title: i18nc("@title", "Accounts")
                subtitle: i18nc("@info", "Mail, calendars and files from Google, Nextcloud or Microsoft.")

                ColumnLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 560)
                    spacing: Tokens.spacing.l

                    Kirigami.Icon {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 96
                        implicitHeight: 96
                        source: "system-users"
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        color: Tokens.color.text
                        text: i18nc("@info", "Add an account whenever you want it in Settings > Accounts. Nothing is set up now, and nothing connects to the internet until you add one.")
                    }
                    QQC2.Button {
                        Layout.alignment: Qt.AlignHCenter
                        text: i18nc("@action:button", "Open Accounts")
                        onClicked: Backend.openAccountsPage()
                    }
                }
            }

            // The overview: every app of the system in one grid, one line
            // each. A card opens its app.
            AppOverview {
                pageId: "overview"
                title: i18nc("@title", "Your apps")
                subtitle: i18nc("@info", "Everything that comes with @DISTRO_NAME@. Click an app to open it.")
            }

            // Done.
            Page {
                pageId: "done"
                closing: true
                title: i18nc("@title", "You Are All Set")
                subtitle: i18nc("@info", "Open this app again from the launcher whenever you like.")

                Kirigami.Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 120
                    height: 120
                    source: "@DISTRO_ID@-logo"
                    Accessible.role: Accessible.Graphic
                    Accessible.name: "@DISTRO_NAME@"
                }
            }
        }
    }

    // Progress and navigation. The step dots stay in the middle of the
    // screen whatever the buttons beside them show.
    Item {
        id: navigation
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.spacing.xl
        anchors.leftMargin: Tokens.spacing.xxl
        anchors.rightMargin: Tokens.spacing.xxl
        implicitHeight: nextButton.implicitHeight

        RowLayout {
            id: leftButtons
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.spacing.m

            QQC2.Button {
                text: i18nc("@action:button", "Back")
                // Kept in the layout on the first page, so nothing moves.
                opacity: window.current > 0 ? 1 : 0
                enabled: window.current > 0
                Behavior on opacity {
                    NumberAnimation { duration: Tokens.motion.fast }
                }
                onClicked: window.goTo(window.current - 1)
            }
            // On every page, from the first: animations are Full on every
            // computer and only the user turns them down (ADR-0172).
            QQC2.Button {
                flat: !pacing.stuttering
                highlighted: pacing.stuttering
                visible: Appearance.animationLevel !== Appearance.Minimal
                text: i18nc("@action:button", "Lagging? Turn off animations")
                onClicked: Appearance.setAnimationLevel(Appearance.Minimal)
            }
            // The other half of the same offer: glass asks the graphics
            // card to blur what is behind every surface, which an older
            // card feels more than motion. Only the user turns it off
            // (CLAUDE.md 5.10); shown while glass is in use.
            QQC2.Button {
                flat: !pacing.stuttering
                highlighted: pacing.stuttering
                visible: Tokens.glass.blur
                text: i18nc("@action:button", "Reduce transparency")
                onClicked: Appearance.reduceTransparency = true
            }
        }

        // Dots for a few steps, a thin bar when there are many.
        Item {
            id: dots
            // Above the buttons when a long label or a narrow screen leaves
            // no room beside them, so nothing overlaps.
            readonly property real side: (navigation.width - width) / 2 - Tokens.spacing.l
            readonly property bool crowded: leftButtons.width > side || nextButton.width > side
            readonly property bool bar: window.pageCount > 16
            anchors.horizontalCenter: parent.horizontalCenter
            y: crowded ? -height - Tokens.spacing.l : (parent.height - height) / 2
            width: bar ? 240 : dotRow.width
            height: 8
            Accessible.role: Accessible.ProgressBar
            Accessible.name: i18nc("@info accessible name, %1 and %2 are numbers", "Step %1 of %2", window.current + 1, window.pageCount)

            Row {
                id: dotRow
                visible: !dots.bar
                spacing: Tokens.spacing.s
                Repeater {
                    model: dots.bar ? 0 : window.pageCount
                    delegate: Rectangle {
                        required property int index
                        anchors.verticalCenter: parent.verticalCenter
                        width: index === window.current ? 20 : 8
                        height: 8
                        radius: 4
                        color: index === window.current ? Tokens.color.accent : Tokens.color.separator
                        Behavior on width {
                            NumberAnimation { duration: Tokens.motion.normal; easing.type: Easing.OutCubic }
                        }
                    }
                }
            }
            Rectangle {
                visible: dots.bar
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 4
                radius: 2
                color: Tokens.color.separator
                Rectangle {
                    height: parent.height
                    radius: 2
                    width: parent.width * (window.current + 1) / Math.max(1, window.pageCount)
                    color: Tokens.color.accent
                    Behavior on width {
                        NumberAnimation { duration: Tokens.motion.normal; easing.type: Easing.OutCubic }
                    }
                }
            }
        }

        QQC2.Button {
            id: nextButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: window.current === window.pageCount - 1 ? i18nc("@action:button", "Start Using @DISTRO_NAME@") : i18nc("@action:button", "Continue")
            highlighted: true
            focus: true
            Keys.onReturnPressed: clicked()
            Keys.onEnterPressed: clicked()
            onClicked: window.next()
        }
    }
}
