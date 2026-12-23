#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the names and icons the dock and the launcher give third-party
applications (docs/beta1-spec.md 9.2, ADR-0159, ADR-0437).

Usage: check-app-names.py [APP_NAMES [APP_ICONS_PY]]

- Mail (Debian's and the Flathub Thunderbird) has our name and our own
  mail icon, never the original logo; the icon is drawn by app-icons.py.
- VLC (Debian's and the Flathub one) has the short name "VLC".
"""
import configparser
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
names_path = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "packages/distro-design/config/app-names"
icons_path = Path(sys.argv[2]) if len(sys.argv) > 2 else root / "packages/distro-icons/debian/app-icons.py"

names = configparser.RawConfigParser(strict=False)
names.optionxform = str
names.read(names_path, encoding="utf-8")
icons_source = icons_path.read_text(encoding="utf-8")
drawn = set(re.findall(r'^    "([^"]+)": \w+,$', icons_source, re.M))

failures = []


def expect(ok, text):
    if not ok:
        failures.append(text)


for app in ("thunderbird", "org.mozilla.Thunderbird"):
    section = names[app] if app in names else {}
    expect(section.get("Name") == "Mail", f"[{app}] Name is not Mail")
    icon = section.get("Icon", "")
    expect(icon == "@DISTRO_ID@-mail", f"[{app}] Icon is {icon!r}, not our mail icon")
    expect(icon in drawn, f"[{app}] Icon {icon!r} is not drawn by app-icons.py")

for app in ("vlc", "org.videolan.VLC"):
    section = names[app] if app in names else {}
    expect(section.get("Name") == "VLC", f"[{app}] Name is {section.get('Name')!r}, not the short name VLC")
    expect("Icon" not in section, f"[{app}] keeps the original cone, in our tile: no Icon override")

for failure in failures:
    print("FAIL:", failure)
print("check-app-names:", "FAILED" if failures else "ok")
sys.exit(1 if failures else 0)
