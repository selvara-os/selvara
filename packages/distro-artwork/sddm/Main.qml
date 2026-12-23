/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects
import QtQuick.Controls
import QtQuick.VirtualKeyboard
import "file:///usr/share/@DISTRO_ID@/greeter"
import "file:///usr/share/@DISTRO_ID@/greeter/translations.js" as Translations
import org.@DISTRO_ID@.design

// The @DISTRO_NAME@ login screen (docs/brief.md section 5.8, ADR-0146, 0152), in
// the macOS layout: the wallpaper blurred and dimmed, the date and a large
// time centred at the top, the user's picture, name and pill password field
// centred near the bottom with the active keyboard layout inside the field,
// Wi-Fi and battery at the top right, the on-screen keyboard at the bottom
// left, the power actions at the bottom right. There is no session choice:
// the session is the one the system remembers, which is the X11 emergency
// session only when the system chose it (ADR-0523). Plain Qt Quick, plus
// KWin's keyboard layouts on Wayland (KdeLayouts.qml, loaded apart): the
// greeter runs before any session. The parts it shares
// with the lock screen live in /usr/share/@DISTRO_ID@/greeter (ADR-0148).
Rectangle {
    id: root

    width: 1920
    height: 1080
    // Black like the boot splash, so the hand-over shows no other colour.
    color: ImageTokens.black

    readonly property color text: ImageTokens.text
    readonly property color secondary: ImageTokens.textSecondary
    readonly property color accent: config.accent || ImageTokens.accent
    // The remembered session (state.conf), chosen by the system; without
    // one the first, our Wayland session (SDDM lists Wayland sessions
    // first).
    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    property int userIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
    property string userName: ""

    // English, Italian, and French, German, Spanish and Dutch from the
    // shared table.
    function tr(english, italianText) {
        return Translations.tr(Qt.locale().name, english, italianText);
    }

    // The keyboard layouts: KWin's on Wayland (SDDM has none there), the X
    // server's through SDDM on X11 (ADR-0521).
    readonly property bool onWayland: Qt.platform.pluginName.startsWith("wayland")
    Loader {
        id: kwinLayouts
        active: root.onWayland
        source: "file:///usr/share/@DISTRO_ID@/greeter/KdeLayouts.qml"
    }
    readonly property var layouts: onWayland
        ? (kwinLayouts.item ? kwinLayouts.item.layouts : [])
        : (keyboard.enabled ? keyboard.layouts : [])
    readonly property int currentLayout: onWayland
        ? (kwinLayouts.item ? kwinLayouts.item.current : -1)
        : (keyboard.enabled ? keyboard.currentLayout : -1)
    function chooseLayout(index) {
        if (root.onWayland) {
            if (kwinLayouts.item)
                kwinLayouts.item.choose(index);
        } else {
            keyboard.currentLayout = index;
        }
    }
    readonly property string layoutName: currentLayout >= 0 && currentLayout < layouts.length
        ? (layouts[currentLayout].longName || layouts[currentLayout].shortName || "") : ""

    // True from a password being sent until SDDM answers.
    property bool checking: false

    // The message under the field after a wrong password, with the wait
    // when there is one (ADR-0217).
    function failureMessage() {
        if (lockout.needsRestart)
            return root.tr("Too many wrong passwords. Restart the computer to try again.",
                           "Troppe password errate. Riavvia il computer per riprovare.");
        if (lockout.remaining > 0)
            return root.tr("Too many wrong passwords. Try again in %1.", "Troppe password errate. Riprova tra %1.").arg(lockout.clock());
        // The layout too: a password set with another layout is refused.
        if (root.layoutName.length > 0)
            return root.tr("Wrong password. The keyboard layout is %1.", "Password errata. Il layout di tastiera è %1.").arg(root.layoutName);
        return root.tr("Wrong password.", "Password errata.");
    }

    Lockout {
        id: lockout
        onRemainingChanged: {
            const prompt = users.itemAt(root.userIndex);
            if (prompt && !root.checking)
                prompt.message = remaining > 0 || needsRestart ? root.failureMessage() : "";
        }
    }

    GreeterEntrance {
        id: entrance
    }
    Component.onCompleted: entrance.start()

    Connections {
        target: sddm
        function onLoginSucceeded() {
            entrance.leave();
        }
        function onLoginFailed() {
            root.checking = false;
            lockout.failed();
            const prompt = users.itemAt(root.userIndex);
            if (!prompt)
                return;
            prompt.reject(root.failureMessage());
            if (lockout.failures >= 3 && prompt.hint.length === 0) {
                const hint = GreeterSupport.passwordHint(root.userName);
                if (hint.length > 0)
                    prompt.hint = root.tr("Hint: %1", "Suggerimento: %1").arg(hint);
            }
        }
    }

    Backdrop {
        anchors.fill: parent
        source: config.background
        scale: entrance.zoom
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 1 - entrance.wake
        visible: opacity > 0.001
    }

    Clock {
        x: position === "left" ? 80 : 0
        width: position === "left" ? parent.width - 160 : parent.width
        y: Math.round(parent.height * 0.075)
        room: parent.height
        textColor: root.text
        style: config.ClockStyle || "tall"
        colorMode: config.ClockColor || "white"
        position: config.ClockPosition || "centre"
        hour12: config.ClockHour12 || "auto"
        seconds: config.ClockSeconds || "false"
        dateBelow: config.ClockDateBelow || "false"
        accent: root.accent
        backdrop: config.background
        // Out of the way of the prompt while the on-screen keyboard is open.
        visible: !inputPanel.active
        opacity: entrance.visibility
        layer.enabled: entrance.blur > 0.01
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: entrance.blur; autoPaddingEnabled: true }
        transform: Translate { y: entrance.offset(-56) }
    }

    // Wi-Fi and battery, top right; loaded apart so a missing module only
    // hides them.
    Loader {
        anchors.top: parent.top
        anchors.topMargin: 24
        anchors.right: parent.right
        anchors.rightMargin: 28
        opacity: entrance.visibility
        layer.enabled: entrance.blur > 0.01
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: entrance.blur; autoPaddingEnabled: true }
        transform: Translate { y: entrance.offset(-120) }
        source: "file:///usr/share/@DISTRO_ID@/greeter/StatusCorner.qml"
        onLoaded: {
            item.networkName = root.tr("Network", "Rete");
            item.batteryName = root.tr("Battery", "Batteria");
            item.chargingName = root.tr("charging", "in carica");
            item.pluggedName = root.tr("plugged in", "collegata all'alimentazione");
        }
    }

    // The last user: picture, name, password.
    Repeater {
        id: users
        model: userModel
        delegate: UserPrompt {
            required property int index
            required property string name
            required property string realName
            required property string icon
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            // Above the on-screen keyboard while it is open.
            anchors.bottomMargin: inputPanel.active ? inputPanel.height + 32 : 120
            visible: index === root.userIndex
            avatar: icon
            displayName: realName || name
            // The field takes the focus by itself; forcing it here would
            // also open SDDM's on-screen keyboard.
            Component.onCompleted: if (index === root.userIndex) root.userName = name
            textColor: root.text
            accent: root.accent
            capsLockOn: keyboard.capsLock
            capsLockText: root.tr("Caps Lock is on", "Bloc Maiusc attivo")
            busy: root.checking || lockout.locked
            checking: root.checking
            arrival: entrance.follow
            opacity: entrance.followVisibility
            layer.enabled: entrance.blur > 0.01
            layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: entrance.blur; autoPaddingEnabled: true }
            transform: Translate { y: entrance.followOffset(72) }
            placeholderText: root.tr("Enter Password", "Inserisci la password")
            fieldName: root.tr("Password", "Password")
            showPasswordText: root.tr("Show password", "Mostra password")
            hidePasswordText: root.tr("Hide password", "Nascondi password")
            layouts: root.layouts
            currentLayout: root.currentLayout
            layoutText: root.tr("Keyboard layout", "Layout di tastiera")
            onLayoutChosen: index => root.chooseLayout(index)
            onSubmitted: password => {
                message = "";
                root.checking = true;
                sddm.login(root.userName, password, root.sessionIndex);
            }
        }
    }

    // Bottom left: the on-screen keyboard.
    Row {
        x: 40
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 40
        spacing: 12
        opacity: entrance.followVisibility
        layer.enabled: entrance.blur > 0.01
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: entrance.blur; autoPaddingEnabled: true }
        transform: Translate { y: entrance.followOffset(40) }

        CircleButton {
            id: keyboardButton
            iconName: "keyboard"
            text: root.tr("On-Screen Keyboard", "Tastiera su schermo")
            checkable: true
            onToggled: {
                const prompt = users.itemAt(root.userIndex);
                if (prompt)
                    prompt.focusField();
                if (checked)
                    Qt.inputMethod.show();
            }
        }
    }

    // "Restart into Windows" (ADR-0481): one for each other system of the
    // computer, none without one.
    readonly property var otherSystems: GreeterSupport.otherSystems.map(system => ({
        id: system.id,
        name: system.name,
        text: root.tr("Restart into %1", "Riavvia in %1").arg(system.name)
    }))
    property string otherSystemId: ""
    property string otherSystemName: ""
    property bool otherSystemFailed: false

    // Sleep, Restart and Shut Down, bottom right; before them, a restart
    // into another system.
    PowerButtons {
        id: powerButtons
        anchors.right: parent.right
        anchors.rightMargin: 40
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 32
        opacity: entrance.followVisibility
        layer.enabled: entrance.blur > 0.01
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: entrance.blur; autoPaddingEnabled: true }
        transform: Translate { y: entrance.followOffset(40) }
        sleepText: root.tr("Sleep", "Sospendi")
        restartText: root.tr("Restart", "Riavvia")
        powerOffText: root.tr("Shut Down", "Spegni")
        canSleep: sddm.canSuspend
        canRestart: sddm.canReboot
        canPowerOff: sddm.canPowerOff
        onSleepRequested: sddm.suspend()
        onRestartRequested: curtain.close(() => sddm.reboot())
        onPowerOffRequested: curtain.close(() => sddm.powerOff())
        otherSystems: root.otherSystems
        onOtherSystemRequested: (systemId, name, button) => {
            root.otherSystemId = systemId;
            root.otherSystemName = name;
            root.otherSystemFailed = false;
            otherConfirm.busy = false;
            otherConfirm.origin = button;
            otherConfirm.open();
        }
    }

    // The question before restarting into another system: the restart
    // happens only once the system is chosen for the next start.
    GreeterConfirm {
        id: otherConfirm
        parent: root
        title: root.tr("Restart into %1 now?", "Riavviare in %1 ora?").arg(root.otherSystemName)
        body: root.otherSystemFailed
            ? root.tr("%1 could not be chosen for the next start. Restart the computer and choose %1 in the menu the computer shows while it starts.",
                      "Non è stato possibile scegliere %1 per il prossimo avvio. Riavvia il computer e scegli %1 nel menu che il computer mostra mentre si avvia.").arg(root.otherSystemName)
            : root.tr("The computer starts %1 once. The time after, it starts as usual.",
                      "Il computer avvia %1 una volta. La volta successiva si avvia come sempre.").arg(root.otherSystemName)
        cancelText: root.otherSystemFailed ? root.tr("Close", "Chiudi") : root.tr("Cancel", "Annulla")
        actionText: root.otherSystemFailed ? "" : root.tr("Restart", "Riavvia")
        onAccepted: {
            busy = true;
            GreeterSupport.prepareOtherSystem(root.otherSystemId);
        }
    }
    Connections {
        target: GreeterSupport
        function onOtherSystemPrepared(systemId, ok) {
            if (systemId !== root.otherSystemId)
                return;
            otherConfirm.busy = false;
            if (ok) {
                otherConfirm.close();
                curtain.close(() => sddm.reboot());
            } else {
                root.otherSystemFailed = true;
            }
        }
    }

    // SDDM's own on-screen keyboard is turned into this panel, shown only
    // when the button above is on (ADR-0151).
    InputPanel {
        id: inputPanel
        width: parent.width
        y: active ? parent.height - height : parent.height
        visible: active
        active: keyboardButton.checked && Qt.inputMethod.visible
    }

    // From the boot splash the login screen fades in out of black, and
    // before Restart or Shut Down it fades back to black, so the splash
    // that follows starts on the same black (ADR-0164).
    Rectangle {
        id: curtain
        anchors.fill: parent
        color: ImageTokens.black
        opacity: 1
        z: 1000

        property var action: null

        function close(then) {
            action = then;
            fadeOut.start();
        }

        Component.onCompleted: fadeIn.start()

        NumberAnimation {
            id: fadeIn
            target: curtain
            property: "opacity"
            to: 0
            duration: 600
            easing.type: Easing.OutCubic
        }
        SequentialAnimation {
            id: fadeOut
            NumberAnimation {
                target: curtain
                property: "opacity"
                to: 1
                duration: 400
                easing.type: Easing.InCubic
            }
            ScriptAction {
                script: if (curtain.action) curtain.action()
            }
        }
        // It never takes clicks or keys meant for the login screen.
        enabled: false
    }
}
