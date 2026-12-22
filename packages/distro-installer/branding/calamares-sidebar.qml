// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The installer's steps (ADR-0257): Language, Beta notice, Location,
// Keyboard, Disk, User, Apps, Summary, Install. Calamares' own pages are
// named here by their place in settings.conf' sequence; the two pages of
// the disk step (other systems, partitions) share one entry.
import QtQuick
import QtQuick.Layouts
import io.calamares.ui 1.0
import io.calamares.core 1.0
import "ui"

Rectangle {
    id: sidebar
    color: Style.sidebar
    implicitWidth: 220

    // One key per Calamares step, in settings.conf order.
    readonly property var stepKeys: ["stepLanguage", "stepBeta", "stepLocation", "stepKeyboard",
                                     "stepDisk", "stepDisk", "stepUser", "stepApps", "stepSummary",
                                     "stepInstall", "stepInstall"]
    readonly property var labels: ({
        stepLanguage: { en: "Language", it: "Lingua", fr: "Langue", de: "Sprache", es: "Idioma", nl: "Taal" },
        stepBeta: { en: "Beta notice", it: "Avviso beta", fr: "Avis bêta", de: "Beta-Hinweis", es: "Aviso beta", nl: "Bèta-melding" },
        stepLocation: { en: "Location", it: "Posizione", fr: "Lieu", de: "Ort", es: "Ubicación", nl: "Locatie" },
        stepKeyboard: { en: "Keyboard", it: "Tastiera", fr: "Clavier", de: "Tastatur", es: "Teclado", nl: "Toetsenbord" },
        stepDisk: { en: "Disk", it: "Disco", fr: "Disque", de: "Festplatte", es: "Disco", nl: "Schijf" },
        stepUser: { en: "User", it: "Utente", fr: "Utilisateur", de: "Benutzer", es: "Usuario", nl: "Gebruiker" },
        stepApps: { en: "Apps", it: "App", fr: "Applications", de: "Apps", es: "Aplicaciones", nl: "Apps" },
        stepSummary: { en: "Summary", it: "Riepilogo", fr: "Résumé", de: "Übersicht", es: "Resumen", nl: "Overzicht" },
        stepInstall: { en: "Install", it: "Installazione", fr: "Installation", de: "Installation", es: "Instalación", nl: "Installatie" }
    })
    function label(key) {
        var code = Style.locale().substring(0, 2);
        var entry = labels[key];
        return entry ? (entry[code] || entry.en) : "";
    }
    function keyAt(i) {
        return i < stepKeys.length ? stepKeys[i] : "stepInstall";
    }
    // Rows shown: the first step of each key.
    function shown(i) {
        return i === 0 || keyAt(i) !== keyAt(i - 1);
    }
    function current(i) {
        return keyAt(i) === keyAt(ViewManager.currentStepIndex);
    }
    function done(i) {
        return !current(i) && i < ViewManager.currentStepIndex;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: Style.spacingXL
        anchors.bottomMargin: Style.spacingXL
        spacing: 2

        Image {
            Layout.alignment: Qt.AlignHCenter
            Layout.bottomMargin: Style.spacingXL
            source: "file:/" + Branding.imagePath(Branding.ProductLogo)
            sourceSize.width: 72
            sourceSize.height: 72
            fillMode: Image.PreserveAspectFit
            Accessible.ignored: true
        }

        Repeater {
            model: ViewManager
            delegate: Item {
                id: step
                required property int index
                Layout.fillWidth: true
                Layout.leftMargin: Style.spacingM
                Layout.rightMargin: Style.spacingM
                visible: sidebar.shown(index)
                implicitHeight: visible ? 38 : 0
                Accessible.role: Accessible.ListItem
                Accessible.name: stepText.text
                Accessible.selected: sidebar.current(index)

                Rectangle {
                    anchors.fill: parent
                    radius: Style.radiusM
                    color: Style.accent
                    opacity: sidebar.current(step.index) ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Style.normal; easing.type: Style.easing } }
                }
                Rectangle {
                    id: dot
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 8
                    radius: 4
                    color: sidebar.current(step.index) ? Style.textOnAccent
                         : sidebar.done(step.index) ? Style.accent : Style.textSecondary
                }
                Text {
                    id: stepText
                    anchors.left: dot.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: sidebar.label(sidebar.keyAt(step.index)) + qsTr("")
                    color: sidebar.current(step.index) ? Style.textOnAccent
                         : sidebar.done(step.index) ? Style.text : Style.textSecondary
                    font.family: Style.font
                    font.pixelSize: Style.body
                    font.weight: sidebar.current(step.index) ? Font.DemiBold : Font.Normal
                    wrapMode: Text.WordWrap
                }
            }
        }

        Item { Layout.fillHeight: true }
    }
}
