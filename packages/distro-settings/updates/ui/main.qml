// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > Software Update (ADR-0237, ADR-0380 to ADR-0384).
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_updates"
    readonly property bool idle: kcm.stage === "idle"
    // A Quick Fix or Security Update installing right away.
    readonly property bool installing: kcm.stage === "installplan" || kcm.stage === "installring" || kcm.stage === "installing"

    function channelName(id) {
        switch (id) {
        case "nightly":
            return i18ndc(root.domain, "@item update channel", "Nightly");
        case "beta":
            return i18ndc(root.domain, "@item update channel", "Beta");
        case "stable":
            return i18ndc(root.domain, "@item update channel", "Stable");
        default:
            return id;
        }
    }

    SettingsColumn {
        // What went wrong, in plain words, with the next step; the report
        // of the update service, technical and in English, only under
        // "Show Details", whole, and ready to copy for a request for help.
        Kirigami.InlineMessage {
            id: errorMessage
            property bool detailsOpen: false
            Layout.fillWidth: true
            visible: kcm.error.length > 0
            type: kcm.errorAction.length > 0 ? Kirigami.MessageType.Warning : Kirigami.MessageType.Information
            text: kcm.error
            Accessible.name: kcm.error
            Connections {
                target: kcm
                function onChanged() {
                    if (kcm.error.length === 0)
                        errorMessage.detailsOpen = false;
                }
            }
        }

        // The parts the update could not take, one sentence each, always
        // in view under the message (ADR-0722).
        ColumnLayout {
            Layout.fillWidth: true
            visible: errorMessage.visible && kcm.errorParts.length > 0
            spacing: Tokens.spacing.xs
            QQC2.Label {
                Layout.fillWidth: true
                text: i18ndc(root.domain, "@label", "What doesn't fit:")
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Font.DemiBold
            }
            Repeater {
                model: kcm.errorParts
                delegate: QQC2.Label {
                    required property string modelData
                    Layout.fillWidth: true
                    text: "• " + modelData
                    wrapMode: Text.Wrap
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.label
                    Accessible.name: modelData
                }
            }
        }

        // Plain buttons, not InlineMessage actions: each one a single
        // control in the keyboard order and the accessibility tree.
        RowLayout {
            Layout.fillWidth: true
            visible: errorMessage.visible
            spacing: Tokens.spacing.s
            QQC2.Button {
                visible: kcm.errorAction === "network"
                text: i18ndc(root.domain, "@action:button", "Network Settings")
                icon.name: "network-wireless"
                onClicked: kcm.openNetworkSettings()
            }
            QQC2.Button {
                visible: kcm.errorAction.length > 0
                enabled: root.idle
                text: i18ndc(root.domain, "@action:button", "Try Again")
                icon.name: "view-refresh"
                onClicked: kcm.checkNow()
            }
            QQC2.Button {
                visible: kcm.errorDetails.length > 0
                text: errorMessage.detailsOpen ? i18ndc(root.domain, "@action:button", "Hide Details") : i18ndc(root.domain, "@action:button", "Show Details")
                icon.name: errorMessage.detailsOpen ? "go-up" : "go-down"
                onClicked: errorMessage.detailsOpen = !errorMessage.detailsOpen
            }
            QQC2.Button {
                text: i18ndc(root.domain, "@action:button", "Copy Details")
                icon.name: "edit-copy"
                onClicked: kcm.copyDetails()
            }
            Item {
                Layout.fillWidth: true
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: errorMessage.visible && errorMessage.detailsOpen && kcm.errorDetails.length > 0
            spacing: Tokens.spacing.s
            QQC2.Label {
                Layout.fillWidth: true
                text: i18ndc(root.domain, "@label", "Technical details (English)")
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
            }
            QQC2.TextArea {
                Layout.fillWidth: true
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                text: kcm.errorDetails
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                Accessible.name: i18ndc(root.domain, "@label", "Technical details (English)")
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: kcm.lastFailure.length > 0
            type: Kirigami.MessageType.Warning
            showCloseButton: true
            text: kcm.lastFailure === "no-ring"
                  ? i18ndc(root.domain, "@info", "The last update wasn't installed: a Ring could not be made first, so you could not go back. Nothing was changed. Free some disk space, then try again.")
                  : kcm.lastFailure === "rolled-back"
                  ? i18ndc(root.domain, "@info", "The last update couldn't be installed. Your computer wasn't changed. We'll try again later.")
                  : i18ndc(root.domain, "@info", "The last update couldn't be installed. We'll try again later.")
            onVisibleChanged: if (!visible && kcm.lastFailure.length > 0) kcm.dismissFailure()
        }

        // A repository made for another system (Nightly 3 Block 0 item 4):
        // named, with what it means and a way to turn it off.
        Repeater {
            model: kcm.foreignRepos
            delegate: ColumnLayout {
                id: repoWarning
                required property var modelData
                Layout.fillWidth: true
                spacing: Tokens.spacing.s
                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    visible: true
                    type: Kirigami.MessageType.Warning
                    text: i18ndc(root.domain, "@info %1 is a web address, %2 the system it was made for, as Ubuntu 22.04 LTS",
                                 "The source “%1” was made for %2, not for @DISTRO_NAME@. Its updates can stop other updates or break apps. Turn it off unless you know you need it.",
                                 repoWarning.modelData.host, repoWarning.modelData.system)
                    Accessible.name: text
                }
                RowLayout {
                    spacing: Tokens.spacing.s
                    QQC2.Button {
                        enabled: kcm.helperAvailable && !kcm.busy && root.idle
                        text: i18ndc(root.domain, "@action:button", "Turn Off This Source")
                        icon.name: "edit-delete-remove"
                        Accessible.name: i18ndc(root.domain, "@action:button accessible name, %1 is a web address", "Turn off the source %1", repoWarning.modelData.host)
                        onClicked: kcm.turnOffRepo(repoWarning.modelData.file, repoWarning.modelData.suite)
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                }
            }
        }

        // The system: installed at a restart, with no app open.
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "System")

            SettingsRow {
                visible: kcm.live
                text: i18ndc(root.domain, "@info", "Updates can't be installed in this trial session")
                description: i18ndc(root.domain, "@info", "Everything changed here goes back when the computer restarts. Install @DISTRO_NAME@ to keep it up to date.")
            }

            SettingsRow {
                visible: !kcm.live
                text: kcm.stage === "checking" ? i18ndc(root.domain, "@info", "Checking for updates…")
                      : kcm.stage === "downloading" ? (kcm.progress >= 0 ? i18ndc(root.domain, "@info, %1 percent", "Downloading the update… %1%", kcm.progress)
                                                                       : i18ndc(root.domain, "@info", "Downloading the update…"))
                      : kcm.stage === "installplan" ? i18ndc(root.domain, "@info %1 is the name of an update", "Getting %1 ready…", kcm.installTitle)
                      : kcm.stage === "installring" ? i18ndc(root.domain, "@info", "Making a Ring first…")
                      : kcm.stage === "installing" ? (kcm.progress >= 0 ? i18ndc(root.domain, "@info, %1 is the name of an update, %2 percent", "Installing %1… %2%", kcm.installTitle, kcm.progress)
                                                                       : i18ndc(root.domain, "@info %1 is the name of an update", "Installing %1…", kcm.installTitle))
                      : kcm.stage === "restarting" ? i18ndc(root.domain, "@info", "Restarting…")
                      : kcm.restartDue ? i18ndc(root.domain, "@info %1 is the name of an update", "%1 is installed", kcm.restartDueTitle)
                      : kcm.pending ? (kcm.preparedTitle.length > 0 ? i18ndc(root.domain, "@info %1 is the name of an update", "%1 is ready to install", kcm.preparedTitle)
                                                                     : i18ndc(root.domain, "@info", "An update is ready to install"))
                      : kcm.available < 0 ? i18ndc(root.domain, "@info", "Looking for updates on this computer…")
                      : kcm.items.length === 0 ? i18ndc(root.domain, "@info", "Everything is up to date.")
                      : i18ndc(root.domain, "@info", "Updates are available for your computer.")
                description: kcm.stage === "downloading" ? i18ndc(root.domain, "@info", "It installs when the computer restarts.")
                             : root.installing ? i18ndc(root.domain, "@info", "You can keep using the computer. Don't turn it off.")
                             : kcm.restartDue && !kcm.pending ? i18ndc(root.domain, "@info", "Restart the computer to finish. Your apps will close.")
                             : kcm.pending && kcm.tonight ? i18ndc(root.domain, "@info", "It installs tonight between 2 and 5 if the computer is on, plugged in and locked, or the next time you restart.")
                             : kcm.pending ? i18ndc(root.domain, "@info", "It installs the next time you restart.")
                             : kcm.items.length > 0 ? i18ndc(root.domain, "@info", "Each one installs on its own. The computer restarts to install, with no apps open, and starts again in a few minutes.")
                             : i18ndc(root.domain, "@info", "Based on the last check. Check Now looks for new updates.")

                RowLayout {
                    spacing: Tokens.spacing.s
                    QQC2.Button {
                        visible: root.idle && kcm.pending
                        text: i18ndc(root.domain, "@action:button", "Cancel Update")
                        onClicked: kcm.cancelUpdate()
                    }
                    QQC2.Button {
                        visible: root.idle && kcm.pending
                        text: i18ndc(root.domain, "@action:button", "Restart Now")
                        highlighted: true
                        onClicked: restartPrompt.openFor(false, -1)
                    }
                    QQC2.Button {
                        visible: root.idle && kcm.restartDue && !kcm.pending
                        text: i18ndc(root.domain, "@action:button", "Restart Now")
                        highlighted: true
                        onClicked: restartPrompt.openFor(false, -1, true)
                    }
                    QQC2.Button {
                        visible: root.idle && !kcm.pending && kcm.available >= 0
                        text: i18ndc(root.domain, "@action:button", "Check Now")
                        onClicked: kcm.checkNow()
                    }
                }
            }

            SettingsRow {
                visible: !kcm.live && (kcm.stage === "downloading" || root.installing)
                QQC2.ProgressBar {
                    Layout.preferredWidth: Tokens.spacing.xxl * 6
                    from: 0
                    to: 100
                    indeterminate: kcm.progress < 0 || kcm.stage !== "downloading" && kcm.stage !== "installing"
                    value: Math.max(0, kcm.progress)
                    Accessible.name: root.installing ? i18ndc(root.domain, "@info accessible name", "Installation progress") : i18ndc(root.domain, "@info accessible name", "Download progress")
                }
            }
        }

        // One group per update, by kind and name (Nightly 3 Block 0 item
        // 7): never a number of packages as the message; the packages only
        // under "Show Details".
        Repeater {
            model: !kcm.live && !kcm.pending ? kcm.items : []
            delegate: SettingsGroup {
                id: updateItem
                required property var modelData
                required property int index
                property bool open: false
                title: modelData.kindName

                SettingsRow {
                    text: updateItem.modelData.title
                    description: updateItem.modelData.notes
                                 + (updateItem.modelData.size.length > 0 ? "\n" + i18ndc(root.domain, "@info %1 is a download size", "Download: %1", updateItem.modelData.size) : "")
                                 + (updateItem.modelData.ring ? "\n" + i18ndc(root.domain, "@info", "A Ring is made first, so you can go back to how your computer is now.") : "")
                    Accessible.name: updateItem.modelData.kindName + ", " + updateItem.modelData.title

                    RowLayout {
                        spacing: Tokens.spacing.s
                        readonly property bool installsNow: updateItem.modelData.kind === "quickfix" || updateItem.modelData.kind === "security"
                        QQC2.Button {
                            visible: root.idle && parent.installsNow
                            text: i18ndc(root.domain, "@action:button", "Install Now")
                            highlighted: true
                            Accessible.name: i18ndc(root.domain, "@action:button accessible name, %1 is the name of an update", "Install %1 now", updateItem.modelData.title)
                            onClicked: kcm.installNow(updateItem.index)
                        }
                        QQC2.Button {
                            visible: root.idle
                            text: i18ndc(root.domain, "@action:button", "Update Tonight")
                            Accessible.name: i18ndc(root.domain, "@action:button accessible name, %1 is the name of an update", "Install %1 tonight", updateItem.modelData.title)
                            onClicked: kcm.updateTonight(updateItem.index)
                        }
                        QQC2.Button {
                            visible: root.idle && !parent.installsNow
                            text: i18ndc(root.domain, "@action:button", "Restart and Update")
                            highlighted: updateItem.index === 0
                            Accessible.name: i18ndc(root.domain, "@action:button accessible name, %1 is the name of an update", "Restart and install %1", updateItem.modelData.title)
                            onClicked: restartPrompt.openFor(true, updateItem.index)
                        }
                    }
                }

                SettingsRow {
                    description: updateItem.open ? updateItem.modelData.packages.join("\n") : ""
                    QQC2.Button {
                        flat: true
                        text: updateItem.open ? i18ndc(root.domain, "@action:button", "Hide Details") : i18ndc(root.domain, "@action:button", "Show Details")
                        Accessible.name: updateItem.open ? i18ndc(root.domain, "@action:button accessible name, %1 is the name of an update", "Hide the parts of %1", updateItem.modelData.title)
                                                          : i18ndc(root.domain, "@action:button accessible name, %1 is the name of an update", "Show the parts of %1", updateItem.modelData.title)
                        onClicked: updateItem.open = !updateItem.open
                    }
                }
            }
        }

        // The names of the last updates installed here.
        SettingsGroup {
            visible: kcm.history.length > 0
            title: i18ndc(root.domain, "@title:group", "Recent Updates")
            Repeater {
                model: kcm.history
                delegate: SettingsRow {
                    required property string modelData
                    text: modelData.split("\t")[0]
                    description: modelData.split("\t")[1] || ""
                }
            }
        }

        SettingsGroup {
            footer: i18ndc(root.domain, "@info", "No forced restarts. No updates while you work: nothing restarts on its own.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Install security updates automatically")
                description: kcm.helperAvailable
                             ? i18ndc(root.domain, "@info", "Fixes for security problems are downloaded and installed in the background.")
                             : i18ndc(root.domain, "@info", "Not available on this system.")
                QQC2.Switch {
                    enabled: kcm.helperAvailable && !kcm.busy
                    checked: kcm.autoSecurity
                    onToggled: kcm.autoSecurity = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Install security updates automatically")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Check for updates once a day")
                description: i18ndc(root.domain, "@info", "Downloads only the list of available updates, then tells you quietly. You choose what to install.")
                QQC2.Switch {
                    checked: kcm.checkDaily
                    onToggled: kcm.checkDaily = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Check for updates once a day")
                }
            }
        }

        SettingsGroup {
            visible: kcm.whatsNewAvailable
            SettingsRow {
                text: i18ndc(root.domain, "@label", "What's new in this version")
                description: i18ndc(root.domain, "@info", "The new features and fixes that came with the latest update.")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Show")
                    onClicked: kcm.showWhatsNew()
                    Accessible.name: i18ndc(root.domain, "@action:button accessible name", "Show what's new in this version")
                }
            }
        }

        // Only the channels that exist, the current one and the steadier
        // ones (ADR-0384). A computer never moves back to an earlier one.
        SettingsGroup {
            visible: kcm.channel.length > 0
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Update channel")
                description: kcm.channels.length <= 1
                             ? i18ndc(root.domain, "@info", "This is the only channel for now. Other channels appear here once they exist. A change of channel never installs older versions.")
                             : i18ndc(root.domain, "@info", "A change of channel never installs older versions.")
                QQC2.Label {
                    visible: kcm.channels.length <= 1
                    text: root.channelName(kcm.channel)
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.label
                }
                QQC2.ComboBox {
                    id: channelBox
                    visible: kcm.channels.length > 1
                    enabled: root.idle && kcm.helperAvailable && !kcm.busy && !kcm.live
                    model: kcm.channels.map(id => root.channelName(id))
                    currentIndex: Math.max(0, kcm.channels.indexOf(kcm.channel))
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.label
                    Accessible.name: i18ndc(root.domain, "@label", "Update channel")
                    onActivated: index => {
                        if (kcm.channels[index] !== kcm.channel) {
                            channelPrompt.target = kcm.channels[index];
                            channelPrompt.open();
                        }
                        channelBox.currentIndex = Qt.binding(() => Math.max(0, kcm.channels.indexOf(kcm.channel)));
                    }
                }
            }

            SettingsRow {
                visible: kcm.channelBehind
                text: i18ndc(root.domain, "@info %1 is the name of an update channel", "You'll stay on your current version until %1 catches up.", root.channelName(kcm.channel))
            }
        }
    }

    Kirigami.PromptDialog {
        id: channelPrompt

        property string target: ""

        title: i18ndc(root.domain, "@title:window", "Change Update Channel?")
        subtitle: i18ndc(root.domain, "@info %1 is the name of an update channel", "Your computer will follow the %1 channel. You can switch to another one here at any time.", root.channelName(channelPrompt.target))
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Change Channel")
                icon.name: "system-software-update"
                onTriggered: {
                    channelPrompt.close();
                    kcm.switchChannel(channelPrompt.target);
                }
            },
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Cancel")
                icon.name: "dialog-cancel"
                onTriggered: channelPrompt.close()
            }
        ]
    }

    Kirigami.PromptDialog {
        id: restartPrompt

        property bool download: true
        property int item: -1
        // The update is installed already: restarting only finishes it.
        property bool finish: false

        function openFor(download, item, finish = false) {
            restartPrompt.download = download;
            restartPrompt.item = item;
            restartPrompt.finish = finish;
            open();
        }

        title: restartPrompt.finish ? i18ndc(root.domain, "@title:window", "Restart Now?") : i18ndc(root.domain, "@title:window", "Restart and Update?")
        subtitle: i18ndc(root.domain, "@info", "Your apps will close. Save your work before continuing.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: restartPrompt.finish ? i18ndc(root.domain, "@action:button", "Restart Now") : i18ndc(root.domain, "@action:button", "Restart and Update")
                icon.name: "system-reboot"
                onTriggered: {
                    restartPrompt.close();
                    if (restartPrompt.finish)
                        kcm.restartForUpdate();
                    else if (restartPrompt.download)
                        kcm.restartAndUpdate(restartPrompt.item);
                    else
                        kcm.restartNow();
                }
            },
            Kirigami.Action {
                text: i18ndc(root.domain, "@action:button", "Cancel")
                icon.name: "dialog-cancel"
                onTriggered: restartPrompt.close()
            }
        ]
    }
}
