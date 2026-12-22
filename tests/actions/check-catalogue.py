#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the actions that features declare for the Actions menu (ADR-0461).

Usage: check-catalogue.py [REPO_ROOT | DIRECTORY...]

Every *.action file of our packages (packages/*/data/actions and any
directory named actions that holds such files) needs: a Name and, when it
has a TargetName, that too, in English and in it, fr, de, es and nl; a
TargetName that contains %1; an Icon; exactly one handler (Exec, or
Service and Path); an integer Order; and a file name that is a plain id.
Prints one line per problem and exits with 1 when there is one.
"""

import re
import sys
from pathlib import Path

LANGUAGES = ["it", "fr", "de", "es", "nl"]
ROOT = Path(__file__).resolve().parents[2]


def read(path):
    values = {}
    in_action = False
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("["):
            in_action = line == "[Action]"
            continue
        if in_action and "=" in line:
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip()
    return values


def check(path):
    problems = []
    values = read(path)
    if not re.fullmatch(r"[a-z][a-z0-9-]*", path.stem):
        problems.append("the file name is not a plain id")
    if path.stem == "open-menu":
        problems.append("open-menu is the id of the menu itself")
    for key in ["Name"] + (["TargetName"] if "TargetName" in values else []):
        for language in [""] + LANGUAGES:
            full = key if not language else "%s[%s]" % (key, language)
            if not values.get(full):
                problems.append("%s is missing" % full)
    if "%1" not in values.get("TargetName", "%1"):
        problems.append("TargetName has no %1")
    for language in LANGUAGES:
        target = values.get("TargetName[%s]" % language)
        if target and "%1" not in target:
            problems.append("TargetName[%s] has no %%1" % language)
    if not values.get("Icon"):
        problems.append("Icon is missing")
    exec_handler = bool(values.get("Exec"))
    service_handler = bool(values.get("Service") and values.get("Path"))
    if exec_handler == service_handler:
        problems.append("it needs exactly one handler: Exec, or Service and Path")
    if not re.fullmatch(r"-?[0-9]+", values.get("Order", "1000")):
        problems.append("Order is not a number")
    return problems


def main():
    arguments = [Path(a) for a in sys.argv[1:]]
    if not arguments:
        arguments = [ROOT / "packages"]
    files = []
    for base in arguments:
        files += sorted(base.rglob("*.action")) if base.is_dir() else [base]
    failed = 0
    for path in files:
        for problem in check(path):
            print("%s: %s" % (path, problem))
            failed += 1
    if failed:
        return 1
    print("%d action files complete" % len(files))
    return 0


sys.exit(main())
