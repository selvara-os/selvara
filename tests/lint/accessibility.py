#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Finds controls a screen reader cannot name (docs/beta1-spec.md 15).

Usage: accessibility.py [REPO_ROOT | PACKAGE_DIR...]   (default: every
own package of this checkout)

In our QML, an item that reacts to a click (a MouseArea or a TapHandler
with an action) is a control: the item it sits in, or the area itself,
needs Accessible.name (or Accessible.role with a name bound elsewhere, or
Accessible.ignored for what is decoration). A button of Qt Quick Controls
names itself from its text; one without text needs Accessible.name.
Prints one line per control found without a name and exits with 1 when
there is any.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OPENER = re.compile(r"^\s*(?:[\w.]+\s*:\s*)?([A-Z][\w.]*)\s*\{")
ACTION = re.compile(r"^\s*on(Clicked|Tapped|Pressed|Released|DoubleClicked|Activated|SingleTapped)\s*:")
BUTTONS = {"Button", "ToolButton", "RoundButton", "DelayButton", "TabButton", "ItemDelegate", "MenuItem",
           "CheckBox", "Switch", "RadioButton", "CheckDelegate", "SwitchDelegate", "RadioDelegate"}


class Node:
    def __init__(self, kind, line, parent):
        self.kind = kind.split(".")[-1]
        self.line = line
        self.parent = parent
        self.props = []

    def has(self, prefix):
        return any(p.lstrip().startswith(prefix) for p in self.props)


def parse(path):
    nodes = []
    stack = []
    for number, raw in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        line = raw.split("//")[0] if "://" not in raw else raw
        match = OPENER.match(line)
        if match and not line.strip().startswith(("import", "property", "signal", "function")):
            node = Node(match.group(1), number, stack[-1] if stack else None)
            nodes.append(node)
            # "Type { a: 1 }" on one line.
            if line.count("{") == line.count("}"):
                node.props.extend(line[line.index("{") + 1:line.rindex("}")].split(";"))
                continue
            stack.append(node)
            continue
        if stack:
            stack[-1].props.append(line)
        opens = line.count("{")
        closes = line.count("}")
        # Braces of functions and JavaScript blocks count against
        # themselves; a line with only a closing brace closes an object
        # when the open blocks inside it are balanced.
        depth = getattr(stack[-1], "depth", 0) if stack else 0
        depth += opens - closes
        if stack:
            if depth < 0:
                stack.pop()
                if stack:
                    stack[-1].depth = getattr(stack[-1], "depth", 0)
            else:
                stack[-1].depth = depth
    return nodes


def named(node):
    return node is not None and (node.has("Accessible.name") or node.has("Accessible.ignored")
                                 or node.has("Accessible.role"))


def check(path):
    problems = []
    for node in parse(path):
        if node.kind in ("MouseArea", "TapHandler") and any(ACTION.match(p) for p in node.props):
            if named(node) or named(node.parent) or (node.parent and named(node.parent.parent)):
                continue
            problems.append((node.line, f"{node.kind} with an action in an item without Accessible.name"))
        elif node.kind in BUTTONS and node.parent is not None:
            # (A file's root button is a style's definition, not a control.)
            if node.has("text:") or node.has("Accessible.name") or node.has("action:") or node.has("Accessible.ignored"):
                continue
            problems.append((node.line, f"{node.kind} without text or Accessible.name"))
    return problems


def main():
    dirs = []
    for arg in sys.argv[1:] or [str(ROOT)]:
        path = Path(arg).resolve()
        dirs += sorted((path / "packages").glob("distro-*")) if (path / "packages").is_dir() else [path]
    count = 0
    for directory in dirs:
        for path in sorted(directory.rglob("*.qml")):
            # The deferred Assistant is in no release build (ADR-0894).
            if "/po/" in str(path) or path.name == "AssistantWindow.qml":
                continue
            for line, text in check(path):
                print(f"{path}:{line}: {text}")
                count += 1
    if count:
        print(f"{count} control(s) without a name for screen readers")
        return 1
    print("every control has a name for screen readers")
    return 0


if __name__ == "__main__":
    sys.exit(main())
