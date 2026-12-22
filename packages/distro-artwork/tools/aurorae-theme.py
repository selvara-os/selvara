#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate the SelvaraOS window decoration themes for KWin's Aurorae engine.

Usage: aurorae-theme.py THEME_PREFIX OUTPUT_DIR

Writes OUTPUT_DIR/<THEME_PREFIX>-dark and OUTPUT_DIR/<THEME_PREFIX>-light,
each with <name>rc, decoration.svg and one SVG per button (close, minimize,
maximize, restore). The look is drawn here: a title bar in the colour
scheme's header colour, rounded top corners, a 1 px outline, a soft shadow,
and the red, yellow and green round buttons with their symbols on hover.

Aurorae renders SVG through QtSvg, which handles plain shapes and images
reliably but not clipping or blur filters. So every frame element and
button state is drawn here with Pillow at twice the size (sharp on HiDPI
screens) and embedded in the SVG as a PNG image, one element per id, in
the layout Aurorae expects (KSvg frame elements <prefix>-topleft ...
<prefix>-bottomright and <state>-center for buttons).
"""

import base64
import io
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

SCALE = 2          # pixels per SVG unit in the embedded images
SUPER = 4          # supersampling for smooth edges

# Geometry in SVG units (logical pixels).
PAD_SIDE = 24      # shadow room left and right
PAD_TOP = 16       # shadow room above
PAD_BOTTOM = 32    # shadow room below (the shadow falls downwards)
TITLE = 28         # title bar height
RADIUS = 12        # top corner radius (docs/beta1-spec.md 6.7)
BORDER = 1         # outline width on the sides and bottom
CENTER = 20        # stretchable middle part of every frame edge
BUTTON = 20        # button cell
DOT = 12           # diameter of the round buttons

THEMES = {
    "dark": {
        # The title bar is glass (6.7): translucent over what KWin blurs
        # behind it (the "mask" frame below), opaque enough for its text.
        "header": (44, 44, 46, 196), "header_inactive": (37, 37, 40, 208),
        "outline": (255, 255, 255, 30), "outline_inactive": (255, 255, 255, 20),
        "shadow": (0, 0, 0, 150), "shadow_inactive": (0, 0, 0, 90),
        "text": "245,245,247", "text_inactive": "152,152,157",
        "off": (90, 90, 94, 255),
    },
    "light": {
        "header": (240, 240, 242, 196), "header_inactive": (246, 246, 248, 208),
        "outline": (0, 0, 0, 38), "outline_inactive": (0, 0, 0, 24),
        "shadow": (0, 0, 0, 90), "shadow_inactive": (0, 0, 0, 50),
        "text": "29,29,31", "text_inactive": "110,110,115",
        "off": (205, 205, 208, 255),
    },
}

BUTTONS = {
    # fill, outline, symbol colour
    "close": ((255, 95, 87, 255), (224, 68, 62, 255), (77, 0, 0, 220)),
    "minimize": ((254, 188, 46, 255), (222, 161, 35, 255), (153, 87, 0, 220)),
    "maximize": ((40, 200, 64, 255), (29, 173, 43, 255), (0, 101, 0, 220)),
}


def png_data(image):
    buffer = io.BytesIO()
    image.save(buffer, format="PNG", optimize=True)
    return base64.b64encode(buffer.getvalue()).decode("ascii")


def frame_image(colors, active):
    """The whole decoration around a CENTER x CENTER client, at SCALE."""
    width = PAD_SIDE * 2 + RADIUS * 2 + CENTER
    height = PAD_TOP + TITLE + CENTER + BORDER + PAD_BOTTOM
    s = SCALE * SUPER
    canvas = Image.new("RGBA", (width * s, height * s), (0, 0, 0, 0))

    window = (PAD_SIDE * s, PAD_TOP * s, (width - PAD_SIDE) * s, (height - PAD_BOTTOM) * s)

    # Soft shadow, offset downwards, blurred.
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        (window[0], window[1] + 6 * s, window[2], window[3] + 6 * s),
        radius=RADIUS * s, fill=colors["shadow" if active else "shadow_inactive"])
    shadow = shadow.filter(ImageFilter.GaussianBlur(9 * s))
    canvas.alpha_composite(shadow)

    draw = ImageDraw.Draw(canvas)
    outline = colors["outline" if active else "outline_inactive"]
    header = colors["header" if active else "header_inactive"]
    # Outline, then the body inset by the border; the top corners are round,
    # the bottom ones square because the client below is square.
    draw.rounded_rectangle(window, radius=RADIUS * s, fill=outline, corners=(True, True, False, False))
    inner = (window[0] + BORDER * s, window[1] + BORDER * s, window[2] - BORDER * s, window[3] - BORDER * s)
    # Clear what is under the outline first so the translucent outline does
    # not add up with the body.
    body = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(body).rounded_rectangle(inner, radius=(RADIUS - BORDER) * s, fill=header,
                                           corners=(True, True, False, False))
    canvas.alpha_composite(body)
    return canvas.resize((width * SCALE, height * SCALE), Image.LANCZOS)


def mask_image():
    """The window's shape, opaque, without shadow: Aurorae turns the "mask"
    frame into the region KWin blurs behind the decoration."""
    width = PAD_SIDE * 2 + RADIUS * 2 + CENTER
    height = PAD_TOP + TITLE + CENTER + BORDER + PAD_BOTTOM
    s = SCALE * SUPER
    canvas = Image.new("RGBA", (width * s, height * s), (0, 0, 0, 0))
    window = (PAD_SIDE * s, PAD_TOP * s, (width - PAD_SIDE) * s, (height - PAD_BOTTOM) * s)
    ImageDraw.Draw(canvas).rounded_rectangle(window, radius=RADIUS * s, fill=(0, 0, 0, 255),
                                             corners=(True, True, False, False))
    return canvas.resize((width * SCALE, height * SCALE), Image.LANCZOS)


def frame_elements(prefix, image, y_offset):
    """Cut the frame image into the nine KSvg frame elements."""
    width = image.width // SCALE
    height = image.height // SCALE
    left = PAD_SIDE + RADIUS
    right = PAD_SIDE + RADIUS
    top = PAD_TOP + TITLE
    bottom = PAD_BOTTOM + BORDER
    columns = [("left", 0, left), ("", left, width - right), ("right", width - right, width)]
    rows = [("top", 0, top), ("", top, height - bottom), ("bottom", height - bottom, height)]
    parts = []
    for row_name, y0, y1 in rows:
        for column_name, x0, x1 in columns:
            name = (row_name + column_name) or "center"
            crop = image.crop((x0 * SCALE, y0 * SCALE, x1 * SCALE, y1 * SCALE))
            parts.append(
                f'<g id="{prefix}-{name}"><image x="{x0}" y="{y0 + y_offset}" width="{x1 - x0}" height="{y1 - y0}" '
                f'preserveAspectRatio="none" xlink:href="data:image/png;base64,{png_data(crop)}"/></g>')
    return parts, width, height


def button_image(kind, state, colors):
    s = SCALE * SUPER
    canvas = Image.new("RGBA", (BUTTON * s, BUTTON * s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    fill, outline, symbol = BUTTONS["maximize" if kind == "restore" else kind]
    lit = state in ("active", "hover", "pressed", "hover-inactive", "pressed-inactive")
    if not lit:
        fill, outline = colors["off"], tuple(max(0, c - 24) for c in colors["off"][:3]) + (255,)
    if state.startswith("pressed"):
        fill = tuple(max(0, c - 40) for c in fill[:3]) + (255,)
    offset = (BUTTON - DOT) / 2 * s
    box = (offset, offset, offset + DOT * s, offset + DOT * s)
    draw.ellipse(box, fill=outline)
    inset = 0.5 * s
    draw.ellipse((box[0] + inset, box[1] + inset, box[2] - inset, box[3] - inset), fill=fill)
    if state.startswith(("hover", "pressed")):
        c = BUTTON * s / 2
        arm = 2.6 * s
        stroke = round(1.3 * s)
        if kind == "close":
            draw.line((c - arm, c - arm, c + arm, c + arm), fill=symbol, width=stroke)
            draw.line((c - arm, c + arm, c + arm, c - arm), fill=symbol, width=stroke)
        elif kind == "minimize":
            draw.line((c - arm - 0.6 * s, c, c + arm + 0.6 * s, c), fill=symbol, width=stroke)
        else:
            # Two triangles pointing to opposite corners: enter or leave full size.
            t = 3.0 * s
            draw.polygon([(c - t, c - t), (c + 0.9 * t * 0.6, c - t), (c - t, c + 0.9 * t * 0.6)], fill=symbol)
            draw.polygon([(c + t, c + t), (c - 0.9 * t * 0.6, c + t), (c + t, c - 0.9 * t * 0.6)], fill=symbol)
    return canvas.resize((BUTTON * SCALE, BUTTON * SCALE), Image.LANCZOS)


def svg(width, height, parts):
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
        f'width="{width}" height="{height}" viewBox="0 0 {width} {height}">\n'
        + "\n".join(parts) + "\n</svg>\n")


def write_theme(output, name, colors):
    theme = output / name
    theme.mkdir(parents=True, exist_ok=True)

    parts = []
    height_total = 0
    width_total = 0
    for prefix, image in (("decoration", frame_image(colors, True)), ("decoration-inactive", frame_image(colors, False)),
                          ("mask", mask_image())):
        # The frames are stacked vertically so their elements do not overlap.
        elements, width, height = frame_elements(prefix, image, height_total)
        parts += elements
        height_total += height
        width_total = max(width_total, width)
    (theme / "decoration.svg").write_text(svg(width_total, height_total, parts), encoding="utf-8")

    states = ["active", "hover", "pressed", "inactive", "hover-inactive", "pressed-inactive"]
    for kind in ("close", "minimize", "maximize", "restore"):
        button_parts = []
        for index, state in enumerate(states):
            image = button_image(kind, state, colors)
            button_parts.append(
                f'<g id="{state}-center"><image x="{index * BUTTON}" y="0" width="{BUTTON}" height="{BUTTON}" '
                f'xlink:href="data:image/png;base64,{png_data(image)}"/></g>')
        (theme / f"{kind}.svg").write_text(svg(BUTTON * len(states), BUTTON, button_parts), encoding="utf-8")

    (theme / f"{name}rc").write_text(
        "[General]\n"
        f"ActiveTextColor={colors['text']}\n"
        f"InactiveTextColor={colors['text_inactive']}\n"
        "UseTextShadow=false\n"
        "TitleAlignment=Center\n"
        "TitleVerticalAlignment=Center\n"
        "Animation=150\n"
        "Shadow=true\n"
        "\n"
        "[Layout]\n"
        f"BorderLeft={BORDER}\n"
        f"BorderRight={BORDER}\n"
        f"BorderBottom={BORDER}\n"
        "TitleEdgeTop=4\n"
        "TitleEdgeBottom=4\n"
        "TitleEdgeLeft=8\n"
        "TitleEdgeRight=8\n"
        "TitleEdgeTopMaximized=4\n"
        "TitleEdgeBottomMaximized=4\n"
        "TitleEdgeLeftMaximized=8\n"
        "TitleEdgeRightMaximized=8\n"
        "TitleBorderLeft=8\n"
        "TitleBorderRight=8\n"
        f"TitleHeight={TITLE - 8}\n"
        f"ButtonWidth={BUTTON}\n"
        f"ButtonHeight={BUTTON}\n"
        "ButtonSpacing=0\n"
        "ButtonMarginTop=0\n"
        "ExplicitButtonSpacer=10\n"
        f"PaddingTop={PAD_TOP}\n"
        f"PaddingBottom={PAD_BOTTOM}\n"
        f"PaddingLeft={PAD_SIDE}\n"
        f"PaddingRight={PAD_SIDE}\n",
        encoding="utf-8")
    (theme / "metadata.desktop").write_text(
        "[Desktop Entry]\n"
        f"Name={name}\n"
        "X-KDE-PluginInfo-License=GPL-3.0-or-later\n"
        f"X-KDE-PluginInfo-Name={name}\n"
        "X-Plasma-API=javascript\n"
        "X-KDE-ServiceTypes=KWin/Decoration\n",
        encoding="utf-8")


def main(argv):
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    prefix, output = argv[1], Path(argv[2])
    for variant, colors in THEMES.items():
        write_theme(output, f"{prefix}-{variant}", colors)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
