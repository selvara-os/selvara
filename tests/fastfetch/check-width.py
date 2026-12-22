#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The system fastfetch output stays inside its box and the terminal's window.

No value of a module may be longer than the room between the key and the box's
right border. A line is the logo's column (padding included), the module's
key, the separator and the value; the window's width comes from the system
Terminal's configuration (kitty, initial_window_width), the logo's from the logo file. Every module whose
value comes from the computer must cut it with an ellipsis ({name:-26}); the
others have a known longest value below. Fails when a value could cross the
border or a line be wider than the window minus a margin.
"""

import json
import re
import sys
from pathlib import Path

BASE = Path(__file__).resolve().parents[2] / "packages" / "distro-base"
MARGIN = 2

# The longest value of the modules that print no free text from the computer.
BOUNDED = {
    "memory": len("999.9 GiB / 999.9 GiB (99%)"),
    "display": len("15360x8640 @ 540 Hz"),
    "packages": len("99999 (dpkg), 999 (flatpak)"),
    "uptime": len("999 days, 23 hours, 59 mins"),
    "command": 20,
}


def strip_comments(text):
    return "\n".join(line for line in text.split("\n") if not line.lstrip().startswith("//"))


def longest_value(module):
    """The longest value a module's format can print, or None when unbounded."""
    kind = module["type"]
    form = module.get("format")
    if form is not None and kind != "custom":
        total = 0
        position = 0
        for found in re.finditer(r"\{([a-z-]+)(?::(-?\d+))?\}", form):
            total += found.start() - position
            position = found.end()
            name, limit = found.group(1), found.group(2)
            if limit is not None:
                # {name:-N} keeps N characters and adds the ellipsis. A cut
                # without one ends a name mid-word, so it is not accepted.
                if not limit.startswith("-"):
                    return None
                total += 1 - int(limit)
            elif (kind, name) in KNOWN_PLACEHOLDERS:
                total += KNOWN_PLACEHOLDERS[(kind, name)]
            else:
                return None
        return total + len(form) - position
    return BOUNDED.get(kind)


KNOWN_PLACEHOLDERS = {
    ("disk", "size-used"): len("999.9 GiB"),
    ("disk", "size-total"): len("999.9 GiB"),
    ("disk", "size-percentage"): len("99%"),
    ("display", "width"): 5,
    ("display", "height"): 4,
    ("display", "refresh-rate"): 3,
    ("kernel", "sysname"): len("Linux"),
}


def main():
    config = json.loads(strip_comments((BASE / "fastfetch" / "config.jsonc").read_text(encoding="utf-8")))
    window = re.search(r"^initial_window_width\s+(\d+)c\s*$", (BASE / "kitty" / "kitty.conf").read_text(encoding="utf-8"), re.MULTILINE)
    if not window:
        raise SystemExit("kitty.conf has no initial_window_width in characters")
    columns = int(window.group(1))
    logo = (BASE / "fastfetch" / "logo.txt").read_text(encoding="utf-8").rstrip("\n").split("\n")
    padding = config["logo"]["padding"]
    start = padding["left"] + max(len(re.sub(r"\$\d", "", row)) for row in logo) + padding["right"]
    separator = len(config["display"]["separator"])
    box = next(len(m["format"]) for m in config["modules"] if isinstance(m, dict) and m["type"] == "custom")
    failures = []
    widest = 0
    for module in config["modules"]:
        if isinstance(module, str):
            if module not in ("title", "break"):
                failures.append(f"{module}: written without a format, so nothing bounds it")
            continue
        if module["type"] == "colors":
            continue
        if module["type"] == "custom":
            width = start + len(module["format"])
        else:
            value = longest_value(module)
            if value is None:
                failures.append(f"{module['type']}: its value has no length limit")
                continue
            # The right border is the box's last column.
            room = box - 1 - len(module["key"]) - separator
            if value > room:
                failures.append(f"{module['key'].strip()}: {value} characters, the box holds {room}")
            width = start + len(module["key"]) + separator + value
        widest = max(widest, width)
        if width > columns - MARGIN:
            failures.append(f"{module.get('key', module['type']).strip()}: {width} columns, the window has {columns} ({MARGIN} kept free)")
    for failure in failures:
        print(f"fastfetch width: {failure}")
    if failures:
        return 1
    print(f"fastfetch width: the widest line takes {widest} of {columns} columns")
    return 0


if __name__ == "__main__":
    sys.exit(main())
