/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import org.@DISTRO_ID@.design

// The date and the time of the login and lock screens (docs/beta1-spec.md
// 10.5, Nightly 2.2). The choices come from Settings > Lock Screen and
// are the same strings on both screens (theme.conf.user for the login
// screen, kscreenlockerrc for the lock screen):
//   style     tall (large light digits, the default), thin (large and
//             thin), bold (hours over minutes, heavy), mono (Geist Mono),
//             outline (hollow digits)
//   colorMode white, accent, or wallpaper (the dominant colour of the
//             backdrop, made light enough to read)
//   position  centre or left
//   hour12    auto (the locale decides), 12 or 24
//   seconds   "true" or "false"
//   dateBelow "true" puts the date under the time
// Both follow the locale for the names of days and months (ADR-0152).
Item {
    id: clock

    property string style: "tall"
    // The height of the screen, which the tall digits are measured against.
    property real room: 1080
    property string colorMode: "white"
    property string position: "centre"
    property string hour12: "auto"
    property string seconds: "false"
    property string dateBelow: "false"
    // The accent of the screen and the picture behind the clock.
    property color accent: ImageTokens.accent
    property url backdrop

    property color textColor: ImageTokens.text
    property color secondaryColor: ImageTokens.textSecondary

    readonly property bool flushLeft: position === "left"
    readonly property bool stacked: style === "bold"
    readonly property bool tall: style === "tall"
    readonly property bool showSeconds: seconds === "true"
    readonly property bool below: dateBelow === "true"
    property color wallpaperColor: textColor
    readonly property color tint: {
        if (colorMode === "accent") {
            // The accent lightened so that it reads over the dimmed picture.
            return Qt.hsla(accent.hslHue, Math.max(accent.hslSaturation, 0.4), Math.max(accent.hslLightness, 0.72), 1);
        }
        return colorMode === "wallpaper" ? wallpaperColor : textColor;
    }
    readonly property color dateTint: colorMode === "white" ? secondaryColor : Qt.alpha(tint, 0.82)

    // The pieces of the time, updated every second.
    property string hours: ""
    property string minutes: ""
    property string secs: ""
    property string meridiem: ""
    property string dateText: ""

    readonly property int digitSize: tall ? Math.round(Math.max(112, Math.min(260, room * 0.18))) : style === "bold" ? 104 : style === "mono" ? ImageTokens.font.clock : 128
    readonly property int digitWeight: tall ? Font.Light : style === "thin" ? Font.Thin : style === "bold" ? Font.Black : style === "outline" ? Font.Bold : ImageTokens.font.light
    readonly property string digitFamily: style === "mono" ? ImageTokens.font.mono : ImageTokens.font.displayFamily

    implicitHeight: body.implicitHeight
    implicitWidth: body.implicitWidth
    Accessible.role: Accessible.StaticText
    Accessible.name: dateText + " " + hours + ":" + minutes + (showSeconds ? ":" + secs : "") + (meridiem ? " " + meridiem : "")

    function refresh() {
        const now = new Date();
        const locale = Qt.locale();
        let twelve = hour12 === "12";
        if (hour12 === "auto") {
            twelve = /[aA][pP]/.test(locale.timeFormat(Locale.ShortFormat));
        }
        const pad = n => (n < 10 ? "0" : "") + n;
        const h = now.getHours();
        if (twelve) {
            hours = String(h % 12 === 0 ? 12 : h % 12);
            meridiem = h < 12 ? locale.amText : locale.pmText;
        } else {
            hours = pad(h);
            meridiem = "";
        }
        minutes = pad(now.getMinutes());
        secs = pad(now.getSeconds());
        dateText = now.toLocaleDateString(locale, "dddd d MMMM");
        Qt.callLater(() => clock.started = true);
    }
    // The time is there: from now on a new minute comes in softly.
    property bool started: false

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: clock.refresh()
    }

    // The dominant colour of the backdrop: a 24 by 24 copy, each pixel
    // weighted by its saturation so that a coloured picture gives its colour
    // and a grey one stays white; then raised to a light value with the
    // same hue.
    Canvas {
        id: sampler
        width: 24
        height: 24
        visible: false
        renderTarget: Canvas.Image
        onPaint: {
            if (!clock.backdrop.toString().length || !isImageLoaded(clock.backdrop)) {
                return;
            }
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            ctx.drawImage(clock.backdrop, 0, 0, width, height);
            const data = ctx.getImageData(0, 0, width, height).data;
            let r = 0, g = 0, b = 0, weight = 0;
            for (let i = 0; i < data.length; i += 4) {
                const high = Math.max(data[i], data[i + 1], data[i + 2]);
                const low = Math.min(data[i], data[i + 1], data[i + 2]);
                const w = (high - low) / 255 * (0.2 + high / 255);
                r += data[i] * w;
                g += data[i + 1] * w;
                b += data[i + 2] * w;
                weight += w;
            }
            if (weight < 0.5) {
                return;
            }
            const mean = Qt.rgba(r / weight / 255, g / weight / 255, b / weight / 255, 1);
            clock.wallpaperColor = Qt.hsla(mean.hslHue, Math.min(0.85, Math.max(mean.hslSaturation, 0.4)), 0.84, 1);
        }
        onImageLoaded: requestPaint()
        function load() {
            if (clock.backdrop.toString().length && !isImageLoaded(clock.backdrop)) {
                loadImage(clock.backdrop);
            } else {
                requestPaint();
            }
        }
        Component.onCompleted: load()
    }
    onBackdropChanged: sampler.load()

    component DateLabel: Text {
        text: clock.dateText
        color: clock.dateTint
        font.family: clock.tall ? ImageTokens.font.displayFamily : ImageTokens.font.clockFamily
        font.pixelSize: clock.tall ? Math.round(ImageTokens.font.title * 1.25) : ImageTokens.font.title
        font.weight: ImageTokens.font.medium
    }

    // One piece of the time in the chosen style.
    component Digits: Text {
        id: digits
        color: clock.style === "outline" ? Qt.alpha(clock.tint, 0.10) : clock.tint
        style: clock.style === "outline" ? Text.Outline : Text.Normal
        styleColor: clock.tint
        font.family: clock.digitFamily
        font.pixelSize: clock.digitSize
        font.weight: clock.digitWeight
        font.features: ({ "tnum": 1 })
        Behavior on text {
            enabled: clock.started && !clock.showSeconds && Tokens.motion.enabled
            SequentialAnimation {
                NumberAnimation { target: digits; property: "opacity"; to: 0.15; duration: 220; easing.type: Easing.InQuad }
                PropertyAction { }
                NumberAnimation { target: digits; property: "opacity"; to: 1; duration: 420; easing.type: Easing.OutQuad }
            }
        }
    }

    Column {
        id: body
        x: clock.flushLeft ? 0 : (clock.width - width) / 2
        spacing: clock.below ? 4 : clock.tall ? -Math.round(clock.digitSize * 0.04) : 0

        DateLabel {
            x: clock.flushLeft ? 0 : (body.width - width) / 2
            visible: !clock.below
        }

        Row {
            visible: !clock.stacked
            spacing: 8
            x: clock.flushLeft ? 0 : (body.width - width) / 2
            Digits {
                text: clock.hours + ":" + clock.minutes + (clock.showSeconds ? ":" + clock.secs : "")
                // The large figures sit closer than running text.
                font.letterSpacing: clock.tall ? -clock.digitSize * 0.025 : 0
            }
            Text {
                visible: clock.meridiem.length > 0
                y: clock.digitSize * 0.22
                text: clock.meridiem
                color: clock.dateTint
                font.family: ImageTokens.font.clockFamily
                font.pixelSize: ImageTokens.font.title
                font.weight: ImageTokens.font.medium
            }
        }

        Column {
            visible: clock.stacked
            spacing: -clock.digitSize * 0.16
            x: clock.flushLeft ? 0 : (body.width - width) / 2
            // A one-figure hour stays over the middle of the minutes.
            Digits {
                anchors.horizontalCenter: clock.flushLeft ? undefined : parent.horizontalCenter
                text: clock.hours
            }
            Digits {
                text: clock.minutes
            }
        }

        Text {
            visible: clock.stacked && (clock.showSeconds || clock.meridiem.length > 0)
            x: clock.flushLeft ? 0 : (body.width - width) / 2
            text: (clock.showSeconds ? clock.secs : "") + (clock.showSeconds && clock.meridiem ? "  " : "") + clock.meridiem
            color: clock.dateTint
            font.family: ImageTokens.font.clockFamily
            font.pixelSize: ImageTokens.font.title
            font.weight: ImageTokens.font.medium
        }

        DateLabel {
            x: clock.flushLeft ? 0 : (body.width - width) / 2
            visible: clock.below
        }
    }
}
