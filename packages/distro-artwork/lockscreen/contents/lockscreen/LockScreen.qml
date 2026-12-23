/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects
import QtQuick.Controls
import org.kde.plasma.workspace.keyboardlayout as Keyboard
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import "file:///usr/share/@DISTRO_ID@/greeter"
import "file:///usr/share/@DISTRO_ID@/greeter/translations.js" as Translations
import org.@DISTRO_ID@.design

// The @DISTRO_NAME@ lock screen (docs/brief.md section 5.8, ADR-0148): the
// login screen's design and components, on the desktop's own picture (drawn
// underneath by kscreenlocker's image wallpaper plugin). kscreenlocker_greet
// provides `authenticator`, `kscreenlocker_userName` and
// `kscreenlocker_userImage`, and reads the properties and signals below.
Item {
    id: root

    // Read by kscreenlocker_greet.
    property bool viewVisible: false
    property bool suspendToRamSupported: false
    property bool suspendToDiskSupported: false
    signal suspendToRam()
    signal suspendToDisk()
    // Emitted by kscreenlocker_greet before the system sleeps.
    signal clearPassword()
    // Written by kscreenlocker_greet: false during the grace time after the
    // screen locks by itself, and when the lock was made without asking for
    // the password; true otherwise.
    property bool locked: true

    readonly property color text: ImageTokens.text
    // A password was sent and the answer has not come yet.
    property bool checking: false
    // The password typed, until PAM has taken it.
    property string pending: ""
    // PAM opened the session without asking anything (a fingerprint).
    property bool unlockedWithoutPrompt: false
    // "Use this computer without a password" (kscreenlockerrc RequirePassword
    // off), read once: the locker opens at the first key or click, so the
    // screen shows an Unlock button, as the login screen does, and no field.
    readonly property bool noPasswordSetting: !GreeterSupport.unlockNeedsPassword()
    // The locker did not open after the Unlock button: the password field
    // comes back, so the screen is never left without a way in.
    property bool askPassword: false
    readonly property bool openWithoutPassword: (root.noPasswordSetting || !root.locked) && !root.askPassword

    // Sends the password (ADR-0217, ADR-0887). What PAM is waiting for is
    // read from the authenticator, never remembered from its signals: a view
    // made after the question was asked (a monitor back from standby gets a
    // new one) never hears it, and a conversation cancelled by a suspend
    // leaves no question without telling anyone.
    function send(password) {
        pending = password;
        deliver();
    }

    function deliver() {
        if (pending.length === 0)
            return;
        // Dropped by the authenticator when nobody is asking: the password
        // stays pending until PAM takes it.
        if (authenticator.promptForSecret.length > 0)
            authenticator.respond(pending);
        // Does nothing while a conversation is open.
        authenticator.startAuthenticating();
    }

    // Tries again until PAM takes the password.
    Timer {
        running: root.checking && root.pending.length > 0
        interval: 1000
        repeat: true
        onTriggered: root.deliver()
    }

    // English, Italian, and French, German, Spanish and Dutch from the
    // shared table.
    function tr(english, italianText) {
        return Translations.tr(Qt.locale().name, english, italianText);
    }

    implicitWidth: 800
    implicitHeight: 600

    // The message under the field after a wrong password, with the wait
    // when there is one (ADR-0217).
    function failureMessage() {
        if (lockout.needsRestart)
            return root.tr("Too many wrong passwords. Restart the computer to try again.",
                           "Troppe password errate. Riavvia il computer per riprovare.");
        if (lockout.remaining > 0)
            return root.tr("Too many wrong passwords. Try again in %1.", "Troppe password errate. Riprova tra %1.").arg(lockout.clock());
        // The layout too: a password typed with another layout is refused.
        if (root.layoutName.length > 0)
            return root.tr("Wrong password. The keyboard layout is %1.", "Password errata. Il layout di tastiera è %1.").arg(root.layoutName);
        return root.tr("Wrong password.", "Password errata.");
    }

    onClearPassword: {
        root.checking = false;
        root.pending = "";
        prompt.clear();
    }
    onViewVisibleChanged: if (viewVisible) {
        authenticator.startAuthenticating();
        entrance.start();
        prompt.focusField();
    }
    Component.onCompleted: authenticator.startAuthenticating()

    GreeterEntrance {
        id: entrance
    }

    Lockout {
        id: lockout
        onRemainingChanged: {
            if (!root.checking)
                prompt.message = remaining > 0 || needsRestart ? root.failureMessage() : "";
        }
    }

    Connections {
        target: authenticator
        function onFailed(kind) {
            // Only the password; fingerprint and smartcard errors come with
            // their own message.
            if (kind !== 0)
                return;
            // A conversation that ended before PAM took a password was
            // cancelled (a suspend): not a wrong password. A new one starts,
            // and a password still pending goes to it.
            if (!root.checking || root.pending.length > 0) {
                Qt.callLater(authenticator.startAuthenticating);
                return;
            }
            // kscreenlocker turns off PAM's delay after a failure: the
            // answer is already final, so the field shakes and takes a new
            // password at once (ADR-0217).
            root.checking = false;
            lockout.failed();
            prompt.reject(root.failureMessage());
            if (lockout.failures >= 3 && prompt.hint.length === 0) {
                const hint = GreeterSupport.passwordHint(kscreenlocker_userName);
                if (hint.length > 0)
                    prompt.hint = root.tr("Hint: %1", "Suggerimento: %1").arg(hint);
            }
            Qt.callLater(authenticator.startAuthenticating);
        }
        function onSucceeded() {
            if (authenticator.hadPrompt) {
                entrance.leave();
                opened.start();
            } else {
                // Unlocked without a password (for example a fingerprint):
                // the user still confirms with the Unlock button.
                root.unlockedWithoutPrompt = true;
                prompt.focusField();
            }
        }
        function onInfoMessageChanged() {
            if (authenticator.infoMessage)
                prompt.message = authenticator.infoMessage;
        }
        function onErrorMessageChanged() {
            if (authenticator.errorMessage)
                prompt.message = authenticator.errorMessage;
        }
        function onPromptForSecretChanged() {
            if (!authenticator.promptForSecret)
                return;
            if (root.pending.length > 0) {
                root.deliver();
                return;
            }
            root.checking = false;
            prompt.focusField();
        }
        // True only once PAM has taken a password.
        function onBusyChanged() {
            if (authenticator.busy)
                root.pending = "";
        }
    }

    // Opens the screen once it has gone away; a timer, so nothing about the
    // animation can keep the screen locked.
    Timer {
        id: opened
        interval: entrance.leaveTime
        onTriggered: Qt.quit()
    }

    // The Unlock button without a password: the key or click itself opens
    // the screen (kscreenlocker unlocks at the first input when no password
    // is required). If the screen is still here, it asks for the password.
    Timer {
        id: openCheck
        interval: 2000
        onTriggered: {
            root.askPassword = true;
            prompt.message = root.tr("Type your password to unlock.", "Digita la password per sbloccare.");
            prompt.focusField();
        }
    }

    // Never leave the field disabled if no answer comes: say so, and start
    // the conversation again.
    Timer {
        running: root.checking
        interval: 15000
        onTriggered: {
            root.checking = false;
            root.pending = "";
            prompt.message = root.tr("The password could not be checked. Try again.",
                                     "Non è stato possibile controllare la password. Riprova.");
            prompt.focusField();
            authenticator.stopAuthenticating();
            Qt.callLater(authenticator.startAuthenticating);
        }
    }

    // The desktop's picture, blurred: the shell writes its path to
    // kscreenlockerrc [Greeter][LnF][General] Background (ADR-0152).
    Backdrop {
        anchors.fill: parent
        source: config.Background || "file:///usr/share/wallpapers/@DISTRO_ID@-rings/contents/greeter_dark/1920x1080.jpg"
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
        accent: ImageTokens.accent
        backdrop: config.Background || "file:///usr/share/wallpapers/@DISTRO_ID@-rings/contents/greeter_dark/1920x1080.jpg"
        opacity: entrance.visibility
        layer.enabled: entrance.blur > 0.01
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: entrance.blur; autoPaddingEnabled: true }
        transform: Translate { y: entrance.offset(-56) }
    }

    // The activity pill with the music that plays, below the user; loaded
    // apart so a system without the MPRIS module only loses it.
    Loader {
        id: media
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: prompt.bottom
        anchors.topMargin: 24
        width: Math.min(440, root.width - 32)
        height: 64
        active: true
        opacity: entrance.followVisibility
        transform: Translate { y: entrance.followOffset(48) }
        source: "MediaControls.qml"
        visible: status === Loader.Ready && item && item.shown
        onLoaded: {
            item.previousText = root.tr("Previous track", "Traccia precedente");
            item.playText = root.tr("Play", "Riproduci");
            item.pauseText = root.tr("Pause", "Pausa");
            item.nextText = root.tr("Next track", "Traccia successiva");
            item.nowPlayingText = root.tr("Now playing", "In riproduzione");
        }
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

    UserPrompt {
        id: prompt
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        // Rises to make room for the pill under it; on a narrow screen the
        // pill also has to clear the corner buttons.
        anchors.bottomMargin: !media.visible ? 120 : media.height + 24 + (root.width < 1100 ? 130 : 56)
        Behavior on anchors.bottomMargin {
            enabled: Tokens.motion.enabled
            NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
        }
        passwordless: root.unlockedWithoutPrompt || root.openWithoutPassword
        onPasswordlessChanged: focusField()
        avatar: kscreenlocker_userImage
        displayName: kscreenlocker_userName
        textColor: root.text
        capsLockOn: capsLockState.locked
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
        unlockText: root.tr("Unlock", "Sblocca")
        // The session's keyboard layouts, from KWin (ADR-0521).
        layouts: kwinLayouts.layoutsList
        currentLayout: kwinLayouts.layout
        layoutText: root.tr("Keyboard layout", "Layout di tastiera")
        onLayoutChosen: index => kwinLayouts.layout = index
        onSubmitted: password => {
            if (root.unlockedWithoutPrompt) {
                Qt.quit();
                return;
            }
            if (passwordless) {
                openCheck.restart();
                return;
            }
            root.checking = true;
            message = "";
            root.send(password);
        }
    }

    Keyboard.KeyboardLayout {
        id: kwinLayouts
    }
    KeyboardIndicator.KeyState {
        id: capsLockState
        key: Qt.Key_CapsLock
    }
    readonly property string layoutName: kwinLayouts.layout >= 0 && kwinLayouts.layout < kwinLayouts.layoutsList.length
        ? (kwinLayouts.layoutsList[kwinLayouts.layout].longName || kwinLayouts.layoutsList[kwinLayouts.layout].shortName || "") : ""

    // Bottom left: the on-screen keyboard (when KWin has one). The keyboard
    // layout is inside the password field.
    Row {
        x: 40
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 40
        spacing: 12
        opacity: entrance.visibility
        layer.enabled: entrance.blur > 0.01
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: entrance.blur; autoPaddingEnabled: true }
        transform: Translate { x: entrance.offset(-400) }

        CircleButton {
            iconName: "keyboard"
            text: root.tr("On-Screen Keyboard", "Tastiera su schermo")
            visible: Keyboard.KWinVirtualKeyboard.available
            checkable: true
            checked: Keyboard.KWinVirtualKeyboard.active
            onClicked: {
                Keyboard.KWinVirtualKeyboard.enabled = true;
                Keyboard.KWinVirtualKeyboard.active = checked;
                prompt.focusField();
            }
        }
    }

    // Sleep, Restart and Shut Down, bottom right; restarting and shutting
    // down go through logind, which allows them for the active session.
    PowerButtons {
        anchors.right: parent.right
        anchors.rightMargin: 40
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 32
        opacity: entrance.visibility
        layer.enabled: entrance.blur > 0.01
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: entrance.blur; autoPaddingEnabled: true }
        transform: Translate { x: entrance.offset(400) }
        sleepText: root.tr("Sleep", "Sospendi")
        restartText: root.tr("Restart", "Riavvia")
        powerOffText: root.tr("Shut Down", "Spegni")
        canSleep: root.suspendToRamSupported
        canRestart: GreeterSupport.canReboot()
        canPowerOff: GreeterSupport.canPowerOff()
        onSleepRequested: root.suspendToRam()
        onRestartRequested: GreeterSupport.reboot()
        onPowerOffRequested: GreeterSupport.powerOff()
    }
}
