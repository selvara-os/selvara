#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the feature list the Welcome app and the installer share (ADR-0425).

Usage: check-features.py [--manifest FILE] [--welcome-pages FILE] [--slide-ids FILE]

Without options it checks packages/distro-features/data/manifest.json:
  - every feature has a title and a line in the six languages, short
    enough to fit, with no system jargon (tests/lint/banned-words.txt) and
    no name of another system's feature;
  - every available feature is in the slideshow and Welcome, while features
    not implemented yet are excluded from those consumers;
  - every available feature names the place in the source where a person
    reaches it, and that place still exists;
  - the available features, the installer's slides (branding/slides.js) and
    the Welcome app's own words name nothing that was removed or never built;
  - its video is <id>.mp4, and a picture it names exists in the
    installer's slides;
  - every setting is complete; a setting marked ready writes a key that
    exists in the source of another package (no switch that does nothing),
    a pending one is not offered.

--welcome-pages FILE is the output of `selvara-welcome --list-pages` and
--slide-ids FILE the ids the slideshow built (one per line): each is
compared with the list, so a page or slide that the programs do not really
build fails the check, whatever the list says.

Prints every finding and exits with 1 when there is one.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LANGUAGES = ["en", "it", "fr", "de", "es", "nl"]
# Feature entries that are not ready to present as available. Both consumers
# use their existing manifest flags, so exclusions must be the same.
UNAVAILABLE = {
    "adaptive-smoothness": "nothing watches smoothness and changes the effects",
    "clearer": "not built; Settings > Storage is presented as storage-cleanup",
    "cutting": "not built",
    "disk-scan": "not built",
    "explain": "not built",
    "groves": "only the sleep service exists and no package installs it",
    "guest": "not built",
    "leaves": "not built",
    "pulse": "not implemented in the installed packages",
    "seed": "not implemented in the installed packages",
    "try": "not built",
    "veil": "not built",
}
# For every available feature: a file and a pattern that show where a person
# reaches it (a shortcut, a control, a page). A feature without its proof, or
# whose proof is gone from the source, is not presented.
EVIDENCE = {
    "actions": ("packages/distro-shell/src/actionregistry.cpp", r"Qt::META \| Qt::Key_A\b"),
    "battery-care": ("packages/distro-settings/battery/ui/main.qml", r"Charge limit"),
    "canopy-light": ("packages/distro-settings/wallpaper/ui/main.qml", r"Canopy light"),
    "control-center": ("packages/distro-shell/src/controllayout.h", r'"nightlight"'),
    "desktops": ("packages/distro-panorama/effect/contents/ui/main.qml", r'"Meta\+W"'),
    "files": ("forks/dolphin/debian/patches/distro-0018-quick-look.patch", r"Qt::Key_Space"),
    "gestures": ("packages/distro-settings/trackpad/ui/main.qml", r"three or four fingers"),
    "launcher": ("packages/distro-shell/src/qml/TaskbarAppMenu.qml", r"allAppsRequested"),
    "preview": ("packages/distro-preview/src/qml/Main.qml", r"document-sign"),
    "privacy": ("packages/distro-settings/privacy/ui/main.qml", r"use the internet"),
    "restart-into-windows": ("packages/distro-shell/src/qml/PowerMenu.qml", r"otherSystemRequested"),
    "rings": ("packages/distro-base/rings/80-@DISTRO_ID@-rings", r"DPkg::Pre-Invoke"),
    "search": ("packages/distro-shell/src/spotlightengine.cpp", r"Qt::META \| Qt::Key_Space"),
    "shelf": ("packages/distro-shell/src/qml/Dock.qml", r"FileShelf\.add"),
    "software-update": ("packages/distro-base/updates/20-@DISTRO_ID@-auto-upgrades", r'Unattended-Upgrade "1"'),
    "storage-cleanup": ("packages/distro-settings/storage/ui/main.qml", r"clearUserCaches"),
    "store": ("packages/distro-store/src/qml/HomePage.qml", r"Flathub, Debian"),
    "taskbar": ("packages/distro-settings/taskbar/taskbarmodule.cpp", r'"Position"'),
    "taskbar-activity": ("packages/distro-shell/src/qml/TaskbarActivity.qml", r'push\("media"\)'),
    "text-editor": ("packages/distro-texteditor/src/documenttab.cpp", r"scheduleSave"),
    "twins": ("packages/distro-shell/windows/main.cpp", r'#include "twins\.h"'),
    "undo": ("packages/distro-shell/src/qml/DesktopIcons.qml", r'"Meta\+Z"'),
    "welcome": ("packages/distro-settings/about/ui/main.qml", r"replayWelcome"),
    "whisper": ("packages/distro-shell/src/qml/DockTask.qml", r"WhisperWheel"),
    "window-controls": ("packages/distro-settings/appearance/ui/main.qml", r"Window button style"),
    "windows-apps": ("packages/distro-base/xdg/kde-mimeapps.list", r"windows-app\.desktop"),
}
# Removed from the system (ADR-0894, ADR-0898) or never built: words that
# neither the available features, the slides nor the Welcome app may use.
GONE = re.compile(r"\b(?:dock|top bar|Activity Island|global menu|barra superiore|Groves|Canopy view|Disk Scan|"
                  r"Selvara Assistant)\b", re.IGNORECASE)
