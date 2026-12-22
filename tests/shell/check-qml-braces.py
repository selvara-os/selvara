#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Every QML file closes what it opens. A page with a missing brace builds,
installs and then shows nothing (Settings > Users)."""

import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "packages"
token = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|`(?:\\.|[^`\\])*`|/(?![/*])(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n])+/(?=[a-z]*\s*[.,;)\n])|[{}]', re.S)
problems = []
count = 0
for path in sorted(root.rglob("*.qml")):
    if "obj-" in str(path):
        continue
    count += 1
    depth = 0
    for match in token.finditer(path.read_text(errors="replace")):
        if match.group() == "{":
            depth += 1
        elif match.group() == "}":
            depth -= 1
    if depth:
        problems.append(f"{path.relative_to(root)}: {depth:+d} braces")
if problems:
    print("\n".join(problems))
    sys.exit(1)
print(f"qml braces: ok ({count} files)")
