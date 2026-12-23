#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run once per user by kconf_update (ADR-0981). The accents of Settings >
Appearance have new shades. Who chose one keeps it by name: the stored old
shade becomes the new one of the same name. The old default green, chosen or
not, becomes the new default. A colour that is not one of ours stays."""

import os
import re
from pathlib import Path

NEW = {
    "2FAE85": "@DISTRO_COLOR_ACCENT@", "2777D1": "#6C97C9", "8B5CD6": "#9A83C4", "D9558F": "#C77B9B",
    "D5413C": "#D2604A", "E07B2E": "#DE8A47", "D4A72C": "#E0B04A", "8A9099": "#9A8F7C",
}


def triple(colour):
    colour = colour.lstrip("#")
    return ",".join(str(int(colour[i:i + 2], 16)) for i in (0, 2, 4))


SHADES = {triple(old): triple(new) for old, new in NEW.items()}
SHADES.update({f"#{old}": triple(new) for old, new in NEW.items()})
KEYS = re.compile(r"^(AccentColor|LastUsedCustomAccentColor)=(\S+)\s*$")


def move(path):
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return
    lines = text.split("\n")
    for number, line in enumerate(lines):
        match = KEYS.match(line)
        if match:
            value = match.group(2)
            lines[number] = f"{match.group(1)}={SHADES.get(value, SHADES.get(value.upper(), value))}"
    if "\n".join(lines) != text:
        temporary = path.with_name(path.name + ".new")
        temporary.write_text("\n".join(lines), encoding="utf-8")
        temporary.chmod(path.stat().st_mode & 0o777)
        temporary.replace(path)


home = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
for name in ("@DISTRO_ID@rc", "kdeglobals"):
    if (home / name).is_file() and not (home / name).is_symlink():
        move(home / name)
