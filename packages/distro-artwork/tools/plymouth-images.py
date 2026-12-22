#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the images of the Plymouth splash (ADR-0164).

Usage: plymouth-images.py LOGO_SVG FONT_DIR BRAND ACCENT OUTPUT_DIR

BRAND and ACCENT are the colours of branding.env (#RRGGBB, ADR-0175): the
wordmark's "OS" is in the brand colour, the unlock button in the default
system accent (the splash comes before any user setting).

One splash for every state: the logo, the wordmark ("Selvara" in white,
"OS" in the brand colour, Inter Display), a spinner, the status lines of
shutdown and restart, and the disk unlock prompt. Plymouth's script plugin
draws images pixel for pixel, so every image is rendered at the four
scales of the shell (1, 1.25, 1.5 and 2) and the script picks the set that
matches the screen. Sizes are those of the reference design in CSS pixels
at scale 1 (docs/research/boot-to-login.md).
"""

import math
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

# The status lines in Geist (docs/beta1-spec.md 6.3), from the copy in the
# package source; the wordmark keeps its own letters.
TEXT_FONTS = Path(__file__).resolve().parent.parent / "source" / "fonts"

SCALES = {"1": 1.0, "1.25": 1.25, "1.5": 1.5, "2": 2.0}
WHITE = (255, 255, 255, 255)
GREY = (111, 122, 118, 255)
LABEL = (169, 180, 176, 255)
SPINNER_FRAMES = 36
# Rendering at four times the size and scaling down gives smooth edges.
SUPER = 4

# Status lines, in the English source form; translations come with the
# languages work (V-languages), the splash cannot know the locale yet.
TEXTS = {
    "status-shutdown": ("Shutting down", 13, GREY),
    "status-reboot": ("Restarting", 13, GREY),
    "unlock-label": ("Enter password to unlock the disk", 13, LABEL),
}


def font(font_dir, name, size):
    return ImageFont.truetype(str(Path(font_dir) / name), size)


def text_image(text, typeface, colour):
    left, top, right, bottom = typeface.getbbox(text)
    ascent, descent = typeface.getmetrics()
    image = Image.new("RGBA", (right - left + 2, ascent + descent), (0, 0, 0, 0))
    ImageDraw.Draw(image).text((-left + 1, 0), text, font=typeface, fill=colour)
    return image


def wordmark(font_dir, scale):
    size = round(40 * scale)
    bold = font(font_dir, "InterDisplay-SemiBold.otf", size)
    light = font(font_dir, "InterDisplay-Light.otf", size)
    first = text_image("Selvara", bold, WHITE)
    second = text_image("OS", light, COLOURS["brand"])
    # letter-spacing -0.8 px at 40 px: the two words sit close.
    gap = -round(0.8 * scale)
    height = max(first.height, second.height)
    image = Image.new("RGBA", (first.width + gap + second.width, height), (0, 0, 0, 0))
    image.alpha_composite(first, (0, height - first.height))
    image.alpha_composite(second, (first.width + gap, height - second.height))
    return image


def spinner_frame(scale, index):
    size = round(32 * scale)
    big = size * SUPER
    image = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    stroke = round(3 * scale * SUPER * 32 / 34)
    inset = round(3 * scale * SUPER * 32 / 34)
    box = (inset, inset, big - inset, big - inset)
    draw.ellipse(box, outline=(255, 255, 255, 36), width=stroke)
    start = index * 360 / SPINNER_FRAMES - 90
    # A quarter of the ring, with round caps.
    draw.arc(box, start, start + 90, fill=WHITE, width=stroke)
    radius = (big - 2 * inset) / 2 - stroke / 2
    centre = big / 2
    for angle in (start, start + 90):
        x = centre + radius * math.cos(math.radians(angle))
        y = centre + radius * math.sin(math.radians(angle))
        draw.ellipse((x - stroke / 2, y - stroke / 2, x + stroke / 2, y + stroke / 2), fill=WHITE)
    return image.resize((size, size), Image.LANCZOS)


def field(scale):
    width, height = round(300 * scale), round(40 * scale)
    image = Image.new("RGBA", (width * SUPER, height * SUPER), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((0, 0, width * SUPER - 1, height * SUPER - 1), radius=height * SUPER // 2,
                           fill=(255, 255, 255, 20), outline=(255, 255, 255, 46), width=round(SUPER * scale))
    # The round submit button with an arrow, at the right end.
    button = round(30 * scale) * SUPER
    x0 = width * SUPER - round(6 * scale) * SUPER - button
    y0 = (height * SUPER - button) // 2
    draw.ellipse((x0, y0, x0 + button, y0 + button), fill=COLOURS["accent"])
    cx, cy, arm = x0 + button / 2, y0 + button / 2, button * 0.22
    line = round(2.4 * scale * SUPER)
    draw.line((cx - arm, cy, cx + arm, cy), fill=(0, 0, 0, 255), width=line)
    draw.line((cx + arm * 0.1, cy - arm, cx + arm, cy, cx + arm * 0.1, cy + arm), fill=(0, 0, 0, 255), width=line, joint="curve")
    return image.resize((width, height), Image.LANCZOS)


def bullet(scale):
    size = round(8 * scale)
    image = Image.new("RGBA", (size * SUPER, size * SUPER), (0, 0, 0, 0))
    ImageDraw.Draw(image).ellipse((0, 0, size * SUPER - 1, size * SUPER - 1), fill=WHITE)
    return image.resize((size, size), Image.LANCZOS)


# The progress bar of the update screen (ADR-0381): a grey track and a
# fill in the accent colour, drawn by the script from a left cap, a middle
# column it stretches and a right cap, so the round ends never distort.
BAR_WIDTH = 240
BAR_HEIGHT = 4
TRACK = (255, 255, 255, 46)


def pill(width, height, colour):
    image = Image.new("RGBA", (width * SUPER, height * SUPER), (0, 0, 0, 0))
    ImageDraw.Draw(image).rounded_rectangle((0, 0, width * SUPER - 1, height * SUPER - 1),
                                            radius=height * SUPER // 2, fill=colour)
    return image.resize((width, height), Image.LANCZOS)


def bar_images(scale):
    width, height = round(BAR_WIDTH * scale), max(2, round(BAR_HEIGHT * scale))
    cap = height // 2
    fill = pill(height * 2, height, COLOURS["accent"])
    return {
        "bar-track": pill(width, height, TRACK),
        "bar-left": fill.crop((0, 0, cap, height)),
        "bar-middle": fill.crop((height, 0, height + 1, height)),
        "bar-right": fill.crop((height * 2 - cap, 0, height * 2, height)),
    }


# Set from the command line: the brand colour and the default accent.
COLOURS = {}


def hex_colour(value):
    value = value.lstrip("#")
    if len(value) != 6:
        raise SystemExit(f"not a #RRGGBB colour: {value}")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


def main(argv):
    if len(argv) != 6:
        sys.stderr.write(__doc__)
        return 2
    logo, font_dir, output = argv[1], argv[2], Path(argv[5])
    COLOURS["brand"] = hex_colour(argv[3])
    COLOURS["accent"] = hex_colour(argv[4])
    output.mkdir(parents=True, exist_ok=True)
    for name, scale in SCALES.items():
        subprocess.run(["rsvg-convert", "-w", str(round(120 * scale)), "-h", str(round(120 * scale)),
                        logo, "-o", str(output / f"logo-{name}.png")], check=True)
        wordmark(font_dir, scale).save(output / f"wordmark-{name}.png")
        for index in range(SPINNER_FRAMES):
            spinner_frame(scale, index).save(output / f"spinner-{name}-{index}.png")
        for key, (text, size, colour) in TEXTS.items():
            text_image(text, font(TEXT_FONTS, "Geist-Regular.ttf", round(size * scale)), colour).save(output / f"{key}-{name}.png")
        field(scale).save(output / f"field-{name}.png")
        for key, image in bar_images(scale).items():
            image.save(output / f"{key}-{name}.png")
        bullet(scale).save(output / f"bullet-{name}.png")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
