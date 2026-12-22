#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks that a folder of .deb files is a complete release set (ADR-0832).

Runs inside the build container (dpkg-deb, dpkg), started by
build/scripts/rc-pipeline.sh. Fails, with one line per problem, unless:

- the set holds exactly one .deb per binary package name (no debug symbols);
- every binary package of the tree (packages/*/debian/control and
  forks/*/debian/control, ID substituted) is in it;
- every own package (ID or ID-*) built from the release version carries that
  version: ID-desktop's, which is VERSION when given;
- every own package except ID-desktop, the three KWin plugins and
  ID-apt-source (ADR-0833) depends on
  "ID-desktop (>= V)" with V the version of ID-desktop in the set (the
  lockstep of a release build, ADR-0722);
- ID-decoration, ID-rounded-corners and ID-window-motion are in the set at
  the release version and need exactly the KWin that ID-desktop needs
  (built against the held KWin: without them apt removes the plugins and
  the desktop when Debian moves KWin, ADR-0711);
- with a published Packages index (optional), no package reuses a published
  version with other contents, and none is older than its published
  version.

Usage: rc-check.py ID DEBS_DIR SOURCE_ROOT [VERSION] [PUBLISHED_PACKAGES...]
"""
import glob
import os
import re
import subprocess
import sys

OWN, DEBS, ROOT = sys.argv[1], sys.argv[2], sys.argv[3]
VERSION = sys.argv[4] if len(sys.argv) > 4 and sys.argv[4] else None
PUBLISHED = sys.argv[5:]
PLUGINS = [f"{OWN}-decoration", f"{OWN}-rounded-corners", f"{OWN}-window-motion"]
DESKTOP = f"{OWN}-desktop"
EXEMPT = {DESKTOP, *PLUGINS, f"{OWN}-apt-source"}
problems = []


def own(name):
    return name == OWN or name.startswith(OWN + "-")


def fields(path):
    out = subprocess.run(["dpkg-deb", "-f", path, "Package", "Version", "Architecture", "Depends", "Pre-Depends"],
                         capture_output=True, text=True, check=True).stdout
    result = {}
    for line in out.splitlines():
        key, _, value = line.partition(": ")
        result[key] = value.strip()
    return result


def sha256(path):
    return subprocess.run(["sha256sum", path], capture_output=True, text=True, check=True).stdout.split()[0]


RELATION = re.compile(r"^(\S+?)(?::\S+)?\s*(?:\(\s*(<<|<=|=|>=|>>)\s*(\S+)\s*\))?$")


def relations(depends):
    """A Depends value as a list of alternatives, each (name, op, version)."""
    out = []
    for group in (depends or "").split(","):
        alternatives = []
        for part in group.split("|"):
            part = re.sub(r"\s*\[[^]]*\]|\s*<[^>]*>", "", part.strip())
            match = RELATION.match(part)
            if match:
                alternatives.append((match.group(1), match.group(2), match.group(3)))
        if alternatives:
            out.append(alternatives)
    return out


def exact(depends, target):
    """The versions "target (= X)" in a Depends value."""
    return [version for group in relations(depends) for name, op, version in group if name == target and op == "="]


def lockstep(depends, version):
    return [(DESKTOP, ">=", version)] in relations(depends)


def version_compare(a, b):
    if subprocess.run(["dpkg", "--compare-versions", a, "eq", b]).returncode == 0:
        return 0
    return -1 if subprocess.run(["dpkg", "--compare-versions", a, "lt", b]).returncode == 0 else 1


debs = {}
for path in sorted(glob.glob(os.path.join(DEBS, "*.deb"))):
    info = fields(path)
    name = info["Package"]
    if name.endswith("-dbgsym"):
        problems.append(f"debug symbols in the set: {os.path.basename(path)}")
        continue
    if name in debs:
        problems.append(f"two versions of {name}: {debs[name]['Version']} and {info['Version']}")
        continue
    info["path"] = path
    debs[name] = info

ACTIVE_PROFILES = set(filter(None, re.split(r"[\s,]+", os.environ.get("DEB_BUILD_PROFILES", ""))))


def profile_allows(value):
    """Whether a Build-Profiles field is met by the active build profiles."""
    for group in re.findall(r"<([^>]*)>", value):
        terms = group.split()
        if all((term[1:] not in ACTIVE_PROFILES) if term.startswith("!") else (term in ACTIVE_PROFILES) for term in terms):
            return True
    return False


expected = set()
for control in glob.glob(os.path.join(ROOT, "packages", "*", "debian", "control")) + \
        glob.glob(os.path.join(ROOT, "forks", "*", "debian", "control")):
    with open(control, encoding="utf-8") as handle:
        for stanza in re.split(r"\n\s*\n", handle.read()):
            match = re.search(r"^Package:\s*(\S+)", stanza, re.M)
            if not match:
                continue
            # A binary package built only under a build profile is expected
            # only when that profile is active.
            profiles = re.search(r"^Build-Profiles:\s*(.+)$", stanza, re.M)
            if profiles and not profile_allows(profiles.group(1)):
                continue
            expected.add(match.group(1).replace("@DISTRO_ID@", OWN))
for name in sorted(expected - set(debs)):
    problems.append(f"missing from the set: {name}")
for name in sorted(set(debs) - expected):
    problems.append(f"not a package of this tree: {name}")

if DESKTOP not in debs:
    problems.append(f"no {DESKTOP} in the set: nothing to check the lockstep against")
else:
    release = debs[DESKTOP]["Version"]
    if VERSION and release != VERSION:
        problems.append(f"{DESKTOP} is {release}, the release is {VERSION}")
    stamp = release.rsplit("+", 1)[-1] if "+n" in release else None
    if not stamp:
        problems.append(f"{DESKTOP} {release} has no +nSTAMP: not a nightly or release build")
    kwin = exact(debs[DESKTOP].get("Depends"), "kwin-wayland")
    if len(kwin) != 1:
        problems.append(f"{DESKTOP} needs no exact KWin ({kwin or 'none'})")
    for name in PLUGINS:
        if name not in debs:
            problems.append(f"{name} is not in the set: apt would remove it and {DESKTOP} when KWin moves")
            continue
        if debs[name]["Version"] != release:
            problems.append(f"{name} {debs[name]['Version']} is not rebuilt at the release version {release}")
        need = exact(debs[name].get("Depends"), "kwin-wayland")
        if need != kwin:
            problems.append(f"{name} needs KWin {need or 'none'}, {DESKTOP} needs {kwin or 'none'}")
    for name, info in sorted(debs.items()):
        if not own(name):
            continue
        # Own packages versioned from the release (not the forks, which keep
        # their upstream version) carry the release version.
        if "~" in info["Version"] and "+n" in info["Version"] and info["Version"] != release:
            problems.append(f"{name} {info['Version']} is not at the release version {release}")
        if name in EXEMPT:
            continue
        if not lockstep(info.get("Depends"), release):
            problems.append(f"{name} {info['Version']} lacks the lockstep Depends {DESKTOP} (>= {release})")

published = {}
for index in PUBLISHED:
    with open(index, encoding="utf-8") as handle:
        for para in handle.read().split("\n\n"):
            name = re.search(r"^Package: (\S+)", para, re.M)
            version = re.search(r"^Version: (\S+)", para, re.M)
            digest = re.search(r"^SHA256: (\S+)", para, re.M)
            arch = re.search(r"^Architecture: (\S+)", para, re.M)
            if name and version and digest:
                published.setdefault(name.group(1), []).append((version.group(1), digest.group(1), arch.group(1) if arch else ""))
for name, info in sorted(debs.items()):
    digest = None
    for version, theirs, arch in published.get(name, []):
        if arch not in ("", "all", info["Architecture"]):
            continue
        digest = digest or sha256(info["path"])
        cmp = version_compare(info["Version"], version)
        if cmp == 0 and theirs != digest:
            problems.append(f"{name} {version} is already published with other contents: raise its version")
        elif cmp < 0:
            problems.append(f"{name} {info['Version']} is older than the published {version}")

print(f"{len(debs)} packages; release {debs.get(DESKTOP, {}).get('Version', 'unknown')}")
for line in problems:
    print(f"FAIL {line}")
if problems:
    sys.exit(1)
print("PASS one version per package, every part of the tree, lockstep on every part, "
      "the three KWin plugins at the release version on the desktop's KWin")
