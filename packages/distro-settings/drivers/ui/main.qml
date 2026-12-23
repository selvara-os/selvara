// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > System Drivers (ADR-0239).
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_drivers"

    // A value on the right of a row, wrapping instead of running past it.
    component Value: QQC2.Label {
        width: Math.min(implicitWidth, root.width * 0.4)
        horizontalAlignment: Text.AlignRight
        wrapMode: Text.WordWrap
        color: Tokens.color.textSecondary
    }

    SettingsColumn {
        QQC2.Label {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.l
            Layout.rightMargin: Tokens.spacing.l
            color: Tokens.color.textSecondary
            wrapMode: Text.WordWrap
            text: i18ndc(root.domain, "@info", "Drivers are the software that lets the system talk to your graphics card and Wi-Fi. Here you can see which ones this computer uses and where they come from.")
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.installMessage.length > 0
            type: kcm.installFailed ? Kirigami.MessageType.Warning : Kirigami.MessageType.Positive
            text: kcm.installMessage
        }

        // Progress in place for an install or a go-back; the result is the
        // message above when it ends.
        ColumnLayout {
            Layout.fillWidth: true
            visible: kcm.installing || kcm.rollingBack
            spacing: Kirigami.Units.smallSpacing
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: kcm.installing
                      ? i18ndc(root.domain, "@info", "Saving a copy of the system, then installing the driver. This can take a few minutes.")
                      : i18ndc(root.domain, "@info", "Getting the saved copy ready…")
            }
            QQC2.ProgressBar {
                Layout.fillWidth: true
                indeterminate: true
                Accessible.name: i18ndc(root.domain, "@info accessible name", "Working on the drivers")
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Secure Boot")
                description: kcm.secureBoot === "on"
                             ? i18ndc(root.domain, "@info", "The computer starts only software signed by a trusted maker, drivers included.")
                             : kcm.secureBoot === "off"
                               ? i18ndc(root.domain, "@info", "The computer also starts software that is not signed.")
                               : i18ndc(root.domain, "@info", "This computer starts in legacy mode, which has no Secure Boot.")
                Value {
                    text: kcm.secureBoot === "on" ? i18ndc(root.domain, "@info Secure Boot state", "On")
                          : kcm.secureBoot === "off" ? i18ndc(root.domain, "@info Secure Boot state", "Off")
                          : i18ndc(root.domain, "@info Secure Boot state", "Not available")
                }
            }
        }

        // A driver built on this computer waits for its key (ADR-0208): the
        // steps of the key-approval screen at the next start, in place.
        SettingsGroup {
            visible: kcm.keyWaiting || kcm.keyCode.length > 0
            title: i18ndc(root.domain, "@title:group", "Approve the driver key")
            footer: kcm.keyCode.length > 0 ? "" : i18ndc(root.domain, "@info", "Secure Boot starts only software signed by a trusted maker. The driver was signed on this computer, so you approve its key once: the computer remembers it for every later driver update.")

            SettingsRow {
                visible: kcm.keyCode.length === 0
                text: i18ndc(root.domain, "@label", "A driver is waiting for your approval")
                description: i18ndc(root.domain, "@info", "Until then the graphics card or the Wi-Fi uses the basic driver.")
                QQC2.Button {
                    text: kcm.approvingKey ? i18ndc(root.domain, "@action:button", "Working…") : i18ndc(root.domain, "@action:button", "Approve…")
                    enabled: !kcm.approvingKey
                    onClicked: kcm.approveKey()
                    Accessible.name: i18ndc(root.domain, "@action:button", "Approve the driver key")
                }
            }
            SettingsRow {
                visible: kcm.keyCode.length > 0
                text: i18ndc(root.domain, "@label", "One-time code")
                description: i18ndc(root.domain, "@info", "Write it down: you type it once on a blue screen at the next start.")
                QQC2.Label {
                    text: kcm.keyCode
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.title
                    font.weight: Tokens.font.bold
                    color: Tokens.color.text
                    Accessible.name: i18ndc(root.domain, "@info accessible name, %1 is a code", "One-time code %1", kcm.keyCode.split("").join(" "))
                }
            }
            SettingsRow {
                visible: kcm.keyCode.length > 0
                text: i18ndc(root.domain, "@label", "At the next start")
                description: i18ndc(root.domain, "@info the menu entries Enroll MOK, Continue, Yes and Reboot are shown in English by the computer's start screen", "A blue screen appears before %1 starts and waits only a few seconds, so stay at the computer. Use the arrow keys and Enter:\n1. Press any key.\n2. Choose “Enroll MOK”.\n3. Choose “Continue”, then “Yes”.\n4. Type the code and press Enter.\n5. Choose “Reboot”.\nIf the blue screen closes before you choose, nothing changes: approve again from this page.", "@DISTRO_NAME@")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Restart now")
                    highlighted: true
                    onClicked: kcm.restartNow()
                }
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.keyMessage.length > 0
            type: Kirigami.MessageType.Warning
            text: kcm.keyMessage
        }

        QQC2.BusyIndicator {
            Layout.alignment: Qt.AlignHCenter
            visible: kcm.loading
            running: visible
        }

        Repeater {
            model: kcm.devices
            delegate: SettingsGroup {
                id: device
                required property var modelData
                readonly property bool details: modelData.signature !== undefined

                title: modelData.kind === "graphics"
                       ? i18ndc(root.domain, "@title:group %1 is the name of a graphics card", "Graphics card: %1", modelData.name)
                       : i18ndc(root.domain, "@title:group %1 is the name of a wireless adapter", "Wi-Fi: %1", modelData.name)
                footer: device.details ? device.modelData.recommendation : ""

                SettingsRow {
                    text: i18ndc(root.domain, "@label", "Driver in use")
                    Value {
                        text: device.modelData.driver.length > 0 ? device.modelData.driver
                                                                 : i18ndc(root.domain, "@info no driver", "None")
                    }
                }
                SettingsRow {
                    visible: device.details && device.modelData.kind === "graphics" && device.modelData.driverVersion.length > 0
                    text: i18ndc(root.domain, "@label", "Version")
                    Value {
                        text: device.details && device.modelData.driverVersion ? device.modelData.driverVersion : ""
                    }
                }
                SettingsRow {
                    visible: device.details && device.modelData.kind === "graphics" && device.modelData.driverVersion.length > 0
                    text: i18ndc(root.domain, "@label", "Newer tested version")
                    description: device.details && device.modelData.testedVersion.length > 0
                                 ? i18ndc(root.domain, "@info %1 is the name of an update", "It comes with the update “%1” in Software Update, after a saved copy of the system.", device.modelData.updateTitle)
                                 : i18ndc(root.domain, "@info", "Only versions we tested on this system are offered.")
                    Value {
                        text: device.details && device.modelData.testedVersion.length > 0 ? device.modelData.testedVersion
                              : i18ndc(root.domain, "@info no newer version", "None, you have the latest")
                        color: device.details && device.modelData.testedVersion.length > 0 ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.disabledTextColor
                    }
                }
                SettingsRow {
                    visible: device.details && device.modelData.driver.length > 0
                    text: i18ndc(root.domain, "@label", "Comes from")
                    Value {
                        text: device.modelData.builtIn ? i18ndc(root.domain, "@info", "Built into the system")
                              : device.modelData.source && device.modelData.source.startsWith("linux-image")
                                ? i18ndc(root.domain, "@info %1 is the name of what the driver comes with", "%1, part of the system", device.modelData.source)
                              : device.modelData.source && device.modelData.source.length > 0 ? device.modelData.source
                              : i18ndc(root.domain, "@info value not available", "Unknown")
                    }
                }
                SettingsRow {
                    visible: device.details && device.modelData.driver.length > 0
                    text: i18ndc(root.domain, "@label", "Open source")
                    Value {
                        text: device.modelData.openSource ? i18ndc(root.domain, "@info", "Yes")
                                                          : i18ndc(root.domain, "@info", "No, closed source from the maker")
                    }
                }
                SettingsRow {
                    visible: device.details && device.modelData.driver.length > 0
                    text: i18ndc(root.domain, "@label", "Signed for Secure Boot")
                    description: device.modelData.signature === "unsigned"
                                 ? (kcm.secureBoot === "on"
                                    ? i18ndc(root.domain, "@info", "Secure Boot is on, so this driver is not allowed to load until it is signed.")
                                    : i18ndc(root.domain, "@info", "Secure Boot is off, so this changes nothing. With Secure Boot on, this driver would not load unless it is signed."))
                                 : ""
                    Value {
                        text: device.modelData.signature === "builtin" ? i18ndc(root.domain, "@info", "Yes, as part of the system")
                              : device.modelData.signature === "signed" ? i18ndc(root.domain, "@info", "Yes")
                              : i18ndc(root.domain, "@info", "No")
                        color: device.modelData.blocked ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.disabledTextColor
                    }
                }
                SettingsRow {
                    visible: device.details && device.modelData.firmware.length > 0
                    text: i18ndc(root.domain, "@label", "Device software (firmware)")
                    Value {
                        text: device.details
                              ? device.modelData.firmware.map(f => f.closed ? i18ndc(root.domain, "@info %1 is a name", "%1 (closed source)", f.name) : f.name).join("\n")
                              : ""
                    }
                }
                SettingsRow {
                    visible: device.details && device.modelData.action.length > 0 && kcm.canInstall
                    text: kcm.secureBoot === "on"
                          ? i18ndc(root.domain, "@info", "Secure Boot is on: the install signs the driver and may ask you to confirm its key once at the next start.")
                          : ""
                    QQC2.Button {
                        text: kcm.installing ? i18ndc(root.domain, "@action:button", "Installing…") : i18ndc(root.domain, "@action:button", "Install")
                        enabled: !kcm.installing
                        onClicked: kcm.install(device.modelData.action)
                    }
                }
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.offerRing.length > 0 && kcm.pendingRing.length === 0
            type: Kirigami.MessageType.Warning
            text: i18ndc(root.domain, "@info", "The last driver change did not finish and the computer could not be put back as it was. You can go back to the saved copy. Nothing happens unless you confirm.")
            actions: [
                Kirigami.Action {
                    text: i18ndc(root.domain, "@action:button", "Go back…")
                    onTriggered: goBackDialog.open()
                }
            ]
        }
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Go back")
            footer: kcm.ringsAvailable ? "" : i18ndc(root.domain, "@info", "Saved copies of the system are not available on this computer, so going back is not possible.")
            visible: kcm.devices.length > 0

            SettingsRow {
                visible: kcm.pendingRing.length > 0
                text: i18ndc(root.domain, "@label", "Going back when you shut down")
                description: i18ndc(root.domain, "@info %1 is a date and time", "The system will go back to the saved copy of %1 when you shut down the computer. If you did not ask for this, cancel it.", kcm.pendingTime)
                RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    QQC2.Button {
                        text: i18ndc(root.domain, "@action:button", "Restart now")
                        onClicked: kcm.restartNow()
                    }
                    QQC2.Button {
                        text: i18ndc(root.domain, "@action:button", "Cancel going back")
                        highlighted: true
                        enabled: !kcm.rollingBack
                        onClicked: kcm.cancelGoBack()
                    }
                }
            }
            SettingsRow {
                visible: kcm.pendingRing.length === 0
                text: i18ndc(root.domain, "@label", "Go back to the previous drivers")
                description: kcm.rollback.name !== undefined
                             ? i18ndc(root.domain, "@info %1 is a date and time", "Before the last driver change, on %1, the system saved a copy. Going back restores it when you next shut down the computer, after you confirm: drivers and system files return to how they were, your files stay as they are.", kcm.rollback.time)
                             : i18ndc(root.domain, "@info", "The system saves a copy (a Ring) before every driver change. There is none yet.")
                QQC2.Button {
                    text: kcm.rollingBack ? i18ndc(root.domain, "@action:button", "Working…") : i18ndc(root.domain, "@action:button", "Go back")
                    enabled: kcm.ringsAvailable && kcm.rollback.name !== undefined && !kcm.rollingBack && !kcm.installing
                    onClicked: goBackDialog.open()
                }
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.rollbackMessage.length > 0
            type: kcm.rollbackFailed ? Kirigami.MessageType.Warning : Kirigami.MessageType.Positive
            text: kcm.rollbackMessage
        }

        QQC2.Label {
            Layout.fillWidth: true
            visible: !kcm.loading && kcm.devices.length === 0
            wrapMode: Text.WordWrap
            text: i18ndc(root.domain, "@info", "No graphics card or Wi-Fi adapter was found.")
        }
    }

    // The question before any going back: the copy by its date, what is
    // lost, Cancel as the answer Enter gives; the other button waits a
    // moment so that a held key cannot answer it (ADR-0949).
    QQC2.Dialog {
        id: goBackDialog
        anchors.centerIn: QQC2.Overlay.overlay
        width: Math.min(root.width - 2 * Kirigami.Units.largeSpacing, Kirigami.Units.gridUnit * 28)
        modal: true
        title: i18ndc(root.domain, "@title:window %1 is a date and time", "Go back to the drivers of %1?", kcm.rollback.time === undefined ? "" : kcm.rollback.time)
        property var summary: ({})
        property bool armed: false
        onAboutToShow: {
            summary = kcm.rollbackSummary();
            armed = false;
            armTimer.restart();
        }
        onOpened: cancelButton.forceActiveFocus()
        onClosed: armTimer.stop()
        Timer {
            id: armTimer
            interval: 1500
            onTriggered: goBackDialog.armed = true
        }
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: i18ndc(root.domain, "@info %1 is a ring's name", "The next time you shut down the computer, the system goes back to the saved copy “%1”.", kcm.rollback.name === undefined ? "" : kcm.rollback.name)
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.bold: true
                text: i18ndc(root.domain, "@info", "Whatever the system changed after that is lost, such as:")
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                visible: goBackDialog.summary.apps !== undefined && goBackDialog.summary.apps.length > 0
                text: goBackDialog.summary.apps === undefined ? "" : i18ndc(root.domain, "@info %1 is a list of apps", "Apps installed since then will be gone: %1.", goBackDialog.summary.apps.join(", "))
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                visible: goBackDialog.summary.updates > 0
                text: i18ndc(root.domain, "@info %1 is a number", "%1 updates made since then will be undone.", goBackDialog.summary.updates)
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                visible: goBackDialog.summary.settings > 0
                text: i18ndc(root.domain, "@info %1 is a number", "%1 system setting files changed since then will be as they were.", goBackDialog.summary.settings)
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: i18ndc(root.domain, "@info", "Anything else the system keeps for itself goes back as well, for example paired Bluetooth devices, saved Wi-Fi passwords and printers.")
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: i18ndc(root.domain, "@info", "The files in your home folder stay exactly as they are. A copy of the system as it is now is made first, so you can undo this.")
            }
        }
        footer: QQC2.DialogButtonBox {
            QQC2.Button {
                id: cancelButton
                text: i18ndc(root.domain, "@action:button", "Cancel")
                highlighted: true
                QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.RejectRole
            }
            QQC2.Button {
                text: i18ndc(root.domain, "@action:button", "Go back when I shut down")
                enabled: goBackDialog.armed
                onClicked: {
                    goBackDialog.close();
                    kcm.goBack();
                }
            }
        }
    }
}