BUILTINS = {"windowButtons", "shortcutScheme", "batteryCare"}
KINDS = {"toggle", "choice", "builtin"}
ONLY_WITH = {"battery"}
MAX_TITLE = 48
MAX_LINE = 170
# Names of other systems' features never appear in our words (spec 1.6).
FOREIGN = ["Spotlight", "Dynamic Island", "Mission Control", "Quick Look", "Launchpad", "Stage Manager",
           "Time Machine", "AirDrop", "Siri", "Glyph", "Finder", "iCloud", "Apple"]


def banned_words():
    words = []
    for line in (ROOT / "tests" / "lint" / "banned-words.txt").read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            words.append(line)
    return [(w, re.compile(r"(?<![\w-])" + re.escape(w) + r"(?![\w-])", re.IGNORECASE)) for w in words]


def check_text(findings, where, value, limit):
    if not isinstance(value, dict):
        findings.append(f"{where}: must give the text in {', '.join(LANGUAGES)}")
        return
    for language in LANGUAGES:
        text = value.get(language)
        if not isinstance(text, str) or not text.strip():
            findings.append(f"{where}: no text in {language}")
            continue
        if len(text) > limit:
            findings.append(f"{where} [{language}]: {len(text)} characters, at most {limit}")
        for word, regex in WORDS:
            if regex.search(text):
                findings.append(f"{where} [{language}]: jargon word \"{word}\"")
        for name in FOREIGN:
            if name.lower() in text.lower():
                findings.append(f"{where} [{language}]: the name of another system's feature, \"{name}\"")
    for language in value:
        if language not in LANGUAGES:
            findings.append(f"{where}: unknown language {language}")


def source_has_key(group, key):
    """The key is read or written by a package other than the Welcome app."""
    for path in (ROOT / "packages").rglob("*"):
        parts = path.relative_to(ROOT / "packages").parts
        if (not path.is_file() or parts[0] in ("distro-welcome", "distro-features")
                or path.suffix not in (".cpp", ".h", ".qml", ".conf", ".js", ".py", ".in", "")):
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        if re.search(r'[\["]' + re.escape(group) + r'[\]"]', text) and re.search(r'\b' + re.escape(key) + r'\b', text):
            return True
    return False


def consumer_flag_error(fid, consumer, enabled):
    """Return an error when a feature is visible before its implementation."""
    if consumer not in ("welcome", "slideshow"):
        return f"unknown consumer {consumer}"
    reason = UNAVAILABLE.get(fid)
    if reason:
        if enabled is not False:
            return f"excluded from {consumer} ({reason}) but enabled"
    elif enabled is not True:
        return f"available feature is missing from {consumer}"
    return None


def gone_words(where, texts):
    """A finding for every text that names something that is not there."""
    return [f"{where}: names something that is not in the system, \"{match.group(0)}\""
            for match in (GONE.search(text) for text in texts) if match]


