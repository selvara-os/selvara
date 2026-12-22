#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks that no interface string uses system jargon (ADR-0171).

Usage: strings.py [REPO_ROOT]

Collects the strings a user can read in our own components: i18n calls in
QML and C++ (i18n, i18nc, i18nd, i18ndc, i18np, i18ncp, kli18n, kli18nc and
their xi18n forms), the English and Italian pairs of the login screen
(root.tr), the Italian translations (msgstr) of our .po files, Name,
GenericName and Comment of our .desktop files (and the actions' Name and
TargetName), Name and Description of our
settings modules, the names in app-names, the installer's i18n.js, the feature list's texts and the
texts of its module configurations, and the lines our patches add to
forked applications (forks/*/debian/patches/distro-*.patch). Search keywords are left out
on purpose: they help people find things by the words they know.

Each string is checked against tests/lint/banned-words.txt (whole words,
case ignored); tests/lint/string-exceptions.txt lists the justified
exceptions. Prints every finding and fails when there is one.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parents[2])
LINT = ROOT / "tests" / "lint"
SOURCES = [ROOT / "packages", ROOT / "forks"]
# AssistantWindow.qml and po-assistant belong to the deferred Assistant, which no
# release builds (BUILD_ASSISTANT, ADR-0894): checked again when it comes back.
SKIP_PARTS = {"debian", "upstream", "build", "obj-x86_64-linux-gnu", "po-assistant", "AssistantWindow.qml"}

STRING = r'"((?:[^"\\]|\\.)*)"'
CALLS = [
    # (regex, index of the user-visible groups)
    (re.compile(r'\bk?x?i18n\s*\(\s*' + STRING), (1,)),
    (re.compile(r'\bk?x?i18nc\s*\(\s*' + STRING + r'\s*,\s*' + STRING), (2,)),
    (re.compile(r'\bk?x?i18nd\s*\(\s*' + STRING + r'\s*,\s*' + STRING), (2,)),
    (re.compile(r'\bk?x?i18ndc\s*\(\s*[^,]+,\s*' + STRING + r'\s*,\s*' + STRING), (2,)),
    (re.compile(r'\bk?x?i18np\s*\(\s*' + STRING + r'\s*,\s*' + STRING), (1, 2)),
    (re.compile(r'\bk?x?i18ncp\s*\(\s*' + STRING + r'\s*,\s*' + STRING + r'\s*,\s*' + STRING), (2, 3)),
    (re.compile(r'\b(?:root\.)?tr\s*\(\s*' + STRING + r'\s*,\s*' + STRING + r'\s*\)'), (1, 2)),
]


def banned_words():
    words = []
    for line in (LINT / "banned-words.txt").read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            words.append(line)
    return [(w, re.compile(r"(?<![\w-])" + re.escape(w) + r"(?![\w-])", re.IGNORECASE)) for w in words]


def exceptions():
    allowed = set()
    for line in (LINT / "string-exceptions.txt").read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.startswith("#") and "\t" in line:
            path, text = line.split("\t", 1)
            allowed.add((path.strip(), text))
    return allowed


def files(*suffixes):
    for base in SOURCES:
        for path in base.rglob("*"):
            if path.is_file() and path.suffix in suffixes and not (SKIP_PARTS & set(path.relative_to(base).parts)):
                yield path


def collect():
    """Yields (path, line number, text) for every interface string."""
    for path in files(".qml", ".cpp", ".h"):
        text = path.read_text(encoding="utf-8", errors="replace")
        for regex, groups in CALLS:
            for match in regex.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                for group in groups:
                    yield path, line, match.group(group)
    for path in files(".po"):
        text = path.read_text(encoding="utf-8")
        for match in re.finditer(r'^msgstr\s+' + STRING, text, re.M):
            if match.group(1):
                yield path, text.count("\n", 0, match.start()) + 1, match.group(1)
    # (the actions of the Actions menu, ADR-0461, are .action files)
    for path in list(files(".desktop", ".action")) + [p for p in (ROOT / "packages").rglob("app-names")]:
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            match = re.match(r'^(Name|GenericName|Comment|FullName|TargetName)(\[[^\]]+\])?=(.*)$', line)
            if match:
                yield path, number, match.group(3)
    # The lines our patch series add to forked applications.
    for path in sorted((ROOT / "forks").glob("*/debian/patches/distro-*.patch")):
        added = []
        for line in path.read_text(encoding="utf-8").splitlines():
            if line.startswith("+") and not line.startswith("+++"):
                added.append(line[1:])
            else:
                added.append("")
        text = "\n".join(added)
        for regex, groups in CALLS:
            for match in regex.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                for group in groups:
                    yield path, line, match.group(group)
        for number, line in enumerate(added, 1):
            match = re.match(r'^(Name|GenericName|Comment)(\[[^\]]+\])?=(.*)$', line)
            if match:
                yield path, number, match.group(3)
    # The installer's own pages: one dictionary of the six languages
    # (ADR-0257), and the texts its Calamares modules read from their
    # configuration (`key[lang]: "..."`, ADR-0410).
    for path in files(".js"):
        if path.name != "i18n.js":
            continue
        text = path.read_text(encoding="utf-8")
        for match in re.finditer(r'\b(?:en|it|fr|de|es|nl):\s*' + STRING, text):
            yield path, text.count("\n", 0, match.start()) + 1, match.group(1)
    for path in (ROOT / "packages").glob("distro-installer/calamares/modules/*.conf"):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            match = re.match(r'^\s*(?:step|title|text|label|noStartTitle|noStartText|description)(?:\[[a-z_A-Z]+\])?:\s*"(.*)"\s*$', line)
            if match:
                yield path, number, match.group(1)
    for path in files(".json"):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (ValueError, UnicodeDecodeError):
            continue
        # The feature list the Welcome app and the installer share: every
        # text of every feature in the six languages (ADR-0425).
        if isinstance(data, dict) and isinstance(data.get("features"), list):
            for texts in feature_texts(data):
                for value in texts.values():
                    yield path, 0, value
        plugin = data.get("KPlugin") if isinstance(data, dict) else None
        if isinstance(plugin, dict):
            for key, value in plugin.items():
                if (key.startswith("Name") or key.startswith("Description")) and isinstance(value, str):
                    yield path, 0, value


def feature_texts(manifest):
    """The language dictionaries (title, line, labels, options) of the feature list."""
    for feature in manifest["features"]:
        for key in ("title", "line"):
            if isinstance(feature.get(key), dict):
                yield feature[key]
        for setting in feature.get("settings", []):
            for key in ("label", "description"):
                if isinstance(setting.get(key), dict):
                    yield setting[key]
            for option in setting.get("options", []):
                if isinstance(option.get("label"), dict):
                    yield option["label"]


def main():
    words = banned_words()
    allowed = exceptions()
    findings = 0
    for path, line, text in collect():
        relative = str(path.relative_to(ROOT))
        if (relative, text) in allowed:
            continue
        for word, regex in words:
            # A placeholder such as @DISTRO_NAME@ or %1 is not a word.
            if regex.search(re.sub(r"@[A-Z_]+@|%\d", " ", text)):
                print(f"{relative}:{line}: \"{word}\" in: {text}")
                findings += 1
                break
    print(f"{findings} interface string(s) with jargon" if findings else "no jargon in interface strings")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
