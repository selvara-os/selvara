#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Applies dpkg's path-exclude rules to a root file system after the fact.

Usage: apply-excludes.py ROOT EXCLUDES_FILE [--dry-run]

dpkg leaves out excluded paths only when it unpacks a package; an image
that had its packages before the rules arrived (the test session's image)
still holds them. This removes the files of every installed package that
the rules exclude, with dpkg's semantics: the last matching
path-exclude or path-include line decides, and "*" also matches "/".
Directories are left in place. Prints what it removes.
"""

import fnmatch
import glob
import os
import sys


def rules_of(path):
    rules = []
    with open(path, encoding="utf-8") as file:
        for line in file:
            line = line.strip()
            for kind in ("path-exclude", "path-include"):
                if line.startswith(kind + "="):
                    rules.append((kind == "path-exclude", line.split("=", 1)[1]))
    return rules


def excluded(path, rules):
    result = False
    for exclude, pattern in rules:
        if fnmatch.fnmatchcase(path, pattern):
            result = exclude
    return result


def main():
    root, excludes = sys.argv[1], sys.argv[2]
    dry = "--dry-run" in sys.argv
    rules = rules_of(excludes)
    removed = 0
    for listing in glob.glob(os.path.join(root, "var/lib/dpkg/info/*.list")):
        with open(listing, encoding="utf-8", errors="replace") as file:
            for path in file:
                path = path.rstrip("\n")
                full = os.path.join(root, path.lstrip("/"))
                if not excluded(path, rules) or not os.path.lexists(full) or (os.path.isdir(full) and not os.path.islink(full)):
                    continue
                print(path)
                removed += 1
                if not dry:
                    os.remove(full)
    print(f"# {removed} files {'would be ' if dry else ''}removed", file=sys.stderr)


if __name__ == "__main__":
    main()
