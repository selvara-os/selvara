#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the Twins list against the samples (ADR-0472, ADR-0474).

Usage: check-list.py [--flathub] [--emit DIR]

Without options: reads packages/distro-twins/data/twins.json and
tests/twins/samples.json and checks that every entry of the list has a
sample, that the sample is recognised as that entry (by its version
strings, and by its file name when the file has none), that no other
entry takes it, and that unrelated programs and file names match nothing.
The matching here follows the rules in Twins::identify (Python's regular
expressions and Qt's PCRE agree on the patterns of the list; the end to end
check below runs the real program).

--flathub  also asks flathub.org whether each store id exists (the only
           network use; run by hand when the list changes).
--emit DIR writes, for each sample, a Windows program file with its
           version strings, and expected.txt ("file<TAB>id<TAB>via"), for
           tests/twins/identify.sh to run the real opener on.
Exit status 0 when everything agrees.
"""

import json
import os
import re
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "packages", "distro-shell", "autotests", "data", "twins"))
import importlib.util  # noqa: E402

spec = importlib.util.spec_from_file_location("make_fixtures", os.path.join(ROOT, "packages", "distro-shell", "autotests", "data", "twins", "make-fixtures.py"))
make_fixtures = importlib.util.module_from_spec(spec)
spec.loader.exec_module(make_fixtures)

LIST = os.path.join(ROOT, "packages", "distro-twins", "data", "twins.json")
SAMPLES = os.path.join(HERE, "samples.json")
ID_SHAPE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
STORE_SHAPE = re.compile(r"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+){2,}$")


def compile_all(patterns):
    return [re.compile(p, re.IGNORECASE) for p in patterns]


def normalised(text):
    for sign in "®™©":
        text = text.replace(sign, "")
    return " ".join(text.split())


def identify(twins, product=None, company=None, filename=None, description=None):
    """(id, via) like Twins::identify, from the strings of a program or its name."""
    if product is not None:
        products = [normalised(product), normalised(description or product)]
        companies = [normalised(company or "")]
        for twin in twins:
            if twin["product"] and any(r.search(p) for r in twin["product"] for p in products if p) \
                    and (not twin["company"] or any(r.search(c) for r in twin["company"] for c in companies if c)):
                return twin["id"], "version"
    if filename is not None:
        for twin in twins:
            if any(r.search(filename) for r in twin["files"]):
                return twin["id"], "name"
    return None, None


def main():
    args = sys.argv[1:]
    errors = []
    data = json.load(open(LIST, encoding="utf-8"))
    samples = json.load(open(SAMPLES, encoding="utf-8"))
    if data.get("schema") != 1:
        errors.append("the list has an unknown schema")
    twins = []
    seen = set()
    for entry in data["twins"]:
        eid = entry["id"]
        if not ID_SHAPE.match(eid) or eid in seen:
            errors.append(f"{eid}: id not valid or repeated")
        seen.add(eid)
        if not entry.get("name") or not STORE_SHAPE.match(entry.get("store", "")):
            errors.append(f"{eid}: name or store id missing or not valid")
        try:
            twins.append({"id": eid, "product": compile_all(entry.get("product", [])), "company": compile_all(entry.get("company", [])),
                          "files": compile_all(entry.get("files", []))})
        except re.error as error:
            errors.append(f"{eid}: pattern not valid: {error}")
        if not entry.get("product") and not entry.get("files"):
            errors.append(f"{eid}: no way to recognise it")
    by_id = {s["id"]: s for s in samples["samples"]}
    for eid in seen:
        if eid not in by_id:
            errors.append(f"{eid}: no sample in samples.json")
    for eid in by_id:
        if eid not in seen:
            errors.append(f"{eid}: a sample for an entry that is not in the list")
    for eid, s in by_id.items():
        found = identify(twins, s["product"], s["company"], s["file"])
        if found != (eid, "version"):
            errors.append(f"{eid}: its version strings give {found}")
        # No version resource (an installer package, or a damaged file): the name.
        found = identify(twins, None, None, s["file"])
        if found != (eid, "name"):
            errors.append(f"{eid}: its file name {s['file']!r} gives {found}")
    for other in samples["others"]:
        found = identify(twins, other["product"], other["company"], None)
        if found[0] is not None:
            errors.append(f"{other['product']!r} is taken for {found[0]}")
    for name in samples["other_files"]:
        found = identify(twins, None, None, name)
        if found[0] is not None:
            errors.append(f"the file name {name!r} is taken for {found[0]}")

    if "--flathub" in args:
        for entry in data["twins"]:
            url = "https://flathub.org/api/v2/appstream/" + entry["store"]
            try:
                with urllib.request.urlopen(url, timeout=30) as reply:
                    if reply.status != 200:
                        errors.append(f"{entry['id']}: Flathub answered {reply.status} for {entry['store']}")
            except Exception as error:  # a 404 is an HTTPError
                errors.append(f"{entry['id']}: {entry['store']} is not on Flathub ({error})")

    if "--emit" in args:
        target = args[args.index("--emit") + 1]
        os.makedirs(target, exist_ok=True)
        lines = []
        for eid, s in by_id.items():
            name = f"{eid}.exe"
            blob = make_fixtures.strings_blob(s["product"], s["company"])
            with open(os.path.join(target, name), "wb") as out:
                out.write(make_fixtures.build_pe([(0x0409, blob)]))
            lines.append(f"{name}\t{eid}\tversion")
        # Files without a version resource: the file name decides. The name
        # is the real one, in a folder of its own (the patterns start at the
        # beginning of the name).
        for eid, s in by_id.items():
            folder = os.path.join(target, "bare", eid)
            os.makedirs(folder, exist_ok=True)
            with open(os.path.join(folder, s["file"]), "wb") as out:
                out.write(make_fixtures.build_pe([], with_resources=False))
            lines.append(f"bare/{eid}/{s['file']}\t{eid}\tname")
        for other in samples["others"]:
            filename = "other-" + re.sub(r"[^A-Za-z0-9]+", "_", other["product"]) + ".exe"
            blob = make_fixtures.strings_blob(other["product"], other["company"])
            with open(os.path.join(target, filename), "wb") as out:
                out.write(make_fixtures.build_pe([(0x0409, blob)]))
            lines.append(f"{filename}\tnone\t-")
        for index, name in enumerate(samples["other_files"]):
            folder = os.path.join(target, "plain", str(index))
            os.makedirs(folder, exist_ok=True)
            with open(os.path.join(folder, name), "wb") as out:
                out.write(make_fixtures.build_pe([], with_resources=False))
            lines.append(f"plain/{index}/{name}\tnone\t-")
        with open(os.path.join(target, "expected.txt"), "w", encoding="utf-8") as out:
            out.write("\n".join(lines) + "\n")

    for error in errors:
        print("ERROR:", error, file=sys.stderr)
    if not errors:
        print(f"twins list: {len(twins)} entries, all samples agree")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
