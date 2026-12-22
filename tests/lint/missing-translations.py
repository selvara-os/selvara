#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Lists the strings of a package that a language's catalogue lacks.

Usage: missing-translations.py PACKAGE_DIR [LANG] [--json]

Reads the calls i18n, i18nc, i18np, i18ncp, xi18n, xi18nc, ki18n,
ki18nc, kli18n, kli18nc and their domain forms (i18nd, i18ndc, ...) in
the package's .cpp, .h and .qml files, and compares them with the
catalogues in PACKAGE_DIR/po/LANG/*.po (LANG defaults to it). A domain
call is checked against the catalogue named after that domain. Prints one
line per missing string: the file, the context and the text.
"""

import glob
import json
import os
import re
import sys

STRING = r'"((?:[^"\\]|\\.)*)"'
# name(  [domain,] [context,] text [, plural]
CALL = re.compile(r'\b(k?l?x?i18n(?:d)?(?:c)?(?:p)?|ki18nd?c?p?|kli18nd?c?p?)\s*\(\s*')


def parse_call(source, start, name):
    """The literal arguments after a call's opening bracket."""
    args = []
    pos = start
    while len(args) < 4:
        m = re.compile(r'\s*(?:u8)?' + STRING).match(source, pos)
        if not m:
            m2 = re.compile(r'\s*([A-Za-z_][\w.]*)').match(source, pos)
            if not m2:
                break
            args.append(None)
            pos = m2.end()
        else:
            args.append(m.group(1))
            pos = m.end()
        m = re.compile(r'\s*,').match(source, pos)
        if not m:
            break
        pos = m.end()
    has_domain = "d" in name.replace("i18n", "").replace("ki18n", "").replace("kli18n", "")
    has_context = name.rstrip("p").endswith("c")
    i = 0
    domain = None
    if has_domain:
        domain = args[0] if args else None
        i = 1
    context = None
    if has_context:
        context = args[i] if len(args) > i else None
        i += 1
    text = args[i] if len(args) > i else None
    return domain, context, text


def catalogue(path):
    entries = set()
    if not os.path.exists(path):
        return None
    ctx = None
    msgid = None
    mode = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if line.startswith("msgctxt "):
                ctx = line[8:].strip().strip('"')
                mode = "ctx"
            elif line.startswith("msgid "):
                msgid = line[6:].strip()[1:-1]
                mode = "id"
            elif line.startswith('"') and mode == "id":
                msgid += line[1:-1]
            elif line.startswith('"') and mode == "ctx":
                ctx += line[1:-1]
            elif line.startswith("msgid_plural") or line.startswith("msgstr"):
                if msgid is not None and mode == "id":
                    entries.add((ctx, msgid))
                mode = "str"
            elif not line.strip():
                ctx, msgid, mode = None, None, None
    return entries


def main():
    package = sys.argv[1].rstrip("/")
    lang = sys.argv[2] if len(sys.argv) > 2 and not sys.argv[2].startswith("--") else "it"
    as_json = "--json" in sys.argv
    po_dir = os.path.join(package, "po", lang)
    catalogues = {}
    for p in glob.glob(os.path.join(po_dir, "*.po")):
        catalogues[os.path.basename(p)[:-3]] = catalogue(p)
    if not catalogues:
        return
    default = list(catalogues)[0] if len(catalogues) == 1 else None
    missing = []
    seen = set()
    for f in glob.glob(os.path.join(package, "**", "*"), recursive=True):
        if not f.endswith((".cpp", ".h", ".qml")) or "/po/" in f:
            continue
        source = open(f, encoding="utf-8", errors="replace").read()
        for m in CALL.finditer(source):
            domain, context, text = parse_call(source, m.end(), m.group(1))
            if text is None:
                continue
            domain = domain or default
            if domain is None:
                # The application's domain of a package with several: the
                # one named after the directory, else any that has it.
                found = any((context, text) in c for c in catalogues.values() if c)
            else:
                name = domain.replace("@DISTRO_ID@", "@DISTRO_ID@")
                c = catalogues.get(name)
                if c is None:
                    continue
                found = (context, text) in c
            key = (domain, context, text)
            if not found and key not in seen:
                seen.add(key)
                missing.append({"file": os.path.relpath(f, package), "domain": domain, "context": context, "text": text})
    if as_json:
        print(json.dumps(missing, indent=1, ensure_ascii=False))
    else:
        for item in missing:
            print(f'{item["file"]}\t{item["domain"]}\t{item["context"]}\t{item["text"]}')


if __name__ == "__main__":
    main()
