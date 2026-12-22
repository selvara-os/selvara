#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Release notes of one release: one JSON source file, two readers.

The file (packages/distro-base/release-notes/current.json) is shipped in the
base package and shown by the "What's new" screen of the Welcome app. The
same file produces the Discord announcement, so the two never disagree.

Usage:
  release-notes.py check FILE      validate the structure, exit 1 if broken
  release-notes.py discord FILE    print the announcement (two messages)
  release-notes.py pot FILE        print a gettext template of every string
  release-notes.py release FILE LABEL KIND [PO...]
                                   print the release.json of the update site
                                   (Nightly 3 Block 0 item 7): LABEL as
                                   os-release VERSION ("Canopy Beta 1 Nightly
                                   2.2.1"), KIND "update" or "quickfix", the
                                   short notes in English and in the language
                                   of every PO file (named <lang>.po). The notes
                                   come from FILE only when its title names
                                   LABEL; otherwise they are left out.
"""
import json
import sys


def load(path):
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
    problems = []

    def need(condition, text):
        if not condition:
            problems.append(text)

    need(data.get("schema") == 1, "schema must be 1")
    for key in ("title", "date", "summary"):
        need(isinstance(data.get(key), str) and data[key], f"{key} must be a non-empty string")
    for card in data.get("new", []):
        need(all(isinstance(card.get(k), str) and card[k] for k in ("icon", "title", "text")),
             f"a card needs icon, title and text: {card}")
    need(isinstance(data.get("new"), list) and data["new"], "new must be a non-empty list")
    for group in data.get("fixed", []):
        need(isinstance(group.get("group"), str) and isinstance(group.get("items"), list),
             f"a fixed group needs group and items: {group}")
    if problems:
        raise SystemExit("\n".join(f"{path}: {p}" for p in problems))
    return data


def bullets(items):
    return [f"- {item}" for item in items]


def discord(data):
    first = [f"**{data['title']}** (1/2)", "", data["summary"], "", "**Fixed**"]
    for group in data.get("fixed", []):
        first.append(group["group"])
        first += bullets(group["items"])
    first += ["", "**New**"]
    first += bullets(f"{c['title']}: {c['text']}" for c in data["new"])
    extra = data.get("discord", {})
    second = [f"**{data['title']}** (2/2)", ""]
    if extra.get("how_to_update"):
        second += ["**How to update**"] + extra["how_to_update"] + [""]
    if extra.get("if_something_breaks"):
        second += ["**If something breaks**"] + extra["if_something_breaks"] + [""]
    if extra.get("known_issues"):
        second += ["**Known issues**"] + bullets(extra["known_issues"]) + [""]
    if extra.get("please_test"):
        second += ["**Please test**"] + bullets(extra["please_test"]) + [""]
    if extra.get("sending_logs"):
        second += ["**Sending logs**", extra["sending_logs"]]
    return "### Message 1\n\n" + "\n".join(first) + "\n\n### Message 2\n\n" + "\n".join(second).rstrip() + "\n"


def strings(data):
    """Every string the screen translates, in file order."""
    out = [data["title"], data["summary"]]
    for card in data["new"]:
        out += [card["title"], card["text"]]
    for group in data.get("fixed", []):
        out.append(group["group"])
        out += group["items"]
    seen = []
    for text in out:
        if text not in seen:
            seen.append(text)
    return seen


def quote(text):
    return json.dumps(text, ensure_ascii=False)


def pot(data):
    lines = ['msgid ""', 'msgstr ""', '"Content-Type: text/plain; charset=UTF-8\\n"', ""]
    for text in strings(data):
        lines += [f"msgid {quote(text)}", 'msgstr ""', ""]
    return "\n".join(lines)


def unquote_po(text):
    return json.loads(text)


def po_messages(path):
    """msgid -> msgstr of a PO file, plain (no plural or context) entries."""
    messages = {}
    current = None
    msgid = msgstr = None
    with open(path, encoding="utf-8") as handle:
        for raw in handle:
            line = raw.strip()
            if line.startswith("msgid "):
                if msgid is not None and msgstr:
                    messages[msgid] = msgstr
                msgid, msgstr, current = unquote_po(line[6:]), None, "id"
            elif line.startswith("msgstr "):
                msgstr, current = unquote_po(line[7:]), "str"
            elif line.startswith('"') and current == "id":
                msgid += unquote_po(line)
            elif line.startswith('"') and current == "str":
                msgstr += unquote_po(line)
            elif not line:
                current = None
    if msgid is not None and msgstr:
        messages[msgid] = msgstr
    return messages


def release(data, label, kind, po_files):
    if kind not in ("update", "quickfix"):
        raise SystemExit(f"kind must be update or quickfix, not {kind!r}")
    out = {"schema": 1, "label": label, "kind": kind, "notes": {}}
    if data["title"].endswith(" " + label):
        out["date"] = data["date"]
        out["notes"]["en"] = data["summary"]
        for path in po_files:
            lang = path.rsplit("/", 1)[-1].removesuffix(".po")
            text = po_messages(path).get(data["summary"])
            if text:
                out["notes"][lang] = text
    else:
        print(f"release-notes.py: the notes are for {data['title']!r}, not {label!r}: left out",
              file=sys.stderr)
    return json.dumps(out, ensure_ascii=False, indent=1) + "\n"


def main(argv):
    if len(argv) >= 5 and argv[1] == "release":
        sys.stdout.write(release(load(argv[2]), argv[3], argv[4], argv[5:]))
        return 0
    if len(argv) != 3 or argv[1] not in ("check", "discord", "pot"):
        print(__doc__, file=sys.stderr)
        return 2
    data = load(argv[2])
    if argv[1] == "discord":
        sys.stdout.write(discord(data))
    elif argv[1] == "pot":
        sys.stdout.write(pot(data))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
