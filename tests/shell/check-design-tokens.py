#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Fail on a design token that does not exist.

QML turns a misspelled or misplaced token (Tokens.size.rowCompact for
Tokens.spacing.rowCompact) into undefined, which becomes 0 or nothing on
screen without any error: the clipboard panel opened squashed that way.
"""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
TOKENS = ROOT / "packages/distro-design/src/Tokens.qml"


def groups():
    found, stack, depth = {}, [], 0
    for line in TOKENS.read_text().splitlines():
        code = line.split("//")[0]
        opening = re.search(r"property\s+QtObject\s+(\w+)\s*:\s*QtObject\s*\{", code)
        if opening:
            if stack and depth == stack[-1][1] + 1:
                found[stack[-1][0]].add(opening.group(1))
            found.setdefault(opening.group(1), set())
            stack.append((opening.group(1), depth))
        elif stack:
            for match in re.finditer(r"(?:property\s+[\w.<>]+\s+|function\s+|signal\s+)(\w+)", code):
                if depth == stack[-1][1] + 1:
                    found[stack[-1][0]].add(match.group(1))
        depth += code.count("{") - code.count("}")
        while stack and depth <= stack[-1][1]:
            stack.pop()
    return found


def main():
    known = groups()
    bad = []
    for base in ("packages", "forks"):
        for path in (ROOT / base).rglob("*.qml"):
            if "/upstream/" in str(path):
                continue
            for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
                for group, name in re.findall(r"\bTokens\.(\w+)\.(\w+)", line.split("//")[0]):
                    if group in known and name not in known[group]:
                        bad.append(f"{path.relative_to(ROOT)}:{number}: Tokens.{group}.{name} does not exist")
    print("\n".join(bad) if bad else f"design tokens: ok ({len(known)} groups)")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