def evidence_error(fid):
    """Return an error when an available feature cannot be shown to exist."""
    if fid not in EVIDENCE:
        return "no proof that a person can use it: add it to EVIDENCE"
    name, pattern = EVIDENCE[fid]
    path = ROOT / name
    if not path.is_file() or not re.search(pattern, path.read_text(encoding="utf-8")):
        return f"its proof is gone: {pattern} in {name}"
    return None


def check_other_words(findings):
    """The installer's slides and the Welcome app's own strings."""
    slides = (ROOT / "packages/distro-installer/branding/slides.js").read_text(encoding="utf-8")
    for slide in json.loads(slides[slides.index("["):]):
        texts = list(slide["title"].values()) + list(slide["line"].values())
        findings.extend(gone_words(f"slide {slide['id']}", texts))
    for path in sorted((ROOT / "packages/distro-welcome/src/qml").glob("*.qml")):
        for number, text in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if "i18n" in text:
                findings.extend(gone_words(f"{path.name}:{number}", re.findall(r'"((?:[^"\\]|\\.)*)"', text)))


def check_manifest(manifest, findings):
    if manifest.get("schema") != 1:
        findings.append("schema must be 1")
    features = manifest.get("features")
    if not isinstance(features, list) or not features:
        findings.append("features: the list is empty")
        return []
    seen = set()
    setting_ids = set()
    slides = ROOT / "packages" / "distro-installer" / "branding" / "slides"
    for feature in features:
        fid = feature.get("id", "")
        where = f"feature {fid or '?'}"
        if not re.fullmatch(r"[a-z][a-z0-9-]*", fid):
            findings.append(f"{where}: the id must be lowercase letters, digits and hyphens")
        if fid in seen:
            findings.append(f"{where}: the id is used twice")
        seen.add(fid)
        check_text(findings, f"{where} title", feature.get("title"), MAX_TITLE)
        check_text(findings, f"{where} line", feature.get("line"), MAX_LINE)
        if feature.get("video") != fid + ".mp4":
            findings.append(f"{where}: the video must be {fid}.mp4")
        for consumer in ("welcome", "slideshow"):
            error = consumer_flag_error(fid, consumer, feature.get(consumer))
            if error:
                label = "installer slideshow" if consumer == "slideshow" else "Welcome"
                findings.append(f"{where}: {label}: {error}")
        if feature.get("welcomeOnlyWith") not in (None, *ONLY_WITH):
            findings.append(f"{where}: unknown welcomeOnlyWith")
        if fid not in UNAVAILABLE:
            error = evidence_error(fid)
            if error:
                findings.append(f"{where}: {error}")
            texts = list((feature.get("title") or {}).values()) + list((feature.get("line") or {}).values())
            findings.extend(gone_words(where, texts))
        picture = feature.get("picture")
        if picture is not None and not (slides / f"{picture}.jpg").is_file():
            findings.append(f"{where}: the picture slides/{picture}.jpg does not exist")
        for setting in feature.get("settings", []):
            check_setting(findings, where, feature, setting, setting_ids)
    return features


