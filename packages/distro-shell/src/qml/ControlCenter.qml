/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.bluezqt as BluezQt
import org.kde.kirigami as Kirigami
import org.kde.notificationmanager as NotificationManager

import org.@DISTRO_ID@.design

import ShellPrivate

import "BluetoothIcon.js" as BluetoothIcon

// The control center (docs/brief.md section 5.3): radios, Do Not Disturb,
// appearance, brightness, volume and the media player, under the top bar at
// the right edge.
ShellPopup {
    id: controlCenter



    // A USB adapter leaves and comes back when Bluetooth is switched off and
    // on: for a moment BlueZ has no adapter and nothing is blocked, and the
    // tile vanished, the Network tile grew over its place and shrank again.
    // The tile stays for a few seconds after the adapter is gone.
    readonly property bool bluetoothPresent: BluezQt.Manager.usableAdapter !== null || BluezQt.Manager.bluetoothBlocked
    property bool bluetoothAvailable: bluetoothPresent
    onBluetoothPresentChanged: {
        if (bluetoothPresent) {
            bluetoothGone.stop();
            bluetoothAvailable = true;
        } else {
            bluetoothGone.restart();
        }
    }
    Timer {
        id: bluetoothGone
        interval: 3000
        onTriggered: controlCenter.bluetoothAvailable = false
    }
    readonly property bool bluetoothOn: BluezQt.Manager.bluetoothOperational
    readonly property bool airplaneOn: !NetworkStatus.wirelessEnabled && !NetworkStatus.wwanEnabled
        && (!bluetoothAvailable || BluezQt.Manager.bluetoothBlocked)
    readonly property bool dark: Tokens.dark
    // DndSchedule.now moves on while a schedule is on, so the end of a
    // scheduled window is noticed.
    readonly property bool doNotDisturb: {
        const until = notificationSettings.notificationsInhibitedUntil;
        return (until !== undefined && !isNaN(until.getTime()) && until > DndSchedule.now) || notificationSettings.notificationsInhibitedByApplication;
    }
    // "On", or "Until 07:00" when it ends within a day (a schedule or a
    // timed Do Not Disturb).
    readonly property string doNotDisturbEnd: {
        const until = notificationSettings.notificationsInhibitedUntil;
        if (until !== undefined && !isNaN(until.getTime()) && until > DndSchedule.now && until - DndSchedule.now < 24 * 3600 * 1000) {
            return i18nc("@info:status Do Not Disturb ends at this time", "Until %1", until.toLocaleTimeString(Qt.locale(), Locale.ShortFormat));
        }
        return i18nc("@info:status", "On");
    }

    function setAirplane(on) {
        NetworkStatus.wirelessEnabled = !on;
        NetworkStatus.wwanEnabled = !on;
        if (bluetoothAvailable) {
            BluezQt.Manager.bluetoothBlocked = on;
        }
    }

    // The timer's lengths to choose from, shown after its tile is pressed.
    property bool timerChoices: false
    onOpenedChanged: if (!opened) timerChoices = false
    // Minutes and seconds left, hours first past one.
    function timerText(seconds) {
        const whole = Math.max(0, Math.round(seconds));
        const two = value => (value < 10 ? "0" : "") + value;
        const minutes = Math.floor(whole / 60);
        return (minutes >= 60 ? Math.floor(minutes / 60) + ":" + two(minutes % 60) : two(minutes)) + ":" + two(whole % 60);
    }

    // The tiles by name (Settings.controlCenterLayout).
    function tileIcon(tile) {
        switch (tile) {
        // No Wi-Fi hardware: the tile shows the connection there is (Nightly 4,
        // item 30).
        case "wifi": return NetworkStatus.wirelessAvailable ? "network-wireless-symbolic" : NetworkStatus.iconName;
        // Our rune, with its dot while a device is connected (the same rule
        // as the taskbar's, BluetoothIcon.js); the tile's own colour says
        // on or off, so the faint symbol of "off" is not used here.
        case "bluetooth": return BluetoothIcon.name(true, bluetoothOn ? BluezQt.Manager.connectedDevices.length : 0);
        case "airplane": return "@DISTRO_ID@-tile-airplane-symbolic";
        case "donotdisturb": return "@DISTRO_ID@-tile-quiet-symbolic";
        case "darkmode": return "@DISTRO_ID@-tile-dark-symbolic";
        case "showdesktop": return "@DISTRO_ID@-tile-desktop-symbolic";
        case "tiling": return "@DISTRO_ID@-tile-tiling-symbolic";
        case "timer": return "@DISTRO_ID@-tile-timer-symbolic";
        case "keepawake": return "@DISTRO_ID@-tile-awake-symbolic";
        case "keyboard": return "input-keyboard-virtual-symbolic";
        default: return "@DISTRO_ID@-tile-night-light-symbolic";
        }
    }
    function tileTitle(tile) {
        switch (tile) {
        case "wifi": return NetworkStatus.wirelessAvailable ? i18nc("@action:button", "Wi-Fi") : i18nc("@action:button the wired connection when there is no Wi-Fi", "Network");
        case "bluetooth": return i18nc("@action:button", "Bluetooth");
        case "airplane": return i18nc("@action:button", "Airplane Mode");
        case "donotdisturb": return i18nc("@action:button", "Do Not Disturb");
        case "darkmode": return i18nc("@action:button", "Dark Mode");
        case "showdesktop": return i18nc("@action:button", "Show Desktop");
        case "tiling": return i18nc("@action:button", "Tiled Windows");
        case "timer": return i18nc("@action:button a countdown", "Timer");
        case "keepawake": return i18nc("@action:button the computer does not sleep on its own", "Keep Awake");
        case "keyboard": return i18nc("@action:button the on-screen keyboard", "Keyboard");
        default: return i18nc("@action:button", "Night Light");
        }
    }
    // The name on a small card: one line in every language, so that all the
    // small cards look alike. The full name is said to the screen reader and
    // on hover.
    function tileShortTitle(tile) {
        switch (tile) {
        case "airplane": return i18nc("@action:button short name of Airplane Mode on a small card, one word", "Airplane");
        case "donotdisturb": return i18nc("@action:button short name of Do Not Disturb on a small card, one word", "Silent");
        case "darkmode": return i18nc("@action:button short name of Dark Mode on a small card, one word", "Dark");
        case "showdesktop": return i18nc("@action:button short name of Show Desktop on a small card, one word", "Desktop");
        case "tiling": return i18nc("@action:button short name of Tiled Windows on a small card, one word", "Tiling");
        case "keepawake": return i18nc("@action:button short name of Keep Awake on a small card, one word", "Awake");
        case "nightlight": return i18nc("@action:button short name of Night Light on a small card, at most eleven letters", "Night Light");
        default: return tileTitle(tile);
        }
    }
    function tileSubtitle(tile) {
        const on = i18nc("@info:status", "On");
        const off = i18nc("@info:status", "Off");
        const unavailable = i18nc("@info:status", "Not available");
        switch (tile) {
        // Without a Wi-Fi adapter the tile is the wired connection; the
        // full description ("Wired network") does not fit the tile.
        case "wifi": return !NetworkStatus.wirelessAvailable ? (NetworkStatus.connected ? i18nc("@info:status", "Connected") : i18nc("@info:status", "Not connected")) : NetworkStatus.wirelessEnabled ? NetworkStatus.description : off;
        case "bluetooth": return !bluetoothAvailable ? unavailable : bluetoothOn ? on : off;
        case "airplane": return airplaneOn ? on : off;
        case "donotdisturb": return doNotDisturb ? doNotDisturbEnd : DndSchedule.enabled ? DndSchedule.summary : off;
        case "darkmode": return dark ? on : off;
        case "showdesktop": return ShowDesktop.active ? on : off;
        case "tiling": return !Tiling.available ? unavailable : Tiling.on ? on : off;
        case "timer": return !IslandTimer.running ? off
            : IslandTimer.paused ? i18nc("@info:status the timer", "Paused") : timerText(IslandTimer.remaining);
        case "keepawake": return KeepAwake.failed ? i18nc("@info:status Keep Awake could not be turned on", "Did not work. Try again.")
            : !KeepAwake.active ? off
            : KeepAwake.timed ? i18nc("@info:status %1 a length of time such as 1 h 12 min", "%1 left", KeepAwake.remainingText)
            : i18nc("@info:status Keep Awake has no end", "Until turned off");
        case "keyboard": return KeyboardControl.shown ? on : off;
        default: return NightLight.on ? on : off;
        }
    }
    // What reports a battery level besides this computer (ADR-0937).
    readonly property DeviceLevels deviceLevels: DeviceLevels {}
    // The page beside the controls (ControlSubPage): empty for none.
    // shownPage stays until the page has slid away.
    property string page: ""
    property string shownPage: ""
    property string cameFrom: ""
    property real slide: page !== "" ? 1 : 0
    Spring on slide {
        preset: Motion.page
        reduced: Spring.Fade
    }
    onSlideChanged: if (page === "" && slide <= 0.001) shownPage = ""
    function openPage(name) {
        stopEditing();
        timerChoices = false;
        cameFrom = name;
        shownPage = name;
        page = name;
        Qt.callLater(() => subPage.focusBack());
    }
    function closePage() {
        if (page === "")
            return;
        page = "";
        grid.focusControl(cameFrom === "network" ? "wifi" : cameFrom === "batteries" ? "battery" : cameFrom);
    }

    // Arranging the controls, inside the panel (ControlGrid).
    property bool editing: false
    onVisibleChanged: if (!visible) {
        stopEditing();
        page = "";
        shownPage = "";
    }
    function stopEditing() {
        if (!editing)
            return;
        // The focus leaves a control's place before it stops taking it.
        layout.forceActiveFocus();
        editing = false;
    }
    onEditingChanged: {
        timerChoices = false;
        flick.contentY = 0;
        // Escape and Tab start from the panel.
        if (editing)
            Qt.callLater(() => layout.forceActiveFocus());
    }

    // Whether a control shows now: its hardware is there, and something
    // plays. While arranging, the player's card shows without music too.
    function controlShown(id, arranging) {
        switch (id) {
        case "bluetooth": return bluetoothAvailable;
        // A computer with no battery of its own still has the ones of its
        // mouse, keyboard or headset (ADR-0937).
        case "battery": return BatteryStatus.present || deviceLevels.list.length > 0;
        // Only where the power daemon offers a mode to choose (ADR-0945).
        case "powermode": return PowerProfile.available;
        case "brightness": return BrightnessControl.available;
        case "sound": return AudioControl.available;
        case "keyboard": return KeyboardControl.available;
        case "media": return arranging || (mediaShown && MediaPlayer.available);
        default: return true;
        }
    }
    function controlName(id) {
        switch (id) {
        case "battery": return i18nc("@title:group a control of the Control Center", "Battery");
        case "powermode": return i18nc("@title:group a control of the Control Center", "Power Mode");
        case "brightness": return i18nc("@label:slider", "Display");
        case "sound": return i18nc("@label:slider", "Sound");
        case "media": return i18nc("@title:group a control of the Control Center: what plays now", "Now Playing");
        default: return tileTitle(id);
        }
    }
    function controlIcon(id) {
        switch (id) {
        case "battery": return "battery-good-symbolic";
        case "powermode": return "power-profile-balanced-symbolic";
        case "brightness": return "brightness-high";
        case "sound": return "audio-volume-high";
        case "media": return "multimedia-player-symbolic";
        default: return tileIcon(id);
        }
    }
    function controlContent(id) {
        switch (id) {
        case "battery": return batteryControl;
        case "powermode": return powerModeControl;
        case "brightness": return brightnessControl;
        case "sound": return soundControl;
        case "media": return mediaControl;
        default: return tileControl;
        }
    }

    // Skipping a track empties the player's names and artwork for a moment:
    // the card stays through it, and goes only when nothing has been named
    // for a while.
    readonly property bool mediaNamed: MediaPlayer.available && (MediaPlayer.title.length > 0 || MediaPlayer.artist.length > 0 || MediaPlayer.playing)
    property bool mediaShown: false
    onMediaNamedChanged: {
        if (mediaNamed) {
            mediaGone.stop();
            mediaShown = true;
        } else {
            mediaGone.restart();
        }
    }

    // A card's note: nothing for plain On and Off, which its colour says.
    function tileNote(tile) {
        // A small card says the time left, and nothing when there is no end.
        if (tile === "keepawake" && KeepAwake.active)
            return KeepAwake.remainingText;
        const text = tileSubtitle(tile);
        return text === i18nc("@info:status", "On") || text === i18nc("@info:status", "Off") ? "" : text;
    }

    function tileEnabled(tile) {
        switch (tile) {
        case "wifi": return NetworkStatus.wirelessAvailable || NetworkStatus.connected;
        case "bluetooth": return bluetoothAvailable;
        case "tiling": return Tiling.available;
        default: return true;
        }
    }
    function tileChecked(tile) {
        switch (tile) {
        case "wifi": return NetworkStatus.wirelessAvailable ? NetworkStatus.wirelessEnabled : NetworkStatus.connected;
        case "bluetooth": return bluetoothOn;
        case "airplane": return airplaneOn;
        case "donotdisturb": return doNotDisturb;
        case "darkmode": return dark;
        case "showdesktop": return ShowDesktop.active;
        case "tiling": return Tiling.on;
        case "timer": return IslandTimer.running;
        case "keepawake": return KeepAwake.active;
        case "keyboard": return KeyboardControl.shown;
        default: return NightLight.on;
        }
    }
    function tileToggle(tile) {
        switch (tile) {
        case "wifi": if (NetworkStatus.wirelessAvailable) NetworkStatus.wirelessEnabled = !NetworkStatus.wirelessEnabled; break;
        case "bluetooth": BluezQt.Manager.bluetoothBlocked = bluetoothOn; break;
        case "airplane": setAirplane(!airplaneOn); break;
        case "donotdisturb": setDoNotDisturb(!doNotDisturb); break;
        case "darkmode": Appearance.setDarkTheme(!dark); break;
        // The desktop is what the user wants to see: the panel closes.
        case "showdesktop": ShowDesktop.toggle(); close(); break;
        case "tiling": Tiling.on = !Tiling.on; break;
        // Off: the choice of a length shows under the tiles; on: it stops.
        case "timer": if (IslandTimer.running) IslandTimer.stop(); else timerChoices = !timerChoices; break;
        // Off: how long is chosen first; on: it stops.
        case "keepawake": if (KeepAwake.active) KeepAwake.stop(); else openPage("keepawake"); break;
        // The panel closes: the keyboard is for typing in what is behind it.
        case "keyboard": KeyboardControl.toggle(); close(); break;
        default: NightLight.on = !NightLight.on; break;
        }
    }

    // Same handling as Plasma's notification applet.
    function setDoNotDisturb(on) {
        if (on) {
            const until = new Date();
            until.setFullYear(until.getFullYear() + 1);
            notificationSettings.notificationsInhibitedUntil = until;
        } else {
            notificationSettings.notificationsInhibitedUntil = undefined;
            notificationSettings.revokeApplicationInhibitions();
        }
        notificationSettings.save();
    }

    title: i18nc("@title:window", "Control Center")
    // As wide as the screen and the tiles want, and never taller than the
    // room under the bar.
    panelWidth: Math.min(sized(Tokens.size.controlCenterWidth), maxPanelWidth)
    readonly property real wantedHeight: Math.min(body.implicitHeight + footer.implicitHeight + Tokens.spacing.m * 2 + Tokens.spacing.s,
        besideHeight)
    // Held still while a control is dragged, so the grid does not move
    // under the pointer.
    property real heldHeight: 0
    // The room for a page, whatever the controls take.
    readonly property real pageRoom: besideHeight
    // The panel's height goes from the controls' to the page's with the
    // slide; with motion reduced it is simply the one of what shows.
    readonly property real pageShare: Motion.reduced ? (page !== "" ? 1 : 0) : Math.max(0, Math.min(1, slide))
    readonly property real mainHeight: grid.dragId !== "" ? heldHeight : wantedHeight
    panelHeight: shownPage === "" ? mainHeight : mainHeight + (Math.min(subPage.wantedHeight, pageRoom) - mainHeight) * pageShare
    // The surface keeps one size while the height moves: for a page, and for
    // the timer's lengths. A surface resized in every frame shows what is in
    // it a few pixels off until the next one.
    reservedArea: Qt.rect(panelX, besideY(pageRoom), panelWidth, pageRoom)
    besideBar: true
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    NotificationManager.Settings {
        id: notificationSettings
        live: true
    }

    Component.onCompleted: mediaShown = mediaNamed

    Timer {
        id: mediaGone
        interval: 1500
        onTriggered: controlCenter.mediaShown = false
    }

    Component {
        id: tileControl
        ControlTile {
            // The ControlSlot this stands in.
            readonly property Item slot: parent ? parent.parent : null
            readonly property string tile: slot ? slot.controlId : ""
            readonly property bool wired: tile === "wifi" && !NetworkStatus.wirelessAvailable

            compact: slot !== null && slot.span === 1
            arranging: controlCenter.editing
            popupScale: controlCenter.screenScale
            iconName: controlCenter.tileIcon(tile)
            title: controlCenter.tileTitle(tile)
            shortTitle: controlCenter.tileShortTitle(tile)
            // Alone on its row, a wired connection has room for its full
            // description.
            subtitle: compact ? controlCenter.tileNote(tile)
                : wired && NetworkStatus.connected && slot !== null && slot.span === 4 ? NetworkStatus.description
                : controlCenter.tileSubtitle(tile)
            enabled: controlCenter.tileEnabled(tile)
            checked: controlCenter.tileChecked(tile)
            detailsLabel: tile === "keepawake" ? i18nc("@action:button", "Show Keep Awake options")
                : tile === "bluetooth" ? (controlCenter.bluetoothAvailable ? i18nc("@action:button", "Show Bluetooth devices") : "")
                : tile !== "wifi" ? "" : NetworkStatus.wirelessAvailable ? i18nc("@action:button", "Show Wi-Fi networks") : i18nc("@action:button", "Show network details")
            onToggled: controlCenter.tileToggle(tile)
            onDetailsRequested: controlCenter.openPage(tile === "wifi" ? "network" : tile)
        }
    }
    Component {
        id: batteryControl
        ControlBattery {
            narrow: width < controlCenter.panelWidth * 0.7
            devices: controlCenter.deviceLevels.list
            onDetailsRequested: controlCenter.openPage("batteries")
        }
    }
    Component {
        id: powerModeControl
        ControlPowerMode {
            titleInset: controlCenter.editing ? Tokens.spacing.l : 0
        }
    }
    Component {
        id: brightnessControl
        ControlSlider {
            titleInset: controlCenter.editing ? Tokens.spacing.l : 0
            title: i18nc("@label:slider", "Display")
            iconName: "brightness-high"
            value: BrightnessControl.brightness
            onMoved: value => BrightnessControl.brightness = value
        }
    }
    Component {
        id: soundControl
        ControlSlider {
            titleInset: controlCenter.editing ? Tokens.spacing.l : 0
            title: i18nc("@label:slider", "Sound")
            iconName: AudioControl.muted || AudioControl.volume === 0 ? "audio-volume-muted" : "audio-volume-high"
            value: AudioControl.volume
            // Muted: the level stays, the slider is dimmed; the symbol
            // toggles mute and a drag unmutes (AudioControl::setVolume).
            dimmed: AudioControl.muted
            iconClickable: true
            onIconClicked: AudioControl.muted = !AudioControl.muted
            // The outputs, the microphones and the volume of each app, on
            // a page beside the controls (SoundContent, ADR-0946).
            detailsLabel: controlCenter.editing ? "" : i18nc("@action:button opens the sound outputs, microphones and the volume of each app", "Devices and apps")
            onDetailsRequested: controlCenter.openPage("sound")
            onMoved: value => AudioControl.volume = value
        }
    }
    Component {
        id: mediaControl
        ControlMedia {
            live: controlCenter.opened && !controlCenter.editing
        }
    }

    Item {
        anchors.fill: parent
        clip: controlCenter.shownPage !== ""

        ColumnLayout {
            id: layout
            width: parent.width
            // As high as the controls want, while the panel moves to a page.
            height: controlCenter.shownPage === "" ? parent.height : controlCenter.mainHeight
            // One page leaves before the other arrives: drawn over each other
            // they were two sheets of see-through text. Each moves only a
            // little, so nothing runs out of the card as its height changes.
            x: Motion.reduced ? 0 : -controlCenter.slide * Tokens.spacing.xxl
            opacity: Math.max(0, 1 - controlCenter.slide / 0.35)
            visible: opacity > 0 || controlCenter.page === ""
            enabled: controlCenter.page === ""
            spacing: 0

            Accessible.role: Accessible.Pane
            Accessible.name: i18nc("@title:window", "Control Center")

            // Escape drops a dragged control back, then ends arranging; only
            // then does it close the panel.
            Keys.onEscapePressed: event => {
                if (grid.dragId !== "") {
                    grid.cancelDrag();
                } else if (controlCenter.editing) {
                    controlCenter.stopEditing();
                    editButton.forceActiveFocus();
                } else {
                    event.accepted = false;
                }
            }
            Keys.onTabPressed: event => {
                if (controlCenter.editing && activeFocus)
                    grid.focusEnd(1);
                else
                    event.accepted = false;
            }

            // Everything but the ways on: it scrolls on a screen too small for
            // it.
            Flickable {
                id: flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: Tokens.spacing.m + body.implicitHeight + Tokens.spacing.s
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height + 1 && grid.dragId === ""
                clip: contentHeight > height + 1
                QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                    policy: flick.contentHeight > flick.height + 1 ? QQC2.ScrollBar.AsNeeded : QQC2.ScrollBar.AlwaysOff
                }

                // The control with the keyboard stays in view.
                function reveal(item) {
                    if (!item)
                        return;
                    const top = item.mapToItem(contentItem, 0, 0).y - Tokens.spacing.s;
                    const bottom = top + item.height + Tokens.spacing.s * 2;
                    if (top < contentY)
                        contentY = Math.max(0, top);
                    else if (bottom > contentY + height)
                        contentY = Math.max(0, Math.min(contentHeight, bottom) - height);
                }
                readonly property Item focused: controlCenter.editing ? controlCenter.activeFocusItem : null
                onFocusedChanged: {
                    let item = focused;
                    while (item && item !== body)
                        item = item.parent;
                    if (item && grid.dragId === "")
                        reveal(focused);
                }

                // A drag held at an edge scrolls on.
                Timer {
                    running: controlCenter.opened && grid.dragId !== "" && flick.contentHeight > flick.height + 1
                    interval: 16
                    repeat: true
                    onTriggered: {
                        const at = grid.mapToItem(flick, 0, grid.dragPointerY).y;
                        const edge = Tokens.size.tileHeight;
                        const step = at < edge ? -Tokens.spacing.xs : at > flick.height - edge ? Tokens.spacing.xs : 0;
                        const next = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY + step));
                        if (next !== flick.contentY) {
                            const moved = next - flick.contentY;
                            flick.contentY = next;
                            const slot = grid.slotOf(grid.dragId);
                            grid.dragTo(Qt.point(slot.dragX + grid.grab.x, slot.dragY + grid.grab.y + moved));
                        }
                    }
                }

                Column {
                    id: body
                    x: Tokens.spacing.m
                    y: Tokens.spacing.m
                    width: flick.width - Tokens.spacing.m * 2
                    spacing: Tokens.spacing.s

                    Text {
                        width: parent.width
                        visible: controlCenter.editing
                        text: i18nc("@info", "Drag a control to move it. Use its corners to resize or remove it.")
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                        bottomPadding: Tokens.spacing.xs
                    }

                    ControlGrid {
                        id: grid
                        width: parent.width
                        height: implicitHeight
                        host: controlCenter
                        editing: controlCenter.editing
                        onDragIdChanged: if (dragId !== "") controlCenter.heldHeight = controlCenter.wantedHeight
                        onTabbedOut: direction => {
                            if (direction > 0)
                                gallery.focusEnd(1);
                            else
                                doneButton.forceActiveFocus(Qt.BacktabFocusReason);
                        }
                    }

                    ControlGallery {
                        id: gallery
                        width: parent.width
                        visible: controlCenter.editing
                        host: controlCenter
                        onAdded: id => {
                            Settings.addControl(id);
                            grid.focusControl(id);
                        }
                        onTabbedOut: direction => {
                            if (direction > 0)
                                restoreButton.forceActiveFocus(Qt.TabFocusReason);
                            else
                                grid.focusEnd(-1);
                        }
                    }
                }
            }

            // The ways on: all settings, and the arranging of these controls.
            RowLayout {
                id: footer
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.m
                Layout.rightMargin: Tokens.spacing.m
                Layout.bottomMargin: Tokens.spacing.m
                spacing: Tokens.spacing.s

                QQC2.Button {
                    visible: !controlCenter.editing
                    flat: true
                    icon.name: "configure"
                    text: i18nc("@action:button", "Settings")
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    Keys.onReturnPressed: clicked()
                    onClicked: {
                        SessionControl.openSettings("kcm_landingpage");
                        controlCenter.close();
                    }
                }
                QQC2.Button {
                    id: restoreButton
                    objectName: "restoreDefaults"
                    visible: controlCenter.editing
                    flat: true
                    icon.name: "edit-undo-symbolic"
                    text: i18nc("@action:button the controls as they were at first", "Restore Defaults")
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    Keys.onReturnPressed: clicked()
                    onClicked: Settings.resetControls()
                }
                Item {
                    Layout.fillWidth: true
                }
                QQC2.Button {
                    id: editButton
                    objectName: "editControls"
                    visible: !controlCenter.editing
                    flat: true
                    text: i18nc("@action:button choose and order the controls of this panel", "Edit Controls…")
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    Keys.onReturnPressed: clicked()
                    onClicked: controlCenter.editing = true
                }
                QQC2.Button {
                    id: doneButton
                    objectName: "doneArranging"
                    visible: controlCenter.editing
                    highlighted: true
                    text: i18nc("@action:button finish arranging", "Done")
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    Keys.onReturnPressed: clicked()
                    KeyNavigation.tab: layout
                    onClicked: {
                        controlCenter.stopEditing();
                        editButton.forceActiveFocus();
                    }
                }
            }
        }

        ControlSubPage {
            id: subPage
            width: parent.width
            height: parent.height
            x: Motion.reduced ? 0 : (1 - controlCenter.slide) * Tokens.spacing.xxl
            opacity: Math.max(0, Math.min(1, (controlCenter.slide - 0.35) / 0.65))
            visible: controlCenter.shownPage !== ""
            enabled: controlCenter.page !== ""
            focus: controlCenter.page !== ""
            name: controlCenter.shownPage
            open: controlCenter.opened && controlCenter.page !== ""
            listHeight: Math.min(controlCenter.sized(Tokens.size.statusMenuListHeight), controlCenter.pageRoom - Tokens.spacing.huge * 3)
            onBack: controlCenter.closePage()
            onCloseRequested: controlCenter.close()
        }
    }
}
