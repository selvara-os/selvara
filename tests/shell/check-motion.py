#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that no animation runs while nobody can see it.

Static: an animation that loops forever must carry its own running binding
(never the literal true), so that it stops with what it moves. The shared
motion components must rest: no loops and no repeating timers.
"""

import re
import sys
from pathlib import Path

PACKAGES = Path(__file__).resolve().parents[2] / "packages"
SHARED = ("Give.qml", "Entrance.qml", "SlidingHighlight.qml")


def opening(text, at):
    """The brace that opens the innermost object around position at."""
    depth = 0
    for index in range(at - 1, -1, -1):
        if text[index] == "}":
            depth += 1
        elif text[index] == "{":
            if depth == 0:
                return index
            depth -= 1
    return -1


def own_text(text, start):
    """The text of the object opened at start, without its nested objects."""
    depth = 0
    own = []
    for char in text[start + 1:]:
        if char == "{":
            depth += 1
        elif char == "}":
            if depth == 0:
                break
            depth -= 1
        elif depth == 0:
            own.append(char)
    return "".join(own)


def running_condition(text, at):
    """The running binding that rules the animation at position at: its own,
    or that of an animation it is a step of."""
    start = opening(text, at)
    while start >= 0:
        if not re.search(r"Animation(?:\s+on\s+[\w.]+)?\s*$", text[:start]):
            return None
        found = re.search(r"(?<![\w.])running\s*:\s*([^\n;]+)", own_text(text, start))
        if found:
            return found.group(1).strip()
        start = opening(text, start)
    return None


def main():
    failures = []
    for path in sorted(PACKAGES.glob("*/**/*.qml")):
        text = re.sub(r"//[^\n]*", "", path.read_text(encoding="utf-8"))
        for match in re.finditer(r"\bloops\s*:\s*(?:Animation\.Infinite|-1\b)", text):
            if running_condition(text, match.start()) in (None, "true"):
                line = text.count("\n", 0, match.start()) + 1
                failures.append(f"{path.relative_to(PACKAGES.parent)}:{line}: endless animation without a running condition")
    for name in SHARED:
        text = (PACKAGES / "distro-design" / "src" / name).read_text(encoding="utf-8")
        if "loops" in text or "repeat: true" in text:
            failures.append(f"{name}: a shared motion component must come to rest")

    for message in failures:
        print("FAIL:", message)
    if failures:
        return 1
    print("motion: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
