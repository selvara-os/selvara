// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Location (ADR-0257): region and city side by side, from Calamares' own
// time zone list. No map and no lookup: nothing goes online.
import QtQuick
import QtQuick.Layouts
import "ui"

PageLayout {
    id: page
    title: Style.tr("location") + qsTr("")
    subtitle: Style.tr("locationHint") + qsTr("")

    property string region
    property string zone

    function indexOf(model, key) {
        for (var i = 0; i < model.rowCount(); ++i) {
            if (model.data(model.index(i, 0), Qt.UserRole) === key)
                return i;
        }
        return -1;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Style.spacingL

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Style.spacingL

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                spacing: 6
                Text { text: Style.tr("region") + qsTr(""); color: Style.textSecondary; font.family: Style.font; font.pixelSize: Style.body - 1; font.weight: Font.Medium }
                ChoiceList {
                    id: regions
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: config.regionModel
                    textRole: "name"
                    accessibleName: Style.tr("region") + qsTr("")
                    onActivated: function(index) {
                        var key = model.data(model.index(index, 0), Qt.UserRole);
                        page.region = key;
                        config.regionalZonesModel.region = key;
                        zones.currentIndex = -1;
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                spacing: 6
                Text { text: Style.tr("zone") + qsTr(""); color: Style.textSecondary; font.family: Style.font; font.pixelSize: Style.body - 1; font.weight: Font.Medium }
                ChoiceList {
                    id: zones
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: config.regionalZonesModel
                    textRole: "name"
                    accessibleName: Style.tr("zone") + qsTr("")
                    onActivated: function(index) {
                        var key = model.data(model.index(index, 0), Qt.UserRole);
                        config.setCurrentLocation(page.region, key);
                    }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            text: Style.tr("timezone").arg(config.currentTimezoneName) + qsTr("")
            color: Style.text
            font.family: Style.font
            font.pixelSize: Style.headline
            font.weight: Font.Medium
            wrapMode: Text.WordWrap
        }
    }

    // The lists follow the time zone Calamares chose (locale.conf), also
    // when it is set after the page was made.
    function sync() {
        const parts = config.currentTimezoneCode.split("/");
        if (parts[0].length === 0)
            return;
        page.region = parts[0];
        page.zone = parts.slice(1).join("/");
        config.regionalZonesModel.region = page.region;
        regions.currentIndex = indexOf(config.regionModel, page.region);
        zones.currentIndex = indexOf(config.regionalZonesModel, page.zone);
        regions.list.positionViewAtIndex(regions.currentIndex, ListView.Center);
        zones.list.positionViewAtIndex(zones.currentIndex, ListView.Center);
    }
    Connections {
        target: config
        function onCurrentTimezoneCodeChanged() { page.sync(); }
    }
    Component.onCompleted: sync()
    onVisibleChanged: if (visible) sync()
}
