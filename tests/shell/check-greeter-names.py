#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The login and lock screens import their own components and then the
design system. A name in both silently means the design's one: the lock
screen then loses its opening and fails on every item that uses it."""

import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
greeter = root / "packages/distro-artwork/greeter"
design = root / "packages/distro-design"

own = {line.split()[0] for line in (greeter / "qmldir").read_text().splitlines()
       if re.match(r"[A-Z]\w* ", line)}
shared = {Path(name).stem for name in re.findall(r"(?:src|controls)/(\w+\.qml)", (design / "CMakeLists.txt").read_text())}
# The design's controls form the Controls style and are not types of its module.
shared -= {Path(p).stem for p in (design / "controls").glob("*.qml")}

problems = [f"{name} is both a greeter component and a design one" for name in sorted(own & shared)]
for name in own:
    if not (greeter / f"{name}.qml").is_file():
        problems.append(f"the greeter's qmldir names {name}.qml, which is not there")

if problems:
    print("\n".join(problems))
    sys.exit(1)
print(f"greeter names: ok ({len(own)} components)")