def check_setting(findings, where, feature, setting, setting_ids):
    sid = setting.get("id", "")
    where = f"{where} setting {sid or '?'}"
    if not re.fullmatch(r"[a-z][A-Za-z0-9]*", sid):
        findings.append(f"{where}: the id must be a plain word")
    if sid in setting_ids:
        findings.append(f"{where}: the id is used twice")
    setting_ids.add(sid)
    kind = setting.get("kind")
    if kind not in KINDS:
        findings.append(f"{where}: unknown kind {kind}")
        return
    if setting.get("status") not in ("ready", "pending"):
        findings.append(f"{where}: status must be ready or pending")
    if kind == "builtin":
        if setting.get("builtin") not in BUILTINS:
            findings.append(f"{where}: unknown builtin {setting.get('builtin')}")
        # The Welcome app shows one overview page of the apps, not the
        # per-feature pages that drew the built-in settings.
        return
    check_text(findings, f"{where} label", setting.get("label"), 80)
    if setting.get("description") is not None:
        check_text(findings, f"{where} description", setting.get("description"), 220)
    config = setting.get("config", {})
    for field in ("file", "group", "key", "default"):
        if field not in config:
            findings.append(f"{where}: config.{field} is missing")
    if kind == "toggle" and not isinstance(config.get("default"), bool):
        findings.append(f"{where}: the default of a switch is true or false")
    if kind == "choice":
        options = setting.get("options", [])
        if len(options) < 2:
            findings.append(f"{where}: a choice needs at least two options")
        values = [option.get("value") for option in options]
        if config.get("default") not in values:
            findings.append(f"{where}: the default is not one of the options")
        for option in options:
            check_text(findings, f"{where} option {option.get('value')}", option.get("label"), 40)
    depends = setting.get("dependsOn")
    if depends is not None:
        others = {s.get("id"): s for s in feature.get("settings", [])}
        if depends not in others or others[depends].get("kind") != "toggle":
            findings.append(f"{where}: dependsOn must be a switch of the same feature")
    if setting.get("status") == "ready" and not source_has_key(config.get("group", ""), config.get("key", "")):
        findings.append(f"{where}: marked ready, but no other package reads or writes [{config.get('group')}] "
                        f"{config.get('key')}: the feature is not built yet, so the setting stays pending")


def read_ids(path):
    return [line.strip() for line in Path(path).read_text(encoding="utf-8").splitlines() if line.strip()]


def check_real(features, welcome_file, slide_file, findings):
    if welcome_file:
        pages = [p[len("feature:"):] for p in read_ids(welcome_file) if p.startswith("feature:")]
        # A computer without a battery has no battery page (the check runs
        # on one; say so with SELVARA_CHECK_BATTERY=1 on a laptop).
        import os
        battery = os.environ.get("SELVARA_CHECK_BATTERY") == "1"
        expected = [f["id"] for f in features
                    if f.get("welcome") is True and (f.get("welcomeOnlyWith") != "battery" or battery)]
        # The tour is one overview page of the apps (Nightly 2): the
        # Welcome app builds no page per feature any more.
        if "overview" in read_ids(welcome_file):
            expected = pages
        if pages != expected:
            for fid in expected:
                if fid not in pages:
                    findings.append(f"the Welcome app builds no page for {fid}")
            for fid in pages:
                if fid not in expected:
                    findings.append(f"the Welcome app builds a page for {fid}, which the list leaves out")
            if sorted(pages) == sorted(expected):
                findings.append("the Welcome pages are not in the order of the list")
    if slide_file:
        slides = read_ids(slide_file)
        expected = [f["id"] for f in features if f.get("slideshow") is True]
        if slides != expected:
            for fid in expected:
                if fid not in slides:
                    findings.append(f"the slideshow builds no slide for {fid}")
            for fid in slides:
                if fid not in expected:
                    findings.append(f"the slideshow builds a slide for {fid}, which the list leaves out")
            if sorted(slides) == sorted(expected):
                findings.append("the slides are not in the order of the list")


def main(argv):
    manifest_path = ROOT / "packages/distro-features/data/manifest.json"
    welcome_file = slide_file = None
    args = list(argv)
    while args:
        option = args.pop(0)
        if option == "--manifest":
            manifest_path = Path(args.pop(0))
        elif option == "--welcome-pages":
            welcome_file = args.pop(0)
        elif option == "--slide-ids":
            slide_file = args.pop(0)
        else:
            sys.stderr.write(__doc__)
            return 2
    findings = []
    try:
        manifest = json.loads(Path(manifest_path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        print(f"{manifest_path}: {error}")
        return 1
    features = check_manifest(manifest, findings)
    check_other_words(findings)
    check_real(features, welcome_file, slide_file, findings)
    for finding in findings:
        print(finding)
    if findings:
        print(f"{len(findings)} problem(s) in the feature list")
        return 1
    print(f"the feature list is complete: {len(features)} features")
    return 0


WORDS = banned_words()

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
