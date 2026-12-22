#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A mute toggle must announce the state it asked for: the sound server
answers later, so reading isMuted() after setMuted() says the opposite."""

import re
import sys
from pathlib import Path

source = (Path(__file__).resolve().parents[2] / "packages/distro-shell/src/islandservice.cpp").read_text()
problems = []
for name in ("toggleMute", "toggleMicrophoneMute"):
    body = re.search(r"void IslandService::" + name + r"\(\)\n\{(.*?)\n\}", source, re.S).group(1)
    if "isMuted()" in body.split("setMuted(", 1)[1]:
        problems.append(f"{name} reads the mute state back right after changing it")
if problems:
    print("\n".join(problems))
    sys.exit(1)
print("mute feedback: ok")
