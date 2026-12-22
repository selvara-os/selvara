#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The update helper's permissions (ADR-0972).

The helper runs as root. polkit picks an action by the program's path and its
first argument, so every command that needs root must have its own action, no
action may match the program without an argument (which one would win then is
not defined), and only the commands that cannot weaken the computer may run
without a password.
"""
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
POLICY = ROOT / "packages/distro-base/drivers/org.@DISTRO_ID@.drivers.policy"
HELPER = ROOT / "packages/distro-base/updates/auto-updates"
PROGRAM = "/usr/libexec/@DISTRO_ID@/auto-updates"
EXPECTED = {
    "on": "yes",
    "check": "yes",
    "refresh": "yes",
    "off": "auth_admin",
    "repo-off": "auth_admin",
}


def annotation(action, key):
    for item in action.findall("annotate"):
        if item.get("key") == "org.freedesktop.policykit.exec." + key:
            return item.text
    return None


def root_commands():
    """The commands of the helper's final case statement that call need_root."""
    body = HELPER.read_text(encoding="utf-8").split('case "${1:-}" in', 1)[1]
    commands = set()
    for block in body.split(";;"):
        label = re.search(r"^\s*([a-z|-]+)\)\s*$", block, re.M)
        if label and "need_root" in block:
            commands.update(label.group(1).split("|"))
    return commands


def main():
    failures = []
    found = {}
    for action in ET.parse(POLICY).getroot().findall("action"):
        if annotation(action, "path") != PROGRAM:
            continue
        command = annotation(action, "argv1")
        if command is None:
            failures.append(f"{action.get('id')}: no argv1, it matches every command")
        elif command in found:
            failures.append(f"{command}: two actions")
        else:
            found[command] = action.findtext("defaults/allow_active")
        for who in ("allow_any", "allow_inactive"):
            if action.findtext("defaults/" + who) != "auth_admin":
                failures.append(f"{action.get('id')}: {who} is not auth_admin")
    for command, allow in EXPECTED.items():
        if found.get(command) != allow:
            failures.append(f"{command}: allow_active is {found.get(command)}, expected {allow}")
    for command in sorted(set(found) - set(EXPECTED)):
        failures.append(f"{command}: action not listed in this check")
    for command in sorted(root_commands() - set(EXPECTED)):
        failures.append(f"{command}: needs root and is not listed in this check")
    if not root_commands():
        failures.append("the helper's commands could not be read")
    for failure in failures:
        print("FAIL", failure)
    if not failures:
        print(f"update helper permissions: {len(found)} actions, as expected")
    return 1 if failures else 0


sys.exit(main())
