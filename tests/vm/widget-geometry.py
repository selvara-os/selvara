#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Prints where every desktop widget of the shell stands, worked out from the
saved layout and the grid of WidgetLayer.qml, for tests/vm/test-widgets.sh:
one line per widget, "kind<TAB>id<TAB>column<TAB>row<TAB>columns<TAB>rows<TAB>centre x<TAB>centre y"
with the centre in screen pixels at the 1920x1080 test screen (scale 1.5).

Runs in the guest. The widget cards themselves are not in the accessibility
tree yet (their Accessible labels exist but AT-SPI shows nothing under the
Desktop pane), so the layout is the honest source of their places.

The grid (WidgetLayer.qml + Tokens.qml): a cell of 40 logical pixels, an edge
of Tokens.spacing.l (16), the top bar reserve of Tokens.size.topBarHeight (32).
"""

import configparser
import json
import os
import re

OWN = "@DISTRO_ID@"
SCALE = 1.0
CELL = 40
EDGE = 16
TOP = 32


def widgets():
    path = os.path.expanduser("~/.config/%s-shellrc" % OWN)
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    # KConfig wraps a long value over several lines, with a backslash at the
    # end of every line but the last, so the JSON has to be put back together
    # before it parses. Whitespace after the backslash goes too.
    text = re.sub(r"\\\s*\n\s*", "", text)
    found = {}
    for match in re.finditer(r"(Layout_[^=\n]+)=(.*)", text):
        value = match.group(2).strip()
        # KConfig quotes and escapes a value that holds quotes or commas.
        if len(value) > 1 and value.startswith('"') and value.endswith('"'):
            value = value[1:-1].replace('\\"', '"').replace("\\\\", "\\")
        try:
            entries = json.loads(value)
        except ValueError:
            continue
        found[match.group(1)] = entries
    return found


def main():
    for screen, entries in widgets().items():
        if isinstance(entries, dict):
            entries = [entries]
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            try:
                column = int(entry.get("column", 0))
                row = int(entry.get("row", 0))
                columns = int(entry.get("columns", 0)) or 6
                rows = int(entry.get("rows", 0)) or 4
            except (TypeError, ValueError):
                continue
            x = (EDGE + column * CELL + columns * CELL / 2) * SCALE
            y = (TOP + EDGE + row * CELL + rows * CELL / 2) * SCALE
            print("%s\t%s\t%d\t%d\t%d\t%d\t%d\t%d"
                  % (entry.get("type", ""), entry.get("id", ""), column, row,
                     columns, rows, round(x), round(y)))


if __name__ == "__main__":
    main()
