// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The first page (ADR-0257): the @DISTRO_NAME@ logo comes to life in 3D,
// then settles above the language list. The requirements Calamares checks
// (space, memory, power) appear only when something is missing.
import QtQuick
import QtQuick.Layouts
import QtQuick3D
import QtQuick3D.AssetUtils
import io.calamares.core 1.0
import io.calamares.ui 1.0
import "ui"

PageLayout {
    id: page
    title: Style.tr("hello") + qsTr("")
    subtitle: Style.tr("language") + qsTr("")

    RowLayout {
        anchors.fill: parent
        spacing: Style.spacingXXL

        Item {
            id: logoBox
            Layout.preferredWidth: Math.min(parent.width * 0.42, 320)
            Layout.fillHeight: true

            View3D {
                id: view
                anchors.centerIn: parent
                width: parent.width
                height: width
                renderMode: View3D.Offscreen
                environment: SceneEnvironment {
                    backgroundMode: SceneEnvironment.Transparent
                    antialiasingMode: SceneEnvironment.MSAA
                    antialiasingQuality: SceneEnvironment.Medium
                }
                PerspectiveCamera {
                    position: Qt.vector3d(0, 0, 260)
                    clipNear: 1
                    clipFar: 2000
                }
                DirectionalLight {
                    eulerRotation: Qt.vector3d(-30, -20, 0)
                    brightness: 1.4
                }
                DirectionalLight {
                    eulerRotation: Qt.vector3d(20, 160, 0)
                    brightness: 0.5
                    color: Qt.lighter(Style.accent, 1.6)
                }
                Node {
                    id: logo
                    scale: Qt.vector3d(0.01, 0.01, 0.01)
                    eulerRotation: Qt.vector3d(0, -140, 0)
                    RuntimeLoader {
                        id: model
                        source: "file:///usr/share/calamares/branding/@DISTRO_ID@/logo-3d.glb"
                    }
                }
            }
            // A flat logo where 3D rendering is not available.
            Image {
                anchors.centerIn: parent
                width: Math.min(parent.width, 220)
                height: width
                visible: model.status === RuntimeLoader.Error
                source: "file:/" + Branding.imagePath(Branding.ProductLogo)
                fillMode: Image.PreserveAspectFit
                sourceSize.width: 440
            }

            // The logo grows out of nothing, turns to face the user and
            // settles with a light spring, then keeps a slow sway.
            SequentialAnimation {
                running: model.status === RuntimeLoader.Success
                ParallelAnimation {
                    PropertyAnimation { target: logo; property: "scale"; to: Qt.vector3d(1.12, 1.12, 1.12); duration: 900; easing.type: Easing.OutCubic }
                    PropertyAnimation { target: logo; property: "eulerRotation"; to: Qt.vector3d(8, 12, 0); duration: 1300; easing.type: Easing.OutBack }
                }
                PropertyAnimation { target: logo; property: "scale"; to: Qt.vector3d(1, 1, 1); duration: 500; easing.type: Easing.OutBack }
                SequentialAnimation {
                    loops: Animation.Infinite
                    PropertyAnimation { target: logo; property: "eulerRotation"; to: Qt.vector3d(4, -10, 0); duration: 4200; easing.type: Easing.InOutSine }
                    PropertyAnimation { target: logo; property: "eulerRotation"; to: Qt.vector3d(8, 12, 0); duration: 4200; easing.type: Easing.InOutSine }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Style.spacingL

            // Our six languages first, in this order, then a line and all
            // the others, marked as not fully translated (docs/beta1-spec.md
            // 10.3). The four machine-translated ones say beta until
            // native speakers review them (13.4).
            ListModel {
                id: languages
                function fill() {
                    const source = config.languagesModel;
                    const count = source.rowCount();
                    // Each language by the English names Calamares may give it.
                    const ours = [[["American English", "English (United States)", "English"], ""],
                                  [["Italian"], ""], [["French"], "betaLanguage"], [["German"], "betaLanguage"],
                                  [["Spanish"], "betaLanguage"], [["Dutch"], "betaLanguage"]];
                    const taken = {};
                    const rows = [];
                    const english = i => String(source.data(source.index(i, 0), 257));
                    for (const [names, note] of ours) {
                        let found = -1;
                        for (const name of names) {
                            for (let i = 0; i < count && found < 0; ++i) {
                                if (english(i) === name)
                                    found = i;
                            }
                        }
                        for (let i = 0; i < count && found < 0; ++i) {
                            if (english(i).startsWith(names[0]))
                                found = i;
                        }
                        if (found >= 0 && !taken[found]) {
                            taken[found] = true;
                            rows.push({ label: source.data(source.index(found, 0), 0), row: found, separatorAbove: false, note: note });
                        }
                    }
                    let first = true;
                    for (let i = 0; i < count; ++i) {
                        if (taken[i])
                            continue;
                        rows.push({ label: source.data(source.index(i, 0), 0), row: i, separatorAbove: first,
                                    note: "notTranslated" });
                        first = false;
                    }
                    clear();
                    for (const entry of rows)
                        append(entry);
                }
                function indexOfRow(row) {
                    for (let i = 0; i < count; ++i) {
                        if (get(i).row === row)
                            return i;
                    }
                    return -1;
                }
                Component.onCompleted: fill()
            }

            ChoiceList {
                Layout.fillWidth: true
                Layout.fillHeight: true
                model: languages
                textRole: "label"
                currentIndex: languages.count > 0 ? languages.indexOfRow(config.localeIndex) : -1
                accessibleName: Style.tr("language") + qsTr("")
                onActivated: function(index) { config.localeIndex = languages.get(index).row; }
            }

            Rectangle {
                Layout.fillWidth: true
                visible: !config.requirementsModel.satisfiedRequirements
                implicitHeight: requirements.implicitHeight + 24
                radius: Style.radiusM
                color: Qt.alpha(Style.warning, 0.12)
                border.color: Qt.alpha(Style.warning, 0.5)
                ColumnLayout {
                    id: requirements
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 4
                    Text {
                        Layout.fillWidth: true
                        text: Style.tr("requirements") + qsTr("")
                        color: Style.text
                        font.family: Style.font
                        font.pixelSize: Style.body
                        font.weight: Font.Medium
                        wrapMode: Text.WordWrap
                    }
                    Repeater {
                        model: config.unsatisfiedRequirements
                        Text {
                            required property var model
                            // Our own words for the checks we configure and
                            // the disk check of Calamares' partition module
                            // ("partitions", Calamares 3.3.14); Calamares'
                            // sentence for anything else.
                            readonly property string key: ({ storage: "reqStorage", ram: "reqRam", power: "reqPower",
                                                             internet: "reqInternet", root: "reqRoot", screen: "reqScreen",
                                                             partitions: "reqDisk" })[model.name] || ""
                            Layout.fillWidth: true
                            text: "• " + (key.length > 0 ? Style.tr(key) + qsTr("") : model.details)
                            color: Style.textSecondary
                            font.family: Style.font
                            font.pixelSize: Style.body - 1
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }
        }
    }
}
