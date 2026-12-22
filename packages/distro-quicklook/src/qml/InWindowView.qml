// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import org.@DISTRO_ID@.design

// Quick Look inside another program's window (Files). The host lays this
// item over its whole window, on a see-through ground, and uses only what
// is declared here: openLook, handleKey, closeLook, closeNow, the "active"
// and "closing" states and the signals. The panel and its content exist
// only while a look is open.
Item {
    id: view

    // True from openLook() until the panel has gone.
    readonly property bool active: loader.active
    readonly property bool closing: loader.item !== null && loader.item.closing
    // The selected icon in this item; empty when unknown.
    property rect origin: Qt.rect(0, 0, 0, 0)
    property bool vertical: false

    // The file shown changed: the host selects it.
    signal selected(string path)
    // The panel is about to close: the host may set "origin" again.
    signal originNeeded()
    // The look has ended and nothing of it is left.
    signal closed()

    // Shows current, moving through files in their order (empty: the folder
    // of current). originRect is the selected icon; verticalKeys lets the up
    // and down keys move too. Also shows another file in an open look.
    function openLook(files, current, originRect, verticalKeys) {
        quickLookBackend.holdFrameDriver(true);
        origin = originRect;
        vertical = verticalKeys;
        quickLookBackend.setFiles(files, current);
        loader.active = true;
        // This view has no frames of its own: the window's pace the motion.
        quickLookBackend.paceFrames(loader.item.hostWindow);
        loader.item.look();
    }
    // True when the key belongs to the panel.
    function handleKey(key, modifiers) {
        return loader.item !== null && loader.item.handleKey(key, modifiers);
    }
    // Closes with the animation; closed() follows.
    function closeLook() {
        if (loader.item)
            loader.item.dismiss();
    }
    // Ends the look at once (the host is closing or changes place).
    function closeNow() {
        if (!loader.active)
            return;
        loader.active = false;
        quickLookBackend.clear();
        closed();
    }
    function endIfGone() {
        if (loader.item && !loader.item.live)
            closeNow();
    }

    Connections {
        target: quickLookBackend
        enabled: loader.item !== null
        function onSelected(path) { view.selected(path) }
    }
    // A click beside the panel closes it; nothing reaches the host's window
    // underneath while a look is open.
    MouseArea {
        anchors.fill: parent
        enabled: loader.active
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        Accessible.role: Accessible.Button
        Accessible.name: i18nc("@action:button close the preview", "Close")
        Accessible.onPressAction: view.closeLook()
        onPressed: mouse => {
            const panel = loader.item;
            if (!panel)
                return;
            const card = panel.drawnRect;
            if (mouse.x < card.x || mouse.y < card.y || mouse.x > card.x + card.width || mouse.y > card.y + card.height)
                panel.dismiss();
        }
        onWheel: wheel => wheel.accepted = true
    }
    Loader {
        id: loader
        anchors.fill: parent
        active: false
        sourceComponent: LookPanel {
            id: panel
            backend: quickLookBackend
            maxWidthShare: 0.9
            maxHeightShare: 0.9
            solid: true
            origin: view.origin
            vertical: view.vertical
            onAboutToClose: view.originNeeded()
            // Not from inside the panel's own signal: it is destroyed.
            onFinished: Qt.callLater(view.endIfGone)
            Connections {
                target: panel.Window.window
                function onAfterRendering() { panel.frameDrawn() }
            }
        }
    }
}
