#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""What the system's own packages are built on, for the held stack (ADR-0711).

Runs on an installed system (a test VM), as any user. Every ELF file of every
installed <id>-* package is resolved with ldd; every library found, and every
direct dependency of an <id>-* package, is mapped to its Debian binary and
source package. Prints one tab-separated line per source package:

  <source>  <how>  <binaries>  <first own packages that need it>

where <how> is "ldd", "depends" or "ldd,depends". Own packages themselves are
left out.

Usage: held-stack-survey.py ID
"""
import os
import re
import subprocess
import sys

ID = sys.argv[1]


def run(*args):
    return subprocess.run(args, capture_output=True, text=True, check=False).stdout


def own_packages():
    out = run("dpkg-query", "-W", "-f=${Package}\t${db:Status-Abbrev}\n", f"{ID}*")
    return sorted(p for p, s in (line.split("\t") for line in out.splitlines()) if s.startswith("ii") and "dbgsym" not in p)


def is_elf(path):
    try:
        with open(path, "rb") as handle:
            return handle.read(4) == b"\x7fELF"
    except OSError:
        return False


def owner(path):
    candidates = [path, os.path.realpath(path)]
    for p in list(candidates):
        if p.startswith("/usr/lib/"):
            candidates.append(p[4:])
        elif p.startswith("/lib/"):
            candidates.append("/usr" + p)
    for p in candidates:
        out = run("dpkg", "-S", p)
        for line in out.splitlines():
            if ": " in line and not line.startswith("diversion"):
                return line.split(": ", 1)[0].split(",")[0].strip()
    return None


def source_of(binaries):
    result = {}
    if not binaries:
        return result
    out = run("dpkg-query", "-W", "-f=${binary:Package}\t${source:Package}\n", *sorted(binaries))
    for line in out.splitlines():
        b, s = line.split("\t")
        result[b] = s
        result[b.split(":")[0]] = s
    return result


def main():
    own = own_packages()
    libs = {}
    for pkg in own:
        for path in run("dpkg", "-L", pkg).splitlines():
            if not os.path.isfile(path) or os.path.islink(path) or not is_elf(path):
                continue
            for line in run("ldd", path).splitlines():
                m = re.search(r"=> (/\S+)", line) or re.match(r"\s*(/\S+)", line)
                if m:
                    libs.setdefault(m.group(1), set()).add(pkg)
    needed = {}  # binary -> (how set, own set)
    for lib, users in libs.items():
        b = owner(lib)
        if b and not b.split(":")[0].startswith(ID):
            how, who = needed.setdefault(b.split(":")[0], (set(), set()))
            how.add("ldd")
            who.update(users)
    deps = run("dpkg-query", "-W", "-f=${Package}\t${Depends}\n", *own)
    for line in deps.splitlines():
        pkg, _, field = line.partition("\t")
        for alt in field.split(","):
            name = alt.strip().split("|")[0].strip().split(" ")[0].split(":")[0]
            if name and not name.startswith(ID) and not name.startswith("$"):
                how, who = needed.setdefault(name, (set(), set()))
                how.add("depends")
                who.add(pkg)
    sources = source_of(needed)
    grouped = {}
    for b, (how, who) in needed.items():
        s = sources.get(b, "(not-installed:" + b + ")")
        g = grouped.setdefault(s, [set(), set(), set()])
        g[0].update(how)
        g[1].add(b)
        g[2].update(who)
    for s in sorted(grouped):
        how, bins, who = grouped[s]
        print("\t".join([s, ",".join(sorted(how)), " ".join(sorted(bins)), " ".join(sorted(who)[:4])]))


main()
