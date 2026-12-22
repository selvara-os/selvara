#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Replays guide files in the VM and takes their screenshots.

A guide is a Markdown file: front matter (title, category, keywords,
settings_page), the text of the guide, and one fenced block "steps" with the
machine-readable steps, one per line (shell-style quoting, '#' starts a
comment). Names are the English source strings; in Italian each name is
looked up in the packages' .po files (msgid -> msgstr) before it is matched.
{id} is replaced by the distro id.

  open PAGE_OR_COMMAND   a Settings page (kcm_...) or a program, started in
                         the user's session with the variant's language
  expect NAME            a node with exactly that accessible name shows
                         (waits up to 20 s)
  expect-not NAME        no node with that name shows (after 2 s)
  expect-checked NAME    that node is selected or on (radio button, switch)
  click NAME             real pointer click in the middle of that node
                         (accessibility extents, QMP input)
  click-shell NAME       the same for a node of the desktop shell (the Dock, the
                         top bar), whose extents are already screen pixels
  press NAME             presses that button through its accessibility action
  key KEYS               real key press, QEMU qcodes joined by '-' (esc, ret)
  wait SECONDS
  screenshot NAME        saved as OUT/GUIDE/VARIANT/NN-NAME.png
  theme dark|light       not a step: the harness sets the variant's theme
                         before each guide (see set_theme)

Variants: dark-en, light-en, dark-it, light-it. The theme goes through our
own Appearance page (a real click on its Light or Dark control); only if
that cannot be done it falls back to plasma-apply-colorscheme, the call
Appearance::setDarkTheme starts, and says so. The language is the
LANGUAGE/LANG/LC_ALL of the program started by "open" (the system language
needs a new login, so the pages are what this checks).

