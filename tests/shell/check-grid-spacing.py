#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A Grid given more rows or columns than it uses still counts the spacing
between the empty ones: the upright taskbar's status column grew by 800 px
and ran off the screen. Leave the other direction unset (-1)."""

import re
import sys
from pathlib import Path

qml = Path(__file__).resolve().parents[2] / "packages/distro-shell/src/qml"
problems = [f"{path.name}:{number}: {line.strip()}" for path in sorted(qml.glob("*.qml"))
            for number, line in enumerate(path.read_text().splitlines(), 1)
            if re.match(r"\s*(rows|columns):.*\b100\b", line)]
if problems:
    print("\n".join(problems))
    sys.exit(1)
print("grid spacing: ok")
