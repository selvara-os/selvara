// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Effects

import org.@DISTRO_ID@.design

// Shows one page and changes pages with the blur cross-dissolve of the
// motion system (docs/beta1-spec.md 7.3): the old page blurs and fades
// out while the new one sharpens in, on the page spring. A new page is
// made when pageKey changes; the page is ready to use from its first frame.
Item {
    id: host

    property string pageKey: ""
    property Component page: null
    readonly property Item currentItem: current
    property Item current: null
    property Item previous: null

    // 0: the previous page, 1: the current one.
    property real mix: 1
    Spring on mix {
        id: spring
        preset: Motion.page
    }

    function change() {
        if (!page)
            return;
        const next = page.createObject(host, {
            width: Qt.binding(() => host.width),
            height: Qt.binding(() => host.height),
        });
        if (!next)
            return;
        if (previous)
            previous.destroy();
        previous = current;
        current = next;
        if (previous === null || Motion.reduced) {
            spring.enabled = false;
            mix = 1;
            spring.enabled = true;
            if (previous) {
                previous.destroy();
                previous = null;
            }
            return;
        }
        spring.enabled = false;
        mix = 0;
        spring.enabled = true;
        mix = 1;
    }

    // Both the key and the page follow the same state: the page is made
    // once both have their new values.
    onPageKeyChanged: Qt.callLater(change)
    Component.onCompleted: change()

    onMixChanged: {
        if (mix >= 0.999 && previous) {
            previous.destroy();
            previous = null;
        }
    }

    // While two pages cross, each is drawn through a blur.
    readonly property bool crossing: previous !== null
    // Without shaders (software drawing) pages cross-fade without blur.
    readonly property bool blurs: !Motion.reduced && GraphicsInfo.api !== GraphicsInfo.Software
    Binding {
        target: host.current
        property: "opacity"
        value: Math.min(1, host.mix * 1.25)
        when: host.current !== null
    }
    Binding {
        target: host.previous
        property: "opacity"
        value: Math.max(0, 1 - host.mix * 1.6)
        when: host.previous !== null
    }
    Binding {
        target: host.current
        property: "layer.enabled"
        value: host.crossing && host.blurs
        when: host.current !== null
    }
    Binding {
        target: host.current
        property: "layer.effect"
        value: currentBlur
        when: host.current !== null
    }
    Binding {
        target: host.previous
        property: "layer.enabled"
        value: host.blurs
        when: host.previous !== null
    }
    Binding {
        target: host.previous
        property: "layer.effect"
        value: previousBlur
        when: host.previous !== null
    }
    Component {
        id: currentBlur
        MultiEffect {
            blurEnabled: true
            blurMax: 32
            blur: Math.max(0, 1 - host.mix)
        }
    }
    Component {
        id: previousBlur
        MultiEffect {
            blurEnabled: true
            blurMax: 32
            blur: Math.min(1, host.mix)
        }
    }
}
