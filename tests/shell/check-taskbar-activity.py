#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the media accent wiring of the taskbar activity pill and its popover.

Static: the accent is read only while the pill is visible, it falls back to
the user's accent, and both the waves and the popover bar take it.
"""

import sys
from pathlib import Path

QML = Path(__file__).resolve().parents[2] / "packages" / "distro-shell" / "src" / "qml"


def read(name):
    return (QML / name).read_text(encoding="utf-8")


def check(condition, message, failures):
    if not condition:
        failures.append(message)


def main():
    pill = read("TaskbarActivity.qml")
    popover = read("TaskbarActivityPopover.qml")
    face = read("ActivityFace.qml")
    failures = []

    check("ArtworkAccent {" in pill, "pill has no ArtworkAccent", failures)
    check("source: pill.mediaActive && pill.visible ? MediaPlayer.artUrl : \"\"" in pill,
          "artwork accent is not gated on the pill being visible", failures)
    check("readonly property color mediaAccent" in pill, "pill does not expose mediaAccent", failures)
    check("return Tokens.color.accent;" in pill, "accent has no fallback to the user's accent", failures)
    check("ratio >= 3.0" in pill, "accent has no 3:1 contrast check", failures)
    check("color: face.pill ? face.pill.mediaAccent" in face.split("ActivityWaves {")[1], "waves do not use the accent", failures)
    check("fill: popover.pill ? popover.pill.mediaAccent : Tokens.color.accent" in popover,
          "popover progress does not use the accent", failures)
    check("Timer" not in pill.split("ArtworkAccent {")[1].split("function relativeLuminance")[0],
          "unexpected timer next to the accent", failures)

    for message in failures:
        print("FAIL:", message)
    if failures:
        return 1
    print("taskbar activity accent: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
