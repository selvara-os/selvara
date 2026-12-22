#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Lists the icon names a theme chain cannot draw without Breeze.

Usage: icon-audit.py ICONS_DIR THEME [REFERENCE...]

ICONS_DIR is a /usr/share/icons tree (of the image). Every icon name in the
REFERENCE themes (default: breeze and breeze-dark, the names KDE and Qt
applications ask for) is looked up in THEME and the themes it inherits,
with Breeze left out of the chain; the names found nowhere are printed,
one a line, symbolic names marked. Exit status 0.
"""
import configparser
import os
import sys

EXTENSIONS = (".svg", ".svgz", ".png", ".xpm")


def names_in(theme_dir):
    names = set()
    for root, _dirs, files in os.walk(theme_dir):
        for f in files:
            for ext in EXTENSIONS:
                if f.endswith(ext):
                    names.add(f[: -len(ext)])
    return names


def inherits(icons, theme):
    parser = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        parser.read(os.path.join(icons, theme, "index.theme"), encoding="utf-8")
        value = parser.get("Icon Theme", "Inherits", fallback="")
    except (configparser.Error, UnicodeDecodeError):
        value = ""
    return [t.strip() for t in value.split(",") if t.strip()]


def chain(icons, theme, skip):
    order, todo = [], [theme]
    while todo:
        t = todo.pop(0)
        if t in order or t.lower().startswith("breeze") or t in skip or not os.path.isdir(os.path.join(icons, t)):
            continue
        order.append(t)
        todo.extend(inherits(icons, t))
    if "hicolor" not in order:
        order.append("hicolor")
    return order


def main():
    icons, theme = sys.argv[1], sys.argv[2]
    references = sys.argv[3:] or ["breeze", "breeze-dark"]
    themes = chain(icons, theme, set())
    available = set()
    for t in themes:
        available |= names_in(os.path.join(icons, t))
    wanted = set()
    for r in references:
        wanted |= names_in(os.path.join(icons, r))

    def found(name):
        # The freedesktop fallback: a name with dashes falls back to its
        # shorter prefixes (edit-copy-path -> edit-copy -> edit).
        parts = name.split("-")
        for i in range(len(parts), 0, -1):
            if "-".join(parts[:i]) in available:
                return True
            if parts[-1] == "symbolic" and "-".join(parts[:i]) + "-symbolic" in available:
                return True
        return False

    missing = sorted(n for n in wanted if not found(n))
    print(f"# chain: {' > '.join(themes)}; reference names: {len(wanted)}; missing: {len(missing)}", file=sys.stderr)
    for n in missing:
        print(n)


if __name__ == "__main__":
    main()
