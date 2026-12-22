import QtQuick
import QtQuick.Window
import org.selvara.design

// The test surface of the design system (docs/beta1-spec.md, section 18,
// stage 1): every token, a popover with the reference behaviour, a dialog
// with the whole-surface focus blur. "-- --demo" plays the popover and
// the dialog by themselves for a recording; "-- --page N" opens on a page.
Window {
    id: win
    width: 1280
    height: 800
    visible: true
    visibility: Qt.application.arguments.indexOf("--windowed") >= 0 ? Window.Windowed : Window.FullScreen
    color: Tokens.color.background
    title: "Design gallery"

    readonly property bool demo: Qt.application.arguments.indexOf("--demo") >= 0
    property bool dialogOpen: false
    property bool popoverOpen: accessLink.hovered || popoverHover.hovered || demoPopover

    property bool demoPopover: false
    component Heading: Text {
        color: Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.headline
        font.weight: Tokens.font.semibold
    }
    component Note: Text {
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }
    component Swatch: Column {
        property alias fill: chip.color
        property string name
        spacing: Tokens.spacing.xs
        Rectangle {
            id: chip
            width: 96; height: 56; radius: Tokens.radius.row
            border.width: 1; border.color: Tokens.color.separator
        }
        Note { text: parent.name }
    }
    component Pill: Rectangle {
        id: pill
        property string text
        property bool primary: false
        signal clicked()
        implicitWidth: label.implicitWidth + Tokens.spacing.xl * 2
        implicitHeight: Tokens.spacing.row
        radius: Tokens.radius.pill
        color: primary ? Tokens.color.accent : (hover.hovered ? Tokens.color.controlHover : Tokens.color.control)
        property real press: tap.pressed ? 0.97 : (hover.hovered ? 1.02 : 1)
        Spring on press { preset: Motion.micro }
        scale: press
        Text {
            id: label
            anchors.centerIn: parent
            text: pill.text
            color: pill.primary ? Tokens.color.textOnAccent : Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
        HoverHandler { id: hover }
        TapHandler { id: tap; onTapped: pill.clicked() }
    }

    FocusBlur {
        id: scene
        anchors.fill: parent
        active: win.dialogOpen

        // Everything the popover's glass shows through.
        Item {
        id: content
        anchors.fill: parent

        // The picture the glass sample shows through: bold shapes, so the
        // blur can be judged.
        Item {
            id: page
            anchors.fill: parent

            Rectangle { x: parent.width * 0.55; y: -80; width: 520; height: 520; radius: 260; color: Qt.alpha(Tokens.color.accent, 0.35) }
            Rectangle { x: parent.width * 0.70; y: 300; width: 380; height: 380; radius: 190; color: Tokens.dark ? "#3A3A44" : "#C9CBD6" }
            Rectangle { x: parent.width * 0.48; y: 470; width: 260; height: 260; radius: 60; rotation: 20; color: Tokens.dark ? "#55402E" : "#E6C9A8" }

            Flickable {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.huge
                contentHeight: column.height
                clip: true

                Column {
                    id: column
                    width: Math.min(820, win.width * 0.5)
                    spacing: Tokens.spacing.section

                    Text {
                        text: "Design tokens"
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.largeTitle
                        font.weight: Tokens.font.semibold
                    }

                    Heading { text: "Colour" }
                    Flow {
                        width: parent.width
                        spacing: Tokens.spacing.l
                        Swatch { fill: Tokens.color.background; name: "background" }
                        Swatch { fill: Tokens.color.surface1; name: "surface 1" }
                        Swatch { fill: Tokens.color.surface2; name: "surface 2" }
                        Swatch { fill: Tokens.color.separator; name: "separator" }
                        Swatch { fill: Tokens.color.text; name: "text" }
                        Swatch { fill: Tokens.color.textSecondary; name: "text secondary" }
                        Swatch { fill: Tokens.color.textTertiary; name: "text tertiary" }
                        Swatch { fill: Tokens.color.accent; name: "accent" }
                        Swatch { fill: Tokens.color.textOnAccent; name: "text on accent" }
                        Swatch { fill: Tokens.color.selectionTint; name: "selection tint" }
                        Swatch { fill: Tokens.color.focusRing; name: "focus ring" }
                        Swatch { fill: Tokens.color.destructive; name: "destructive" }
                        Swatch { fill: Tokens.color.destructiveText; name: "destructive text" }
                        Swatch { fill: Tokens.color.windowClose; name: "close" }
                        Swatch { fill: Tokens.color.windowMinimize; name: "minimise" }
                        Swatch { fill: Tokens.color.windowZoom; name: "zoom" }
                    }

                    Heading { text: "Type" }
                    Column {
                        spacing: Tokens.spacing.s
                        Text { text: "Large title 28, Geist Mono 600"; color: Tokens.color.text; font.family: Tokens.font.family; font.pixelSize: Tokens.font.largeTitle; font.weight: Tokens.font.semibold }
                        Text { text: "Title 20, Geist Mono 600"; color: Tokens.color.text; font.family: Tokens.font.family; font.pixelSize: Tokens.font.title; font.weight: Tokens.font.semibold }
                        Text { text: "Headline 15, Geist Mono 600"; color: Tokens.color.text; font.family: Tokens.font.family; font.pixelSize: Tokens.font.headline; font.weight: Tokens.font.semibold }
                        Text { text: "Body 14, Geist 400. Paragraphs, descriptions and long texts are set in Geist."; color: Tokens.color.text; font.family: Tokens.font.textFamily; font.pixelSize: Tokens.font.body }
                        Text { text: "Label 13, Geist Mono 500"; color: Tokens.color.text; font.family: Tokens.font.family; font.pixelSize: Tokens.font.label; font.weight: Tokens.font.medium }
                        Text { text: "Caption 12, Geist 400, secondary"; color: Tokens.color.textSecondary; font.family: Tokens.font.textFamily; font.pixelSize: Tokens.font.caption }
                        Text { text: "09:41"; color: Tokens.color.text; font.family: Tokens.font.clockFamily; font.pixelSize: Tokens.font.clock; font.weight: Tokens.font.light; font.features: { "tnum": 1 } }
                    }

                    Heading { text: "Spacing, radii, shadows" }
                    Row {
                        spacing: Tokens.spacing.l
                        Repeater {
                            model: [4, 8, 12, 16, 20, 24, 32, 40, 48]
                            Column {
                                required property int modelData
                                spacing: Tokens.spacing.xs
                                Rectangle { width: modelData; height: modelData; color: Tokens.color.accent }
                                Note { text: modelData }
                            }
                        }
                    }
                    Row {
                        spacing: Tokens.spacing.xl
                        Repeater {
                            model: [["row", Tokens.radius.row], ["menu", Tokens.radius.menu], ["panel", Tokens.radius.panel], ["dock", Tokens.radius.dock], ["pill", 28]]
                            Column {
                                required property var modelData
                                spacing: Tokens.spacing.xs
                                Item {
                                    width: 112; height: 56
                                    Shadow { radius: modelData[1] }
                                    Rectangle { anchors.fill: parent; radius: modelData[1]; color: Tokens.color.surface1 }
                                }
                                Note { text: modelData[0] + " " + modelData[1] }
                            }
                        }
                    }

                }
            }

        }


        // Over the shapes, so that the glass has something to show.
        Column {
            id: stage
            x: win.width * 0.62
            y: win.height * 0.30
            spacing: Tokens.spacing.section
            Heading { text: "Glass" }
            Glass {
                width: 420; height: 120
                backdrop: page
                Text {
                    anchors.centerIn: parent
                    text: "Fill over the blur, grain, light top edge"
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.label
                    font.weight: Tokens.font.medium
                }
            }

            Heading { text: "Motion" }
            Column {
                spacing: Tokens.spacing.m
                Pill { id: start; text: "Get Started"; primary: true; onClicked: win.dialogOpen = true }
                Row {
                    spacing: Tokens.spacing.xl
                    Text {
                        id: accessLink
                        property alias hovered: linkHover.hovered
                        text: "Accessibility"
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                        HoverHandler { id: linkHover }
                    }
                    Text {
                        text: "Emergency"
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        font.weight: Tokens.font.medium
                    }
                }
            }
        }

        }

        Popover {
            id: popover
            trigger: accessLink
            backdrop: content
            open: win.popoverOpen
            edge: Qt.TopEdge
            HoverHandler { id: popoverHover }
            Column {
                spacing: Tokens.spacing.s
                Repeater {
                    model: ["Larger text", "English (United States)"]
                    Rectangle {
                        required property string modelData
                        width: 240; height: Tokens.spacing.rowCompact
                        radius: Tokens.radius.row
                        color: rowHover.hovered ? Tokens.color.controlHover : "transparent"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            x: Tokens.spacing.m
                            text: parent.modelData
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                            font.weight: Tokens.font.medium
                        }
                        HoverHandler { id: rowHover }
                    }
                }
            }
        }
    }

    // The dialog: what stays sharp, above the scene that goes out of focus.
    Item {
        id: dialog
        anchors.centerIn: parent
        width: 420
        height: 190
        property real progress: win.dialogOpen ? 1 : 0
        Spring on progress { preset: Motion.snappy; reduced: Spring.Fade }
        visible: progress > 0.001
        opacity: Math.min(1, Math.max(0, progress) / Motion.bornOpaqueAt)
        scale: Motion.reduced ? 1 : 0.9 + 0.1 * progress
        Shadow { }
        Glass {
            anchors.fill: parent
            backdrop: scene
            Column {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.xl
                spacing: Tokens.spacing.m
                Text { text: "Restart the computer?"; color: Tokens.color.text; font.family: Tokens.font.family; font.pixelSize: Tokens.font.headline; font.weight: Tokens.font.semibold }
                Text { width: parent.width; wrapMode: Text.WordWrap; text: "Your apps will close. Save your work before continuing."; color: Tokens.color.textSecondary; font.family: Tokens.font.textFamily; font.pixelSize: Tokens.font.body }
                Row {
                    anchors.right: parent.right
                    spacing: Tokens.spacing.s
                    Pill { text: "Cancel"; onClicked: win.dialogOpen = false }
                    Pill { text: "Restart"; primary: true; onClicked: win.dialogOpen = false }
                }
            }
        }
    }

    // The demo: the popover opens, closes, opens and turns back midway;
    // then the dialog.
    SequentialAnimation {
        running: win.demo
        loops: Animation.Infinite
        PauseAnimation { duration: 800 }
        ScriptAction { script: win.demoPopover = true }
        PauseAnimation { duration: 1400 }
        ScriptAction { script: win.demoPopover = false }
        PauseAnimation { duration: 900 }
        ScriptAction { script: win.demoPopover = true }
        PauseAnimation { duration: 120 }
        ScriptAction { script: win.demoPopover = false }
        PauseAnimation { duration: 90 }
        ScriptAction { script: win.demoPopover = true }
        PauseAnimation { duration: 1200 }
        ScriptAction { script: win.demoPopover = false }
        PauseAnimation { duration: 800 }
        ScriptAction { script: win.dialogOpen = true }
        PauseAnimation { duration: 1600 }
        ScriptAction { script: win.dialogOpen = false }
        PauseAnimation { duration: 1000 }
    }
}
