// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_wallpaper"
    // The variant the thumbnails show: the one the desktop shows now.
    // With "Day and Night" an estimate by the hour is enough for the
    // thumbnails; the desktop itself follows the sun (the shell's SunClock).
    readonly property bool showDark: kcm.matchTheme ? Tokens.dark
        : kcm.variant === "auto" ? (new Date().getHours() < 7 || new Date().getHours() >= 19)
        : kcm.darkVariant

    SettingsColumn {
        SettingsGroup {
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Match light/dark mode")
                QQC2.Switch {
                    checked: kcm.matchTheme
                    onToggled: kcm.matchTheme = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Match light/dark mode")
                }
            }
            SettingsRow {
                visible: !kcm.matchTheme
                text: i18ndc(root.domain, "@label", "Version")
                description: kcm.variant === "auto" ? i18ndc(root.domain, "@info", "Dark from sunset to sunrise where you are, worked out on this computer from its time zone.") : ""
                SegmentedControl {
                    readonly property var variants: ["light", "dark", "auto"]
                    model: [i18ndc(root.domain, "@option:radio wallpaper variant", "Light"),
                            i18ndc(root.domain, "@option:radio wallpaper variant", "Dark"),
                            i18ndc(root.domain, "@option:radio wallpaper variant: light by day, dark by night", "Day and Night")]
                    currentIndex: Math.max(0, variants.indexOf(kcm.variant))
                    accessibleName: i18ndc(root.domain, "@label", "Version")
                    onActivated: index => kcm.variant = variants[index]
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox how the picture fills the screen", "Fit:").replace(/:$/, "")
                QQC2.ComboBox {
                    readonly property var modes: ["Fill", "Fit", "Center"]
                    model: [
                        i18ndc(root.domain, "@item:inlistbox fill mode", "Fill Screen"),
                        i18ndc(root.domain, "@item:inlistbox fill mode", "Fit to Screen"),
                        i18ndc(root.domain, "@item:inlistbox fill mode", "Center")
                    ]
                    currentIndex: Math.max(0, modes.indexOf(kcm.fillMode))
                    onActivated: index => kcm.fillMode = modes[index]
                    Accessible.name: i18ndc(root.domain, "@label accessible name", "How the picture fills the screen")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Canopy light")
                description: i18ndc(root.domain, "@info", "The wallpaper and the glass shift slowly through the day, like light through leaves.")
                QQC2.Switch {
                    checked: kcm.canopyEnabled
                    onToggled: kcm.canopyEnabled = checked
                    Accessible.name: i18ndc(root.domain, "@label", "Canopy light")
                }
            }
            SettingsRow {
                visible: kcm.canopyEnabled
                text: i18ndc(root.domain, "@label", "Canopy light strength")
                QQC2.Slider {
                    from: 0
                    to: 100
                    stepSize: 5
                    value: kcm.canopyIntensity
                    onMoved: kcm.canopyIntensity = value
                    Accessible.name: i18ndc(root.domain, "@label", "Canopy light strength")
                }
            }
            SettingsRow {
                visible: kcm.canopyEnabled
                text: i18ndc(root.domain, "@label", "Canopy light hours")
                description: kcm.canopyMode === "sun" ? i18ndc(root.domain, "@info", "Follows sunrise and sunset where you are, worked out on this computer from its time zone.") : ""
                SegmentedControl {
                    readonly property var modes: ["sun", "hours"]
                    model: [i18ndc(root.domain, "@option:radio", "Sunrise and sunset"),
                            i18ndc(root.domain, "@option:radio", "My hours")]
                    currentIndex: Math.max(0, modes.indexOf(kcm.canopyMode))
                    accessibleName: i18ndc(root.domain, "@label", "Canopy light hours")
                    onActivated: index => kcm.canopyMode = modes[index]
                }
            }
            SettingsRow {
                visible: kcm.canopyEnabled && kcm.canopyMode === "hours"
                text: i18ndc(root.domain, "@label", "Day starts at")
                QQC2.SpinBox {
                    from: 0
                    to: 23
                    value: kcm.canopyStartHour
                    onValueModified: kcm.canopyStartHour = value
                    Accessible.name: i18ndc(root.domain, "@label", "Day starts at")
                }
            }
            SettingsRow {
                visible: kcm.canopyEnabled && kcm.canopyMode === "hours"
                text: i18ndc(root.domain, "@label", "Day ends at")
                QQC2.SpinBox {
                    from: 1
                    to: 24
                    value: kcm.canopyEndHour
                    onValueModified: kcm.canopyEndHour = value
                    Accessible.name: i18ndc(root.domain, "@label", "Day ends at")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Your photos")
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Add Photo…")
                    icon.name: "list-add"
                    onClicked: photoDialog.open()
                }
            }
        }

        // The pictures by folder, each in as many equal columns as fit,
        // filling the width of the column exactly, so the grid lines up with
        // the card above. Tab moves between folders, the arrow keys inside
        // a folder and on to the next or previous one at its edges.
        Repeater {
            model: kcm.sections

            delegate: ColumnLayout {
                id: section
                required property var modelData
                required property int index

                Layout.fillWidth: true
                spacing: Tokens.spacing.s

                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.spacing.m
                    text: section.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.headline
                    font.weight: Tokens.font.semibold
                    Accessible.role: Accessible.Heading
                    Accessible.name: text
                }

                // Folders put first the pictures that look best in the theme.
                Binding {
                    target: section.modelData.model
                    property: "dark"
                    value: root.showDark
                }

                Item {
                    id: gridArea
                    Layout.fillWidth: true
                    implicitHeight: grid.contentHeight

                    GridView {
                        id: grid
                        readonly property int gap: Tokens.spacing.l
                        readonly property int columns: Math.max(2, Math.min(4, Math.floor((gridArea.width + gap) / (200 + gap))))
                        readonly property int thumbWidth: Math.floor((gridArea.width - (columns - 1) * gap) / columns)
                        readonly property int thumbHeight: Math.round(thumbWidth * 9 / 16)
                        // One gap wider than the area: the last column's gap
                        // falls outside it.
                        width: gridArea.width + gap
                        height: contentHeight
                        cellWidth: thumbWidth + gap
                        cellHeight: thumbHeight + Tokens.spacing.s + Tokens.font.body * 2 + gap
                        interactive: false
                        keyNavigationEnabled: true
                        keyNavigationWraps: false
                        activeFocusOnTab: true
                        model: section.modelData.model
                        Accessible.role: Accessible.List
                        Accessible.name: section.modelData.name

                        function step(direction) {
                            const target = grid.nextItemInFocusChain(direction > 0);
                            if (target && target !== grid) {
                                target.forceActiveFocus(direction > 0 ? Qt.TabFocusReason : Qt.BacktabFocusReason);
                            }
                        }
                        Keys.onUpPressed: event => {
                            if (currentIndex < columns) {
                                step(-1);
                            } else {
                                event.accepted = false;
                            }
                        }
                        Keys.onDownPressed: event => {
                            if (currentIndex + columns >= count) {
                                step(1);
                            } else {
                                event.accepted = false;
                            }
                        }
                        Keys.onReturnPressed: if (currentItem) kcm.select(currentItem.path)
                        Keys.onEnterPressed: if (currentItem) kcm.select(currentItem.path)
                        Keys.onSpacePressed: if (currentItem) kcm.select(currentItem.path)
                        Keys.onDeletePressed: if (currentItem && currentItem.userImage) kcm.removePhoto(currentItem.path)
                        // The picture in use is the one the arrow keys start from.
                        onActiveFocusChanged: if (activeFocus) {
                            for (let i = 0; i < count; ++i) {
                                if (itemAtIndex(i) && itemAtIndex(i).selected) {
                                    currentIndex = i;
                                    break;
                                }
                            }
                        }

                        delegate: QQC2.AbstractButton {
                            id: tile
                            required property int index
                            required property string path
                            required property string name
                            required property url lightThumbnail
                            required property url darkThumbnail
                            required property bool userImage

                            readonly property bool selected: kcm.current === path
                            readonly property bool current: GridView.isCurrentItem && grid.activeFocus
                            readonly property int thumbHeight: grid.thumbHeight

                            width: grid.thumbWidth
                            height: grid.cellHeight - grid.gap
                            padding: 0
                            // The grid holds the keyboard focus and moves the
                            // current item.
                            focusPolicy: Qt.NoFocus
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: name
                            Accessible.description: section.modelData.name
                            Accessible.checked: selected
                            Accessible.checkable: true
                            onClicked: {
                                grid.currentIndex = index;
                                kcm.select(path);
                            }

                            background: null
                            clip: true
                            contentItem: Item {
                                // The picture, inset when selected so the ring shows
                                // around it, with rounded corners from a mask.
                                Item {
                                    id: thumbArea
                                    x: 0
                                    y: 0
                                    width: tile.width
                                    height: tile.thumbHeight

                                    Kirigami.ShadowedImage {
                                        id: picture
                                        anchors.fill: parent
                                        anchors.margins: tile.selected ? 5 : 0
                                        radius: Math.max(0, Tokens.radius.l - anchors.margins)
                                        color: Tokens.color.control
                                        source: root.showDark ? tile.darkThumbnail : tile.lightThumbnail
                                        sourceSize: Qt.size(grid.thumbWidth * 2, grid.thumbHeight * 2)
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        opacity: tile.hovered && !tile.selected ? 0.85 : 1
                                        Behavior on opacity {
                                            NumberAnimation {
                                                duration: Tokens.motion.fast
                                                easing.type: Tokens.motion.easing
                                            }
                                        }
                                    }
                                    // A hairline edge on every picture: a plain colour
                                    // (Ardesia, Nebbia, Notte) reads as a swatch of that
                                    // colour, not as a picture that did not load.
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: tile.selected ? 5 : 0
                                        radius: Math.max(0, Tokens.radius.l - anchors.margins)
                                        color: "transparent"
                                        border.width: 1
                                        border.color: Tokens.color.border
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: Tokens.radius.l
                                        color: "transparent"
                                        border.width: tile.selected ? 3 : (tile.current ? 2 : 0)
                                        border.color: tile.selected ? Tokens.color.accent : Tokens.color.focusRing
                                    }

                                    QQC2.ToolButton {
                                        visible: tile.userImage && (tile.hovered || tile.current)
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: Tokens.spacing.xs
                                        icon.name: "edit-delete-remove"
                                        text: i18ndc(root.domain, "@action:button remove a user photo from the list", "Remove")
                                        display: QQC2.AbstractButton.IconOnly
                                        onClicked: kcm.removePhoto(tile.path)
                                        QQC2.ToolTip.visible: hovered
                                        QQC2.ToolTip.text: text
                                    }
                                }

                                QQC2.Label {
                                    id: label
                                    y: tile.thumbHeight + Tokens.spacing.s
                                    width: tile.width
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideMiddle
                                    text: tile.name
                                    font.weight: tile.selected ? Tokens.font.semibold : Tokens.font.regular
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Change automatically")
            footer: kcm.rotation === "off" ? ""
                    : kcm.rotationSource === "folder" && kcm.rotationFolder.length === 0 ? i18ndc(root.domain, "@info", "Choose a folder with pictures.")
                    : i18ndc(root.domain, "@info", "The next picture fades in softly, one after the other.")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Change the picture")
                QQC2.ComboBox {
                    id: rotationBox
                    objectName: "rotation"
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var modes: ["off", "hourly", "daily"]
                    model: [i18ndc(root.domain, "@item:inlistbox how often the wallpaper changes", "Never"),
                            i18ndc(root.domain, "@item:inlistbox how often the wallpaper changes", "Every hour"),
                            i18ndc(root.domain, "@item:inlistbox how often the wallpaper changes", "Every day")]
                    currentIndex: Math.max(0, modes.indexOf(kcm.rotation))
                    onActivated: index => kcm.rotation = modes[index]
                    Accessible.name: i18ndc(root.domain, "@label", "Change the picture")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Pictures from")
                enabled: kcm.rotation !== "off"
                QQC2.ComboBox {
                    id: rotationSourceBox
                    objectName: "rotationSource"
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var sources: ["collection", "folder"]
                    model: [i18ndc(root.domain, "@item:inlistbox where the pictures come from", "@DISTRO_BRAND@ collection"),
                            i18ndc(root.domain, "@item:inlistbox where the pictures come from", "A folder")]
                    currentIndex: Math.max(0, sources.indexOf(kcm.rotationSource))
                    onActivated: index => kcm.rotationSource = sources[index]
                    Accessible.name: i18ndc(root.domain, "@label", "Pictures from")
                }
            }
            SettingsRow {
                visible: kcm.rotationSource === "folder"
                text: i18ndc(root.domain, "@label", "Folder")
                description: kcm.rotationFolder
                enabled: kcm.rotation !== "off"
                QQC2.Button {
                    text: i18ndc(root.domain, "@action:button", "Choose Folder")
                    onClicked: rotationFolderDialog.open()
                }
            }
        }

        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Login and lock screen")
            footer: i18ndc(root.domain, "@info", "The picture behind the login screen and the lock screen, blurred.")
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Picture")
                QQC2.ComboBox {
                    id: loginPicture
                    textRole: "name"
                    valueRole: "value"
                    model: kcm.loginChoices
                    currentIndex: Math.max(0, indexOfValue(kcm.loginBackground))
                    onActivated: kcm.loginBackground = currentValue
                    Accessible.name: i18ndc(root.domain, "@label accessible name", "Login and lock screen picture")
                }
            }
        }

        // The same choices as the desktop's own menu (View).
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Desktop")
            footer: i18ndc(root.domain, "@info", "You can also change these by right-clicking an empty spot on the desktop.")
            SettingsRow {
                text: i18ndc(root.domain, "@option:check", "Show desktop icons")
                QQC2.Switch {
                    objectName: "showDesktopIcons"
                    checked: kcm.showIcons
                    onToggled: kcm.showIcons = checked
                    Accessible.name: i18ndc(root.domain, "@option:check", "Show desktop icons")
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Show on desktop")
                description: i18ndc(root.domain, "@info", "Drives are other disks and USB drives, shown while they are connected.")
                enabled: kcm.showIcons
                Column {
                    spacing: Tokens.spacing.xs
                    Accessible.role: Accessible.Grouping
                    Accessible.name: i18ndc(root.domain, "@label", "Show on desktop")

                    QQC2.CheckBox {
                        objectName: "showDesktopTrash"
                        text: i18ndc(root.domain, "@option:check shown on the desktop", "Trash")
                        checked: kcm.showTrash
                        onToggled: kcm.showTrash = checked
                    }
                    QQC2.CheckBox {
                        objectName: "showDesktopHome"
                        text: i18ndc(root.domain, "@option:check shown on the desktop", "Home folder")
                        checked: kcm.showHome
                        onToggled: kcm.showHome = checked
                    }
                    QQC2.CheckBox {
                        objectName: "showDesktopDrives"
                        text: i18ndc(root.domain, "@option:check shown on the desktop", "Drives")
                        checked: kcm.showDrives
                        onToggled: kcm.showDrives = checked
                    }
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label", "Icon size")
                enabled: kcm.showIcons
                SegmentedControl {
                    objectName: "desktopIconSize"
                    // The segments have no disabled look of their own: dimmed
                    // like the other controls.
                    opacity: enabled ? 1 : 0.4
                    readonly property var sizes: ["small", "medium", "large"]
                    model: [i18ndc(root.domain, "@option:radio desktop icon size", "Small"),
                            i18ndc(root.domain, "@option:radio desktop icon size", "Medium"),
                            i18ndc(root.domain, "@option:radio desktop icon size", "Large")]
                    currentIndex: Math.max(0, sizes.indexOf(kcm.iconSize))
                    accessibleName: i18ndc(root.domain, "@label", "Icon size")
                    onActivated: index => kcm.iconSize = sizes[index]
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label the side of the screen the desktop icons start from", "Align")
                enabled: kcm.showIcons
                SegmentedControl {
                    objectName: "desktopAlignment"
                    opacity: enabled ? 1 : 0.4
                    readonly property var sides: ["left", "right"]
                    model: [i18ndc(root.domain, "@option:radio align the desktop icons", "Left"),
                            i18ndc(root.domain, "@option:radio align the desktop icons", "Right")]
                    currentIndex: Math.max(0, sides.indexOf(kcm.alignment))
                    accessibleName: i18ndc(root.domain, "@label the side of the screen the desktop icons start from", "Align")
                    onActivated: index => kcm.alignment = sides[index]
                }
            }
            SettingsRow {
                text: i18ndc(root.domain, "@label:listbox order of the desktop icons", "Sort by")
                enabled: kcm.showIcons
                QQC2.ComboBox {
                    objectName: "desktopSortBy"
                    implicitContentWidthPolicy: QQC2.ComboBox.WidestTextWhenCompleted
                    readonly property var keys: ["name", "modified", "type", "size"]
                    model: [i18ndc(root.domain, "@item:inlistbox sort desktop icons by", "Name"),
                            i18ndc(root.domain, "@item:inlistbox sort desktop icons by", "Date modified"),
                            i18ndc(root.domain, "@item:inlistbox sort desktop icons by", "Type"),
                            i18ndc(root.domain, "@item:inlistbox sort desktop icons by", "Size")]
                    currentIndex: Math.max(0, keys.indexOf(kcm.sortBy))
                    onActivated: index => kcm.sortBy = keys[index]
                    Accessible.name: i18ndc(root.domain, "@label:listbox order of the desktop icons", "Sort by")
                }
            }
        }
    }

    FolderDialog {
        id: rotationFolderDialog
        title: i18ndc(root.domain, "@title:window", "Choose a Folder of Pictures")
        onAccepted: kcm.rotationFolder = decodeURIComponent(selectedFolder.toString().replace(/^file:\/\//, ""))
    }

    FileDialog {
        id: photoDialog
        title: i18ndc(root.domain, "@title:window", "Choose a Photo")
        fileMode: FileDialog.OpenFile
        nameFilters: [i18ndc(root.domain, "@item:inlistbox file type filter", "Images (*.png *.jpg *.jpeg *.webp)")]
        onAccepted: kcm.addPhoto(selectedFile)
    }
}
