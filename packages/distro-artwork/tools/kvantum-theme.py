#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate the @DISTRO_NAME@ widget style: a Kvantum theme, light and dark.

Usage: kvantum-theme.py NAME ACCENT OUTPUT_DIR
       kvantum-theme.py --apply NAME DEFAULT_ACCENT

With --apply (run at login and when the accent changes) the user's accent,
read from kdeglobals, is drawn into a theme of the same name in the user's
Kvantum folder, which Kvantum prefers to the system's; with the default
accent that copy is removed again. A folder the user made is left alone.

Writes OUTPUT_DIR/NAME/NAME.{kvconfig,svg} (light) and
OUTPUT_DIR/NAME-dark/NAME-dark.{kvconfig,svg} (dark). Every widget of Qt
applications draws from these: buttons, fields, menus, tabs, lists,
scroll bars, sliders, check boxes and the rest (ADR-0350). The values
come from the design tokens (packages/distro-design/src/Tokens.qml):
the grounds, the text, the accent, the radii. Shapes are plain SVG
(rounded rectangles cut into Kvantum's nine-piece frames, chevrons drawn
with a 1.5 px stroke), so they stay sharp at every scale.

Kvantum reads, for a frame element E in state S: E-S-top, -bottom,
-left, -right, -topleft, -topright, -bottomleft, -bottomright, and the
interior E-S. States: normal, focused (pointer over), pressed, toggled,
disabled.
"""

import os
import sys
from pathlib import Path

STATES = ("normal", "focused", "pressed", "toggled", "disabled")


def mix(a, b, t):
    """Colour a over b with opacity t, as #RRGGBB."""
    a = [int(a[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(b[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x * t + y * (1 - t)):02X}" for x, y in zip(a, b))


def palette(dark, accent):
    if dark:
        p = {"window": "#201E19", "base": "#2A2721", "alt": "#35312A", "text": "#F3EDE0",
             "on_accent": "#14261D", "shadow": "#000000"}
        p["secondary"] = mix("#EFE6D3", p["window"], 0.74)
        p["disabled"] = mix("#EFE6D3", p["window"], 0.30)
        p["control"] = mix("#FFF0D1", p["base"], 0.09)
        p["control_hover"] = mix("#FFF0D1", p["base"], 0.14)
        p["control_pressed"] = mix("#FFF0D1", p["base"], 0.19)
        p["border"] = mix("#FFF0D1", p["window"], 0.12)
        p["separator"] = mix("#FFF0D1", p["window"], 0.10)
        p["thumb"] = mix("#FFF0D1", p["window"], 0.35)
        p["knob"] = "#F3EDE0"
        p["indicator_edge"] = mix("#FFF0D1", p["base"], 0.45)
    else:
        p = {"window": "#F5F1E8", "base": "#FFFDF8", "alt": "#EAE4D6", "text": "#26231C",
             "on_accent": "#14261D", "shadow": "#000000"}
        p["secondary"] = mix("#40392B", p["base"], 0.86)
        p["disabled"] = mix("#40392B", p["base"], 0.30)
        p["control"] = mix("#382B14", p["base"], 0.07)
        p["control_hover"] = mix("#382B14", p["base"], 0.11)
        p["control_pressed"] = mix("#382B14", p["base"], 0.16)
        p["border"] = mix("#382B14", p["window"], 0.14)
        p["separator"] = mix("#382B14", p["window"], 0.10)
        p["thumb"] = mix("#382B14", p["window"], 0.32)
        p["knob"] = "#FFFDF8"
        p["indicator_edge"] = mix("#000000", p["base"], 0.45)
    p["accent"] = accent
    # Dark text on a light accent, white on a dark one.
    red, green, blue = (int(accent[i:i + 2], 16) / 255 for i in (1, 3, 5))
    luminance = sum(w * (v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
                    for w, v in ((0.2126, red), (0.7152, green), (0.0722, blue)))
    if luminance < 0.30:
        p["on_accent"] = "#FFFFFF"
    p["accent_pressed"] = mix("#000000", accent, 0.15)
    p["selection_tint"] = mix(accent, p["base"], 0.22)
    return p


class Svg:
    def __init__(self):
        self.parts = []
        self.x = 0

    def place(self, width):
        x = self.x
        self.x += width + 4
        return x

    def frame(self, name, fill, stroke=None, radius=6, border=1, size=None):
        """A rounded rectangle as Kvantum's nine pieces, each drawn on its
        own (QtSvg renders only the element asked for, and has no
        clipping): corners as arcs, edges as strips and lines, the
        interior as a rectangle, all within a square of the frame size."""
        r = radius
        side = max(size or r, r, 1)
        b = border if stroke else 0
        x0 = self.place(side * 9 + 16)

        def bounds():
            # Kvantum maps the element's bounds onto the frame: an
            # invisible square fixes them.
            return f'<rect width="{side}" height="{side}" fill="#000000" fill-opacity="0"/>'

        def corner():
            # No stroked paths: QtSvg grows the bounds of a stroked path by
            # half the stroke width, so the piece Kvantum maps onto the
            # frame was drawn 6/6.5 of its size and left a one pixel dark
            # seam on the inner edges of every corner (the "square corner
            # marks" of buttons, Nightly 3 item 20). The border is a filled
            # ring instead: its bounds are exactly the square.
            body = bounds()
            outer = f"M0,{side} V{r} A{r},{r} 0 0 1 {r},0 H{side} V{side} Z"
            if fill:
                body += f'<path d="{outer}" fill="{fill}"/>'
            if b:
                rr = r - b
                arc = f"A{rr},{rr} 0 0 1 {r},{b} " if rr > 0 else ""
                inner = f"M{b},{side} V{r} {arc}H{side} V{side} Z" if rr > 0 else ""
                body += f'<path d="{outer} {inner}" fill="{stroke}" fill-rule="evenodd"/>'
            return body

        def edge():
            body = bounds()
            if fill:
                body += f'<rect width="{side}" height="{side}" fill="{fill}"/>'
            if b:
                body += f'<rect width="{side}" height="{b}" fill="{stroke}"/>'
            return body

        def interior():
            body = bounds()
            if fill:
                body += f'<rect width="{side}" height="{side}" fill="{fill}"/>'
            return body

        # Mirrors of the top-left corner and the top edge.
        pieces = [
            ("topleft", corner(), ""), ("topright", corner(), f"translate({side},0) scale(-1,1)"),
            ("bottomleft", corner(), f"translate(0,{side}) scale(1,-1)"),
            ("bottomright", corner(), f"translate({side},{side}) scale(-1,-1)"),
            ("top", edge(), ""), ("bottom", edge(), f"translate(0,{side}) scale(1,-1)"),
            ("left", edge(), f"translate(0,{side}) rotate(-90)"),
            ("right", edge(), f"translate({side},0) rotate(90)"),
            ("", interior(), ""),
        ]
        for index, (piece, body, transform) in enumerate(pieces):
            element = f"{name}-{piece}" if piece else name
            x = x0 + index * (side + 2)
            inner = f'<g transform="{transform}">{body}</g>' if transform else body
            self.parts.append(f'<g id="{element}" transform="translate({x},0)">{inner}</g>')

    def frame_states(self, element, looks, radius=6, border=1, size=None):
        for state in STATES:
            fill, stroke = looks.get(state, looks["normal"])
            self.frame(f"{element}-{state}", fill, stroke, radius, border, size)

    def icon(self, name, size, body):
        x0 = self.place(size)
        self.parts.append(f'<g id="{name}" transform="translate({x0},0)">'
                          f'<rect width="{size}" height="{size}" fill="none"/>{body}</g>')

    def write(self, path):
        height = 120
        path.write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.x}" height="{height}" '
            f'viewBox="0 0 {self.x} {height}">\n' + "\n".join(self.parts) + "\n</svg>\n", encoding="utf-8")


def chevron(direction, colour):
    points = {"down": "5,7 9,11 13,7", "up": "5,11 9,7 13,11", "left": "11,5 7,9 11,13", "right": "7,5 11,9 7,13"}[direction]
    return (f'<polyline points="{points}" fill="none" stroke="{colour}" stroke-width="1.5" '
            f'stroke-linecap="round" stroke-linejoin="round"/>')


def build(p, dark):
    svg = Svg()
    # Buttons, combo boxes and tool buttons: a quiet surface, the accent
    # only when on (toggled) and for the default button.
    svg.frame_states("button", {
        "normal": (p["control"], p["border"]), "focused": (p["control_hover"], p["border"]),
        "pressed": (p["control_pressed"], p["border"]), "toggled": (p["accent"], None),
        "disabled": (p["control"], None)}, radius=6)
    svg.frame("button-toggled-inactive", p["selection_tint"], None, 6)
    # Kvantum draws a triangle in the corner of a default button when the
    # theme has no indicator of its own: an empty one, so none shows.
    svg.icon("button-default-indicator", 6, "")
    # Fields: the ground of the content, a hairline, the accent ring with
    # the keyboard.
    svg.frame_states("lineedit", {
        "normal": (p["base"], p["border"]), "focused": (p["base"], p["accent"]),
        "pressed": (p["base"], p["accent"]), "toggled": (p["base"], p["accent"]),
        "disabled": (p["window"], p["separator"])}, radius=6, border=1)
    # Menus and tooltips: raised panels with large corners.
    svg.frame("menu-normal", p["base"], p["border"], 10)
    svg.frame("menu-shadow", None, None, 10)
    svg.frame_states("menuitem", {"normal": (None, None), "focused": (p["accent"], None),
                                  "pressed": (p["accent"], None), "toggled": (p["accent"], None),
                                  "disabled": (None, None)}, radius=5)
    svg.frame("menubar-normal", None, None, 1)
    svg.frame_states("menubaritem", {"normal": (None, None), "focused": (p["control_hover"], None),
                                     "pressed": (p["control_pressed"], None), "toggled": (p["control_pressed"], None),
                                     "disabled": (None, None)}, radius=5)
    svg.frame("tooltip-normal", p["alt"], p["border"], 6)
    # Lists, trees and sidebars: rows tinted by the pointer, a subtle tint
    # of the accent for the selection, never a full green bar
    # (docs/beta1-spec.md 6.3).
    svg.frame_states("itemview", {"normal": (None, None), "focused": (p["control"], None),
                                  "pressed": (p["selection_tint"], None), "toggled": (p["selection_tint"], None),
                                  "disabled": (None, None)}, radius=5)
    # Tabs: a segmented row; the current tab is a raised surface.
    svg.frame_states("tab", {"normal": (None, None), "focused": (p["control"], None),
                             "pressed": (p["control_pressed"], None), "toggled": (p["base"], p["border"]),
                             "disabled": (None, None)}, radius=6)
    svg.frame("tabframe-normal", p["base"], p["border"], 10)
    svg.frame("tabbarframe-normal", p["control"], None, 8)
    # Grounds.
    svg.frame("group-normal", p["base"], p["border"], 10)
    svg.frame("common-normal", p["base"], p["border"], 6)
    # A view keeps its hairline with the keyboard: the focus shows in the
    # selection, not as an accent outline around the whole view.
    svg.frame("common-focused", p["base"], p["border"], 6)
    svg.frame("window-normal", p["window"], None, 1)
    svg.frame("dock-normal", p["window"], p["separator"], 1)
    svg.frame("dock-focused", p["window"], p["separator"], 1)
    svg.frame("toolbar-normal", p["window"], None, 1)
    svg.frame("statusbar-normal", p["window"], None, 1)
    svg.frame("header-normal", p["base"], p["separator"], 1)
    svg.frame("header-focused", p["control"], p["separator"], 1)
    svg.frame("header-pressed", p["control_pressed"], p["separator"], 1)
    svg.frame("header-toggled", p["base"], p["separator"], 1)
    # The generic focus rectangle (check boxes, tabs, lists): Kvantum clamps
    # its frame to two pixels, so the pieces are two pixels.
    svg.frame("focus", None, p["accent"], 2, 1)
    # The focus ring of a button follows its rounded shape and sits on its
    # edge (focusFrame in the kvconfig): Kvantum otherwise draws the generic
    # rectangle six pixels inside the button, square and out of line.
    svg.frame("button-focus", None, p["accent"], 6, 2)
    # Scroll bars: a thin pill, wider under the pointer; no groove.
    svg.frame_states("scrollbarslider", {"normal": (p["thumb"], None), "focused": (p["secondary"], None),
                                         "pressed": (p["secondary"], None), "toggled": (p["secondary"], None),
                                         "disabled": (p["separator"], None)}, radius=4, size=4)
    svg.frame("scrollbargroove-normal", None, None, 4, size=4)
    # Sliders and progress: a pill track, the accent for the value.
    svg.frame("slider-normal", p["control_pressed"], None, 3, size=3)
    svg.frame("slider-toggled", p["accent"], None, 3, size=3)
    svg.frame("slider-toggled-inactive", p["secondary"], None, 3, size=3)
    svg.frame("progress-normal", p["control_pressed"], None, 4, size=4)
    svg.frame("progress-pattern-normal", p["accent"], None, 4, size=4)
    svg.frame("progress-pattern-normal-inactive", p["secondary"], None, 4, size=4)
    svg.frame("progress-pattern-disabled", p["separator"], None, 4, size=4)

    # Indicators, 18 px.
    for state, ring in (("normal", p["border"]), ("focused", p["accent"]), ("pressed", p["accent"]), ("disabled", p["separator"])):
        svg.icon(f"slidercursor-{state}", 18,
                 f'<circle cx="9" cy="9" r="8" fill="{p["knob"]}" stroke="{ring}" stroke-width="1"/>')
    for state in ("normal", "focused", "pressed", "disabled"):
        # The edge of an empty box or circle: 3:1 on the ground (WCAG AA
        # for the parts of a control), so it is seen before it is ticked.
        stroke = p["accent"] if state == "focused" else (p["separator"] if state == "disabled" else p["indicator_edge"])
        fill = p["window"] if state == "disabled" else p["base"]
        svg.icon(f"checkbox-{state}", 18, f'<rect x="1" y="1" width="16" height="16" rx="4" fill="{fill}" stroke="{stroke}"/>')
        svg.icon(f"radio-{state}", 18, f'<circle cx="9" cy="9" r="8" fill="{fill}" stroke="{stroke}"/>')
        on = p["disabled"] if state == "disabled" else p["accent"]
        tick = p["on_accent"]
        svg.icon(f"checkbox-checked-{state}", 18,
                 f'<rect x="1" y="1" width="16" height="16" rx="4" fill="{on}"/>'
                 f'<polyline points="5,9.5 8,12.5 13,6" fill="none" stroke="{tick}" stroke-width="2" '
                 f'stroke-linecap="round" stroke-linejoin="round"/>')
        svg.icon(f"checkbox-tristate-{state}", 18,
                 f'<rect x="1" y="1" width="16" height="16" rx="4" fill="{on}"/>'
                 f'<line x1="5.5" y1="9" x2="12.5" y2="9" stroke="{tick}" stroke-width="2" stroke-linecap="round"/>')
        svg.icon(f"radio-checked-{state}", 18,
                 f'<circle cx="9" cy="9" r="8" fill="{on}"/><circle cx="9" cy="9" r="3.5" fill="{tick}"/>')
    for name in ("checkbox-checked-normal-inactive", "item-checkbox-checked-focused", "item-checkbox-checked-focused-inactive"):
        svg.icon(name, 18, f'<rect x="1" y="1" width="16" height="16" rx="4" fill="{p["secondary"]}"/>'
                 f'<polyline points="5,9.5 8,12.5 13,6" fill="none" stroke="{p["base"]}" stroke-width="2" '
                 f'stroke-linecap="round" stroke-linejoin="round"/>')
    svg.icon("radio-checked-normal-inactive", 18,
             f'<circle cx="9" cy="9" r="8" fill="{p["secondary"]}"/><circle cx="9" cy="9" r="3.5" fill="{p["base"]}"/>')

    # Chevrons for combo boxes, spin boxes, scroll arrows, tree branches.
    colours = {"normal": p["secondary"], "focused": p["text"], "pressed": p["text"],
               "toggled": p["on_accent"], "disabled": p["disabled"]}
    for direction in ("up", "down", "left", "right"):
        for state, colour in colours.items():
            svg.icon(f"arrow-{direction}-{state}", 18, chevron(direction, colour))
            svg.icon(f"flat-arrow-{direction}-{state}", 18, chevron(direction, colour))
    for state, colour in colours.items():
        svg.icon(f"arrow-plus-{state}", 18, f'<path d="M5 9h8M9 5v8" stroke="{colour}" stroke-width="1.5" stroke-linecap="round"/>')
        svg.icon(f"arrow-minus-{state}", 18, f'<path d="M5 9h8" stroke="{colour}" stroke-width="1.5" stroke-linecap="round"/>')
        # The current tab ("toggled") is a raised surface, not an accent
        # fill: its close mark is in the text colour, not the dark colour for
        # text on the accent, which vanishes on the dark tab.
        mark = p["text"] if state == "toggled" else colour
        svg.icon(f"tab-close-{state}", 18,
                 f'<path d="M6 6l6 6M12 6l-6 6" stroke="{mark}" stroke-width="1.5" stroke-linecap="round"/>')
    svg.icon("tab-close-toggledFocused", 18, f'<path d="M6 6l6 6M12 6l-6 6" stroke="{p["text"]}" stroke-width="1.5" stroke-linecap="round"/>')
    svg.icon("tab-close-toggledPressed", 18, f'<path d="M6 6l6 6M12 6l-6 6" stroke="{p["text"]}" stroke-width="1.5" stroke-linecap="round"/>')
    for state in ("normal", "focused", "pressed"):
        svg.icon(f"splitter-grip-{state}", 18, f'<line x1="9" y1="3" x2="9" y2="15" stroke="{p["separator"]}" stroke-width="2" stroke-linecap="round"/>')
    svg.icon("resize-grip-normal", 12, "")
    svg.icon("toolbar-handle", 6, "")
    return svg


def kvconfig_text(p, name, comment):
    return f"""[%General]
author=@DISTRO_NAME@
comment={comment}
x11drag=true
alt_mnemonic=true
left_tabs=false
attach_active_tab=false
embedded_tabs=true
center_normal_tabs=true
group_toolbar_buttons=false
spread_progressbar=true
composite=true
menu_shadow_depth=0
tooltip_shadow_depth=0
scroll_width=8
scroll_arrows=false
scroll_min_extent=36
transient_scrollbar=true
transient_groove=true
slider_width=4
slider_handle_width=18
slider_handle_length=18
check_size=18
textless_progressbar=false
progressbar_thickness=6
menubar_mouse_tracking=true
toolbutton_style=0
click_behavior=0
translucent_windows=false
blurring=false
popup_blurring=false
vertical_spin_indicators=false
fill_rubberband=false
merge_menubar_with_toolbar=false
small_icon_size=16
large_icon_size=32
button_icon_size=16
toolbar_icon_size=18
combo_as_lineedit=false
combo_menu=true
combo_focus_rect=false
inline_spin_indicators=true
remove_extra_frames=true
animate_states=true
no_inactiveness=false
menu_separator_height=9
spin_button_width=20
tree_branch_line=false
layout_spacing=6
layout_margin=12
submenu_overlap=0
dark_titlebar={"true" if p["window"] == "#201E19" else "false"}

[GeneralColors]
window.color={p["window"]}
base.color={p["base"]}
alt.base.color={p["alt"]}
button.color={p["control"]}
light.color={p["base"]}
mid.light.color={p["alt"]}
dark.color={p["border"]}
mid.color={p["separator"]}
highlight.color={p["selection_tint"]}
inactive.highlight.color={p["selection_tint"]}
text.color={p["text"]}
window.text.color={p["text"]}
button.text.color={p["text"]}
disabled.text.color={p["disabled"]}
tooltip.text.color={p["text"]}
highlight.text.color={p["text"]}
link.color={p["accent"]}
link.visited.color={p["accent"]}
progress.indicator.text.color={p["text"]}

[Hacks]
transparent_ktitle_label=true
transparent_dolphin_view=false
respect_darkness=true
force_size_grip=false
iconless_pushbutton=true
iconless_menu=false
transparent_arrow_button=true
single_top_toolbar=true
no_selection_tint=false
centered_forms=false
tint_on_mouseover=0
# Kvantum marks a default button with a corner indicator, not a full
# accent fill: drawn like the others instead.
normal_default_pushbutton=true
kcapacitybar_as_progressbar=true

[PanelButtonCommand]
frame=true
frame.element=button
frame.top=6
frame.bottom=6
frame.left=6
frame.right=6
interior=true
interior.element=button
indicator.size=18
indicator.element=arrow
text.normal.color={p["text"]}
text.focus.color={p["text"]}
text.press.color={p["text"]}
text.toggle.color={p["on_accent"]}
text.disabled.color={p["disabled"]}
text.bold=false
text.margin.top=4
text.margin.bottom=4
text.margin.left=10
text.margin.right=10
text.iconspacing=6
min_width=+0.3font
min_height=+0.4font

[PanelButtonTool]
inherits=PanelButtonCommand

[ToolbarButton]
inherits=PanelButtonCommand
frame=true
interior=true

[Dock]
inherits=PanelButtonCommand
interior.element=dock
frame.element=dock
frame.top=1
frame.bottom=1
frame.left=1
frame.right=1
text.normal.color={p["text"]}

[DockTitle]
inherits=PanelButtonCommand
frame=false
interior=false
text.normal.color={p["secondary"]}
text.focus.color={p["text"]}
text.bold=true

[IndicatorSpinBox]
inherits=PanelButtonCommand
frame=false
interior=false
indicator.element=arrow
indicator.size=18

[RadioButton]
inherits=PanelButtonCommand
frame=false
# The indicator is the "interior": without it no circle is drawn.
interior=true
interior.element=radio
text.toggle.color={p["text"]}

[CheckBox]
inherits=PanelButtonCommand
frame=false
# The indicator is the "interior": without it no box is drawn.
interior=true
interior.element=checkbox
text.toggle.color={p["text"]}

[GenericFrame]
inherits=PanelButtonCommand
frame=true
interior=false
frame.element=common
interior.element=common
frame.top=6
frame.bottom=6
frame.left=6
frame.right=6
text.margin.top=0
text.margin.bottom=0
text.margin.left=0
text.margin.right=0

[LineEdit]
inherits=PanelButtonCommand
frame.element=lineedit
interior.element=lineedit
text.margin.left=8
text.margin.right=8

[DropDownButton]
inherits=PanelButtonCommand
indicator.element=arrow

[IndicatorArrow]
indicator.element=arrow
indicator.size=18

[ToolboxTab]
inherits=PanelButtonCommand

[Tab]
inherits=PanelButtonCommand
interior.element=tab
frame.element=tab
indicator.element=tab
text.toggle.color={p["text"]}
frame.top=6
frame.bottom=6
frame.left=6
frame.right=6

[TabFrame]
inherits=PanelButtonCommand
frame.element=tabframe
interior.element=tabframe
frame.top=10
frame.bottom=10
frame.left=10
frame.right=10

[TabBarFrame]
inherits=GenericFrame
frame=true
interior=true
frame.element=tabbarframe
interior.element=tabbarframe
frame.top=8
frame.bottom=8
frame.left=8
frame.right=8

[TreeExpander]
inherits=PanelButtonCommand
indicator.size=18
indicator.element=arrow

[HeaderSection]
inherits=PanelButtonCommand
interior.element=header
frame.element=header
frame.top=1
frame.bottom=1
frame.left=1
frame.right=1
text.toggle.color={p["text"]}
text.bold=false

[SizeGrip]
indicator.element=resize-grip

[Toolbar]
inherits=PanelButtonCommand
indicator.element=toolbar
indicator.size=6
frame=false
interior=true
interior.element=toolbar

[Slider]
inherits=PanelButtonCommand
interior.element=slider
frame.element=slider
frame.top=3
frame.bottom=3
frame.left=3
frame.right=3

[SliderCursor]
inherits=PanelButtonCommand
frame=false
interior.element=slidercursor

[Progressbar]
inherits=PanelButtonCommand
frame.element=progress
interior.element=progress
frame.top=4
frame.bottom=4
frame.left=4
frame.right=4
text.normal.color={p["text"]}
text.bold=false

[ProgressbarContents]
inherits=PanelButtonCommand
frame=true
frame.element=progress-pattern
interior.element=progress-pattern
frame.top=4
frame.bottom=4
frame.left=4
frame.right=4

[ItemView]
inherits=PanelButtonCommand
text.margin=4
frame.element=itemview
interior.element=itemview
frame.top=5
frame.bottom=5
frame.left=5
frame.right=5
text.toggle.color={p["text"]}
text.press.color={p["text"]}
text.focus.color={p["text"]}

[Splitter]
indicator.size=18
indicator.element=splitter-grip

[Scrollbar]
inherits=PanelButtonCommand
indicator.element=arrow
interior.element=scrollbargroove
frame.element=scrollbargroove
frame=false
interior=false

[ScrollbarSlider]
inherits=PanelButtonCommand
interior.element=scrollbarslider
frame.element=scrollbarslider
frame.top=4
frame.bottom=4
frame.left=4
frame.right=4

[ScrollbarGroove]
inherits=PanelButtonCommand
interior=false
frame=false

[MenuItem]
inherits=PanelButtonCommand
frame=true
frame.element=menuitem
interior.element=menuitem
indicator.element=menuitem
text.normal.color={p["text"]}
text.focus.color={p["on_accent"]}
text.margin.top=1
text.margin.bottom=1
text.margin.left=10
text.margin.right=10
frame.top=4
frame.bottom=4
frame.left=5
frame.right=5
min_height=0

[MenuBar]
inherits=PanelButtonCommand
frame.element=menubar
interior.element=menubar
frame.bottom=0
text.normal.color={p["text"]}

[MenuBarItem]
inherits=PanelButtonCommand
interior=true
interior.element=menubaritem
frame.element=menubaritem
frame.top=5
frame.bottom=5
frame.left=5
frame.right=5
text.margin.left=8
text.margin.right=8

[TitleBar]
inherits=PanelButtonCommand
frame=false
interior=false
text.normal.color={p["secondary"]}
text.focus.color={p["text"]}
text.bold=true

[ComboBox]
inherits=PanelButtonCommand
indicator.element=arrow

[Menu]
inherits=PanelButtonCommand
frame.element=menu
interior.element=menu
frame.top=10
frame.bottom=10
frame.left=10
frame.right=10
text.normal.color={p["text"]}

[GroupBox]
inherits=GenericFrame
frame=true
interior=true
frame.element=group
interior.element=group
frame.top=10
frame.bottom=10
frame.left=10
frame.right=10
text.normal.color={p["text"]}
text.bold=true

[ToolTip]
inherits=GenericFrame
frame.element=tooltip
interior.element=tooltip
frame.top=6
frame.bottom=6
frame.left=6
frame.right=6
text.normal.color={p["text"]}
text.margin.left=8
text.margin.right=8
text.margin.top=4
text.margin.bottom=4

[StatusBar]
inherits=GenericFrame
frame=false
interior=false

[Window]
interior=true
interior.element=window
"""


# Groups that draw Kvantum's "button" element and so get the focus ring of
# the button; every other group inherits PanelButtonCommand but draws its own
# element, which has no focus ring pieces, and keeps the generic rectangle.
FOCUS_RING_GROUPS = ("PanelButtonCommand", "PanelButtonTool", "ToolbarButton", "ComboBox", "DropDownButton")


def kvconfig(p, name, comment):
    out = []
    group = ""
    for line in kvconfig_text(p, name, comment).splitlines():
        out.append(line)
        if line.startswith("["):
            group = line.strip("[]")
            if group in FOCUS_RING_GROUPS:
                out.append("focusFrame=true")
            elif group not in ("%General", "Hacks", "GeneralColors", "Window", "Splitter"):
                out.append("focusFrame=false")
    return "\n".join(out) + "\n"


def user_accent(path):
    """kdeglobals [General] AccentColor ("r,g,b") as #RRGGBB, else None."""
    group = ""
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return None
    for line in lines:
        if line.startswith("["):
            group = line.strip()
        elif group == "[General]" and line.startswith("AccentColor="):
            parts = line.split("=", 1)[1].split(",")
            if len(parts) >= 3 and all(v.strip().isdigit() and int(v) <= 255 for v in parts[:3]):
                return "#" + "".join(f"{int(v):02X}" for v in parts[:3])
    return None


# Marks a folder this program made, with what it was made from.
MARKER = ".accent"


def apply(name, default):
    config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    accent = user_accent(config / "kdeglobals")
    out = config / "Kvantum"
    folders = [out / name, out / (name + "-dark")]
    if accent is None or accent.upper() == default.upper():
        for folder in folders:
            if (folder / MARKER).is_file():
                for item in (f"{folder.name}.svg", f"{folder.name}.kvconfig", MARKER):
                    (folder / item).unlink(missing_ok=True)
                if not any(folder.iterdir()):
                    folder.rmdir()
        return
    stamp = f"{accent} {int(Path(__file__).stat().st_mtime)}"
    # A theme of this name the user put there is theirs.
    if any(folder.exists() and not (folder / MARKER).is_file() for folder in folders):
        return
    if all((folder / MARKER).is_file() and (folder / MARKER).read_text() == stamp for folder in folders):
        return
    generate(name, accent, out)
    for folder in folders:
        (folder / MARKER).write_text(stamp)


def main():
    if sys.argv[1] == "--apply":
        apply(sys.argv[2], sys.argv[3])
    else:
        generate(sys.argv[1], sys.argv[2], Path(sys.argv[3]))


def generate(name, accent, out):
    for dark, suffix, comment in ((False, "", "The light widget style of @DISTRO_NAME@"),
                                  (True, "-dark", "The dark widget style of @DISTRO_NAME@")):
        theme = name + suffix
        p = palette(dark, accent)
        folder = out / theme
        folder.mkdir(parents=True, exist_ok=True)
        build(p, dark).write(folder / f"{theme}.svg")
        (folder / f"{theme}.kvconfig").write_text(kvconfig(p, theme, comment), encoding="utf-8")


if __name__ == "__main__":
    main()
