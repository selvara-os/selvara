// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The real login screen (the SDDM theme's Main.qml, from THEME) for the
// pictures of "Restart into Windows" (ADR-0483), with stand-ins for what
// SDDM gives a theme (sddm, config, userModel, sessionModel, keyboard). The
// other systems come from the real GreeterSupport, so from the helper the
// image has (shots.sh puts a stand-in there). With the argument "confirm"
// the question is opened as a click on the button would. Prints the
// centre of the button and of the question's Restart button ("CLICK name
// x y"), which the virtual machine test clicks on a screen of the same
// size. Run by shots.sh.
import QtQuick
import QtQuick.Window

Window {
    id: host

    width: Number(Qt.application.arguments.find(a => a.startsWith("width=")) ? Qt.application.arguments.find(a => a.startsWith("width=")).slice(6) : 1280)
    height: Number(Qt.application.arguments.find(a => a.startsWith("height=")) ? Qt.application.arguments.find(a => a.startsWith("height=")).slice(7) : 800)
    visible: true
    color: "black"

    readonly property bool openConfirm: Qt.application.arguments.indexOf("confirm") >= 0
    readonly property string theme: Qt.application.arguments.find(a => a.startsWith("theme=")).slice(6)
    readonly property string background: Qt.application.arguments.find(a => a.startsWith("background=")).slice(11)

    QtObject {
        id: sddm
        readonly property bool canReboot: true
        readonly property bool canSuspend: true
        readonly property bool canPowerOff: true
        signal loginFailed()
        function login(user, password, session) {}
        function suspend() {}
        function reboot() { console.log("REBOOT"); }
        function powerOff() {}
    }
    QtObject {
        id: config
        readonly property string background: host.background
        readonly property string accent: ""
    }
    ListModel {
        id: userModel
        property int lastIndex: 0
        ListElement { name: "davide"; realName: "Davide"; icon: "" }
    }
    ListModel {
        id: sessionModel
        property int lastIndex: 0
        ListElement { name: "SelvaraOS" }
        ListElement { name: "SelvaraOS (compatibility mode)" }
    }
    QtObject {
        id: keyboard
        property var layouts: []
        property int currentLayout: 0
    }

    // The backdrop's blur needs the GPU (MultiEffect); offscreen the
    // picture is drawn here unblurred, under the screen's own dimming.
    Image {
        anchors.fill: parent
        source: "file://" + host.background
        fillMode: Image.PreserveAspectCrop
    }
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)
    }
    Loader {
        id: screen
        anchors.fill: parent
        source: "file://" + host.theme + "/Main.qml"
        onLoaded: {
            item.color = "transparent";
            const backdrop = host.find(item, child => child.source !== undefined && child.toString().startsWith("Backdrop"));
            if (backdrop)
                backdrop.visible = false;
        }
    }

    function find(item, test) {
        if (!item)
            return null;
        if (test(item))
            return item;
        const children = item.children || [];
        for (let i = 0; i < children.length; ++i) {
            const found = find(children[i], test);
            if (found)
                return found;
        }
        return null;
    }

    function report(name, item) {
        const point = item.mapToItem(screen.item, item.width / 2, item.height / 2);
        console.log("CLICK", name, Math.round(point.x), Math.round(point.y));
    }

    Timer {
        // After the screen's entrance animation.
        interval: 2500
        running: true
        onTriggered: {
            const button = host.find(screen.item, item => item.iconName === "restart-other");
            if (!button) {
                console.log("NO-BUTTON");
                return;
            }
            host.report("button", button);
            if (!host.openConfirm)
                return;
            const buttons = host.find(screen.item, item => item.otherSystemRequested !== undefined);
            buttons.otherSystemRequested(buttons.otherSystems[0].id, buttons.otherSystems[0].name, button);
        }
    }
    Timer {
        interval: 3200
        running: host.openConfirm
        onTriggered: {
            const popups = screen.item.data.filter(item => item.accepted !== undefined && item.actionText !== undefined);
            const confirm = popups[0];
            const action = host.find(confirm.contentItem, item => item.strong === true);
            host.report("restart", action);
        }
    }
}
