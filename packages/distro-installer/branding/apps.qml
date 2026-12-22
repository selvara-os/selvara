// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Apps (ADR-0257): a browser is required, LibreWolf is preselected and
// already on the image; optional bundles are all unchecked. The choice
// goes to /tmp/@DISTRO_ID@-installer/apps.json for the install-apps job,
// which downloads the other apps from Flathub at the end of the
// installation when there is a connection.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import "ui"

PageLayout {
    id: page
    title: Style.tr("apps") + qsTr("")

    property string browser: "io.gitlab.librewolf-community"
    property var bundles: []

    readonly property var browsers: [
        { id: "io.gitlab.librewolf-community", name: "LibreWolf",
          detail: { en: "Built for privacy. Included, works offline.", it: "Pensato per la privacy. Incluso, funziona senza rete.", fr: "Conçu pour la vie privée. Inclus, fonctionne hors ligne.", de: "Für Privatsphäre gebaut. Dabei, funktioniert offline.", es: "Pensado para la privacidad. Incluido, funciona sin conexión.", nl: "Gemaakt voor privacy. Inbegrepen, werkt offline." } },
        { id: "google-chrome", name: "Google Chrome",
          detail: { en: "Google's browser. Downloaded only if selected.", it: "Il browser di Google. Scaricato solo se selezionato.", fr: "Le navigateur de Google. Téléchargé uniquement si sélectionné.", de: "Googles Browser. Wird nur bei Auswahl heruntergeladen.", es: "El navegador de Google. Solo se descarga si lo eliges.", nl: "Googles browser. Alleen gedownload als je deze kiest." } },
        { id: "org.mozilla.firefox", name: "Firefox",
          detail: { en: "Mozilla's browser.", it: "Il browser di Mozilla.", fr: "Le navigateur de Mozilla.", de: "Der Browser von Mozilla.", es: "El navegador de Mozilla.", nl: "De browser van Mozilla." } },
        { id: "com.brave.Browser", name: "Brave",
          detail: { en: "Blocks ads and trackers.", it: "Blocca pubblicità e tracker.", fr: "Bloque publicités et traqueurs.", de: "Blockiert Werbung und Tracker.", es: "Bloquea anuncios y rastreadores.", nl: "Blokkeert advertenties en trackers." } },
        { id: "org.chromium.Chromium", name: "Chromium",
          detail: { en: "The open source base of Chrome.", it: "La base open source di Chrome.", fr: "La base open source de Chrome.", de: "Die Open-Source-Basis von Chrome.", es: "La base de código abierto de Chrome.", nl: "De opensourcebasis van Chrome." } },
        { id: "io.github.ungoogled_software.ungoogled_chromium", name: "Ungoogled Chromium",
          detail: { en: "Chromium without Google services.", it: "Chromium senza i servizi Google.", fr: "Chromium sans les services Google.", de: "Chromium ohne Google-Dienste.", es: "Chromium sin servicios de Google.", nl: "Chromium zonder Google-diensten." } },
        { id: "app.zen_browser.zen", name: "Zen",
          detail: { en: "A calm browser based on Firefox.", it: "Un browser essenziale basato su Firefox.", fr: "Un navigateur épuré basé sur Firefox.", de: "Ein ruhiger Browser auf Firefox-Basis.", es: "Un navegador sencillo basado en Firefox.", nl: "Een rustige browser op basis van Firefox." } }
    ]
    readonly property var bundleList: [
        { key: "office", apps: ["org.libreoffice.LibreOffice"], names: "LibreOffice" },
        { key: "games", apps: ["com.valvesoftware.Steam", "com.heroicgameslauncher.hgl"], names: "Steam, Heroic" },
        { key: "creativity", apps: ["org.gimp.GIMP", "org.kde.krita", "org.kde.kdenlive", "org.blender.Blender"], names: "GIMP, Krita, Kdenlive, Blender" },
        { key: "communication", apps: ["com.discordapp.Discord", "org.telegram.desktop"], names: "Discord, Telegram" }
    ]

    function detail(entry) {
        var code = Style.locale().substring(0, 2);
        return entry[code] || entry.en;
    }
    // Writes are asynchronous and one at a time: a synchronous PUT to a local
    // file leaves it empty (Qt 6.8), and two overlapping writes mix their text.
    property bool saving: false
    property bool saveAgain: false
    function save() {
        if (saving) {
            saveAgain = true;
            return;
        }
        saving = true;
        var apps = [];
        for (var i = 0; i < bundleList.length; ++i) {
            if (bundles.indexOf(bundleList[i].key) >= 0)
                apps = apps.concat(bundleList[i].apps);
        }
        var request = new XMLHttpRequest();
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE)
                return;
            page.saving = false;
            if (page.saveAgain) {
                page.saveAgain = false;
                page.save();
            }
        };
        request.open("PUT", "file:///tmp/@DISTRO_ID@-installer/apps.json", true);
        request.send(JSON.stringify({ browser: browser, apps: apps }));
    }
    Component.onCompleted: save()

    Flickable {
        anchors.fill: parent
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }

        ColumnLayout {
            id: column
            width: parent.width - 22
            spacing: Style.spacingM

            Text { text: Style.tr("browser") + qsTr(""); color: Style.text; font.family: Style.font; font.pixelSize: Style.headline; font.weight: Font.DemiBold }
            Text { Layout.fillWidth: true; text: Style.tr("browserHint") + qsTr(""); color: Style.textSecondary; font.family: Style.font; font.pixelSize: Style.body - 1; wrapMode: Text.WordWrap }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                rowSpacing: Style.spacingS
                columnSpacing: Style.spacingS
                Repeater {
                    model: page.browsers
                    delegate: CheckRow {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        radio: true
                        title: modelData.name
                        detail: page.detail(modelData.detail) + qsTr("")
                        iconName: modelData.id === "google-chrome" ? "google-chrome" : ""
                        checked: page.browser === modelData.id
                        onClicked: { page.browser = modelData.id; page.save(); }
                    }
                }
            }

            Text { Layout.topMargin: Style.spacingM; text: Style.tr("bundles") + qsTr(""); color: Style.text; font.family: Style.font; font.pixelSize: Style.headline; font.weight: Font.DemiBold }
            Text { Layout.fillWidth: true; text: Style.tr("bundlesHint") + qsTr(""); color: Style.textSecondary; font.family: Style.font; font.pixelSize: Style.body - 1; wrapMode: Text.WordWrap }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                rowSpacing: Style.spacingS
                columnSpacing: Style.spacingS
                Repeater {
                    model: page.bundleList
                    delegate: CheckRow {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: Style.tr(modelData.key) + qsTr("")
                        detail: modelData.names
                        checked: page.bundles.indexOf(modelData.key) >= 0
                        onClicked: {
                            var list = page.bundles.slice();
                            var at = list.indexOf(modelData.key);
                            if (at >= 0) list.splice(at, 1); else list.push(modelData.key);
                            page.bundles = list;
                            page.save();
                        }
                    }
                }
            }
            Text { Layout.fillWidth: true; text: Style.tr("mailIncluded") + qsTr(""); color: Style.textSecondary; font.family: Style.font; font.pixelSize: Style.body - 1; wrapMode: Text.WordWrap }
        }
    }
}
