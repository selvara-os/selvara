#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""WCAG contrast of the accent-coloured text of GTK 3 and GTK 4 applications,
Firefox among them: every offered accent, light and dark, at least 4.5:1.

Usage: gtk-contrast.py [REPO_ROOT]
       gtk-contrast.py --themes DIR    (themes installed on a system)

The checked colours are the ones that ship: the theme generator is run as
the package build runs it (tokens from branding.env), and the GTK settings
helper is run for every accent and appearance on a throwaway configuration,
starting from a gtk.css that holds an older block of ours. The grounds below
are stated here, not taken from the generator.

Firefox reads these colours from the GTK 3 theme: LinkText and VisitedText
from the link rules, AccentColor from accent_bg_color, SelectedItem from
theme_selected_bg_color, Highlight from the text selection rule. It reads no
KDE colour scheme. It takes the desktop portal's accent-color instead only
when its theme's name starts with "adw", which happens when its Flatpak
sandbox does not have our theme; so every theme must ship as a Flatpak theme
extension, and that is checked too.

Exits with 1 when a check fails.
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

MINIMUM = 4.5
HELPER_BEGIN = "links begin */"
# What the text is drawn on: GTK's Adwaita views and windows, our own
# surfaces, and the address bar row under the pointer in Firefox (the text
# colour at 17% over the view).
GROUNDS = {
    "light": ("#FFFFFF", "#F6F5F4", "#F2F2F4", "#E9E9EC", "#D4D4D4"),
    "dark": ("#1C1C1E", "#242426", "#2C2C2E", "#2D2D2D", "#353535", "#515151"),
}
# Secondary text is not drawn on a row under the pointer.
SECONDARY_GROUNDS = {name: grounds[:-1] for name, grounds in GROUNDS.items()}
TEXT = ("link_color", "link_visited_color", "visited_link_color", "accent_color",
        "accent_bg_color", "theme_selected_bg_color")
PAIRS = (("accent_fg_color", "accent_bg_color"), ("theme_selected_fg_color", "theme_selected_bg_color"))

failures = 0
checked = 0
lowest = {}


def fail(message):
    global failures
    failures += 1
    print(f"FAIL {message}")


