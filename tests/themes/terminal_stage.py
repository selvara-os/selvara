# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Puts the terminal's files where kitty finds them, in a folder of its own.

The package files hold @DISTRO_...@ words that the build fills in from
branding.env, and absolute paths under /usr. This does the same, and points
the paths at the folder, so that kitty can be run against the real files
without installing anything.

Usage: terminal_stage.py FOLDER
Result: FOLDER/kitty.conf (the system file of the terminal),
FOLDER/usr/share/<id>/kitty/*.conf, FOLDER/usr/libexec/<id>/kitty-appearance.py.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "packages/distro-base/kitty"


def branding():
    values = {}
    for line in (ROOT / "branding.env").read_text().splitlines():
        match = re.match(r'(DISTRO_[A-Z_]+)="(.*)"\s*$', line)
        if match:
            values[match.group(1)] = match.group(2)
    return values


def fill_text(text):
    """The words the build fills in."""
    values = branding()
    return re.sub(r"@(DISTRO_[A-Z_]+)@", lambda m: values[m.group(1)], text)


def stage(folder):
    folder = Path(folder)
    ident = branding()["DISTRO_ID"]

    def fill(text):
        text = fill_text(text)
        return text.replace(f"/usr/share/{ident}", f"{folder}/usr/share/{ident}").replace(f"/usr/libexec/{ident}", f"{folder}/usr/libexec/{ident}")

    for source, target in (
        ("kitty.conf", "kitty.conf"),
        ("dark.conf", f"usr/share/{ident}/kitty/dark.conf"),
        ("light.conf", f"usr/share/{ident}/kitty/light.conf"),
        ("kitty-appearance.py", f"usr/libexec/{ident}/kitty-appearance.py"),
    ):
        path = folder / target
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(fill((SOURCE / source).read_text(encoding="utf-8")), encoding="utf-8")
    return folder / "kitty.conf"


if __name__ == "__main__":
    print(stage(sys.argv[1]))
