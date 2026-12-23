// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtMultimedia
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// The Quick Look panel (docs/beta1-spec.md): a Selvara Glass card with the
// file shown. It grows out of the selected icon, takes the shape of what it
// shows and shrinks back into the icon. It is used by the Quick Look window
// of the desktop (the area is the screen) and inside the window of Files (the
// area is that window).
//
// Motion (ADR-0930): the panel is laid out once, at its resting place, and
// every motion is a transform of the drawn card, never a change of the
// layout or of the window: a spring from the icon to the place (progress), a
// spring from the old shape to the new (reshape) and a slide between two
// files (slide). Each motion starts only after the frame that holds its
// first picture has been drawn, so that building the items, loading shaders
// and decoding a picture never happen inside it. The shape arrives first;
// the picture and then the controls fade in after it.
//
// The host sets the area, the selected icon's place in it, calls look(), and
// calls frameDrawn() after each frame.
Item {
    id: panel

    // The files and what is known about the one shown (QuickLookBackend).
    required property var backend
    // The space the panel lives in, and the share of it the panel may take.
    property real areaWidth: width
    property real areaHeight: height
    property real maxWidthShare: 0.82
    property real maxHeightShare: 0.84
    // Where the area starts in this item (the desktop window covers only
    // the part of the screen the panel travels in).
    property real offsetX: 0
    property real offsetY: 0
    // The selected icon in the area; empty when unknown.
    property rect origin: Qt.rect(0, 0, 0, 0)
    // The up and down keys move between files too (list view).
    property bool vertical: false
    // The surface under the glass is opaque: inside another window nothing
    // blurs what is behind the panel.
    property bool solid: false
    // The window that draws this panel (a view in a widget window has an
    // offscreen one).
    readonly property var hostWindow: Window.window

    readonly property string kind: backend.kind
    // Between look() and the end of the closing animation.
    property bool live: false
    property bool closing: false
    property int turn: 0
    property bool fullscreen: false
    // The panel is about to be shown at these rectangles of the area (the
    // desktop window covers them).
    signal travels(var rects)
    // The panel is about to close: the host may bring "origin" up to date.
    signal aboutToClose()
    // The closing animation has ended.
    signal finished()
    // The first frame of a look is on screen.
    signal firstFrame()
    signal framesMeasured(string animation, var intervals)

    // The panel takes the content's shape within the area.
    readonly property real contentAspect: backend.contentAspect > 0.1 ? backend.contentAspect : 4 / 3
    readonly property real maxPanelW: Math.min(areaWidth * maxWidthShare, 1100)
    readonly property real maxPanelH: Math.min(areaHeight * maxHeightShare, 820)
    readonly property real edgeRoom: Tokens.spacing.m
    // A folder, a song, a file with nothing to draw: only a symbol and a few
    // lines, so the panel is only as large as those want.
    readonly property bool compactContent: kind === "folder" || kind === "other" || kind === "audio" || backend.failed
    readonly property real fitW: Math.max(1, Math.min(areaWidth - edgeRoom * 2,
        compactContent ? 560 : Math.max(520, Math.min(maxPanelW, maxPanelH * contentAspect))))
    readonly property real fitH: Math.max(1, Math.min(areaHeight - edgeRoom * 2,
        compactContent ? 320 : Math.max(360, Math.min(maxPanelH, fitW / contentAspect))))
    // The largest place the panel can rest at, whatever the file: what the
    // desktop window covers, so that it never has to change size between
    // two files.
    readonly property rect largestRestRect: {
        const w = Math.max(1, Math.min(areaWidth - edgeRoom * 2, Math.max(520, maxPanelW)));
        const h = Math.max(1, Math.min(areaHeight - edgeRoom * 2, Math.max(360, maxPanelH)));
        return Qt.rect(Math.round((areaWidth - w) / 2), Math.round((areaHeight - h) / 2), Math.round(w), Math.round(h));
    }
    // Image zoom and pan (pinch or Ctrl+wheel).
    property real zoom: 1.0
    property real panX: 0
    property real panY: 0

    readonly property bool hasOrigin: origin.width > 0 && origin.height > 0
    // Where the panel rests.
    readonly property rect restRect: fullscreen ? Qt.rect(0, 0, areaWidth, areaHeight)
                                                : Qt.rect(Math.round((areaWidth - fitW) / 2), Math.round((areaHeight - fitH) / 2), Math.round(fitW), Math.round(fitH))
    readonly property int shadowRoom: 48
    // The panel's rectangle now: set once for each shape (a new file, full
    // screen), never animated; the motion is in the transforms.
    property real panelX: 0
    property real panelY: 0
    property real panelW: 0
    property real panelH: 0
    // The picture the software surround is cut from (see BorderImage in
    // the card): made at the first look, again when light and dark change.
    property url chromeImage: ""
    readonly property int chromeEdge: shadowRoom + Tokens.radius.panel + 1
    readonly property bool chromeTiles: String(chromeImage) !== "" && liveChrome.plain
    function makeChromeImage() {
        if (String(chromeImage) !== "" || !liveChrome.plain)
            return;
        chromeTemplate.grabToImage(result => { panel.chromeImage = result.url; });
    }
    Connections {
        target: Tokens
        function onDarkChanged() { panel.chromeImage = ""; }
    }
    Item {
        id: chromeTemplate
        // Outside the surface's visible part; drawn only into the picture.
        x: -width - 10
        visible: String(panel.chromeImage) === ""
        width: panel.chromeEdge * 2 + 128
        height: width
        ChromeLayers {
            solid: panel.solid
            anchors.fill: parent
            anchors.margins: panel.shadowRoom
        }
    }
    // Heavy content (a player, colours of code) waits until the panel has
    // come to rest, so that it never takes the main thread mid-animation.
    readonly property bool contentSettled: live && !closing && !travelling
    property bool highlightPending: false
    function highlightNow() {
        if (highlightPending && contentSettled) {
            highlightPending = false;
            backend.attachHighlighter(textView.textDocument, Tokens.dark);
        }
    }
    onContentSettledChanged: {
        if (contentSettled)
            contentChanged();
        highlightNow();
        settleMedia();
    }
    // The player's file changes only while the panel rests: loading or
    // unloading a player mid-animation took the main thread for frames.
    property url mediaUrl: ""
    function settleMedia() {
        if (!contentSettled)
            return;
        const wanted = kind === "video" || kind === "audio" ? backend.url : "";
        if (String(mediaUrl) !== String(wanted))
            mediaUrl = wanted;
    }
    onKindChanged: settleMedia()
    onHighlightPendingChanged: highlightNow()

    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    // ---- Motion ---------------------------------------------------------

    // From the selected icon (0) to the place the panel rests at (1): a
    // spring of the window preset, which passes the place by a hair and
    // settles; closing is critically damped, so the panel never goes
    // through the icon.
    property real progress: 0
    Spring on progress {
        id: progressSpring
        preset: panel.closing ? Motion.page : Motion.window
        reduced: Spring.Fade
    }
    // From the shape of the file before (0) to the shape of this one (1).
    property real reshape: 1
    Spring on reshape {
        id: reshapeSpring
        preset: Motion.page
    }
    // From the file before (0) to this one (1), sliding in the direction of
    // the arrow.
    property real slide: 1
    property int slideDir: 0
    Spring on slide {
        id: slideSpring
        preset: Motion.page
        reduced: Spring.Fade
    }
    function ease(x, from, to) {
        const t = Math.max(0, Math.min(1, (x - from) / (to - from)));
        return t * t * (3 - 2 * t);
    }
    // A motion waits for the next frame to be drawn before it starts: the
    // frame that holds its first picture (items built, shaders loaded, the
    // new file laid out) is drawn at the starting position, so none of that
    // work lands in the motion. goGuard starts it anyway if no frame comes.
    property bool pendingGo: false
    // A step waits for the picture of the new file as well, for a moment.
    property bool stepGate: false
    property string lookAnimation: "open"
    function arm() {
        pendingGo = true;
        goGuard.restart();
    }
    function contentReady() {
        return !stepGate || kind !== "image" || imageStage.animatedPicture || stillPicture.status !== Image.Loading;
    }
    function go() {
        if (!pendingGo || !live)
            return;
        pendingGo = false;
        stepGate = false;
        goGuard.stop();
        if (!closing)
            progress = 1;
        reshape = 1;
        slide = 1;
    }
    Timer {
        id: goGuard
        interval: 300
        onTriggered: panel.go()
    }
    readonly property bool travelling: pendingGo || progressSpring.running || reshapeSpring.running || slideSpring.running
    onTravellingChanged: measure(travelling, closing ? "close" : lookAnimation)

    // The panel as drawn: a scale and a move from the icon (or, without
    // one, from a little smaller) to the place, then the same from the old
    // shape to the new. Nothing is laid out again.
    readonly property bool useOrigin: hasOrigin && !fullscreen
    readonly property real shapeP: Motion.reduced ? 1 : progress
    readonly property real startScale: useOrigin ? Math.min(0.9, Math.max(0.05, origin.width / Math.max(1, panelW))) : Motion.windowOpenScale
    readonly property real growScale: startScale + (1 - startScale) * shapeP
    readonly property real growDX: useOrigin ? (origin.x + origin.width / 2 - (panelX + panelW / 2)) * (1 - shapeP) : 0
    readonly property real growDY: useOrigin ? (origin.y + origin.height / 2 - (panelY + panelH / 2)) * (1 - shapeP) : 0
    // The panel as drawn now, on the screen.
    readonly property rect drawnRect: Qt.rect(panelX + panelW / 2 + growDX - panelW * growScale / 2, panelY + panelH / 2 + growDY - panelH * growScale / 2,
                                              panelW * growScale, panelH * growScale)
    property rect reshapeFrom: Qt.rect(0, 0, 0, 0)
    // The rectangle drawn now by the reshape alone.
    function drawnRestRect() {
        if (reshape >= 1 || reshapeFrom.width <= 0)
            return Qt.rect(panelX, panelY, panelW, panelH);
        const w = reshapeFrom.width + (panelW - reshapeFrom.width) * reshape;
        const h = reshapeFrom.height + (panelH - reshapeFrom.height) * reshape;
        const cx = reshapeFrom.x + reshapeFrom.width / 2 + (panelX + panelW / 2 - reshapeFrom.x - reshapeFrom.width / 2) * reshape;
        const cy = reshapeFrom.y + reshapeFrom.height / 2 + (panelY + panelH / 2 - reshapeFrom.y - reshapeFrom.height / 2) * reshape;
        return Qt.rect(cx - w / 2, cy - h / 2, w, h);
    }
    readonly property real reshapeSX: reshape >= 1 || panelW <= 0 ? 1 : (reshapeFrom.width + (panelW - reshapeFrom.width) * reshape) / panelW
    readonly property real reshapeSY: reshape >= 1 || panelH <= 0 ? 1 : (reshapeFrom.height + (panelH - reshapeFrom.height) * reshape) / panelH
    readonly property real reshapeDX: reshape >= 1 ? 0 : (reshapeFrom.x + reshapeFrom.width / 2 - panelX - panelW / 2) * (1 - reshape)
    readonly property real reshapeDY: reshape >= 1 ? 0 : (reshapeFrom.y + reshapeFrom.height / 2 - panelY - panelH / 2) * (1 - reshape)
    // What shows at each moment: the card (its glass and shadow) at once, the
    // picture once the shape is nearly there, the controls after it.
    readonly property real cardP: live ? Math.max(0.004, ease(progress, 0, 0.2)) : 0
    readonly property real previewP: ease(progress, 0.25, 0.75)
    readonly property real chromeP: ease(progress, 0.6, 1.0)
    readonly property real slideShift: Motion.reduced ? 0 : 40
    // Where the panel's glass can be blurred by the compositor: only at
    // rest, because KWin rebuilds its blur textures every time the blurred
    // region changes size, which was every frame of the motion (ADR-0911).
    // Before, the glass is a little more opaque and settles into the blur.
    readonly property bool blurReady: live && !closing && !pendingGo && !progressSpring.running && progress > 0.99 && !reshapeSpring.running && reshape >= 1
    readonly property rect blurArea: Qt.rect(panelX, panelY, panelW, panelH)
    property real solidify: blurReady ? 0 : 1
    Behavior on solidify {
        enabled: Tokens.glass.blur && !panel.solid
        NumberAnimation { duration: panel.blurReady && !Motion.reduced ? 160 : 0 }
    }

    function place(r) {
        panelX = r.x; panelY = r.y; panelW = r.width; panelH = r.height;
    }
    // A new shape (another file, full screen): the panel is laid out once at
    // its new place and drawn from the old rectangle to the new one.
    function moveTo(r, animate) {
        const from = drawnRestRect();
        reshapeSpring.jump(1);
        place(r);
        if (!animate || from.width <= 0 || from.height <= 0)
            return;
        reshapeFrom = from;
        reshapeSpring.jump(0);
        lookAnimation = "step";
        arm();
    }
    function look() {
        if (live && closing) {
            // Looked at again while it was closing: it turns round where it
            // is.
            closing = false;
            closeGuard.stop();
            resetZoom();
            turn = 0;
            moveTo(restRect, true);
            progress = 1;
            return;
        }
        player.stop();
        // Loaded again once the panel rests, so a video or a song that is
        // opened again starts again.
        mediaUrl = "";
        closing = false;
        fullscreen = false;
        turn = 0;
        zoom = 1.0; panX = 0; panY = 0;
        pendingStep = 0;
        stepGate = false;
        reshapeSpring.jump(1);
        slideSpring.jump(1);
        slideDir = 0;
        // The panel is laid out once, at its place; it grows out of the
        // icon by a scale and a move of the drawn item, so no frame of the
        // animation lays the content out again.
        placedArea = Qt.size(areaWidth, areaHeight);
        place(restRect);
        travels([largestRestRect, hasOrigin ? origin : Qt.rect(0, 0, 0, 0)]);
        progressSpring.jump(0);
        shownAtStart = true;
        highlightPending = kind === "text";
        lookAnimation = "open";
        live = true;
        arm();
    }
    function dismiss() {
        if (closing || !live) {
            return;
        }
        aboutToClose();
        closing = true;
        player.pause();
        pendingGo = false;
        stepGate = false;
        goGuard.stop();
        progress = 0;
        if (progressSpring.running)
            closeGuard.restart();
        else
            endClose();
    }
    function endClose() {
        if (!closing || !live)
            return;
        closeGuard.stop();
        live = false;
        player.stop();
        finished();
    }
    Connections {
        target: progressSpring
        function onSettled() { panel.endClose() }
    }
    Timer {
        id: closeGuard
        interval: 1500
        onTriggered: panel.endClose()
    }
    // A new file or full screen: the panel travels to its new shape. A new
    // size of the area places it at once.
    property size placedArea: Qt.size(0, 0)
    onRestRectChanged: if (live && !closing) {
        const resized = placedArea.width !== areaWidth || placedArea.height !== areaHeight;
        placedArea = Qt.size(areaWidth, areaHeight);
        if (fullscreen)
            travels([restRect]);
        moveTo(restRect, !(resized || Motion.reduced));
    }
    // The keys of the panel for a host without its own shortcuts. True when
    // the key was one of them.
    function handleKey(key, modifiers) {
        if (!live || closing) {
            return false;
        }
        if (key === Qt.Key_Space || key === Qt.Key_Escape) {
            fullscreen ? fullscreen = false : dismiss();
        } else if (key === Qt.Key_F11) {
            fullscreen = !fullscreen;
        } else if (key === Qt.Key_0 && (modifiers & Qt.ControlModifier)) {
            resetZoom();
        } else if (key === Qt.Key_Left || (vertical && key === Qt.Key_Up)) {
            step(false);
        } else if (key === Qt.Key_Right || (vertical && key === Qt.Key_Down)) {
            step(true);
        } else {
            return false;
        }
        return true;
    }
    function resetZoom() {
        zoom = 1.0; panX = 0; panY = 0;
    }
    function measure(running, name) {
        if (running) {
            frameTimes = [];
            lastFrame = 0;
        } else {
            framesMeasured(name, frameTimes);
        }
    }
    // The first frame of each look (the time is logged for the budget).
    property bool shownAtStart: false
    // Frame times of the panel's animations, for the timing log.
    property var frameTimes: []
    property real lastFrame: 0
    function frameDrawn() {
        const now = Date.now();
        if (travelling && lastFrame > 0) {
            frameTimes.push(now - lastFrame);
        }
        lastFrame = now;
        if (shownAtStart && live) {
            shownAtStart = false;
            firstFrame();
            Qt.callLater(panel.makeChromeImage);
        }
        // The picture of the file shown is in the frame just drawn. After
        // the draw, not inside it.
        if (pendingStep !== 0) {
            Qt.callLater(panel.applyStep);
        } else if (pendingGo && contentReady()) {
            Qt.callLater(panel.go);
        }
    }

    // The arrows change the file in place: the panel keeps a picture of the
    // file it showed, slides it out and slides the next one in.
    function step(forward) {
        // A playing video stops before its picture is kept for the slide:
        // decoding it on during the slide cost more than a frame each time.
        const wasPlaying = player.playbackState === MediaPlayer.PlayingState;
        player.pause();
        pendingStep = forward ? 1 : -1;
        if (snapshotFresh && !wasPlaying && !(kind === "image" && /\.(gif|apng)$/i.test(backend.path))) {
            // The picture of what is shown was taken while the panel rested:
            // the slide starts at once, with no frame spent taking it.
            Qt.callLater(panel.applyStep);
        } else {
            frozen.scheduleUpdate();
        }
    }
    // The picture of the file shown for the next slide, taken while the
    // panel rests and taken again whenever what is shown changes (a
    // picture or page arriving, scrolling, zoom, a playing video).
    property bool snapshotFresh: false
    function contentChanged() {
        snapshotFresh = false;
        snapshotTimer.restart();
    }
    Timer {
        id: snapshotTimer
        interval: 350
        onTriggered: {
            if (!panel.contentSettled || player.playbackState === MediaPlayer.PlayingState)
                return;
            frozen.scheduleUpdate();
            panel.snapshotFresh = true;
        }
    }
    onZoomChanged: contentChanged()
    onPanXChanged: contentChanged()
    onPanYChanged: contentChanged()
    onTurnChanged: contentChanged()
    Connections {
        target: panel.backend
        function onChanged() { panel.contentChanged() }
        function onDetailsChanged() { panel.contentChanged() }
    }
    Connections {
        target: player
        function onPlaybackStateChanged() { panel.contentChanged() }
        function onPositionChanged() { if (player.playbackState === MediaPlayer.PlayingState) panel.snapshotFresh = false }
    }
    property int pendingStep: 0
    function applyStep() {
        if (pendingStep === 0) {
            return;
        }
        const forward = pendingStep > 0;
        pendingStep = 0;
        // The old picture stays where it is while the new file is loaded
        // and laid out (the frame that does it shows no change); the slide
        // starts after that frame.
        slideDir = forward ? 1 : -1;
        slideSpring.jump(0);
        stepGate = true;
        lookAnimation = "step";
        zoom = 1.0; panX = 0; panY = 0; turn = 0;
        forward ? backend.next() : backend.previous();
        arm();
    }

    Item {
        id: card
        x: panel.panelX - panel.offsetX
        y: panel.panelY - panel.offsetY
        width: panel.panelW
        height: panel.panelH
        opacity: panel.cardP
        transform: [
            Scale {
                origin.x: card.width / 2
                origin.y: card.height / 2
                xScale: panel.growScale
                yScale: panel.growScale
            },
            Translate {
                x: panel.growDX
                y: panel.growDY
            },
            Scale {
                origin.x: card.width / 2
                origin.y: card.height / 2
                xScale: panel.reshapeSX
                yScale: panel.reshapeSY
            },
            Translate {
                x: panel.reshapeDX
                y: panel.reshapeDY
            }
        ]

        Accessible.role: Accessible.Dialog
        Accessible.name: backend.name
        Accessible.description: i18nc("@info screen reader: position in the files Quick Look moves through", "File %1 of %2", backend.position, backend.count)

        // The shadow, the card's surface and its glass, drawn once into one
        // texture and then only moved and scaled with the panel: with
        // software rendering the two blurred shadows and the glass cost a
        // full pass over the panel on every frame. The glass here blurs
        // nothing of its own (KWin blurs behind the window), so the texture
        // changes only when the panel's size does.
        Item {
            id: chrome
            anchors.fill: parent
            anchors.margins: -panel.shadowRoom
            visible: !panel.chromeTiles
            layer.enabled: visible
            layer.smooth: true
            ChromeLayers {
                id: liveChrome
                solid: panel.solid
                solidify: panel.solidify
                anchors.fill: parent
                anchors.margins: panel.shadowRoom
            }
        }
        // With software rendering (plain glass, the same all over), the
        // panel's surround is cut from one small picture of it made once
        // (corners kept, edges and middle repeated), so a panel of a new
        // size needs no new blurred shadow either.
        BorderImage {
            anchors.fill: parent
            anchors.margins: -panel.shadowRoom
            visible: panel.chromeTiles
            source: panel.chromeImage
            border.left: panel.chromeEdge
            border.right: panel.chromeEdge
            border.top: panel.chromeEdge
            border.bottom: panel.chromeEdge
            horizontalTileMode: BorderImage.Repeat
            verticalTileMode: BorderImage.Repeat
            cache: false
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.m
                Layout.leftMargin: Tokens.spacing.m
                Layout.rightMargin: Tokens.spacing.m
                spacing: Tokens.spacing.xs
                opacity: panel.chromeP
                QQC2.ToolButton {
                    icon.name: "window-close-symbolic"
                    display: QQC2.AbstractButton.IconOnly
                    Accessible.name: i18nc("@action:button close the preview", "Close")
                    onClicked: panel.dismiss()
                }
                QQC2.ToolButton {
                    icon.name: panel.fullscreen ? "view-restore-symbolic" : "view-fullscreen-symbolic"
                    display: QQC2.AbstractButton.IconOnly
                    Accessible.name: panel.fullscreen ? i18nc("@action:button", "Leave full screen") : i18nc("@action:button", "Full screen")
                    onClicked: panel.fullscreen = !panel.fullscreen
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideMiddle
                    textFormat: Text.PlainText
                    text: backend.name
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.headline
                    font.weight: Tokens.font.semibold
                    Accessible.role: Accessible.Heading
                    Accessible.name: backend.name
                }
                QQC2.ToolButton {
                    visible: panel.kind === "image"
                    icon.name: "object-rotate-right-symbolic"
                    display: QQC2.AbstractButton.IconOnly
                    Accessible.name: i18nc("@action:button rotate the picture", "Rotate")
                    onClicked: panel.turn = (panel.turn + 90) % 360
                }
                QQC2.ToolButton {
                    icon.name: "document-send-symbolic"
                    display: QQC2.AbstractButton.IconOnly
                    Accessible.name: i18nc("@action:button copy the file to share it", "Share")
                    QQC2.ToolTip.text: i18nc("@info:tooltip", "Copy the file")
                    onClicked: backend.share()
                }
                Text {
                    visible: panel.kind === "pdf" && backend.pageCount > 0
                    text: i18ncp("@info number of pages of a PDF document", "%1 page", "%1 pages", backend.pageCount)
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
            }

            Item {
                id: stage
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: Tokens.spacing.m
                clip: true
                opacity: panel.previewP

                // The file shown, sliding in: moved and faded by the
                // slide, never laid out again.
                Item {
                    id: newLayer
                    anchors.fill: parent
                    opacity: panel.slideDir === 0 ? 1 : panel.ease(panel.slide, 0.15, 0.85)
                    transform: Translate { x: panel.slideDir * panel.slideShift * (1 - panel.slide) }

                Item {
                    id: stageContent
                    anchors.fill: parent

                    // Pictures: fit, zoom with the wheel or a pinch, drag to pan.
                    Item {
                        id: imageStage
                        anchors.fill: parent
                        visible: panel.kind === "image"
                        clip: true
                        // Decoded at the size it is shown (larger only while
                        // zoomed in), off the main thread, and kept: the
                        // arrows find the next picture already decoded.
                        readonly property bool animatedPicture: /\.(gif|apng)$/i.test(backend.path)
                        readonly property size shownSize: panel.zoom > 1.01 ? Qt.size(2400, 2400)
                            : Qt.size(Math.ceil(imageStage.width * Screen.devicePixelRatio), Math.ceil(imageStage.height * Screen.devicePixelRatio))
                        Image {
                            id: stillPicture
                            anchors.fill: parent
                            onStatusChanged: panel.contentChanged()
                            visible: !imageStage.animatedPicture
                            source: imageStage.visible && !imageStage.animatedPicture ? backend.url : ""
                            asynchronous: true
                            cache: true
                            fillMode: Image.PreserveAspectFit
                            autoTransform: true
                            rotation: panel.turn
                            sourceSize: imageStage.shownSize
                            scale: Math.max(1, Math.min(4, panel.zoom * (pinch.active ? pinch.activeScale : 1)))
                            x: panel.panX + (panDrag.active ? panDrag.activeTranslation.x : 0)
                            y: panel.panY + (panDrag.active ? panDrag.activeTranslation.y : 0)
                            Accessible.role: Accessible.Graphic
                            Accessible.name: backend.name
                        }
                        AnimatedImage {
                            anchors.fill: parent
                            visible: imageStage.animatedPicture
                            source: imageStage.visible && imageStage.animatedPicture ? backend.url : ""
                            asynchronous: true
                            cache: false
                            fillMode: Image.PreserveAspectFit
                            autoTransform: true
                            rotation: panel.turn
                            sourceSize: imageStage.shownSize
                            scale: stillPicture.scale
                            x: stillPicture.x
                            y: stillPicture.y
                            Accessible.role: Accessible.Graphic
                            Accessible.name: backend.name
                        }
                        // The pictures before and after, decoded ahead into
                        // the same cache at the same size.
                        Repeater {
                            model: [-1, 1]
                            delegate: Image {
                                required property int modelData
                                visible: false
                                asynchronous: true
                                cache: true
                                autoTransform: true
                                sourceSize: imageStage.shownSize
                                source: panel.live && !panel.closing && !panel.travelling ? backend.neighbourPicture(modelData) : ""
                            }
                        }
                        WheelHandler {
                            acceptedModifiers: Qt.ControlModifier
                            onWheel: event => {
                                const next = panel.zoom * (event.angleDelta.y > 0 ? 1.1 : 1 / 1.1);
                                panel.zoom = Math.max(1, Math.min(4, next));
                                if (panel.zoom === 1) { panel.panX = 0; panel.panY = 0; }
                            }
                        }
                        // The picture follows the fingers while they move.
                        PinchHandler {
                            id: pinch
                            target: null
                            onActiveChanged: if (!active) panel.zoom = Math.max(1, Math.min(4, panel.zoom * activeScale))
                        }
                        DragHandler {
                            id: panDrag
                            enabled: panel.zoom > 1
                            onActiveChanged: if (!active) {
                                panel.panX += activeTranslation.x;
                                panel.panY += activeTranslation.y;
                            }
                        }
                    }

                    // PDF documents, page after page.
                    ListView {
                        id: pages
                        anchors.fill: parent
                        onContentYChanged: panel.contentChanged()
                        visible: panel.kind === "pdf"
                        model: visible ? backend.pageCount : 0
                        spacing: Tokens.spacing.m
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        cacheBuffer: height * 2
                        QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
                        delegate: Image {
                            onStatusChanged: panel.contentChanged()
                            required property int index
                            width: pages.width - Tokens.spacing.m * 2
                            x: Tokens.spacing.m
                            height: implicitHeight > 0 ? width * implicitHeight / implicitWidth : width * 1.3
                            asynchronous: true
                            cache: false
                            fillMode: Image.PreserveAspectFit
                            sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                            source: "image://quicklook/" + index + "/" + encodeURIComponent(backend.path)
                            Accessible.role: Accessible.Graphic
                            Accessible.name: i18nc("@info screen reader: a page of a PDF document", "Page %1 of %2", index + 1, backend.pageCount)
                        }
                    }

                    // Video and music.
                    VideoOutput {
                        id: videoOutput
                        anchors.fill: parent
                        visible: panel.kind === "video"
                        fillMode: VideoOutput.PreserveAspectFit
                    }
                    // The video's thumbnail while the player starts: a long
                    // video is on screen as soon as the panel is.
                    Image {
                        anchors.fill: parent
                        visible: panel.kind === "video" && !backend.failed && (String(panel.mediaUrl) === "" || player.position <= 0)
                        source: panel.kind === "video" ? backend.poster : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: false
                        Accessible.ignored: true
                    }
                    MediaPlayer {
                        id: player
                        // Started once the panel has come to rest: opening a
                        // player mid-animation took the main thread for
                        // several frames.
                        source: panel.mediaUrl
                        videoOutput: videoOutput
                        audioOutput: AudioOutput {}
                        onMediaStatusChanged: if (mediaStatus === MediaPlayer.LoadedMedia && !panel.closing) play()
                    }

                    // Text and code.
                    QQC2.ScrollView {
                        id: textScroll
                        anchors.fill: parent
                        visible: panel.kind === "text"
                        Connections {
                            target: textScroll.contentItem
                            ignoreUnknownSignals: true
                            function onContentYChanged() { panel.contentChanged() }
                            function onContentXChanged() { panel.contentChanged() }
                        }
                        TextEdit {
                            id: textView
                            readOnly: true
                            selectByMouse: true
                            textFormat: TextEdit.PlainText
                            text: backend.text
                            wrapMode: TextEdit.NoWrap
                            color: Tokens.color.text
                            padding: Tokens.spacing.m
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                            Accessible.role: Accessible.StaticText
                            Accessible.name: backend.name
                            // Colours once the panel has come to rest.
                            onTextChanged: panel.highlightPending = true
                        }
                    }

                    // Folders and files that have no preview.
                    RowLayout {
                        anchors.centerIn: parent
                        width: parent.width - Tokens.spacing.xxl * 2
                        spacing: Tokens.spacing.xxl
                        visible: panel.kind === "folder" || panel.kind === "other" || backend.failed || panel.kind === "audio"
                        Kirigami.Icon {
                            implicitWidth: 128
                            implicitHeight: 128
                            source: panel.kind === "folder" ? "folder" : backend.iconName
                            fallback: panel.kind === "folder" ? "folder" : "application-x-executable"
                            Accessible.role: Accessible.Graphic
                            Accessible.name: backend.name
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.xs
                            Text {
                                Layout.fillWidth: true
                                text: backend.name
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                color: Tokens.color.text
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.title
                                font.weight: Tokens.font.semibold
                            }
                            Text {
                                Layout.fillWidth: true
                                text: backend.typeName
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Tokens.color.textSecondary
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.body
                            }
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                visible: backend.details.length > 0
                                text: backend.details
                                color: Tokens.color.textSecondary
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.body
                            }
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                visible: panel.kind === "other" || backend.failed
                                text: backend.failed ? i18nc("@info", "This file could not be shown. Open it to see what is inside.")
                                                       : i18nc("@info", "There is no preview for this kind of file.")
                                color: Tokens.color.textSecondary
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.body
                            }
                        }
                    }
                }
                }
                // The file shown before an arrow, sliding out the other way
                // and fading as the new one slides in.
                ShaderEffectSource {
                    id: frozen
                    anchors.fill: parent
                    sourceItem: stageContent
                    live: false
                    // Kept in the scene at opacity 0 once the slide is over,
                    // so scheduleUpdate() takes the picture without drawing it.
                    opacity: panel.slideDir === 0 ? 0 : 1 - panel.ease(panel.slide, 0, 0.55)
                    transform: Translate { x: -panel.slideDir * panel.slideShift * panel.slide }
                }
            }

            // Play, pause and position of a video or a song.
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.xl
                Layout.rightMargin: Tokens.spacing.xl
                Layout.bottomMargin: Tokens.spacing.s
                spacing: Tokens.spacing.m
                visible: panel.kind === "video" || panel.kind === "audio"
                opacity: panel.chromeP
                QQC2.Button {
                    icon.name: player.playbackState === MediaPlayer.PlayingState ? "media-playback-pause" : "media-playback-start"
                    display: QQC2.AbstractButton.IconOnly
                    Accessible.name: player.playbackState === MediaPlayer.PlayingState ? i18nc("@action:button", "Pause") : i18nc("@action:button", "Play")
                    onClicked: player.playbackState === MediaPlayer.PlayingState ? player.pause() : player.play()
                }
                QQC2.Slider {
                    Layout.fillWidth: true
                    from: 0
                    to: Math.max(1, player.duration)
                    value: player.position
                    Accessible.name: i18nc("@info:tooltip", "Position")
                    onMoved: player.setPosition(value)
                }
                Text {
                    text: i18nc("@info elapsed and total time of a video or a song", "%1 / %2",
                                Qt.formatTime(new Date(player.position), "mm:ss"),
                                Qt.formatTime(new Date(player.duration), "mm:ss"))
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                opacity: panel.chromeP
                color: Tokens.color.separator
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.margins: Tokens.spacing.m
                Layout.leftMargin: Tokens.spacing.xl
                Layout.rightMargin: Tokens.spacing.xl
                spacing: Tokens.spacing.m
                opacity: panel.chromeP
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: backend.typeName
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: backend.truncated ? i18nc("@info", "Showing the start of the file only.") : (panel.kind === "folder" ? "" : backend.details)
                        visible: text.length > 0
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.caption
                    }
                }
                // Where this file is among the ones around it.
                Text {
                    visible: backend.count > 1
                    text: i18nc("@info position in the files the preview moves through", "%1 of %2", backend.position, backend.count)
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.features: Tokens.font.tabular
                    font.pixelSize: Tokens.font.label
                }
                QQC2.ToolButton {
                    visible: backend.count > 1
                    icon.name: "go-previous-symbolic"
                    display: QQC2.AbstractButton.IconOnly
                    Accessible.name: i18nc("@action:button show the file before this one", "Previous")
                    onClicked: panel.step(false)
                }
                QQC2.ToolButton {
                    visible: backend.count > 1
                    icon.name: "go-next-symbolic"
                    display: QQC2.AbstractButton.IconOnly
                    Accessible.name: i18nc("@action:button show the file after this one", "Next")
                    onClicked: panel.step(true)
                }
                QQC2.Button {
                    highlighted: true
                    text: backend.appName.length > 0 ? i18nc("@action:button %1 is the name of an app", "Open with %1", backend.appName)
                                                       : i18nc("@action:button", "Open")
                    onClicked: {
                        backend.openWithDefault();
                        panel.dismiss();
                    }
                }
            }
        }
    }
}