def luminance(colour):
    channels = [int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    linear = [c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def ratio(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def need(label, foreground, ground, key=None):
    global checked
    checked += 1
    value = ratio(foreground, ground)
    if key:
        lowest[key] = min(lowest.get(key, 99.0), value)
    if value < MINIMUM:
        fail(f"{label}: {foreground} on {ground} {value:.2f}:1")


def check_css(label, css, scheme, key):
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.DOTALL)
    colours = dict(re.findall(r"@define-color\s+(\w+)\s+(#[0-9A-Fa-f]{6});", css))
    for name in TEXT + tuple(p[0] for p in PAIRS) + ("selvara_text_secondary",):
        if name not in colours:
            fail(f"{label}: {name} is not defined")
            return
    for name in TEXT:
        for ground in GROUNDS[scheme]:
            need(f"{label}: {name}", colours[name], ground, key)
    for ground in SECONDARY_GROUNDS[scheme]:
        need(f"{label}: secondary text", colours["selvara_text_secondary"], ground)
    for foreground, background in PAIRS:
        need(f"{label}: {foreground} on {background}", colours[foreground], colours[background])
    kinds = set()
    for selectors, body in re.findall(r"([^{};]+)\{([^{}]*)\}", css):
        declarations = dict(re.findall(r"([\w-]+)\s*:\s*([^;]+?)\s*(?:;|$)", body.strip()))
        colour = declarations.get("color")
        if "background-color" in declarations and "selection" in selectors:
            kinds.add("selection")
            need(f"{label}: selected text", colour, declarations["background-color"])
            for ground in GROUNDS[scheme][:-1]:
                need(f"{label}: selection against the page", declarations["background-color"], ground)
        elif "link" in selectors and "*:selected" in selectors:
            kinds.add("selected link")
            need(f"{label}: link in a selection", colour, colours["theme_selected_bg_color"])
        elif "link" in selectors:
            kinds.add("visited" if "*:link:visited" in selectors else "link")
            for ground in GROUNDS[scheme]:
                need(f"{label}: link rule", colour, ground, key)
    for kind in ("selection", "selected link", "visited", "link"):
        if kind not in kinds:
            fail(f"{label}: no rule for the {kind}")


def check_themes(folder, name, accents):
    """The themes in folder; accents maps a theme name without -dark to the
    accent it must be for, or is None to take what is there."""
    themes = sorted(p.name for p in folder.glob(name + "*") if (p / "gtk-3.0" / "gtk.css").is_file())
    if accents is None:
        accents = {theme: None for theme in themes if not theme.endswith("-dark")}
    if not accents:
        fail(f"no themes in {folder}")
    for base, accent in accents.items():
        for scheme, theme in (("light", base), ("dark", base + "-dark")):
            if theme.lower().startswith(("adw", "breeze")):
                fail(f"{theme}: Firefox treats this name as a theme family of its own")
            for file in ("gtk-3.0/gtk.css", "colors-gtk4.css"):
                path = folder / theme / file
                if not path.is_file():
                    fail(f"{theme}: {file} is missing")
                    continue
                css = path.read_text(encoding="utf-8")
                form = "gtk-contained-dark.css" if scheme == "dark" else "gtk-contained.css"
                if file.startswith("gtk-3.0") and form not in css:
                    fail(f"{theme}: does not import Adwaita's {form}")
                found = re.search(r"@define-color selvara_accent_base (#[0-9A-Fa-f]{6});", css)
                if accent and (not found or found.group(1).upper() != accent.upper()):
                    fail(f"{theme}: is not the theme of the accent {accent}")
                key = (found.group(1) if found else base, scheme)
                check_css(f"{theme} {file}", css, scheme, key)


def branding(root):
    values = {}
    for line in (root / "branding.env").read_text(encoding="utf-8").splitlines():
        match = re.match(r'^(\w+)="?([^"]*)"?$', line.strip())
        if match:
            values[match.group(1)] = match.group(2)
    return values


def render(text, values):
    return re.sub(r"@(DISTRO_\w+)@", lambda m: values.get(m.group(1), m.group(0)), text)


def check_repository(root):
    brand = branding(root)
    name, identifier, default = brand["DISTRO_NAME"], brand["DISTRO_ID"], brand["DISTRO_COLOR_ACCENT"]
    tokens = (root / "packages/distro-design/src/Tokens.qml").read_text(encoding="utf-8")
    listed = re.search(r"readonly property var accents: \[(.+)\]", tokens).group(1)
    offered = [render(a.strip().strip('"'), brand).upper() for a in listed.split(",")]
    artwork = root / "packages/distro-artwork"
    rules = (artwork / "debian/rules").read_text(encoding="utf-8")
    if "dh_link $$(cat build/gtk/flatpak.links)" not in rules:
        fail("distro-artwork does not install the Flatpak theme extensions")
    install = (artwork / "debian/@DISTRO_ID@-artwork.install").read_text(encoding="utf-8")
    if "build/gtk/themes/* usr/share/themes/" not in install:
        fail("distro-artwork does not install the GTK themes")

    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        for source, target in ((artwork / "tools/gtk-theme.py", "gtk-theme.py"),
                               (root / "packages/distro-base/gtk/gtk-settings", "gtk-settings")):
            (work / target).write_text(render(source.read_text(encoding="utf-8"), brand), encoding="utf-8")
        subprocess.run([sys.executable, "-I", str(work / "gtk-theme.py"), name, default, str(work / "out")], check=True)
        themes = work / "out" / "themes"

        bases = sorted(p.name for p in themes.iterdir() if not p.name.endswith("-dark"))
        accents = {}
        for base in bases:
            css = (themes / base / "colors-gtk4.css").read_text(encoding="utf-8")
            accents[base] = re.search(r"@define-color selvara_accent_base (#[0-9A-Fa-f]{6});", css).group(1).upper()
        if sorted(accents.values()) != sorted(offered):
            fail(f"themes for {sorted(accents.values())}, but Settings offers {sorted(offered)}")
        check_themes(themes, name, accents)

        links = (work / "out" / "flatpak.links").read_text(encoding="utf-8").split("\n")
        for folder in themes.iterdir():
            for arch in ("x86_64", "aarch64"):
                wanted = (f"usr/share/themes/{folder.name}/gtk-3.0 "
                          f"var/lib/flatpak/extension/org.gtk.Gtk3theme.{folder.name}/{arch}/3.22")
                if wanted not in links:
                    fail(f"{folder.name}: no Flatpak theme extension for {arch}")

        # The helper that keeps the user's settings: the theme it picks and
        # what it leaves in gtk.css.
        stubs = work / "bin"
        stubs.mkdir()
        (stubs / "gsettings").write_text(
            '#!/bin/sh\nif [ "$1" = set ]; then echo "$4" > "$GSETTINGS_RECORD"; else echo "\'Breeze\'"; fi\n')
        (stubs / "gdbus").write_text("#!/bin/sh\nexit 0\n")
        for stub in stubs.iterdir():
            stub.chmod(0o755)
        expected = {accent: base for base, accent in accents.items()}
        for accent in offered:
            for scheme in ("dark", "light"):
                config = work / f"config-{accent[1:]}-{scheme}"
                (config / "gtk-3.0").mkdir(parents=True)
                (config / "gtk-4.0").mkdir()
                channels = ",".join(str(int(accent[i:i + 2], 16)) for i in (1, 3, 5))
                (config / "kdeglobals").write_text(
                    f"[General]\nAccentColor={channels}\nColorScheme={name}{scheme.title()}\n")
                for version in ("gtk-3.0", "gtk-4.0"):
                    (config / version / "gtk.css").write_text(
                        f"@import 'colors.css';\n/* {identifier} links begin */\n"
                        f"@define-color link_color #123456;\n/* {identifier} links end */\n")
                    (config / version / "settings.ini").write_text("[Settings]\ngtk-theme-name=Breeze\n")
                record = config / "gtk-theme"
                environment = {"PATH": f"{stubs}:/usr/bin:/bin", "HOME": str(config), "XDG_CONFIG_HOME": str(config),
                               "XDG_DATA_HOME": str(config / "data"), "GSETTINGS_RECORD": str(record),
                               f"{identifier}_THEMES_DIR": str(themes)}
                subprocess.run([sys.executable, "-I", str(work / "gtk-settings")], env=environment, check=True)
                label = f"gtk-settings, {accent} {scheme}"
                theme = expected.get(accent, "") + ("-dark" if scheme == "dark" else "")
                chosen = record.read_text().strip() if record.is_file() else ""
                if chosen != theme:
                    fail(f"{label}: GSettings theme {chosen!r}, not {theme!r}")
                for version in ("gtk-3.0", "gtk-4.0"):
                    if f"gtk-theme-name={theme}\n" not in (config / version / "settings.ini").read_text():
                        fail(f"{label}: {version}/settings.ini does not name {theme}")
                if "@define-color" in (config / "gtk-3.0/gtk.css").read_text():
                    fail(f"{label}: gtk-3.0/gtk.css still overrides the theme's colours")
                css = (config / "gtk-4.0/gtk.css").read_text()
                if "#123456" in css or css.count(HELPER_BEGIN) != 1:
                    fail(f"{label}: the old block in gtk-4.0/gtk.css was not replaced")
                found = re.search(r"@define-color selvara_accent_base (#[0-9A-Fa-f]{6});", css)
                if not found or found.group(1).upper() != accent:
                    fail(f"{label}: gtk-4.0/gtk.css has the colours of another accent")
                check_css(f"{label}: gtk-4.0/gtk.css", css, scheme, (accent, scheme))


def main():
    if len(sys.argv) > 2 and sys.argv[1] == "--themes":
        folder = Path(sys.argv[2])
        defaults = sorted(p.name[:-len("-dark")] for p in folder.glob("*-dark"))
        check_themes(folder, os.path.commonprefix(defaults).rstrip("-"), None)
    else:
        root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(__file__).resolve().parents[2]
        check_repository(root)
    for (accent, scheme), value in sorted(lowest.items()):
        print(f"{'ok  ' if value >= MINIMUM else 'FAIL'} {scheme:5} accent {accent}: accent-coloured text at least {value:.2f}:1")
    print(f"{checked} pairs checked, {failures} failures")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
