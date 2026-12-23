/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts
import calamares.slideshow 1.0
import io.calamares.core 1.0
import org.@DISTRO_ID@.design
import "ui"
import "slides.js" as Slides

// Shown above the progress bar while the system is installed (ADR-0257):
// one slide for each thing to look forward to, from slides.js. Every slide
// has a picture of the real system; where a video of the same name is
// installed by @DISTRO_ID@-features and the slide asks for it, the video
// plays over the picture (ADR-0426).
Presentation {
    id: presentation

    readonly property var slides: Slides.slides
    // Where the compressed videos are (the tests point it elsewhere).
    property url videoFolder: "file:///usr/share/@DISTRO_ID@/features/videos/"
    // Seconds on each slide; the list starts again for longer installations.
    property int slideSeconds: 18
    property int current: 0

    // Sizes that depend only on the area, never on the words of a slide, so
    // that nothing moves from one slide to the next.
    readonly property bool compact: height < 560
    readonly property int margin: compact ? Style.spacingL : Style.spacingXXL
    readonly property int titleSize: compact ? Style.title : Style.largeTitle
    readonly property int lineSize: compact ? Style.body : Style.headline + 1
    readonly property int titleHeight: Math.ceil(titleSize * 1.4)
    readonly property int lineHeight: Math.ceil(lineSize * 1.45) * 2
    readonly property int dotsHeight: 6
    readonly property int statusHeight: Math.ceil(Style.headline * 1.5)
    readonly property real textHeight: titleHeight + lineHeight + dotsHeight + statusHeight + 4 * Style.spacingS
    readonly property real pictureWidth: Math.floor(Math.max(160, Math.min(width - 2 * margin, 1280,
        (height - textHeight - 2 * margin) * 16 / 9)))
    readonly property real pictureHeight: Math.floor(pictureWidth * 9 / 16)

    // The step of the installation, as our modules mark it in global
    // storage (ADR-0358); Calamares' own job names are not shown.
    property string step: ""
    readonly property var stepKeys: ({ disk: "statusDisk", copy: "statusCopy", setup: "statusSetup",
                                       apps: "statusApps", updates: "statusUpdates",
                                       finish: "statusFinish" })
    Timer {
        interval: 500
        running: presentation.activatedInCalamares
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const value = Global.value("installStep");
            presentation.step = value ? String(value) : "";
        }
    }
    Text {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: presentation.compact ? Style.spacingS : Style.spacingL
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 2 * presentation.margin
        height: presentation.statusHeight
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        z: 2
        visible: text.length > 0
        text: (presentation.stepKeys[presentation.step] ? Style.tr(presentation.stepKeys[presentation.step]) : "") + qsTr("")
        color: Style.text
        font.family: Style.font
        font.pixelSize: Style.headline
        font.weight: Font.Medium
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }

    // The whole slideshow area in the installer's colour, not just the
    // slide, which Calamares draws with margins.
    Rectangle {
        anchors.fill: parent
        color: Style.window
        z: -1
    }
    function pick(entry) {
        var code = Style.locale().substring(0, 2);
        return entry[code] || entry.en;
    }

    Timer {
        interval: presentation.slideSeconds * 1000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: presentation.current = (presentation.current + 1) % presentation.slides.length
    }

    // The slide fills the whole slideshow area, edge to edge (Calamares'
    // Slide is 90 % by 70 % of it by default).
    Slide {
        x: 0
        y: 0
        width: presentation.width
        height: presentation.height

        Column {
            id: card
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(0, Math.floor((parent.height - presentation.statusHeight - height) / 2))
            width: parent.width - 2 * presentation.margin
            spacing: Style.spacingS

            // Two layers that cross over: the new slide fades in over the
            // old one, which stays until it is covered. Without motion the
            // change is immediate.
            Item {
                id: stage
                anchors.horizontalCenter: parent.horizontalCenter
                width: presentation.pictureWidth
                height: presentation.pictureHeight

                property bool second: false
                property int first: 0
                property int other: 0
                function show(index) {
                    if (second)
                        first = index;
                    else
                        other = index;
                    second = !second;
                }
                Connections {
                    target: presentation
                    function onCurrentChanged() { stage.show(presentation.current); }
                }
                component Layer: SlideMedia {
                    property int index: 0
                    property bool front: false
                    readonly property var slide: presentation.slides[index]
                    anchors.fill: parent
                    title: presentation.pick(slide.title)
                    source: slide.video ? presentation.videoFolder + slide.video : ""
                    picture: Qt.resolvedUrl("slides/" + slide.id + ".jpg")
                    current: front && presentation.activatedInCalamares
                    z: front ? 1 : 0
                    opacity: front ? 1 : 0
                    Behavior on opacity {
                        enabled: Tokens.motion.enabled
                        // The old picture waits under the new one.
                        SequentialAnimation {
                            PauseAnimation { duration: front ? 0 : 500 }
                            NumberAnimation { duration: front ? 500 : 0; easing.type: Easing.InOutCubic }
                        }
                    }
                }
                Layer { index: stage.first; front: !stage.second }
                Layer { index: stage.other; front: stage.second }
            }
            Text {
                width: parent.width
                height: presentation.titleHeight
                text: presentation.pick(presentation.slides[presentation.current].title) + qsTr("")
                color: Style.text
                font.family: Style.font
                font.pixelSize: presentation.titleSize
                font.weight: Font.DemiBold
                fontSizeMode: Text.Fit
                minimumPixelSize: Style.body
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width, 760)
                height: presentation.lineHeight
                text: presentation.pick(presentation.slides[presentation.current].line) + qsTr("")
                color: Style.textSecondary
                font.family: Style.font
                font.pixelSize: presentation.lineSize
                fontSizeMode: Text.Fit
                minimumPixelSize: Style.body - 2
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
            // Where we are in the list.
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                height: presentation.dotsHeight
                spacing: 6
                Accessible.ignored: true
                Repeater {
                    model: presentation.slides.length
                    Rectangle {
                        required property int index
                        width: index === presentation.current ? 18 : 6
                        height: 6
                        radius: 3
                        color: index === presentation.current ? Style.accent : Style.border
                        Behavior on width {
                            enabled: Tokens.motion.enabled
                            NumberAnimation { duration: Style.normal; easing.type: Style.easing }
                        }
                    }
                }
            }
        }
    }

    // The whole slideshow area in the installer's colour, not just the
    // slide, which Calamares draws with margins.
    Rectangle {
        anchors.fill: parent
        color: Style.window
        z: -1
    }
}
