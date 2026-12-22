// SPDX-FileCopyrightText: 2014 David Edmundson <kde@davidedmundson.co.uk>
// SPDX-FileCopyrightText: 2020 David Redondo <kde@david-redondo.de>
// SPDX-FileCopyrightText: 2022 Aleix Pol <aleixpol@kde.org>
// SPDX-FileCopyrightText: 2024 Ivan Tkachenko <me@ratijas.tk>
// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: LGPL-2.1-or-later

// A shortcut and its recorder, after KeySequenceItem of org.kde.kquickcontrols
// (KF6, kdeclarative): the recording, the conflict check and its questions
// are KDE's. Three things differ: the key Qt calls "Meta" is written with
// the name the rest of the system gives it (metaName, "Super"), the button
// has no "configure" icon, and Escape alone cancels instead of becoming the
// shortcut (KDE's records it, which would take Escape from every app). It uses KDE's private module of the same package
// as KeySequenceItem, at the version Debian holds.

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.private.kquickcontrols as KQuickControlsPrivate

RowLayout {
    id: root

    // The name of the Meta key as people read it on their keyboard.
    required property string metaName
    property bool showClearButton: true
    property alias modifierlessAllowed: helper.modifierlessAllowed
    property alias keySequence: helper.currentKeySequence

    // The user recorded or cleared the shortcut.
    signal keySequenceModified()

    // The shortcut as written on the button.
    readonly property string shortcutText: helper.keySequenceIsEmpty(helper.currentKeySequence)
        ? ""
        : helper.keySequenceNativeText(helper.currentKeySequence).replace(/\bMeta\b/g, root.metaName)

    Layout.fillHeight: false

    KQuickControlsPrivate.KeySequenceHelper {
        id: helper

        onGotKeySequence: keySequence => {
            if (helper.keySequenceNativeText(keySequence) === "Esc") {
                // The recorder already holds Escape: put back what was there.
                helper.updateKeySequence(validator.currentKeySequence);
                mainButton.checked = false;
                return;
            }
            validator.validateSequence(keySequence);
        }
        onQuestionDialogAccepted: validator.accept()
        onQuestionDialogRejected: validator.reject()
    }

    KQuickControlsPrivate.KeySequenceValidator {
        id: validator

        validateTypes: helper.checkAgainstShortcutTypes

        onError: (title, message) => helper.showErrorDialog(title, message)
        onQuestion: (title, message) => helper.showQuestionDialog(title, message)
        onFinished: keySequence => {
            helper.updateKeySequence(keySequence);
            mainButton.checked = false;
            root.keySequenceModified();
        }
    }

    // KDE's own strings, already translated in its catalogue.
    KQuickControlsPrivate.TranslationContext {
        id: kde
        domain: "kdeclarative6"
    }

    QQC2.Button {
        id: mainButton

        Layout.fillHeight: true
        checkable: true
        focus: checked
        hoverEnabled: true

        text: {
            const value = root.shortcutText.length > 0
                ? root.shortcutText.replace(/&/g, "&&")
                : helper.isRecording
                    ? kde.i18nc("What the user inputs now will be taken as the new shortcut", "Input")
                    : kde.i18nc("No shortcut defined", "None");
            return helper.isRecording ? value + " ... " : value;
        }

        Accessible.description: kde.i18n("Click on the button, then enter the shortcut like you would in the program.\nExample for Ctrl+A: hold the Ctrl key and press A.")
        Accessible.role: Accessible.Button

        QQC2.ToolTip.visible: hovered
        QQC2.ToolTip.text: Accessible.description

        onCheckedChanged: {
            if (checked) {
                validator.currentKeySequence = root.keySequence;
                helper.window = helper.renderWindow(root.Window.window);
                forceActiveFocus();
                helper.startRecording();
            } else if (helper.isRecording) {
                helper.cancelRecording();
            }
        }
        onFocusChanged: {
            if (!focus)
                checked = false;
        }
    }

    QQC2.Button {
        Layout.fillHeight: true
        Layout.preferredWidth: height
        visible: root.showClearButton && !helper.isRecording
        enabled: !helper.keySequenceIsEmpty(helper.currentKeySequence)
        icon.name: Qt.application.layoutDirection === Qt.LeftToRight ? "edit-clear-locationbar-rtl" : "edit-clear-locationbar-ltr"
        Accessible.name: kde.i18nc("@info:tooltip", "Clear Key Sequence")
        QQC2.ToolTip.visible: hovered
        QQC2.ToolTip.text: Accessible.name
        onClicked: {
            root.keySequence = "";
            root.keySequenceModified();
        }
    }
}
