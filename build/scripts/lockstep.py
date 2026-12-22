#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Lockstep dependencies of a release build (ADR-0722).

Usage: lockstep.py CONTROL ID VERSION

Edits a rendered debian/control in place: every binary package named ID or
ID-* gets "ID-desktop (>= VERSION)" in Depends, except ID-desktop itself and
the three KWin plugins, and ID-apt-source. ID-desktop needs exactly the KWin of the held stack
(its control says so), and the plugins need exactly the KWin they were built
against, so none of the release's parts can be installed without the others:
an updater that plans from out-of-date lists moves all of them or none
(never half a release). ">=" and not "=", so that a later release can move
the desktop without rebuilding every part, and apt never has to remove a
part to move the desktop forward.

ID-apt-source (the repository's sources file and key) stays out (ADR-0833):
removing the desktop must never take the key away, so that the desktop can
be installed again from the repository. It moves with the base instead:
it Breaks every older base, and the base needs it at least at its own
version (packages/distro-base/debian/control).
"""
import re
import sys

CONTROL, OWN, VERSION = sys.argv[1], sys.argv[2], sys.argv[3]
EXEMPT = {f"{OWN}-desktop", f"{OWN}-decoration", f"{OWN}-rounded-corners", f"{OWN}-window-motion",
          f"{OWN}-apt-source"}
NEED = f"{OWN}-desktop (>= {VERSION})"

with open(CONTROL, encoding="utf-8") as handle:
    text = handle.read()
paragraphs = re.split(r"\n\s*\n", text.strip("\n"))
out = []
changed = []
for para in paragraphs:
    lines = para.split("\n")
    match = re.match(r"^Package:\s*(\S+)", lines[0])
    name = match.group(1) if match else None
    if name and (name == OWN or name.startswith(OWN + "-")) and name not in EXEMPT:
        start = next((i for i, line in enumerate(lines) if line.startswith("Depends:")), None)
        if start is None:
            lines.insert(1, f"Depends: {NEED}")
        else:
            end = start + 1
            while end < len(lines) and lines[end][:1] in (" ", "\t"):
                end += 1
            last = lines[end - 1].rstrip()
            if last.endswith(","):
                last = last[:-1]
            lines[end - 1] = last + ","
            lines.insert(end, f" {NEED}")
        changed.append(name)
    out.append("\n".join(lines))
with open(CONTROL, "w", encoding="utf-8") as handle:
    handle.write("\n\n".join(out) + "\n")
print(" ".join(changed))
