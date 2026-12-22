// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Effects

import org.@DISTRO_ID@.design

// The hello of the first page (docs/beta1-spec.md 10.2): a greeting in
// each language of the system, set in thin Geist. Its letters come in one
// after the other, rising and going from blurred to sharp on the glide
// spring; the word holds, leaves together, and the next one comes. It
// starts with the language of the session.
//
// Reduce motion: each greeting fades into the next. Animations off: each
// greeting is shown complete and changed without motion.
Item {
    id: hello

    property color color: Tokens.color.text
    // Whether the greetings cycle; off while the page is not shown.
    property bool running: true

    readonly property var greetings: ordered()
    property int index: 0
    readonly property string word: greetings[index].word

    readonly property int fontSize: 132
    readonly property real letterSpacing: -fontSize * 0.03

    implicitWidth: {
        let widest = 0;
        for (const greeting of greetings)
            widest = Math.max(widest, metrics.advanceWidth(greeting.word) + letterSpacing * (greeting.word.length - 1));
        return Math.ceil(widest + fontSize * 0.2);
    }
    implicitHeight: Math.ceil(metrics.height + fontSize * 0.3)

    Accessible.role: Accessible.StaticText
    Accessible.name: word

    // The session's language first, then the others in their order.
    function ordered() {
        const all = [
            { language: "en", word: "hello" },
            { language: "it", word: "ciao" },
            { language: "fr", word: "bonjour" },
            { language: "de", word: "hallo" },
            { language: "es", word: "hola" },
            { language: "nl", word: "hoi" }
        ];
        const language = Qt.locale().name.split("_")[0];
        const first = all.findIndex(greeting => greeting.language === language);
        if (first <= 0)
            return all;
        return all.slice(first).concat(all.slice(0, first));
    }

    FontMetrics {
        id: metrics
        font.family: Tokens.font.family
        font.pixelSize: hello.fontSize
        font.weight: Tokens.font.light
    }

    // 1 while the word is on screen, 0 as it leaves.
    property real presence: 1
    Spring on presence {
        preset: Motion.snappy
        reduced: Spring.Fade
    }

    Row {
        id: letters
        anchors.centerIn: parent
        spacing: hello.letterSpacing
        opacity: hello.presence
        // Leaving: a little up and out of focus.
        transform: Translate { y: -(1 - hello.presence) * hello.fontSize * 0.12 }
        layer.enabled: hello.presence < 0.995 && !Motion.reduced
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 32
            blur: 1 - hello.presence
            autoPaddingEnabled: true
        }

        Repeater {
            id: repeater
            model: hello.word.split("")
            delegate: Text {
                id: letter
                required property string modelData
                required property int index

                // 0 before its turn, 1 in place.
                property real shown: 0
                Spring on shown {
                    preset: Motion.glide
                    reduced: Spring.Fade
                }

                text: modelData
                color: hello.color
                font: metrics.font
                renderType: Text.QtRendering
                opacity: Math.min(1, shown * 1.6)
                transform: Translate { y: (1 - letter.shown) * hello.fontSize * 0.28 }
                layer.enabled: letter.shown < 0.995 && !Motion.reduced
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blurMax: 32
                    blur: Math.max(0, 1 - letter.shown)
                    autoPaddingEnabled: true
                }

                Timer {
                    id: turn
                    interval: 70 * letter.index
                    onTriggered: letter.shown = 1
                }
                function enter() {
                    turn.restart();
                }
                Component.onCompleted: {
                    if (!Tokens.motion.enabled)
                        shown = 1;
                    else if (hello.running)
                        enter();
                }
            }
        }
    }

    function next() {
        index = (index + 1) % greetings.length;
        presence = 1;
    }

    // Hold the word, let it leave, bring the next.
    Timer {
        id: hold
        interval: 2600 + 70 * hello.word.length
        running: hello.running && hello.visible && Tokens.motion.enabled && hello.presence > 0.99
        onTriggered: hello.presence = 0
    }
    Timer {
        // Once the word has gone.
        running: hello.running && Tokens.motion.enabled && hello.presence < 0.02
        interval: 60
        onTriggered: hello.next()
    }

    // Animations off: every greeting complete, changed without motion.
    Timer {
        running: hello.running && hello.visible && !Tokens.motion.enabled
        interval: 2600
        repeat: true
        onTriggered: hello.next()
    }

    // The letters of a word shown while the page was hidden come in when
    // it shows.
    onRunningChanged: {
        if (!running || !Tokens.motion.enabled)
            return;
        for (let i = 0; i < repeater.count; ++i) {
            const item = repeater.itemAt(i);
            if (item && item.shown < 1)
                item.enter();
        }
    }
}