Exit status 1 when any step of any guide fails; the message names the
guide, the variant, the step number and its line.
"""

import argparse
import os
import re
import shlex
import subprocess
import sys
import time

LANGS = {"en": ("en", "en_US.UTF-8"), "it": ("it", "it_IT.UTF-8")}
VARIANTS = [("dark", "en"), ("light", "en"), ("dark", "it"), ("light", "it")]


class StepError(Exception):
    pass


def parse_guide(path, distro_id):
    text = open(path, encoding="utf-8").read()
    match = re.match(r"---\n(.*?)\n---\n(.*)", text, re.S)
    if not match:
        raise SystemExit("%s: no front matter" % path)
    meta = {}
    for line in match.group(1).splitlines():
        key, _, value = line.partition(":")
        meta[key.strip()] = value.strip()
    for key in ("title", "category", "keywords", "settings_page"):
        if not meta.get(key):
            raise SystemExit("%s: front matter has no %s" % (path, key))
    block = re.search(r"```steps\n(.*?)```", match.group(2), re.S)
    if not block:
        raise SystemExit("%s: no steps block" % path)
    steps = []
    base = text[: match.start(2)].count("\n") + match.group(2)[: block.start(1)].count("\n") + 1
    for offset, raw in enumerate(block.group(1).splitlines()):
        line = raw.strip().replace("{id}", distro_id)
        if not line or line.startswith("#"):
            continue
        words = shlex.split(line, comments=True)
        verbs = {"open": 1, "expect": 1, "expect-not": 1, "expect-checked": 1, "click": 1, "click-shell": 1, "press": 1, "key": 1, "wait": 1, "screenshot": 1}
        if words[0] not in verbs or len(words) != 2:
            raise SystemExit("%s:%d: bad step: %s" % (path, base + offset + 1, raw.strip()))
        steps.append((base + offset + 1, raw.strip(), words[0], words[1]))
    return meta, steps


def load_po(po_dir, lang):
    table = {}
    folder = os.path.join(po_dir, lang)
    if not os.path.isdir(folder):
        return table
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".po"):
            continue
        msgid, msgstr, current = None, None, None
        for line in open(os.path.join(folder, name), encoding="utf-8"):
            line = line.rstrip("\n")
            if line.startswith("msgid "):
                if msgid and msgstr:
                    table.setdefault(msgid, msgstr)
                msgid, msgstr, current = shlex.split(line[6:])[0] if line[6:] else "", None, "id"
            elif line.startswith("msgstr "):
                msgstr, current = shlex.split(line[7:])[0] if line[7:] else "", "str"
            elif line.startswith('"') and current:
                piece = shlex.split(line)[0]
                if current == "id":
                    msgid += piece
                else:
                    msgstr += piece
            elif line.startswith("msgctxt"):
                current = None
        if msgid and msgstr:
            table.setdefault(msgid, msgstr)
    return table


class Guest:
    def __init__(self, args):
        self.args = args

    def devvm(self, *argv, timeout=180):
        return subprocess.run([self.args.devvm, *argv], capture_output=True, text=True, timeout=timeout)

    def session(self, command, timeout=180):
        prefix = "export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus; "
        return self.devvm("ssh", prefix + command, timeout=timeout)

    def names(self):
        out = self.session("python3 -I /tmp/ui-test/names.py '*'").stdout
        return [line.split("\t", 1)[1] for line in out.splitlines() if "\t" in line]

    def extents(self):
        rows = []
        for line in self.session("python3 -I /tmp/ui-test/extents.py '*'").stdout.splitlines():
            parts = line.split("\t")
            if len(parts) == 6:
                rows.append((parts[0], parts[1], *map(int, parts[2:])))
        return rows

    def origin(self):
        """Top left of the active window's client area, in screen pixels.

        On Wayland the accessibility extents of an application's nodes are
        relative to its window; KWin knows where the window is (a KWin script
        printing to the journal, as tests/vm/test-n22.sh does).
        """
        tag = "walk%d" % int(time.time() * 1000)
        script = "var w = workspace.activeWindow; if (w) { print('walk-origin ' + w.clientGeometry.x + ' ' + w.clientGeometry.y); }"
        out = self.session(
            "echo %s > /tmp/%s.js; since=$(date '+%%Y-%%m-%%d %%H:%%M:%%S'); "
            "id=$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/%s.js %s | awk '{print $2}'); "
            "busctl --user call org.kde.KWin /Scripting/Script$id org.kde.kwin.Script run >/dev/null; sleep 1; "
            "busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s %s >/dev/null; rm -f /tmp/%s.js; "
            "journalctl --user --since \"$since\" -o cat --no-pager | sed -n 's/^js: walk-origin //p' | tail -n1"
            % (shlex.quote(script), tag, tag, tag, tag, tag)
        ).stdout.split()
        if len(out) != 2:
            raise StepError("no active window to click in")
        return int(float(out[0])), int(float(out[1]))

    def stop_app(self):
        # Settings is a single instance program: one that is already open
        # (the session starts one) would take the page and the language.
        self.session(
            "systemctl --user stop walk-app.service >/dev/null 2>&1; systemctl --user reset-failed walk-app.service >/dev/null 2>&1; "
            "pkill -f '^/usr/bin/%s-settings' >/dev/null 2>&1; true" % self.args.distro_id
        )

    def start_app(self, command, lang):
        code, locale = LANGS[lang]
        self.stop_app()
        result = self.session(
            "systemd-run --user --quiet --collect --unit=walk-app --setenv=LANGUAGE=%s --setenv=LANG=%s --setenv=LC_ALL=%s %s"
            % (code, locale, locale, command)
        )
        if result.returncode:
            raise StepError("could not start %s: %s" % (command, result.stderr.strip()))


class Walker:
    def __init__(self, args):
        self.args = args
        self.guest = Guest(args)
        self.po = {lang: load_po(args.po_dir, lang) for lang in LANGS if lang != "en"}
        self.failures = []

    def local(self, text, lang):
        return self.po.get(lang, {}).get(text, text)

    def find(self, name, lang, deadline):
        want = self.local(name, lang)
        while True:
            seen = self.guest.names()
            if want in seen:
                return want
            if time.time() > deadline:
                shown = ", ".join(sorted(set(seen))[:20])
                raise StepError("no element named %r (%s); showing: %s" % (want, lang, shown))
            time.sleep(1)

    def click_name(self, name, lang, shell=False):
        want = self.local(name, lang)
        deadline = time.time() + 20
        while True:
            hits = [r for r in self.guest.extents() if r[1] == want and r[4] > 0 and r[5] > 0]
            if hits:
                _, _, x, y, w, h = hits[-1]
                if not shell:
                    ox, oy = self.guest.origin()
                    x, y = x + ox, y + oy
                self.guest.devvm("pointer", str(x + w // 2), str(y + h // 2))
                time.sleep(0.6)
                self.guest.devvm("click")
                return
            if time.time() > deadline:
                raise StepError("nothing to click named %r (%s)" % (want, lang))
            time.sleep(1)

    def set_theme(self, theme, lang):
        """Through the Appearance page's own control; else plasma-apply-colorscheme."""
        wanted = "%s%s" % (self.args.distro_name, theme.capitalize())
        current = self.guest.session("kreadconfig6 --group General --key ColorScheme --file kdeglobals").stdout.strip()
        if current == wanted:
            return "already %s" % theme
        try:
            self.guest.start_app("%s-settings kcm_%s_appearance" % (self.args.distro_id, self.args.distro_id), "en")
            self.find("Light or dark", "en", time.time() + 25)
            self.click_name(theme.capitalize(), "en")
            for _ in range(10):
                time.sleep(2)
                now = self.guest.session("kreadconfig6 --group General --key ColorScheme --file kdeglobals").stdout.strip()
                if now == wanted:
                    self.guest.stop_app()
                    return "Appearance page"
            raise StepError("the page did not switch the theme")
        except StepError as error:
            print("  note: theme through the page failed (%s); using plasma-apply-colorscheme" % error)
            self.guest.session("plasma-apply-colorscheme %s >/dev/null 2>&1" % wanted)
            time.sleep(4)
            self.guest.stop_app()
            return "plasma-apply-colorscheme (fallback)"

    def run_step(self, verb, arg, lang, shots, guide_name, variant):
        guest = self.guest
        if verb == "open":
            command = "%s-settings %s" % (self.args.distro_id, arg) if arg.startswith("kcm_") else arg
            guest.start_app(command, lang)
        elif verb == "expect":
            self.find(arg, lang, time.time() + 20)
        elif verb == "expect-not":
            time.sleep(2)
            want = self.local(arg, lang)
            if want in guest.names():
                raise StepError("%r shows but must not" % want)
        elif verb == "expect-checked":
            want = self.local(arg, lang)
            deadline = time.time() + 10
            while want not in guest.session("python3 -I /tmp/ui-test/states.py '*'").stdout.splitlines():
                if time.time() > deadline:
                    raise StepError("%r is not selected or on" % want)
                time.sleep(1)
        elif verb == "click":
            self.click_name(arg, lang)
        elif verb == "click-shell":
            self.click_name(arg, lang, shell=True)
        elif verb == "press":
            want = self.local(arg, lang)
            result = guest.session("python3 -I /tmp/ui-test/press.py '*' %s 20" % shlex.quote(want))
            if result.returncode:
                raise StepError("no button %r to press" % want)
        elif verb == "key":
            result = guest.devvm("key", arg)
            if result.returncode:
                raise StepError("key %s: %s" % (arg, result.stderr.strip()))
        elif verb == "wait":
            time.sleep(float(arg))
        elif verb == "screenshot":
            shots.append(arg)
            path = os.path.join(self.args.out, guide_name, variant, "%02d-%s.png" % (len(shots), arg))
            os.makedirs(os.path.dirname(path), exist_ok=True)
            result = guest.devvm("screenshot", path)
            if result.returncode or not os.path.exists(path):
                raise StepError("screenshot %s failed: %s" % (arg, result.stderr.strip()))

    def run_guide(self, path, theme, lang):
        guide_name = os.path.splitext(os.path.basename(path))[0]
        variant = "%s-%s" % (theme, lang)
        meta, steps = parse_guide(path, self.args.distro_id)
        shots = []
        print("== %s [%s]" % (meta["title"], variant), flush=True)
        for number, (lineno, text, verb, arg) in enumerate(steps, 1):
            try:
                self.run_step(verb, arg, lang, shots, guide_name, variant)
                print("  ok   step %d: %s" % (number, text), flush=True)
            except (StepError, subprocess.TimeoutExpired) as error:
                message = "FAIL %s [%s] step %d (%s:%d) %s: %s" % (guide_name, variant, number, os.path.basename(path), lineno, text, error)
                print("  " + message, flush=True)
                self.failures.append(message)
                evidence = os.path.join(self.args.out, guide_name, variant, "FAILED-step-%02d.png" % number)
                os.makedirs(os.path.dirname(evidence), exist_ok=True)
                self.guest.devvm("screenshot", evidence)
                self.guest.stop_app()
                return
        self.guest.stop_app()

    def run(self, guides):
        for theme, lang in VARIANTS:
            if self.args.variants and "%s-%s" % (theme, lang) not in self.args.variants.split(","):
                continue
            how = self.set_theme(theme, lang)
            print("theme %s: %s" % (theme, how), flush=True)
            for path in guides:
                self.run_guide(path, theme, lang)
        os.makedirs(self.args.out, exist_ok=True)
        with open(os.path.join(self.args.out, "result.txt"), "w", encoding="utf-8") as result:
            result.write("\n".join(self.failures) + ("\n" if self.failures else "PASS\n"))
        for message in self.failures:
            sys.stderr.write(message + "\n")
        return 1 if self.failures else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", required=True)
    parser.add_argument("--devvm", required=True)
    parser.add_argument("--distro-id", required=True)
    parser.add_argument("--distro-name", required=True)
    parser.add_argument("--po-dir", required=True)
    parser.add_argument("--user", default="tester")
    parser.add_argument("--variants", help="comma separated subset of dark-en, light-en, dark-it, light-it")
    parser.add_argument("--check", action="store_true", help="only parse the guides")
    parser.add_argument("guides", nargs="+")
    args = parser.parse_args()
    if args.check:
        for path in args.guides:
            meta, steps = parse_guide(path, args.distro_id)
            print("%s: %d steps" % (meta["title"], len(steps)))
        return 0
    return Walker(args).run(args.guides)


if __name__ == "__main__":
    sys.exit(main())
