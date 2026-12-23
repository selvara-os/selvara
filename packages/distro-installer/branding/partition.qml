// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The Disk page (ADR-0410, ADR-0411). `config` is the DiskChoice object of
// our `partition` view module, which drives Calamares' own partitioning
// engine. The default view names disks by their model and size and parts
// by what they are; technical details only appear under Advanced.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import "ui"

PageLayout {
    id: page
    title: Style.tr("diskTitle") + qsTr("")

    readonly property string product: "@DISTRO_NAME@"
    // The start-up part a new disk gets (partition.conf, efi.recommendedSize).
    readonly property real startupSize: 512 * 1024 * 1024
    property bool advanced: false

    // Sizes as disk makers print them (1 GB = 1000 MB), in the page's
    // language.
    function sizeText(bytes) {
        var locale = Qt.locale(Style.locale());
        if (bytes >= 1e12)
            return Number(bytes / 1e12).toLocaleString(locale, "f", 1) + " " + Style.tr("unitTB");
        if (bytes >= 1e10)
            return Number(Math.round(bytes / 1e9)).toLocaleString(locale, "f", 0) + " " + Style.tr("unitGB");
        if (bytes >= 1e9)
            return Number(bytes / 1e9).toLocaleString(locale, "f", 1) + " " + Style.tr("unitGB");
        return Number(Math.max(1, Math.round(bytes / 1e6))).toLocaleString(locale, "f", 0) + " " + Style.tr("unitMB");
    }
    function diskName(index) {
        var disk = config.disks[index];
        if (!disk)
            return "";
        return (disk.name.length > 0 ? disk.name : Style.tr("diskDefault")) + ", " + sizeText(disk.size);
    }
    function kindName(part) {
        switch (part.kind) {
        case "selvara": return page.product;
        case "macos": return "macOS";
        case "windows": return "Windows";
        case "linux": return part.name && part.name.length > 0 ? part.name : "Linux";
        case "free": return Style.tr("diskFree");
        case "system": return Style.tr("diskSystem");
        case "files": return Style.tr("diskFiles");
        case "locked": return Style.tr("diskLocked");
        default: return Style.tr("diskUnknown");
        }
    }
    function kindColor(kind) {
        switch (kind) {
        case "selvara": return Style.accent;
        case "windows": return Style.accents[1];
        case "macos": return Style.accents[2];
        case "locked": return Style.accents[3];
        case "linux": return Style.accents[5];
        case "files": return Style.accents[6];
        case "system": return Style.accents[7];
        case "unknown": return Qt.darker(Style.accents[7], 1.6);
        default: return Style.surface;
        }
    }
    function isSystem(kind) {
        return ["selvara", "macos", "windows", "linux"].indexOf(kind) >= 0;
    }
    // The systems on the chosen disk, by name, each once.
    function systemNames() {
        var names = [];
        for (var i = 0; i < config.parts.length; ++i) {
            var part = config.parts[i];
            var name = kindName(part);
            if (isSystem(part.kind) && names.indexOf(name) < 0)
                names.push(name);
        }
        return names;
    }
    function joinNames(names) {
        if (names.length <= 1)
            return names.join("");
        return names.slice(0, -1).join(", ") + Style.tr("diskAnd") + names[names.length - 1];
    }
    // What erasing deletes: every system and every part with files.
    function contentNames() {
        var names = [];
        for (var i = 0; i < config.parts.length; ++i) {
            var part = config.parts[i];
            if (part.kind === "free" || part.kind === "system")
                continue;
            var name = kindName(part);
            if (names.indexOf(name) < 0)
                names.push(name);
        }
        return names;
    }
    function optionTitle(option) {
        var part = config.parts[option.part];
        if (option.action === "alongside") {
            if (part.kind === "free") {
                var names = systemNames();
                return names.length > 0 ? Style.tr("diskNextTo").arg(joinNames(names)) : Style.tr("diskUseFree");
            }
            return Style.tr("diskShrink").arg(kindName(part));
        }
        if (option.action === "replace")
            return Style.tr("diskReplace").arg(kindName(part));
        return Style.tr("diskErase");
    }
    function optionDetail(option) {
        var part = config.parts[option.part];
        if (option.action === "alongside")
            return part.kind === "free" ? Style.tr("diskNextFreeHint").arg(sizeText(part.size))
                                        : Style.tr("diskNextShrinkHint").arg(kindName(part));
        if (option.action === "replace")
            return Style.tr("diskReplaceHint").arg(kindName(part)).arg(sizeText(part.size));
        var names = contentNames();
        return names.length > 0 ? Style.tr("diskEraseWarn").arg(diskName(config.disk)).arg(joinNames(names))
                                : Style.tr("diskEraseEmpty");
    }
    // The disk once the chosen way is applied, for the drawing.
    function afterParts() {
        var parts = config.parts;
        var result = [];
        if (config.action === "erase") {
            var total = config.disks[config.disk] ? config.disks[config.disk].size : 0;
            if (config.efi) {
                result.push({ kind: "system", name: "", size: page.startupSize });
                total -= page.startupSize;
            }
            result.push({ kind: "selvara", name: "", size: total });
            return result;
        }
        for (var i = 0; i < parts.length; ++i) {
            var part = parts[i];
            if (i !== config.part) {
                result.push(part);
            } else if (config.action === "replace") {
                result.push({ kind: "selvara", name: "", size: part.size });
            } else if (part.kind === "free") {
                result.push({ kind: "selvara", name: "", size: config.size });
                if (part.size - config.size > 1e6)
                    result.push({ kind: "free", name: "", size: part.size - config.size });
            } else {
                result.push({ kind: part.kind, name: part.name, size: part.size - config.size });
                result.push({ kind: "selvara", name: "", size: config.size });
            }
        }
        return result;
    }
    function chosenOption() {
        for (var i = 0; i < config.options.length; ++i) {
            var option = config.options[i];
            if (option.action === config.action && option.part === config.part)
                return option;
        }
        return null;
    }
    // The password fields and their warning come into view once the layout
    // has placed them.
    Timer {
        id: revealTimer
        interval: 60
        onTriggered: page.reveal(forgetText)
    }
    // Scrolls the page so that the item is in view.
    function reveal(item) {
        var bottom = item.mapToItem(column, 0, item.height).y + Style.spacingL;
        if (bottom > flick.contentY + flick.height)
            flick.contentY = Math.min(bottom - flick.height, Math.max(0, flick.contentHeight - flick.height));
    }
    // Scrolls the page so that the item is at the top of the view (the details
    // under Advanced open below the fold).
    function revealTop(item) {
        var top = item.mapToItem(column, 0, 0).y - Style.spacingL;
        flick.contentY = Math.max(0, Math.min(top, flick.contentHeight - flick.height));
    }
    Timer {
        id: advancedTimer
        interval: 60
        onTriggered: page.revealTop(advancedButton)
    }
    function updatePassword() {
        var same = password.text === repeat.text;
        config.setPassword(same && password.text.length > 0 ? password.text : "");
    }
    // The summary page's line for this step, in the page's language.
    function updateSummary() {
        if (!config.ready)
            return;
        var disk = diskName(config.disk);
        var part = config.parts[config.part];
        var text = "";
        if (config.action === "erase")
            text = Style.tr("diskSumErase").arg(disk);
        else if (config.action === "replace" && part)
            text = Style.tr("diskSumReplace").arg(disk).arg(kindName(part)).arg(sizeText(part.size));
        else if (config.action === "alongside" && part && part.kind === "free")
            text = Style.tr("diskSumFree").arg(disk).arg(sizeText(config.size));
        else if (config.action === "alongside" && part)
            text = Style.tr("diskSumShrink").arg(disk).arg(kindName(part)).arg(sizeText(part.size - config.size)).arg(sizeText(config.size));
        else if (config.action === "manual")
            text = Style.tr("diskSumManual");
        if (text.length > 0 && config.encrypt && config.action !== "manual")
            text += Style.tr("diskSumEncrypt");
        config.summary = text;
    }

    Connections {
        target: config
        function onChoiceChanged() { page.updateSummary(); }
        function onSizeChanged() { page.updateSummary(); }
        function onEncryptChanged() { page.updateSummary(); }
        function onDiskChanged() { page.updateSummary(); }
        // The way already chosen counts too, without a click on it.
        function onReadyChanged() { page.updateSummary(); }
    }
    // Also on the way out: the summary page reads it right after.
    onVisibleChanged: updateSummary()

    // A disk drawn as one rounded bar, each part as wide as its share
    // (tiny parts stay visible).
    component DiskBar: Item {
        id: bar
        property var parts: []
        readonly property real minimum: 6
        implicitHeight: 30
        function widths() {
            var total = 0, small = 0, smallCount = 0;
            for (var i = 0; i < parts.length; ++i)
                total += Math.max(0, parts[i].size);
            var raw = [];
            for (i = 0; i < parts.length; ++i) {
                raw.push(total > 0 ? width * Math.max(0, parts[i].size) / total : 0);
                if (raw[i] < minimum) { small += minimum; smallCount++; }
            }
            var rest = width - small - Math.max(0, parts.length - 1) * 2;
            var big = 0;
            for (i = 0; i < raw.length; ++i)
                if (raw[i] >= minimum) big += raw[i];
            var out = [];
            for (i = 0; i < raw.length; ++i)
                out.push(raw[i] < minimum ? minimum : (big > 0 ? raw[i] / big * rest : 0));
            return out;
        }
        // Drawn without shader effects, so that it also shows with
        // software rendering: the outer ends are rounded by the first and
        // the last part themselves.
        Row {
            anchors.fill: parent
            spacing: 2
            Repeater {
                model: bar.parts.length
                delegate: Rectangle {
                    id: segment
                    required property int index
                    readonly property var part: bar.parts[index]
                    readonly property bool first: index === 0
                    readonly property bool last: index === bar.parts.length - 1
                    width: bar.widths()[index] || 0
                    height: bar.height
                    radius: (first || last) ? Math.min(Style.radiusM, width / 2) : 0
                    color: page.kindColor(part.kind)
                    border.width: part.kind === "free" ? 1 : 0
                    border.color: Style.border
                    Behavior on width { NumberAnimation { duration: Style.normal; easing.type: Style.easing } }
                    Behavior on color { ColorAnimation { duration: Style.fast } }
                    // Square inner corners next to the neighbours.
                    Rectangle {
                        visible: segment.radius > 0 && !(segment.first && segment.last) && segment.part.kind !== "free"
                        x: segment.first ? segment.width - width : 0
                        width: segment.width / 2
                        height: segment.height
                        color: segment.color
                    }
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: Style.radiusM
            color: "transparent"
            border.color: Style.border
        }
        Accessible.role: Accessible.Graphic
        Accessible.name: {
            var names = [];
            for (var i = 0; i < parts.length; ++i)
                names.push(page.kindName(parts[i]) + " " + page.sizeText(parts[i].size));
            return names.join(", ");
        }
    }

    // One entry per kind and name, with the sizes added up.
    component Legend: Flow {
        id: legend
        property var parts: []
        spacing: Style.spacingL
        readonly property var entries: {
            var list = [];
            for (var i = 0; i < parts.length; ++i) {
                var part = parts[i];
                var name = page.kindName(part) + qsTr("");
                var found = false;
                for (var j = 0; j < list.length; ++j) {
                    if (list[j].name === name && list[j].kind === part.kind) {
                        list[j].size += part.size;
                        found = true;
                    }
                }
                if (!found)
                    list.push({ kind: part.kind, name: name, size: part.size });
            }
            return list;
        }
        Repeater {
            model: legend.entries
            delegate: Row {
                required property var modelData
                spacing: 8
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: 12
                    radius: 4
                    color: page.kindColor(modelData.kind)
                    border.width: modelData.kind === "free" ? 1 : 0
                    border.color: Style.textTertiary
                }
                Text {
                    text: modelData.name
                    color: Style.text
                    font.family: Style.font
                    font.pixelSize: Style.body
                    font.weight: Font.Medium
                }
                Text {
                    text: page.sizeText(modelData.size) + qsTr("")
                    color: Style.textSecondary
                    font.family: Style.dataFont
                    font.features: Style.tabular
                    font.pixelSize: Style.body
                }
            }
        }
    }

    component Caption: Text {
        Layout.fillWidth: true
        color: Style.textSecondary
        font.family: Style.font
        font.pixelSize: Style.body - 1
        font.weight: Font.Medium
        wrapMode: Text.WordWrap
    }

    Column {
        anchors.centerIn: parent
        visible: !config.ready
        spacing: Style.spacingM
        QQC2.BusyIndicator {
            anchors.horizontalCenter: parent.horizontalCenter
            running: !config.ready
        }
        Text {
            text: Style.tr("diskLoading") + qsTr("")
            color: Style.textSecondary
            font.family: Style.font
            font.pixelSize: Style.body
        }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        visible: config.ready
        contentHeight: column.implicitHeight + Style.spacingL
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }

        ColumnLayout {
            id: column
            width: flick.width - 16
            spacing: Style.spacingM

            // The disks, when there is more than one.
            Caption {
                visible: config.disks.length > 1
                text: Style.tr("diskWhich") + qsTr("")
            }
            Flow {
                Layout.fillWidth: true
                visible: config.disks.length > 1
                spacing: Style.spacingS
                Repeater {
                    model: config.disks.length
                    delegate: QQC2.AbstractButton {
                        id: diskButton
                        required property int index
                        readonly property bool current: index === config.disk
                        implicitHeight: 36
                        implicitWidth: diskLabel.implicitWidth + 32
                        focusPolicy: Qt.StrongFocus
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: page.diskName(index)
                        // As CheckRow: the button's own state is what assistive
                        // technology reads first.
                        checked: current
                        Accessible.checked: current
                        // Assistive technology chooses the disk the way a click does:
                        // the role of a radio button would only toggle, and this
                        // button is not checkable.
                        Accessible.onPressAction: diskButton.clicked()
                        Accessible.onToggleAction: diskButton.clicked()
                        onClicked: config.disk = index
                        background: Rectangle {
                            radius: height / 2
                            color: diskButton.current ? Qt.alpha(Style.accent, 0.16) : (diskButton.hovered ? Style.surfaceHover : Style.surface)
                            border.width: diskButton.visualFocus ? 2 : 1
                            border.color: diskButton.current || diskButton.visualFocus ? Qt.alpha(Style.accent, 0.8) : Style.border
                        }
                        contentItem: Text {
                            id: diskLabel
                            text: page.diskName(diskButton.index) + qsTr("")
                            color: Style.text
                            font.family: Style.font
                            font.pixelSize: Style.body
                            font.weight: diskButton.current ? Font.DemiBold : Font.Normal
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                visible: config.disks.length === 1
                text: page.diskName(0) + qsTr("")
                color: Style.text
                font.family: Style.font
                font.pixelSize: Style.headline
                font.weight: Font.DemiBold
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }

            // The disk as it is now.
            DiskBar {
                Layout.fillWidth: true
                parts: config.parts
            }
            Legend {
                Layout.fillWidth: true
                parts: config.parts
            }

            Text {
                Layout.fillWidth: true
                visible: config.blocked.length > 0
                text: (config.blocked === "raid" ? Style.tr("diskBlockedRaid") : Style.tr("diskBlockedInUse")) + qsTr("")
                color: Style.warning
                font.family: Style.font
                font.pixelSize: Style.body
                wrapMode: Text.WordWrap
            }

            // The ways to install.
            Caption {
                Layout.topMargin: Style.spacingS
                visible: config.options.length > 0
                text: Style.tr("diskHow") + qsTr("")
            }
            Repeater {
                model: config.options
                delegate: ColumnLayout {
                    id: optionItem
                    required property var modelData
                    readonly property bool chosen: config.action === modelData.action && config.part === modelData.part
                    Layout.fillWidth: true
                    spacing: Style.spacingS
                    CheckRow {
                        Layout.fillWidth: true
                        radio: true
                        checkable: false
                        checked: optionItem.chosen
                        title: page.optionTitle(optionItem.modelData) + qsTr("")
                        detail: page.optionDetail(optionItem.modelData) + qsTr("")
                        detailColor: optionItem.modelData.action === "erase" && page.contentNames().length > 0 ? Style.destructiveText : Style.textSecondary
                        onClicked: config.choose(optionItem.modelData.action, optionItem.modelData.part)
                    }
                    // The disk after this way, under the chosen card, and the
                    // size of the new system next to another one.
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 44
                        Layout.bottomMargin: Style.spacingS
                        visible: optionItem.chosen
                        spacing: Style.spacingS
                        Caption { text: Style.tr("diskAfter") + qsTr("") }
                        DiskBar {
                            Layout.fillWidth: true
                            parts: optionItem.chosen ? page.afterParts() : []
                        }
                        Legend {
                            Layout.fillWidth: true
                            parts: optionItem.chosen ? page.afterParts() : []
                        }
                        ColumnLayout {
                            id: sizeBox
                            readonly property var option: page.chosenOption()
                            Layout.fillWidth: true
                            Layout.topMargin: Style.spacingS
                            visible: config.action === "alongside" && option !== null && option.maxSize > option.minSize
                            spacing: 4
                            // The slider comes into view with the card that holds it.
                            onVisibleChanged: if (visible) sizeTimer.restart()
                            Timer {
                                id: sizeTimer
                                interval: 60
                                onTriggered: page.reveal(sizeBox)
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: Style.tr("diskSpace") + qsTr("")
                                    color: Style.text
                                    font.family: Style.font
                                    font.pixelSize: Style.body
                                    font.weight: Font.Medium
                                }
                                Text {
                                    text: page.sizeText(config.size) + qsTr("")
                                    color: Style.text
                                    font.family: Style.dataFont
                                    font.features: Style.tabular
                                    font.pixelSize: Style.body
                                    font.weight: Font.DemiBold
                                }
                            }
                            QQC2.Slider {
                                id: slider
                                Layout.fillWidth: true
                                from: sizeBox.option ? sizeBox.option.minSize : 0
                                to: sizeBox.option ? sizeBox.option.maxSize : 1
                                stepSize: 1e9
                                // As tall as the handle and its room: the style gives a slider
                                // with a drawn track no height of its own, and a click on the
                                // track would miss it.
                                implicitHeight: 28
                                value: config.size
                                // The value is clamped to the range it had when it was set:
                                // read it again once the range is known.
                                onFromChanged: value = Qt.binding(function () { return config.size; })
                                onToChanged: value = Qt.binding(function () { return config.size; })
                                onMoved: config.size = Math.round(value)
                                Accessible.name: Style.tr("diskSpace") + qsTr("")
                                background: Rectangle {
                                    x: slider.leftPadding
                                    y: slider.topPadding + slider.availableHeight / 2 - height / 2
                                    width: slider.availableWidth
                                    height: 6
                                    radius: 3
                                    color: Style.surface
                                    Rectangle {
                                        width: slider.visualPosition * parent.width
                                        height: parent.height
                                        radius: 3
                                        color: Style.accent
                                    }
                                }
                                handle: Rectangle {
                                    x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                                    y: slider.topPadding + slider.availableHeight / 2 - height / 2
                                    width: 22
                                    height: 22
                                    radius: 11
                                    color: Style.text
                                    border.width: slider.visualFocus ? 3 : 0
                                    border.color: Style.accent
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: Style.tr("diskSpaceHint") + qsTr("")
                                color: Style.textSecondary
                                font.family: Style.font
                                font.pixelSize: Style.body - 1
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
            }

            // Encryption: offered, never chosen for the user.
            CheckRow {
                id: encryptRow
                Layout.fillWidth: true
                Layout.topMargin: Style.spacingS
                visible: config.options.length > 0
                checkable: false
                checked: config.encrypt
                title: Style.tr("diskEncrypt") + qsTr("")
                detail: Style.tr("diskEncryptHint") + qsTr("")
                onClicked: {
                    config.encrypt = !config.encrypt;
                    if (config.encrypt)
                        revealTimer.restart();
                }
            }
            RowLayout {
                id: passwordRow
                Layout.fillWidth: true
                visible: config.encrypt
                spacing: Style.spacingM
                Field {
                    id: password
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    label: Style.tr("diskEncryptPassword") + qsTr("")
                    echoMode: TextInput.Password
                    onEdited: page.updatePassword()
                }
                Field {
                    id: repeat
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    label: Style.tr("repeatPassword") + qsTr("")
                    echoMode: TextInput.Password
                    error: repeat.text.length > 0 && repeat.text !== password.text
                    message: error ? Style.tr("diskEncryptMismatch") + qsTr("") : ""
                    onEdited: page.updatePassword()
                }
            }
            Text {
                id: forgetText
                Layout.fillWidth: true
                visible: config.encrypt
                text: Style.tr("diskEncryptForget") + qsTr("")
                color: Style.warning
                font.family: Style.font
                font.pixelSize: Style.body - 1
                wrapMode: Text.WordWrap
            }

            // Advanced: the details, and the detailed editor.
            QQC2.AbstractButton {
                id: advancedButton
                Layout.topMargin: Style.spacingS
                implicitHeight: 32
                implicitWidth: advancedLabel.implicitWidth + 28
                focusPolicy: Qt.StrongFocus
                Accessible.role: Accessible.Button
                Accessible.name: Style.tr("diskAdvanced") + qsTr("")
                onClicked: {
                    page.advanced = !page.advanced;
                    if (page.advanced)
                        advancedTimer.restart();
                }
                contentItem: Row {
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "›"
                        rotation: page.advanced ? 90 : 0
                        color: Style.textSecondary
                        font.family: Style.font
                        font.pixelSize: Style.headline
                        Behavior on rotation { NumberAnimation { duration: Style.fast } }
                    }
                    Text {
                        id: advancedLabel
                        anchors.verticalCenter: parent.verticalCenter
                        text: Style.tr("diskAdvanced") + qsTr("")
                        color: advancedButton.hovered ? Style.text : Style.textSecondary
                        font.family: Style.font
                        font.pixelSize: Style.body
                        font.weight: Font.Medium
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                visible: page.advanced
                spacing: Style.spacingS

                Caption { text: Style.tr("diskDetails") + qsTr("") }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: details.implicitHeight + 16
                    radius: Style.radiusM
                    color: Style.surface
                    border.color: Style.border
                    ColumnLayout {
                        id: details
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 2
                        Repeater {
                            model: config.parts
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Style.spacingM
                                Rectangle {
                                    width: 10
                                    height: 10
                                    radius: 3
                                    color: page.kindColor(modelData.kind)
                                    border.width: modelData.kind === "free" ? 1 : 0
                                    border.color: Style.textTertiary
                                }
                                Text {
                                    Layout.preferredWidth: 110
                                    text: modelData.path ? modelData.path.replace("/dev/", "") : "–"
                                    color: Style.text
                                    font.family: Style.dataFont
                                    font.features: Style.tabular
                                    font.pixelSize: Style.body - 1
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.preferredWidth: 90
                                    text: modelData.fs || ""
                                    color: Style.textSecondary
                                    font.family: Style.dataFont
                                    font.features: Style.tabular
                                    font.pixelSize: Style.body - 1
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.preferredWidth: 80
                                    text: page.sizeText(modelData.size) + qsTr("")
                                    color: Style.textSecondary
                                    font.family: Style.dataFont
                                    font.features: Style.tabular
                                    font.pixelSize: Style.body - 1
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: [modelData.label, modelData.flags].filter(function (s) { return s && s.length > 0; }).join(" · ")
                                    color: Style.textSecondary
                                    font.family: Style.font
                                    font.pixelSize: Style.body - 1
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: (Style.tr("diskFormat") + " " + Style.tr("diskSwap") + (config.efi ? " " + Style.tr("diskStartup") : "")) + qsTr("")
                    color: Style.textSecondary
                    font.family: Style.font
                    font.pixelSize: Style.body - 1
                    wrapMode: Text.WordWrap
                }
                CheckRow {
                    Layout.fillWidth: true
                    radio: true
                    checkable: false
                    checked: config.action === "manual"
                    title: Style.tr("diskManual") + qsTr("")
                    detail: Style.tr("diskManualHint") + qsTr("")
                    onClicked: config.choose("manual", -1)
                }
            }
        }
    }
}
