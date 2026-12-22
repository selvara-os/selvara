#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The Terminal's settings (kitty, ADR-0942; first the Alacritty file of ADR-0453).

Usage: check-terminal.py

Puts the real files of packages/distro-base/kitty in a folder
(terminal_stage.py), then has kitty itself read them, as kitty does at its
start (kitty +runpy with kitty.config.load_config): no setting may be unknown
or invalid, in any of the situations below, and what the person chose must
arrive as the right value: the light and dark colours with enough contrast,
the accent, the glass (and its absence with Reduce transparency and at the
animation level Minimal), the shortcuts of both schemes. The start script
and the launcher entry are run and read for real.

kitty is taken from $KITTY, else from PATH. Without it the check says so and
passes nothing (exit 77), so that a missing program is never taken for a
pass.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import terminal_stage  # noqa: E402

root = Path(__file__).resolve().parents[2]
base = root / "packages/distro-base"
failures = []


def check(ok, text):
    print(("ok   " if ok else "FAIL ") + text)
    if not ok:
        failures.append(text)


def luminance(rgb):
    def channel(value):
        value /= 255
        return value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4

    r, g, b = (channel(v) for v in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def rgb(text):
    return tuple(int(text[i : i + 2], 16) for i in (1, 3, 5))


kitty = os.environ.get("KITTY") or shutil.which("kitty")
if not kitty:
    print("SKIP no kitty: set KITTY to a kitty 0.41 binary")
    sys.exit(77)

# Run inside kitty's own interpreter: it holds the module that reads the file.
READER = r"""
import json, sys
from kitty.config import load_config
bad = []
o = load_config(sys.argv[1], accumulate_bad_lines=bad)
keys = {}
for key, defs in o.keyboard_modes[""].keymap.items():
    keys[f"{key.mods}:{key.key}"] = defs[-1].definition
def colour(c):
    return "#%02x%02x%02x" % (c.red, c.green, c.blue)
print(json.dumps({
    "bad": [f"{b.line}: {b.exception}" for b in bad],
    "keys": keys,
    "background": colour(o.background), "foreground": colour(o.foreground),
    "cursor": colour(o.cursor), "selection_background": colour(o.selection_background),
    "selection_foreground": colour(o.selection_foreground), "active_tab_background": colour(o.active_tab_background),
    "active_tab_foreground": colour(o.active_tab_foreground), "active_border_color": colour(o.active_border_color),
    "colours": [colour(getattr(o, f"color{i}")) for i in range(16)],
    "opacity": o.background_opacity, "blur": o.background_blur,
    "font_family": str(o.font_family), "padding": list(o.window_padding_width),
    "update_check": o.update_check_interval, "trail": o.cursor_trail, "layouts": list(o.enabled_layouts),
    "shell_integration": sorted(o.shell_integration), "term": o.term, "remote": o.allow_remote_control,
    "min_tabs": o.tab_bar_min_tabs, "tab_style": o.tab_bar_style, "scrollback": o.scrollback_lines,
    "confirm": o.confirm_os_window_close, "notify": [o.notify_on_cmd_finish.when, o.notify_on_cmd_finish.duration],
}))
"""

with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    stage = tmp / "stage"
    config = terminal_stage.stage(stage)
    ident = terminal_stage.branding()["DISTRO_ID"]
    brand_accent = rgb(terminal_stage.branding()["DISTRO_COLOR_ACCENT"])

    def load(files=None):
        """What kitty makes of the files, in a home with the given settings."""
        home = tmp / "home"
        if home.exists():
            shutil.rmtree(home)
        (home / "config").mkdir(parents=True)
        for name, text in (files or {}).items():
            (home / "config" / name).write_text(text, encoding="utf-8")
        env = {"PATH": os.environ["PATH"], "HOME": str(home), "XDG_CONFIG_HOME": str(home / "config")}
        result = subprocess.run([kitty, "+runpy", f"import sys; sys.argv=['x', {str(config)!r}]; exec({READER!r})"],
                                env=env, capture_output=True, text=True, timeout=60)
        if result.returncode != 0:
            print(result.stdout, result.stderr)
            raise SystemExit("kitty could not read the files")
        return json.loads(result.stdout.strip().splitlines()[-1]), result.stderr

    def key(opts, mods, char):
        return opts["keys"].get(f"{mods}:{ord(char)}")

    CTRL, CTRL_SHIFT = 4, 5
    dark, stderr = load()
    check(dark["bad"] == [] and "ignoring" not in stderr.lower(), f"the default files have no unknown or invalid setting {dark['bad']} {stderr.strip()}")
    check(dark["background"] == "#1c1c1e" and dark["foreground"] == "#f2f2f2", "default: the dark colours of the design tokens")
    check(dark["opacity"] < 1.0 and dark["blur"] > 0, f"default: the glass (opacity {dark['opacity']}, blur {dark['blur']})")
    check(rgb(dark["cursor"]) == brand_accent, f"default: the cursor takes the brand accent ({dark['cursor']})")
    check(contrast(rgb(dark["active_tab_foreground"]), rgb(dark["active_tab_background"])) >= 4.5, "default: the active tab's text is readable on the accent")
    check(contrast(rgb(dark["selection_foreground"]), rgb(dark["selection_background"])) >= 4.5, "default: selected text is readable")
    check(key(dark, CTRL_SHIFT, "c") == "copy_to_clipboard" and key(dark, CTRL, "c") is None, "Linux scheme: copy is Ctrl+Shift+C and Ctrl+C stays interrupt")
    check(key(dark, CTRL_SHIFT, "t") == "new_tab_with_cwd", "Linux scheme: Ctrl+Shift+T opens a tab in the same folder")
    check(key(dark, CTRL_SHIFT, "d") == "launch --location=vsplit --cwd=current", "Linux scheme: Ctrl+Shift+D splits in the same folder")
    check(dark["font_family"].startswith("Geist Mono") or "Geist Mono" in dark["font_family"], f"font is the project's mono font ({dark['font_family']})")
    check(dark["padding"] and min(dark["padding"]) >= 8, f"window padding {dark['padding']}")
    check(dark["update_check"] == 0, "no check for a newer version (nothing goes to the network)")
    check(dark["remote"] == "no", "remote control is off")
    check(dark["trail"] > 0, "the cursor has its trail")
    check("splits" in " ".join(dark["layouts"]), f"splits layout is on {dark['layouts']}")
    check("enabled" in dark["shell_integration"], f"shell integration is on {dark['shell_integration']}")
    check(dark["min_tabs"] == 2, "the tab bar shows only with more than one tab")
    check(dark["term"] == "xterm-256color", "the terminal type is the common one, known by every computer reached with ssh")
    check(dark["notify"][0] == "unfocused", f"long commands announce themselves when the window is in the background {dark['notify']}")

    light, _ = load({"kdeglobals": "[General]\nColorScheme=" + terminal_stage.branding()["DISTRO_NAME"] + "Light\nAccentColor=61,174,233\n"})
    check(light["bad"] == [], f"light: no unknown or invalid setting {light['bad']}")
    check(light["background"] == "#ffffff" and light["foreground"] == "#1c1c1e", "light: the light colours of the design tokens")
    check(light["active_tab_background"] == "#3daee9", f"light: the accent of kdeglobals is used ({light['active_tab_background']})")
    check(contrast(rgb(light["cursor"]), rgb(light["background"])) >= 3.0, "light: the cursor and the active pane show on white")
    check(contrast(rgb(light["selection_foreground"]), rgb(light["selection_background"])) >= 4.5, "light: selected text is readable")
    check(contrast(rgb(light["active_tab_foreground"]), rgb(light["active_tab_background"])) >= 4.5, "light: the active tab's text is readable")

    # The accent chosen in the system's own file wins over kdeglobals, which
    # is rewritten a moment later.
    chosen, _ = load({"kdeglobals": "[General]\nAccentColor=61,174,233\n", f"{ident}rc": "[Appearance]\nAccentColor=200,60,60\n"})
    check(rgb(chosen["active_tab_background"]) == (200, 60, 60), f"the accent just chosen is used ({chosen['active_tab_background']})")

    for text, what in (("[Appearance]\nReduceTransparency=true\n", "Reduce transparency"), ("[Appearance]\nAnimationLevel=Minimal\n", "animation level Minimal")):
        opaque, _ = load({f"{ident}rc": text})
        check(opaque["bad"] == [] and opaque["opacity"] == 1.0 and opaque["blur"] == 0, f"{what}: opaque window, no blur")

    mac, _ = load({f"{ident}rc": "[Input]\nShortcutScheme=macos\n"})
    check(mac["bad"] == [], f"macOS scheme: no unknown or invalid setting {mac['bad']}")
    check(key(mac, CTRL, "c") == "copy_or_interrupt", "macOS scheme: Command+C copies a selection and still stops a program")
    check(key(mac, CTRL, "v") == "paste_from_clipboard", "macOS scheme: Command+V pastes")
    check(key(mac, CTRL, "t") == "new_tab_with_cwd", "macOS scheme: Command+T opens a tab")
    check(key(mac, CTRL, "w") == "close_window" and key(mac, CTRL, "q") == "quit", "macOS scheme: Command+W closes, Command+Q quits")
    check(key(mac, CTRL, "1") == "goto_tab 1", "macOS scheme: Command+1 goes to the first tab")
    check(key(mac, CTRL_SHIFT, "d") == "launch --location=vsplit --cwd=current", "macOS scheme: the splits stay on Command+Shift+D")

    # The colour sets: every colour of the ANSI table readable on its ground.
    # (The bright colours of the light set are lighter by design: 3:1.)
    for name, text, normal, bright in (("dark", None, 4.5, 4.5), ("light", "[General]\nColorScheme=" + terminal_stage.branding()["DISTRO_NAME"] + "Light\n", 4.5, 3.0)):
        opts = load({"kdeglobals": text} if text else None)[0]
        weak = [i for i in range(1, 7) if contrast(rgb(opts["colours"][i]), rgb(opts["background"])) < normal]
        weak += [i for i in range(9, 15) if contrast(rgb(opts["colours"][i]), rgb(opts["background"])) < bright]
        check(not weak, f"{name}: ANSI colours 1-6 reach {normal}:1 and 9-14 reach {bright}:1 on the background (below: {weak})")

    # Without any file of the user's: a start that cannot read a setting
    # gives the defaults, and the script prints nothing wrong on its own.
    generated = subprocess.run([sys.executable, "-I", str(stage / "usr/libexec" / ident / "kitty-appearance.py")],
                               env={"HOME": str(tmp / "nowhere"), "XDG_CONFIG_HOME": str(tmp / "nowhere")}, capture_output=True, text=True, timeout=20)
    check(generated.returncode == 0 and "background_opacity" in generated.stdout, "the appearance script runs by itself and prints settings")
    check("notify-send --app-name=Terminal" in generated.stdout and '"Finished"' in generated.stdout, "the notification of a finished command has the Terminal's name, in English")
    italian = subprocess.run([sys.executable, "-I", str(stage / "usr/libexec" / ident / "kitty-appearance.py")],
                             env={"HOME": str(tmp / "nowhere"), "XDG_CONFIG_HOME": str(tmp / "nowhere"), "LANG": "it_IT.UTF-8"}, capture_output=True, text=True, timeout=20)
    check('"Completato"' in italian.stdout, "... and in Italian for an Italian system")
    check("kitty" not in " ".join(line for line in generated.stdout.splitlines() if "notify-send" in line and "desktop-entry" not in line).lower(),
          "the notification does not say kitty")

    # The launcher entry and its start script.
    desktop = (base / "kitty/kitty.desktop").read_text(encoding="utf-8")
    entries = dict(line.split("=", 1) for line in desktop.splitlines() if "=" in line)
    check(entries.get("Name") == "Terminal" and entries.get("GenericName", "").endswith("Terminal"), "the entry is Terminal, and the full name is the brand's Terminal")
    check("TerminalEmulator" in entries.get("Categories", ""), "the entry is a terminal for the chooser of default applications")
    check(entries.get("Name[it]") == "Terminale", "the entry has its Italian name")
    check(entries.get("StartupWMClass") == "kitty", "the window of kitty (its app id) matches the entry")
    check("kitty" not in entries.get("Name", "").lower(), "the name the person sees does not say kitty")

    script = tmp / "terminal"
    script.write_text(terminal_stage.fill_text((base / "kitty/terminal").read_text(encoding="utf-8")), encoding="utf-8")
    script.chmod(0o755)
    fake_bin = tmp / "bin"
    fake_bin.mkdir()
    fake = fake_bin / "kitty"
    fake.write_text('#!/bin/sh\npwd -P\nprintf "%s\\n" "$@"\n')
    fake.chmod(0o755)
    home = tmp / "homedir"
    home.mkdir()
    elsewhere = tmp / "project"
    elsewhere.mkdir()
    env = {"PATH": f"{fake_bin}:{os.environ['PATH']}", "HOME": str(home)}
    for start, wanted, what in (("/", home, "started in /: goes home"), (elsewhere, elsewhere, "started in a folder: stays there")):
        out = subprocess.run([str(script)], cwd=start, env=env, capture_output=True, text=True, timeout=20).stdout.split("\n")
        check(Path(out[0]) == wanted.resolve(), f"{what} ({out[0]})")
        check(out[1:4] == ["--single-instance", "--title", "Terminal"], "the window is called Terminal and joins the kitty that is running")

sys.exit(1 if failures else 0)
