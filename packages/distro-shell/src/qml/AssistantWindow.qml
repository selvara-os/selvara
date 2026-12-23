/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

Window {
    id: root

    width: 1120
    height: 780
    minimumWidth: 620
    minimumHeight: 520
    visible: true
    color: "transparent"
    title: i18nc("@title:window", "Selvara Assistant")

    property int assistantRow: -1
    property string currentConversationId: AssistantHistory.newConversationId()
    property bool temporaryChat: false
    property bool shareSystemContext: false
    readonly property bool compact: width < 820
    readonly property bool darkTheme: Tokens.dark
    readonly property QtObject assistantPalette: QtObject {
        readonly property color background: root.darkTheme ? "#201E19" : "#F5F1E8"
        readonly property color surface1: root.darkTheme ? "#242426" : "#FFFDF8"
        readonly property color surface2: root.darkTheme ? "#35312A" : "#EAE4D6"
        readonly property color text: root.darkTheme ? "#F3EDE0" : "#201E19"
        readonly property color textSecondary: root.darkTheme ? Qt.alpha("#EBEBF5", 0.70) : Qt.alpha("#3C3C43", 0.77)
        readonly property color textTertiary: root.darkTheme ? Qt.alpha("#EBEBF5", 0.30) : Qt.alpha("#3C3C43", 0.30)
        readonly property color accent: Appearance.accentColor
        readonly property color destructive: "#D7373C"
        readonly property color destructiveText: root.darkTheme ? "#F26D72" : "#C22B30"
        readonly property color selectionTint: Qt.alpha(accent, root.darkTheme ? 0.22 : 0.20)
        readonly property color focusRing: root.darkTheme ? accent : Qt.darker(accent, 1.38)
        readonly property color textOnAccent: root.darkTheme ? "#201E19" : "#FFFDF8"
        readonly property color separator: root.darkTheme ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
        readonly property color border: root.darkTheme ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.10)
    }

    WindowBlur {
        window: root
        active: !root.compact && Tokens.glass.blur && Tokens.glass.fill.a < 1
        area: !root.compact ? Qt.rect(sidebarSurface.x, sidebarSurface.y, sidebarSurface.width, sidebarSurface.height) : Qt.rect(0, 0, 0, 0)
    }

    Binding {
        target: Tokens
        property: "appearanceOverride"
        value: AssistantPreferences.appearanceMode === "System"
            ? (Appearance.darkTheme ? "Dark" : "Light")
            : AssistantPreferences.appearanceMode
    }

    function saveCurrentConversation() {
        if (AssistantHistory.enabled && AssistantTranscript.count > 0)
            AssistantHistory.saveConversation(currentConversationId, AssistantTranscript.messages(), temporaryChat);
    }

    function removeSavedConversation(id) {
        for (let row = 0; row < AssistantHistory.count; ++row) {
            if (AssistantHistory.conversationId(row) === id) {
                AssistantHistory.removeConversation(row);
                return;
            }
        }
    }

    function loadConversation(row, id) {
        saveCurrentConversation();
        AskClient.cancel();
        AskClient.clear();
        AssistantTranscript.replaceMessages(AssistantHistory.loadConversation(row));
        currentConversationId = id;
        temporaryChat = false;
        AssistantAttachments.clear();
        assistantRow = -1;
        const last = AssistantTranscript.count - 1;
        if (last >= 0 && AssistantTranscript.data(AssistantTranscript.index(last), AssistantTranscript.AuthorRole) === "assistant")
            assistantRow = last;
        Qt.callLater(() => transcript.positionViewAtEnd());
    }

    function sendMessage() {
        const message = promptField.text.trim();
        if (message.length === 0 || !AskClient.enabled || !AskClient.disclosureAccepted || AskClient.busy)
            return;
        const attachedNames = AssistantAttachments.transcriptSummary();
        AssistantTranscript.appendUserMessage(attachedNames.length > 0 ? message + "\n\n" + attachedNames : message);
        assistantRow = AssistantTranscript.appendAssistantMessage();
        saveCurrentConversation();
        promptField.clear();
        AskClient.askWithAttachments(message, AssistantAttachments.promptContext(), shareSystemContext);
        AssistantAttachments.clear();
        Qt.callLater(() => transcript.positionViewAtEnd());
    }

    function startNewChat(saveCurrent = true) {
        if (saveCurrent)
            saveCurrentConversation();
        AskClient.cancel();
        AskClient.clear();
        AssistantAttachments.clear();
        AssistantTranscript.clear();
        assistantRow = -1;
        currentConversationId = AssistantHistory.newConversationId();
        promptField.forceActiveFocus();
    }

    function deleteHistoryRow(row, id) {
        AssistantHistory.removeConversation(row);
        if (currentConversationId === id)
            startNewChat(false);
    }

    function deleteAllHistory() {
        historySaveTimer.stop();
        startNewChat(false);
        AssistantHistory.clear();
    }

    Connections {
        target: AskClient
        function onAnswerChanged() {
            if (root.assistantRow < 0)
                return;
            if (AskClient.error.length > 0)
                AssistantTranscript.updateMessage(root.assistantRow, AskClient.error, true);
            else
                AssistantTranscript.updateMessage(root.assistantRow, AskClient.answer, false);
            historySaveTimer.restart();
            Qt.callLater(() => transcript.positionViewAtEnd());
        }
        function onBusyChanged() {
            if (!AskClient.busy)
                historySaveTimer.restart();
        }
    }

    Timer {
        id: historySaveTimer
        interval: 500
        repeat: false
        onTriggered: root.saveCurrentConversation()
    }

    Component {
        id: sidebarContents
        ColumnLayout {
            spacing: 18

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Rectangle {
                    width: 34; height: 34; radius: 11
                    color: root.assistantPalette.selectionTint
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 20; height: 20
                        source: "applications-utilities"
                        color: root.assistantPalette.accent
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    QQC2.Label { text: i18nc("@title", "Selvara Assistant"); color: root.assistantPalette.text; font.bold: true; font.pixelSize: 15 }
                    QQC2.Label { text: i18nc("@info", "Your desktop companion"); color: root.assistantPalette.textSecondary; font.pixelSize: 11 }
                }
            }

            QQC2.Button {
                Layout.fillWidth: true
                text: i18nc("@action:button", "New chat")
                icon.name: "list-add"
                highlighted: true
                onClicked: root.startNewChat()
            }

            RowLayout {
                Layout.fillWidth: true
                QQC2.Label {
                    Layout.fillWidth: true
                    text: i18nc("@title", "Recent")
                    color: root.assistantPalette.textSecondary
                    font.pixelSize: 12
                    font.bold: true
                }
                QQC2.ToolButton {
                    visible: AssistantHistory.enabled && AssistantHistory.count > 0
                    icon.name: "edit-delete"
                    display: QQC2.AbstractButton.IconOnly
                    QQC2.ToolTip.text: i18nc("@action:button", "Delete all")
                    QQC2.ToolTip.visible: hovered
                    onClicked: root.deleteAllHistory()
                }
            }

            ListView {
                id: historyList
                Layout.fillWidth: true
                Layout.fillHeight: true
                model: AssistantHistory.enabled ? AssistantHistory : null
                clip: true
                spacing: 3
                boundsBehavior: Flickable.StopAtBounds
                delegate: RowLayout {
                    required property string conversationId
                    required property string title
                    required property int index
                    width: historyList.width
                    spacing: 2
                    QQC2.Button {
                        Layout.fillWidth: true
                        text: parent.title
                        icon.name: "text-x-generic"
                        display: QQC2.AbstractButton.TextBesideIcon
                        highlighted: root.currentConversationId === parent.conversationId
                        onClicked: root.loadConversation(parent.index, parent.conversationId)
                    }
                    QQC2.ToolButton {
                        icon.name: "edit-delete"
                        display: QQC2.AbstractButton.IconOnly
                        onClicked: root.deleteHistoryRow(parent.index, parent.conversationId)
                    }
                }
                QQC2.Label {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    visible: !AssistantHistory.enabled || AssistantHistory.count === 0
                    text: AssistantHistory.enabled
                        ? i18nc("@info", "Your conversations will appear here.")
                        : i18nc("@info", "Conversation history is off.")
                    color: root.assistantPalette.textTertiary
                    wrapMode: Text.Wrap
                    padding: 8
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.assistantPalette.separator }

            QQC2.Menu {
                id: privacyMenu
                title: i18nc("@title", "Privacy and chat options")
                QQC2.Menu {
                    title: i18nc("@title", "Appearance")
                    QQC2.MenuItem {
                        text: i18nc("@option:radio", "System")
                        checkable: true
                        checked: AssistantPreferences.appearanceMode === "System"
                        onTriggered: AssistantPreferences.appearanceMode = "System"
                    }
                    QQC2.MenuItem {
                        text: i18nc("@option:radio", "Light")
                        checkable: true
                        checked: AssistantPreferences.appearanceMode === "Light"
                        onTriggered: AssistantPreferences.appearanceMode = "Light"
                    }
                    QQC2.MenuItem {
                        text: i18nc("@option:radio", "Dark")
                        checkable: true
                        checked: AssistantPreferences.appearanceMode === "Dark"
                        onTriggered: AssistantPreferences.appearanceMode = "Dark"
                    }
                }
                QQC2.MenuSeparator {}
                QQC2.MenuItem {
                    text: i18nc("@option:check", "Save chats on this device")
                    checkable: true
                    checked: AssistantHistory.enabled
                    onTriggered: AssistantHistory.setEnabled(checked)
                }
                QQC2.MenuItem {
                    text: i18nc("@option:check", "Temporary chat")
                    checkable: true
                    checked: root.temporaryChat
                    onTriggered: {
                        root.temporaryChat = checked;
                        if (checked)
                            root.removeSavedConversation(root.currentConversationId);
                    }
                }
                QQC2.MenuItem {
                    text: i18nc("@option:check", "Share basic system details for troubleshooting")
                    checkable: true
                    checked: root.shareSystemContext
                    onTriggered: root.shareSystemContext = checked
                }
                QQC2.MenuSeparator {}
                QQC2.MenuItem {
                    text: AssistantHistory.enabled
                        ? i18nc("@info", "Saved chats stay on this device. Turning off chat saving deletes them.")
                        : i18nc("@info", "Chat history stays in memory and is cleared when the app closes.")
                    enabled: false
                }
            }
            QQC2.Button {
                Layout.fillWidth: true
                text: i18nc("@action:button", "Privacy and settings")
                icon.name: "preferences-other"
                onClicked: privacyMenu.open()
            }
        }
    }

    QQC2.Drawer {
        id: mobileSidebar
        edge: Qt.LeftEdge
        width: Math.min(300, root.width * 0.84)
        height: root.height
        modal: true
        background: Rectangle { color: root.assistantPalette.surface1 }
        contentItem: Loader {
            sourceComponent: sidebarContents
            anchors.fill: parent
            anchors.margins: 18
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Glass {
            id: sidebarSurface
            Layout.fillHeight: true
            Layout.preferredWidth: 258
            visible: !root.compact
            radius: 0
            // Use the shared Glass token directly so tint, contrast floor,
            // reduce-transparency, and graphics fallback stay in sync with
            // Settings > Appearance.
            fill: Tokens.glass.fill
            dark: root.darkTheme
            Loader {
                anchors.fill: parent
                anchors.margins: 18
                sourceComponent: sidebarContents
            }
        }

        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            visible: !root.compact
            color: root.assistantPalette.separator
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: root.assistantPalette.background

            ColumnLayout {
                anchors.fill: parent
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: root.compact ? 14 : 28
                Layout.rightMargin: root.compact ? 14 : 28
                Layout.topMargin: 16
                Layout.bottomMargin: 10
                spacing: 12
                QQC2.ToolButton {
                    visible: root.compact
                    icon.name: "application-menu"
                    display: QQC2.AbstractButton.IconOnly
                    onClicked: mobileSidebar.open()
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Kirigami.Heading {
                        Layout.fillWidth: true
                        level: 2
                        text: i18nc("@title", "Selvara Assistant")
                        color: root.assistantPalette.text
                        font.pixelSize: 20
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: root.temporaryChat ? i18nc("@info", "Temporary chat")
                            : AssistantHistory.enabled ? i18nc("@info", "Saved only on this device")
                            : i18nc("@info", "History is off")
                        color: root.assistantPalette.textSecondary
                        font.pixelSize: 12
                    }
                }
                QQC2.ToolButton {
                    icon.name: "list-add"
                    display: QQC2.AbstractButton.IconOnly
                    QQC2.ToolTip.text: i18nc("@action:button", "New chat")
                    QQC2.ToolTip.visible: hovered
                    onClicked: root.startNewChat()
                }
                QQC2.ToolButton {
                    icon.name: "configure"
                    display: QQC2.AbstractButton.IconOnly
                    QQC2.ToolTip.text: i18nc("@action:button", "Privacy and settings")
                    QQC2.ToolTip.visible: hovered
                    onClicked: mobileSidebar.open()
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.assistantPalette.separator }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: root.compact ? 14 : 28
                Layout.rightMargin: root.compact ? 14 : 28
                Layout.topMargin: 12

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: AssistantTranscript.count === 0
                        ColumnLayout {
                            anchors.centerIn: parent
                            width: Math.min(parent.width, 580)
                            spacing: 12
                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                width: 54; height: 54; radius: 18
                                color: root.assistantPalette.selectionTint
                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    width: 28; height: 28
                                    source: "applications-utilities"
                                    color: root.assistantPalette.accent
                                }
                            }
                            Kirigami.Heading {
                                Layout.fillWidth: true
                                level: 2
                                horizontalAlignment: Text.AlignHCenter
                                color: root.assistantPalette.text
                                text: i18nc("@title", "What would you like help with?")
                            }
                            QQC2.Label {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.Wrap
                                color: root.assistantPalette.textSecondary
                                text: !AskClient.enabled
                                    ? i18nc("@info", "Set up a provider in Settings > Search to use the assistant.")
                                    : i18nc("@info", "Ask a question about SelvaraOS or anything else.")
                            }
                        }
                    }

                    ListView {
                        id: transcript
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: AssistantTranscript.count > 0
                        model: AssistantTranscript
                        spacing: 22
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: Item {
                            id: messageRow
                            required property string author
                            required property string text
                            required property bool error
                            required property int index
                            width: transcript.width
                            implicitHeight: Math.max(messageText.contentHeight + (author === "user" ? 26 : 44), author === "user" ? 44 : 30)

                            ColumnLayout {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: messageRow.author === "user" ? Math.min(parent.width * 0.18, 120) : 0
                                anchors.rightMargin: messageRow.author === "user" ? 0 : Math.min(parent.width * 0.04, 24)
                                spacing: 7
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: messageRow.author === "user" ? i18nc("@info", "You") : i18nc("@info", "Selvara Assistant")
                                    color: root.assistantPalette.textSecondary
                                    font.pixelSize: 12
                                    font.bold: true
                                    horizontalAlignment: messageRow.author === "user" ? Text.AlignRight : Text.AlignLeft
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: messageText.contentHeight + (messageRow.author === "user" ? 24 : 0)
                                    radius: messageRow.author === "user" ? 16 : 0
                                    color: messageRow.error ? Qt.alpha(root.assistantPalette.destructive, 0.10)
                                        : messageRow.author === "user" ? root.assistantPalette.surface2 : "transparent"
                                    border.width: messageRow.author === "user" ? 1 : 0
                                    border.color: root.assistantPalette.border
                                    TextEdit {
                                        id: messageText
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: messageRow.author === "user" ? 14 : 0
                                        anchors.rightMargin: messageRow.author === "user" ? 14 : 0
                                        text: messageRow.author === "assistant"
                                            ? AssistantMarkdown.safeHtmlStyled(messageRow.text, root.assistantPalette.text.toString(), root.assistantPalette.textSecondary.toString(), root.assistantPalette.surface2.toString(), root.assistantPalette.border.toString(), Tokens.font.mono)
                                            : messageRow.text
                                        textFormat: messageRow.author === "assistant" ? TextEdit.RichText : TextEdit.PlainText
                                        color: messageRow.error ? root.assistantPalette.destructiveText : root.assistantPalette.text
                                        font.family: Tokens.font.family
                                        font.pixelSize: 14
                                        wrapMode: Text.Wrap
                                        readOnly: true
                                        selectByMouse: true
                                        selectByKeyboard: true
                                        selectionColor: root.assistantPalette.accent
                                        selectedTextColor: root.assistantPalette.textOnAccent
                                        onLinkActivated: link => {
                                            if (link.startsWith("https://") || link.startsWith("http://") || link.startsWith("mailto:"))
                                                Qt.openUrlExternally(link);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                visible: AskClient.enabled && !AskClient.disclosureAccepted
                Layout.leftMargin: root.compact ? 14 : 28
                Layout.rightMargin: root.compact ? 14 : 28
                Layout.topMargin: 10
                implicitHeight: disclosureColumn.implicitHeight + 24
                radius: 14
                color: root.assistantPalette.surface1
                border.width: 1
                border.color: root.assistantPalette.border
                ColumnLayout {
                    id: disclosureColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8
                    QQC2.Label { Layout.fillWidth: true; text: i18nc("@info", "Before you continue"); color: root.assistantPalette.text; font.bold: true }
                    QQC2.Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: root.assistantPalette.textSecondary
                        text: i18nc("@info", "Questions and replies are sent to %1. Relevant built-in SelvaraOS help notes may also be sent. Basic OS release, kernel, CPU architecture and session type are included only when relevant. GPU vendor and device IDs and the detected driver name or version are included only for graphics questions; system language is included only for language questions. This context is added only when you select the system details option. Text files you attach are sent only with that message, and their contents are not saved in chat history. Selvara saves chat history on this device only if you enable it; the provider handles sent data under its own privacy terms.", AskClient.providerHost)
                    }
                    QQC2.Button { Layout.alignment: Qt.AlignRight; text: i18nc("@action:button", "Continue"); onClicked: AskClient.disclosureAccepted = true }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                visible: !AskClient.enabled
                Layout.leftMargin: root.compact ? 14 : 28
                Layout.rightMargin: root.compact ? 14 : 28
                Layout.topMargin: 10
                implicitHeight: setupLabel.implicitHeight + 24
                radius: 12
                color: root.assistantPalette.surface1
                border.width: 1
                border.color: root.assistantPalette.border
                QQC2.Label {
                    id: setupLabel
                    anchors.fill: parent
                    anchors.margins: 12
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.Wrap
                    color: root.assistantPalette.textSecondary
                    text: i18nc("@info", "The assistant is optional and off until you configure it in Settings > Search.")
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.leftMargin: root.compact ? 14 : 28
                Layout.rightMargin: root.compact ? 14 : 28
                Layout.topMargin: 12
                Layout.bottomMargin: 16
                implicitHeight: composerColumn.implicitHeight + 18
                radius: 18
                color: root.assistantPalette.surface1
                border.width: promptField.activeFocus ? 2 : 1
                border.color: promptField.activeFocus ? root.assistantPalette.focusRing : root.assistantPalette.border
                ColumnLayout {
                    id: composerColumn
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    Flow {
                        Layout.fillWidth: true
                        visible: AssistantAttachments.count > 0 || AssistantAttachments.error.length > 0
                        spacing: 6
                        Repeater {
                            model: AssistantAttachments
                            delegate: Rectangle {
                                required property string fileName
                                required property int index
                                height: 30
                                width: attachmentLabel.implicitWidth + removeAttachment.width + 28
                                radius: 9
                                color: root.assistantPalette.surface2
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 3
                                    QQC2.Label { id: attachmentLabel; Layout.maximumWidth: 200; text: parent.parent.fileName; color: root.assistantPalette.text; elide: Text.ElideMiddle; font.pixelSize: 12 }
                                    QQC2.ToolButton { id: removeAttachment; icon.name: "window-close"; display: QQC2.AbstractButton.IconOnly; onClicked: AssistantAttachments.remove(parent.parent.index) }
                                }
                            }
                        }
                        QQC2.Label {
                            visible: AssistantAttachments.error.length > 0
                            text: AssistantAttachments.error
                            color: root.assistantPalette.destructiveText
                            wrapMode: Text.Wrap
                        }
                    }

                    QQC2.TextArea {
                        id: promptField
                        Layout.fillWidth: true
                        Layout.minimumHeight: 54
                        Layout.maximumHeight: 150
                        enabled: AskClient.enabled && AskClient.disclosureAccepted && !AskClient.busy
                        placeholderText: i18nc("@placeholder", "Message Selvara Assistant")
                        background: null
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        font.family: Tokens.font.family
                        font.pixelSize: 14
                        Keys.onReturnPressed: event => {
                            if (event.modifiers & Qt.ControlModifier) {
                                root.sendMessage();
                                event.accepted = true;
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        QQC2.ToolButton {
                            icon.name: "document-attach"
                            display: QQC2.AbstractButton.IconOnly
                            enabled: AskClient.enabled && AskClient.disclosureAccepted && !AskClient.busy
                            QQC2.ToolTip.text: i18nc("@action:button", "Attach text")
                            QQC2.ToolTip.visible: hovered
                            onClicked: attachmentDialog.open()
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: root.temporaryChat ? i18nc("@info", "Temporary chat · not saved") : i18nc("@info", "Ctrl + Enter to send")
                            color: root.assistantPalette.textTertiary
                            font.pixelSize: 11
                        }
                        QQC2.Button {
                            text: AskClient.busy ? i18nc("@action:button", "Stop") : i18nc("@action:button", "Send")
                            icon.name: AskClient.busy ? "media-playback-stop" : "go-up"
                            highlighted: !AskClient.busy
                            enabled: AskClient.busy || (promptField.enabled && promptField.text.trim().length > 0)
                            onClicked: AskClient.busy ? AskClient.cancel() : root.sendMessage()
                        }
                    }
                }
            }
            }
        }
    }

    FileDialog {
        id: attachmentDialog
        title: i18nc("@title:window", "Choose text files")
        fileMode: FileDialog.OpenFiles
        options: FileDialog.DontUseNativeDialog
        nameFilters: [i18nc("@title:filter file dialog", "Text files (*.txt *.md *.markdown *.csv *.json *.log)")]
        onAccepted: {
            for (const url of selectedFiles)
                AssistantAttachments.addFile(url);
        }
    }
}
