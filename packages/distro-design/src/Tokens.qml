/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

pragma Singleton

import QtQuick

import org.kde.kirigami as Kirigami

// Design tokens of @DISTRO_NAME@ (docs/beta1-spec.md, section 6): the one
// place for colours, sizes, radii, spacing, shadows, typography, glass and
// motion. No component writes a colour, a size, a radius, a duration or a
// curve of its own. Sizes are logical pixels; Qt scales them on HiDPI
// screens. The springs are in Motion.
QtObject {
    id: tokens

    // The taskbar layout's size relative to its default (the Size slider
    // of Settings > Dock over its default of 60); the shell sets it. Every
    // taskbar number below is this much of its base value.
    property real taskbarScale: 1.0
    function taskbarPx(base) {
        return Math.round(base * tokens.taskbarScale);
    }

    // Theme: follows the global colour scheme (light or dark).
    readonly property Item themeProbe: Item {
        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false
    }
    // Process-local override for applications with their own appearance
    // picker. System is always the default and follows the active palette.
    property string appearanceOverride: "System"
    readonly property bool dark: appearanceOverride === "Dark" ? true
        : appearanceOverride === "Light" ? false
        : themeProbe.Kirigami.Theme.backgroundColor.hslLightness < 0.5

    readonly property QtObject color: QtObject {
        // Opaque grounds, from the lowest to the most raised: the content
        // of windows, cards and list groups, raised controls and hover.
        readonly property color background: tokens.dark ? "#201E19" : "#F5F1E8"
        readonly property color surface1: tokens.dark ? "#2A2721" : "#FFFDF8"
        readonly property color surface2: tokens.dark ? "#35312A" : "#EAE4D6"

        // Text. Never pure white on dark. The secondary text is as faint
        // as it can be while keeping 4.5:1 (WCAG AA) on every ground,
        // including a row under the pointer or pressed: 74% in the dark
        // theme, 86% in the light one (tests/lint/contrast.py). The
        // tertiary one is for what is disabled.
        readonly property color text: tokens.dark ? "#F3EDE0" : "#26231C"
        readonly property color textSecondary: tokens.dark ? Qt.alpha("#EFE6D3", 0.74) : Qt.alpha("#40392B", 0.86)
        readonly property color textTertiary: tokens.dark ? Qt.alpha("#EFE6D3", 0.30) : Qt.alpha("#4A4436", 0.30)

        // The system accent, chosen in Settings > Appearance (ADR-0175).
        // It appears only where it carries meaning: the logo, a switch
        // that is on, the selected item, the main button of a dialog,
        // progress, the focus ring.
        readonly property color accent: Appearance.accentColor
        // The Selvara green of the logo: fixed, not the accent.
        readonly property color brand: "@DISTRO_COLOR_BRAND@"
        // Dark, solid text on the accent; white only on an accent too dark
        // for it (4.5:1 either way).
        readonly property color textOnAccent: tokens.textOn(accent)
        // The selected item of a list or a sidebar: a warm neutral ground
        // under the normal text.
        readonly property color selectionTint: tokens.dark ? Qt.rgba(1, 0.94, 0.82, 0.14) : Qt.rgba(0.22, 0.17, 0.08, 0.11)
        // The focus ring; darker on the light grounds, where the accent
        // itself has under 3:1.
        readonly property color focusRing: tokens.dark ? accent : Qt.darker(accent, 1.38)

        // Destructive actions: the fill of a button (white text has 4.7:1
        // on it) and the colour of destructive text on the theme's grounds.
        readonly property color destructive: "#C4442F"
        readonly property color destructiveText: tokens.dark ? "#F0836A" : "#B03A26"
        readonly property color textOnDestructive: "#FFFFFF"
        // Count badges: round, red, white bold numerals.
        readonly property color badge: destructive
        readonly property color textOnBadge: "#FFFFFF"
        readonly property color success: tokens.dark ? "#7CC48F" : "#2B7A4B"
        readonly property color warning: tokens.dark ? "#EFBB4E" : "#8F6212"

        // Lines between things: 8% of the text's side of the theme.
        readonly property color separator: tokens.dark ? Qt.rgba(1, 0.94, 0.82, 0.10) : Qt.rgba(0.22, 0.17, 0.08, 0.11)
        readonly property color border: tokens.dark ? Qt.rgba(1, 0.94, 0.82, 0.07) : Qt.rgba(0.22, 0.17, 0.08, 0.10)

        // Controls drawn on glass or on a ground (tiles, fields, rows), by
        // state.
        readonly property color control: tokens.dark ? Qt.rgba(1, 0.94, 0.82, 0.09) : Qt.rgba(0.22, 0.17, 0.08, 0.07)
        readonly property color controlHover: tokens.dark ? Qt.rgba(1, 0.94, 0.82, 0.14) : Qt.rgba(0.22, 0.17, 0.08, 0.11)
        readonly property color controlPressed: tokens.dark ? Qt.rgba(1, 0.94, 0.82, 0.19) : Qt.rgba(0.22, 0.17, 0.08, 0.16)

        // Glass (section 6.6): the fill over the blur and the 1 px light
        // edge at the top of every glass panel.
        readonly property color glass: tokens.glass.fill
        readonly property color glassHighlight: tokens.dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.60)
        // The surfaces of the shell are all the same glass.
        readonly property color bar: glass
        readonly property color dock: glass
        readonly property color panel: glass
        readonly property color tooltip: glass
        // Until the components move to glassHighlight.
        readonly property color glassRim: glassHighlight
        readonly property color glassSheen: "transparent"

        // The window buttons (docs/beta1-signature-features.md 3): their
        // dots take these colours while the pointer is over the window, and
        // the title's colour at rest. The decoration has the same values in
        // its theme.conf (packages/distro-decoration/tools/dot-buttons.py,
        // checked by its test).
        readonly property color windowClose: destructiveText
        readonly property color windowMinimize: warning
        readonly property color windowZoom: success

        // The taskbar layout (docs/design/taskbar-layout): the wide dot
        // under the focused application, the waves of the music playing
        // and the progress of a live activity; a running timer's amber.
        readonly property color taskbarFocus: tokens.dark ? "#8CCBA3" : "#2F7F58"
        readonly property color activityTimer: tokens.dark ? "#F2C46A" : "#9A6A10"
        readonly property color activityTimerGround: Qt.rgba(242 / 255, 184 / 255, 76 / 255, 0.22)
        // The App menu's recent files: a small page in the colour of its
        // kind, its extension at the bottom (docs/design/taskbar-layout).
        readonly property var docTiles: ({
            text: ["#5D6B66", "#323B38"],
            pdf: ["#E5625F", "#A9364A"],
            image: ["#6FC489", "#3F8C5C"],
            sheet: ["#4FC0B0", "#2B8A7F"],
            document: ["#7FB2E8", "#4C7FC4"],
            slides: ["#F0A25A", "#D8604A"],
            media: ["#EF6F8E", "#B8406A"]
        })

        // Until the components move to selectionTint: a filled selection
        // with textOnAccent on it.
        readonly property color selection: accent
        readonly property color shadow: Qt.rgba(0, 0, 0, tokens.dark ? 0.30 : 0.18)
        // Dims the desktop behind a full-screen surface.
        readonly property color scrim: tokens.dark ? ImageTokens.scrimStrong : ImageTokens.scrim
        // The text cursor of a field.
        readonly property color cursor: text
        readonly property color cursorGlow: "transparent"
    }

    // The accents offered in Settings > Appearance (ADR-0175), the default
    // first; the page names them in the same order.
    readonly property var accents: ["@DISTRO_COLOR_ACCENT@", "#6C97C9", "#9A83C4", "#C77B9B", "#D2604A", "#DE8A47", "#E0B04A", "#9A8F7C"]

    // Pictures of windows in both themes side by side (Welcome's choices),
    // whatever the current theme.
    readonly property QtObject preview: QtObject {
        readonly property color windowDark: "#2A2721"
        readonly property color windowLight: "#FFFFFF"
        readonly property color borderDark: "#3A3A3C"
        readonly property color borderLight: "#D1D1D6"
        readonly property color contentDark: "#201E19"
        readonly property color contentLight: "#F5F1E8"
        readonly property color close: "#FF5F57"
        readonly property color minimize: "#FEBC2E"
        readonly property color zoom: "#28C840"
    }

    // A 4 px grid: 4, 8, 12, 16, 20, 24, 32, 40, 48. hair is for the gap
    // between a picture and its label, nothing else.
    readonly property QtObject spacing: QtObject {
        readonly property int hair: 2
        readonly property int xxs: 2
        readonly property int xs: 4
        readonly property int s: 8
        readonly property int m: 12
        readonly property int l: 16
        readonly property int ml: 20
        readonly property int xl: 24
        readonly property int xxl: 32
        readonly property int xxxl: 40
        readonly property int huge: 48
        // Rows are 36 to 44 high, groups have 12 of inner padding and
        // sections stand 24 to 32 apart.
        readonly property int row: 40
        readonly property int rowCompact: 36
        readonly property int rowLarge: 44
        readonly property int group: 12
        readonly property int section: 28
    }

    readonly property QtObject radius: QtObject {
        // By what the thing is.
        readonly property int window: 10
        readonly property int panel: 14
        readonly property int menu: 10
        readonly property int row: 6
        // Tiles and cards inside a panel: inside its corner, never rounder.
        readonly property int tile: 10
        readonly property int dock: 16
        // The floating top bar (ADR-0496).
        readonly property int topBar: 10
        // The taskbar layout: the floating bar, its buttons and status
        // items, the App menu and the popovers of live activities.
        readonly property int taskbar: 14
        readonly property int taskbarButton: 10
        readonly property int taskbarStatus: 8
        readonly property int appMenu: 16
        readonly property int activityPopover: 16
        readonly property int activityArt: 7
        readonly property int activityArtLarge: 12
        // Buttons and fields: a cut corner, not a pill (ADR-0981). Only what
        // is round by nature (a switch, a knob, a dot) is round.
        readonly property int control: 8
        readonly property int pill: control
        // By size, for everything else.
        readonly property int xs: 4
        readonly property int s: 6
        readonly property int m: 10
        readonly property int l: 12
        readonly property int xl: 16
        readonly property int xxl: 22
    }

    // Shadows are small and crisp: a contact shadow and a short soft one,
    // never a wide halo. Each is a vertical offset, a blur and an opacity
    // of black; the light theme uses about 40% less.
    readonly property QtObject shadow: QtObject {
        readonly property real strength: tokens.dark ? 1.0 : 0.6
        // Active windows; inactive ones use half the opacities.
        readonly property QtObject window: QtObject {
            readonly property int contactOffset: 1
            readonly property int contactBlur: 2
            readonly property real contactOpacity: 0.30 * tokens.shadow.strength
            readonly property int offset: 4
            readonly property int blur: 10
            readonly property real opacity: 0.20 * tokens.shadow.strength
        }
        // Panels, menus and popovers.
        readonly property QtObject panel: QtObject {
            readonly property int contactOffset: 1
            readonly property int contactBlur: 2
            readonly property real contactOpacity: 0.25 * tokens.shadow.strength
            readonly property int offset: 3
            readonly property int blur: 8
            readonly property real opacity: 0.18 * tokens.shadow.strength
        }
        // The room a surface leaves around what it draws for the shadow.
        readonly property int margin: 16
        // Until the components move to the two-layer shadows.
        readonly property int panelBlur: 8
        readonly property int panelOffset: 3
        readonly property int smallBlur: 2
        readonly property int smallOffset: 1
    }

    // Typography (ADR-0981). Source Sans 3 for everything on the screen,
    // numbers included: its figures have one width, so a clock or a
    // percentage does not jitter and needs no typewriter face. Geist Mono is
    // only for code: the terminal and the Text Editor. Titles 600, labels
    // 500, body 400; nothing heavier but the numerals of a badge.
    readonly property QtObject font: QtObject {
        // The face of the interface.
        readonly property string family: "Source Sans 3"
        // The face of running text.
        readonly property string textFamily: "Source Sans 3"
        // Large text: titles.
        readonly property string displayFamily: "Source Sans 3"
        // Numbers and technical values.
        readonly property string data: "Source Sans 3"
        readonly property string clockFamily: "Source Sans 3"
        // Figures of the same width, for numbers that change while they
        // show (font.features), so they do not jitter.
        readonly property var tabular: ({ "tnum": 1 })
        // Code: the terminal and the Text Editor.
        readonly property string mono: "Geist Mono"

        // A tag beside a title ("Default").
        readonly property int tag: 11
        // The extension on a recent file's page in the App menu.
        readonly property int docTile: 9
        // The smallest text: the dock's activity total (ADR-0497).
        readonly property int small: 12
        readonly property int caption: 13
        readonly property int label: 15
        readonly property int footnote: 14
        readonly property int body: 15
        readonly property int headline: 17
        readonly property int title: 24
        readonly property int largeTitle: 32
        // The time left of a timer in the taskbar's popover.
        readonly property int activityTime: 40
        readonly property int topBar: 14
        readonly property int clock: 72
        readonly property int display: 72

        readonly property int light: Font.Light
        readonly property int regular: Font.Normal
        readonly property int medium: Font.Medium
        readonly property int semibold: Font.DemiBold
        // Titles are the boldest text there is.
        readonly property int bold: Font.DemiBold
        readonly property int badge: Font.Bold
    }

    // Component sizes.
    readonly property QtObject size: QtObject {
        readonly property int iconSmall: 16
        readonly property int icon: 20
        readonly property int iconMedium: 32
        readonly property int iconLarge: 48
        // The stroke of the line symbols at 100%.
        readonly property real symbolStroke: 1.5
        readonly property int cursor: 32

        readonly property int topBarHeight: 32
        // The floating top bar (ADR-0496): this far from the top, left and
        // right edges, this high.
        readonly property int topBarInset: 8
        readonly property int topBarFloatingHeight: 36
        readonly property int topBarIcon: 18
        readonly property int topBarItemPadding: 10

        readonly property int dockIcon: 64
        readonly property int dockPadding: 8
        readonly property int dockEdgeGap: 8

        readonly property int panelGap: 8
        readonly property int controlCenterWidth: 400
        // The Activity Island's open panel (Nightly 3): as large as its
        // content, between these two widths, with this padding around it,
        // this square for the section buttons inside it and this tile of
        // its module grid. All of them are logical pixels, so Qt scales them
        // with the screen's density and the panel keeps its proportions on
        // every resolution and at every UI scale.
        readonly property int islandMinWidth: 264
        readonly property int islandMaxWidth: 460
        readonly property int islandPadding: 14
        readonly property int islandSection: 28
        readonly property int islandTileWidth: 76
        readonly property int islandTileHeight: 80
        // The timer's ruler and the time it counts, in the numbers' type.
        readonly property int islandRuler: 92
        readonly property int islandTime: 44
        readonly property int tileHeight: 52
        readonly property int notificationWidth: 380
        readonly property int notificationHistoryWidth: 420
        readonly property int notificationHistoryHeight: 600
        readonly property int clipboardWidth: 460
        readonly property int clipboardPreviewWidth: 360
        readonly property int clipboardHeight: 600
        readonly property int spotlightWidth: 760
        readonly property int spotlightBarHeight: 60
        readonly property int spotlightRowHeight: 52
        readonly property int spotlightResultsHeight: 520
        // Launcher above the dock (ADR-0161): six columns of appGridCell.
        readonly property int launcherWidth: 6 * appGridCell + 2 * 16
        readonly property int launcherHeight: 640
        readonly property int launcherSearchWidth: 360
        // Full-screen launcher, on a 1080p screen.
        readonly property int launchpadIcon: 112
        readonly property int launchpadCellWidth: 200
        readonly property int launchpadSearchWidth: 480
        readonly property int launchpadSearchHeight: 44
        readonly property int appGridIcon: 72
        readonly property int appGridCell: 132
        readonly property int rowHeight: 40
        // A plain row of a menu.
        readonly property int menuRowHeight: 30
        // The menus under the icons of the top bar (ADR-0214).
        readonly property int statusMenuWidth: 320
        readonly property int statusMenuListHeight: 360
        readonly property int fieldHeight: 36
        // The column of every page of Settings (ADR-0449): the same width
        // and the same inset on every page, so titles and cards line up.
        readonly property int settingsPageWidth: 680
        readonly property int previewWidth: 240

        // The taskbar layout (Nightly 3, docs/design/taskbar-layout): the
        // bar's height; floating, its gap to the bottom edge and its inset
        // from each side as a share of the screen's width; the padding at
        // its ends; one cell of an application (a 40 px button with a
        // 32 px icon, 4 px apart); the status items, smaller than the
        // application icons; the dots under the running and the focused
        // application. At the default size; they follow taskbarScale.
        readonly property int taskbarHeight: tokens.taskbarPx(54)
        readonly property int taskbarEdgeGap: 12
        readonly property real taskbarSideInset: 0.08
        // Upright, along a side of the screen: the floating bar's inset from
        // the top and the bottom, and the width of its status items.
        readonly property real taskbarEndInset: 0.05
        readonly property int taskbarColumnWidth: tokens.taskbarPx(44)
        readonly property int taskbarPadding: tokens.taskbarPx(10)
        readonly property int taskbarButton: tokens.taskbarPx(40)
        readonly property int taskbarIcon: tokens.taskbarPx(32)
        readonly property int taskbarCell: tokens.taskbarPx(44)
        readonly property int taskbarStatusHeight: Math.max(22, tokens.taskbarPx(32))
        readonly property int taskbarStatusMinWidth: Math.max(22, tokens.taskbarPx(32))
        readonly property int taskbarStatusPadding: tokens.taskbarPx(6)
        readonly property int taskbarStatusIcon: Math.max(13, tokens.taskbarPx(16))
        // The words, the pictures and the spaces of the status items grow
        // and shrink with the bar as their capsules do. The words stop at
        // the smallest size that can be read; upright, where a line has the
        // column's width only, a little below it.
        readonly property int taskbarText: Math.max(11, tokens.taskbarPx(12))
        readonly property int taskbarTextSmall: Math.max(10, tokens.taskbarPx(11))
        readonly property int taskbarTextUpright: Math.max(9, tokens.taskbarPx(11))
        readonly property int taskbarTextFigure: Math.max(12, tokens.taskbarPx(tokens.font.headline))
        readonly property int taskbarArt: tokens.taskbarPx(26)
        readonly property int taskbarSpaceXxs: Math.max(1, tokens.taskbarPx(2))
        readonly property int taskbarSpaceXs: tokens.taskbarPx(4)
        readonly property int taskbarSpaceS: tokens.taskbarPx(8)
        readonly property int taskbarSpaceM: tokens.taskbarPx(12)
        // Two lines of words fit in a status item; below this height the
        // pill says the first one only.
        readonly property bool taskbarTwoLines: taskbarStatusHeight >= 30
        readonly property int taskbarLogo: tokens.taskbarPx(24)
        readonly property int taskbarSeparator: tokens.taskbarPx(24)
        // The dot under a running application: a clear gap below the icon,
        // never on it. To make room the icon stands taskbarIconLift above
        // the middle of the bar, and the button's ground is as high as the
        // icon and its dot.
        readonly property int taskbarDot: tokens.taskbarPx(4)
        readonly property int taskbarDotWide: tokens.taskbarPx(16)
        readonly property int taskbarDotGap: tokens.taskbarPx(3)
        readonly property int taskbarIconLift: tokens.taskbarPx(2)
        readonly property int taskbarButtonHeight: tokens.taskbarPx(46)
        // A popup over the floating bar stands this far from it; over the
        // attached bar a little closer.
        readonly property int taskbarPopupGap: 12
        readonly property int taskbarPopupGapAttached: 8
        // The App menu behind the logo and the popovers of live activities.
        readonly property int appMenuWidth: 540
        readonly property int appMenuIcon: 36
        readonly property int activityPopoverWidth: 320
        readonly property int activityArt: 26
        readonly property int activityGlyph: 15
        readonly property int activityRing: 22
        readonly property int activityArtLarge: 56
    }

    // Blur radii, in logical pixels: the Gaussian sigma of glass (shapes
    // behind stay guessable) and the pictures the shell blurs itself.
    readonly property QtObject blur: QtObject {
        readonly property int glass: 24
        readonly property int launcher: 48
    }

    // Motion. The springs and the choreography are in Motion; these are
    // the plain durations of colour and opacity cross-fades, and the
    // delays before an interaction responds, which express intent and are
    // not scaled.
    readonly property QtObject motion: QtObject {
        readonly property int fast: tokens.duration(120)
        readonly property int normal: tokens.duration(220)
        readonly property int slow: tokens.duration(360)
        readonly property int emphasized: tokens.duration(480)
        readonly property int easing: Easing.OutCubic
        readonly property int easingEmphasized: Appearance.animationLevel === Appearance.Full ? Easing.OutBack : Easing.OutCubic
        readonly property real overshoot: Appearance.animationLevel === Appearance.Full ? 1.2 : 0
        readonly property bool enabled: Appearance.animationLevel !== Appearance.Minimal
        // The taskbar joining the bottom edge and floating again
        // (docs/design/taskbar-layout): 460 ms on cubic-bezier(.22, 1, .36,
        // 1), an ease-out that moves the edges one way only: no start in
        // the other direction, nothing past the end and back; at once at
        // Minimal. The same rule holds for every bar- or dock-sized
        // morph (Motion.morph).
        readonly property int taskbarAttach: tokens.duration(460)
        readonly property var taskbarCurve: [0.22, 1, 0.36, 1, 1, 1]
        // The taskbar's colours and corners change on a plain ease of 380 ms.
        readonly property int taskbarLook: tokens.duration(380)
        // The dock shows after the pointer rests at the edge this long,
        // and hides after it has left for this long (section 4.2).
        readonly property int revealDelay: 120
        readonly property int hideDelay: 400
        readonly property int hoverDelay: 600
        // Window thumbnails above a dock icon (ADR-0211).
        readonly property int previewDelay: 1000
    }

    // Selvara Glass (ADR-0134, section 6.6): a neutral fill over a blurred
    // backdrop, a fine grain so it never looks like plastic, a light edge
    // all around. The fill is #2B2821 at 72% in the dark theme and #FAF6ED
    // at 78% in the light one with the tint setting in the middle; the
    // setting moves it between clearer and more tinted. It never goes
    // below the opacity that keeps body text at 4.5:1 over the backdrop's
    // luminance (WCAG AA). Glass is the opaque surface colour only where
    // blur is impossible (no graphics acceleration) or the user asked for
    // it (Reduce transparency); never because of the animation level.
    // The light of a pane that is dark in both themes.
    readonly property QtObject glassOnDark: QtObject {
        readonly property real rimTop: 0.09
        readonly property real rimSide: 0.05
        readonly property real rimBottom: 0.03
        readonly property real glow: 0.02
        readonly property real sheen: 0.02
        readonly property real shade: 0.04
        readonly property real veil: 0.0
    }

    readonly property QtObject glass: QtObject {
        // Blur needs a graphics card: on OpenGL drawn by the processor the
        // glass is opaque (CLAUDE.md 5.10, ADR-0370).
        readonly property bool blur: !Appearance.reduceTransparency && Appearance.blurAvailable && Appearance.hardwareGraphics
        readonly property color surface: tokens.dark ? "#2B2821" : "#FAF6ED"
        readonly property real base: blur ? (tokens.dark ? 0.72 : 0.78) + (Appearance.glassTint - 0.5) * 0.6 : 1
        readonly property real contrastFloor: tokens.contrastFloor(surface, tokens.dark, Appearance.backdropLuminance)
        // Panels open over other windows, whose colours nobody knows: over a
        // white page dark glass turned grey and its text could not be read.
        // At this density all text keeps 4.5:1 on any backdrop.
        readonly property real panelFloor: tokens.dark ? 0.83 : 0.76
        readonly property color fill: Qt.alpha(surface, Math.max(panelFloor, opacity(1)))
        // The grain: monochrome noise, still, this strong.
        readonly property real grain: 0.03
        // The light of the glass (shaders/glass.frag): the rim where the
        // edge faces up, sideways and down; the glow of its thickness
        // inside the edge; the sheen from the top; the shade at the
        // bottom; and how much richer the colours behind it are.
        readonly property real rimTop: tokens.dark ? tokens.glassOnDark.rimTop : 0.40
        readonly property real rimSide: tokens.dark ? tokens.glassOnDark.rimSide : 0.25
        readonly property real rimBottom: tokens.dark ? tokens.glassOnDark.rimBottom : 0.18
        readonly property real glow: tokens.dark ? tokens.glassOnDark.glow : 0.06
        readonly property real sheen: tokens.dark ? tokens.glassOnDark.sheen : 0.06
        readonly property real shade: tokens.dark ? tokens.glassOnDark.shade : 0.03
        // An even light over the whole surface: on a dark backdrop the
        // glass still reads as a pane, lighter than what is behind.
        readonly property real veil: tokens.dark ? tokens.glassOnDark.veil : 0.0
        // How solid a pane of black glass is (the Activity Island and the
        // buttons around it, dark in both themes): over the light
        // wallpapers it needs more black to stay dark and keep its white
        // text readable.
        readonly property real blackPane: !blur ? 1 : tokens.dark ? 0.5 : 0.84
        readonly property real saturation: 0.25
        // How much of the full blur a pane inside a window takes: clear
        // glass blurs less, as the compositor does for the shell.
        readonly property real depth: Math.min(1, 0.3 + 1.4 * Appearance.glassTint)

        // How much denser a pane of glass inside an application window is
        // than the shell's: behind a window lie other windows with text on
        // them, not only the wallpaper, and the compositor's blur alone
        // leaves their shapes readable (ADR-0454). The factor goes to
        // opacity().
        readonly property real windowPane: 1.5

        function opacity(factor) {
            return Math.min(1, Math.max(contrastFloor, base * factor));
        }
    }

    function linear(channel) {
        return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4);
    }

    // The text on a fill: dark and solid where that reaches 4.5:1, as on
    // the default accent, white otherwise.
    function textOn(background) {
        return contrast("#14261D", background) >= 4.5 ? "#14261D" : "#FFFFFF";
    }

    // WCAG contrast ratio of two colours.
    function contrast(a, b) {
        const la = luminance(Qt.color(a));
        const lb = luminance(Qt.color(b));
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }

    function luminance(c) {
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
    }

    // The lowest opacity of a surface of colour surfaceColor over a backdrop
    // of luminance backdrop that keeps the theme's text at 4.5:1, plus a
    // small margin for the variation the average hides.
    function contrastFloor(surfaceColor, darkTheme, backdrop) {
        const surfaceLum = luminance(surfaceColor);
        const margin = 0.08;
        if (darkTheme) {
            const textLum = 0.88;
            const maxLum = (textLum + 0.05) / 4.5 - 0.05;
            return backdrop <= maxLum ? 0 : Math.min(1, (backdrop - maxLum) / (backdrop - surfaceLum) + margin);
        }
        const textLum = 0.012;
        const minLum = 4.5 * (textLum + 0.05) - 0.05;
        return backdrop >= minLum ? 0 : Math.min(1, (minLum - backdrop) / (surfaceLum - backdrop) + margin);
    }

    // How much a popup of the shell grows or shrinks with its screen
    // (Nightly 3 directive, item 10): the designs are drawn for a screen
    // of 1440 x 900 logical pixels; a smaller or larger one scales the
    // popup's sizes by the smaller of the two ratios, from 0.8 to 1.4.
    // Logical pixels already follow the display's scale factor.
    function screenScale(width, height) {
        if (!(width > 0) || !(height > 0))
            return 1;
        return Math.max(0.8, Math.min(1.4, Math.min(width / 1440, height / 900)));
    }

    // The kind of a file by its extension, for Tokens.color.docTiles.
    function docKind(suffix) {
        const s = String(suffix).toLowerCase();
        if (s === "pdf")
            return "pdf";
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "heic", "tif", "tiff", "bmp"].indexOf(s) >= 0)
            return "image";
        if (["ods", "xls", "xlsx", "csv"].indexOf(s) >= 0)
            return "sheet";
        if (["odt", "doc", "docx", "rtf"].indexOf(s) >= 0)
            return "document";
        if (["odp", "ppt", "pptx", "key"].indexOf(s) >= 0)
            return "slides";
        if (["mp3", "ogg", "flac", "wav", "m4a", "mp4", "mkv", "webm", "mov"].indexOf(s) >= 0)
            return "media";
        return "text";
    }

    // A colour between two, at t from 0 (the first) to 1 (the second).
    function mix(from, to, t) {
        const a = Qt.color(from);
        const b = Qt.color(to);
        const k = Math.max(0, Math.min(1, t));
        return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, a.a + (b.a - a.a) * k);
    }

    function duration(ms) {
        return Math.round(ms * Appearance.animationScale);
    }
}
