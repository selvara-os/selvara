#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Finds and presses controls by their accessible name, in the guest's
graphical session (XDG_RUNTIME_DIR, WAYLAND_DISPLAY and the session bus set,
accessibility on). Every position it prints is in global logical pixels,
the coordinates KWin uses for the pointer.

On Wayland a Qt application reports the extents of its nodes relative to
its own window (it does not know where the compositor placed it). The
window's place comes from KWin: the window of the same process whose size
is the size of the node's top-level accessible.

Usage:
  ui.py find NAME [--role ROLE] [--app APP] [--contains] [--last]
        one JSON line: role, name, app, pid, rect, center, states, actions
  ui.py press NAME [same options]   do the node's first action
  ui.py dump [--app APP]            TSV: role name x y w h states (global)
  ui.py digest [--app APP]          a hash of what is showing and its states,
                                    the focused node, the windows
  ui.py cursor                      the pointer position from KWin: "X Y"
  ui.py screens                     JSON list of outputs, logical geometry
  ui.py windows                     JSON list of KWin windows
Exit status 1 when nothing matches (within --wait SECONDS, default 0).
"""

import hashlib
import warnings
import json
import os
import subprocess
import sys
import tempfile
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib  # noqa: E402

warnings.filterwarnings("ignore", category=DeprecationWarning)

STATES = {
    "focused": Atspi.StateType.FOCUSED,
    "checked": Atspi.StateType.CHECKED,
    "selected": Atspi.StateType.SELECTED,
    "expanded": Atspi.StateType.EXPANDED,
    "pressed": Atspi.StateType.PRESSED,
    "enabled": Atspi.StateType.ENABLED,
    "sensitive": Atspi.StateType.SENSITIVE,
    "active": Atspi.StateType.ACTIVE,
}


def kwin_eval(body):
    """Runs a KWin script and returns the lines it printed with print()."""
    marker = "uiharness%d%d" % (os.getpid(), int(time.time() * 1000) % 100000)
    js = "(function () { var out = []; %s ; for (var i = 0; i < out.length; ++i) { print('%s ' + out[i]); } })();" % (body, marker)
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, dir=os.environ.get("XDG_RUNTIME_DIR", "/tmp")) as f:
        f.write(js)
        path = f.name
    since = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(time.time() - 1))
    try:
        res = subprocess.run(["busctl", "--user", "call", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting",
                              "loadScript", "ss", path, marker], capture_output=True, text=True, timeout=15)
        script_id = res.stdout.split()[-1] if res.stdout.split() else ""
        if not script_id:
            return []
        subprocess.run(["busctl", "--user", "call", "org.kde.KWin", "/Scripting/Script" + script_id,
                        "org.kde.kwin.Script", "run"], capture_output=True, timeout=15)
        lines = []
        for _ in range(20):
            time.sleep(0.25)
            log = subprocess.run(["journalctl", "--user", "--since", since, "-o", "cat", "--no-pager"],
                                 capture_output=True, text=True, timeout=15).stdout
            lines = [line.split(marker + " ", 1)[1] for line in log.splitlines() if (marker + " ") in line]
            if lines:
                break
        subprocess.run(["busctl", "--user", "call", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting",
                        "unloadScript", "s", marker], capture_output=True, timeout=15)
        return lines
    finally:
        os.unlink(path)


def kwin_windows():
    lines = kwin_eval(
        "var ws = workspace.stackingOrder; for (var i = 0; i < ws.length; ++i) { var w = ws[i];"
        " var g = w.clientGeometry; var f = w.frameGeometry;"
        " out.push(JSON.stringify({pid: w.pid, caption: w.caption, cls: w.resourceClass, x: g.x, y: g.y,"
        " w: g.width, h: g.height, fx: f.x, fy: f.y, fw: f.width, fh: f.height,"
        " output: w.output ? w.output.name : '', active: w.active, minimized: w.minimized, normal: w.normalWindow}));"
        " }")
    out = []
    for line in lines:
        try:
            out.append(json.loads(line))
        except ValueError:
            pass
    return out


def kwin_cursor():
    lines = kwin_eval("out.push(workspace.cursorPos.x + ' ' + workspace.cursorPos.y)")
    return lines[-1] if lines else ""


def kwin_screens():
    lines = kwin_eval(
        "var s = workspace.screens; for (var i = 0; i < s.length; ++i) { var g = s[i].geometry;"
        " out.push(JSON.stringify({name: s[i].name, x: g.x, y: g.y, w: g.width, h: g.height, scale: s[i].devicePixelRatio})); }")
    return [json.loads(line) for line in lines]


def children(node):
    try:
        count = node.get_child_count()
    except GLib.Error:
        return []
    out = []
    for i in range(count):
        try:
            c = node.get_child_at_index(i)
        except GLib.Error:
            c = None
        if c is not None:
            out.append(c)
    return out


def states_of(node):
    try:
        ss = node.get_state_set()
    except GLib.Error:
        return []
    return [k for k, v in STATES.items() if ss.contains(v)]


def showing(node):
    try:
        return node.get_state_set().contains(Atspi.StateType.SHOWING)
    except GLib.Error:
        return False


def extents(node):
    try:
        comp = node.get_component_iface()
        if comp is None:
            return None
        b = comp.get_extents(Atspi.CoordType.SCREEN)
        return [b.x, b.y, b.width, b.height]
    except GLib.Error:
        return None


class Offsets:
    """Window origin per top-level accessible, from KWin's window list."""

    def __init__(self):
        self.windows = None
        self.cache = {}

    def of(self, pid, top):
        key = (pid, tuple(top or ()))
        if key in self.cache:
            return self.cache[key]
        off = (0, 0)
        if top and top[2] > 0 and top[3] > 0:
            if self.windows is None:
                self.windows = kwin_windows()
            best = None
            for w in self.windows:
                if w.get("pid") != pid:
                    continue
                for (wx, wy, ww, wh) in ((w["x"], w["y"], w["w"], w["h"]), (w["fx"], w["fy"], w["fw"], w["fh"])):
                    if abs(ww - top[2]) <= 2 and abs(wh - top[3]) <= 2:
                        if top[0] == wx and top[1] == wy:
                            best = (0, 0)
                        elif best is None:
                            best = (int(wx) - top[0], int(wy) - top[1])
                if best == (0, 0):
                    break
            if best is not None:
                off = best
        self.cache[key] = off
        return off


def walk(app, visit, offsets, all_nodes=False):
    try:
        pid = app.get_process_id()
    except GLib.Error:
        pid = -1
    appname = app.get_name() or ""

    def rec(node, top, depth):
        if depth > 60:
            return
        for child in children(node):
            if not all_nodes and not showing(child):
                continue
            ext = extents(child)
            mytop = top
            if depth == 0:
                mytop = ext
            try:
                name = child.get_name() or ""
                role = child.get_role_name()
            except GLib.Error:
                continue
            if ext is not None:
                ox, oy = offsets.of(pid, mytop)
                rect = [ext[0] + ox, ext[1] + oy, ext[2], ext[3]]
            else:
                rect = None
            visit({"node": child, "name": name, "role": role, "app": appname, "pid": pid, "rect": rect})
            rec(child, mytop, depth + 1)

    rec(app, None, 0)


def apps(filt):
    out = []
    for app in children(Atspi.get_desktop(0)):
        name = app.get_name() or ""
        if filt in (None, "*") or filt.lower() in name.lower():
            out.append(app)
    return out


def describe(m):
    node = m["node"]
    actions = []
    try:
        act = node.get_action_iface()
        if act is not None:
            actions = [Atspi.Action.get_action_name(act, i) for i in range(act.get_n_actions())]
    except GLib.Error:
        pass
    r = m["rect"]
    center = [r[0] + r[2] // 2, r[1] + r[3] // 2] if r else None
    return {"role": m["role"], "name": m["name"], "app": m["app"], "pid": m["pid"], "rect": r,
            "center": center, "states": states_of(node), "actions": actions}


INTERACTIVE = {"push button", "button", "toggle button", "check box", "radio button", "combo box",
               "menu item", "check menu item", "radio menu item", "page tab", "link", "slider", "spin button",
               "text", "entry", "password text", "list item", "table cell", "tree item", "switch"}


def find(opts):
    deadline = time.time() + opts["wait"]
    while True:
        offsets = Offsets()
        found = []

        def visit(m):
            n = m["name"]
            ok = (opts["name"] in n) if opts["contains"] else (n == opts["name"])
            if ok and (opts["role"] is None or m["role"] == opts["role"]):
                if m["rect"] is None or m["rect"][2] > 0 and m["rect"][3] > 0 or opts["any_size"]:
                    found.append(m)

        for app in apps(opts["app"]):
            walk(app, visit, offsets, opts["hidden"])
        if found or time.time() >= deadline:
            # A control before a label of the same name (a switch and the
            # text of its row share the name).
            found.sort(key=lambda m: 0 if m["role"] in INTERACTIVE else 1)
            return found
        time.sleep(0.5)


def parse(argv):
    opts = {"name": None, "role": None, "app": None, "contains": False, "last": False, "wait": 0.0, "any_size": False, "hidden": False}
    rest = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--role":
            opts["role"] = argv[i + 1]
            i += 1
        elif a == "--app":
            opts["app"] = argv[i + 1]
            i += 1
        elif a == "--wait":
            opts["wait"] = float(argv[i + 1])
            i += 1
        elif a == "--contains":
            opts["contains"] = True
        elif a == "--last":
            opts["last"] = True
        elif a == "--any-size":
            opts["any_size"] = True
        elif a == "--hidden":
            # nodes not showing too (below the visible part of a page)
            opts["hidden"] = True
            opts["any_size"] = True
        else:
            rest.append(a)
        i += 1
    if rest:
        opts["name"] = rest[0]
    return opts


CLOCK = __import__("re").compile(r"\b\d{1,2}:\d{2}\b")


def digest(opts):
    offsets = Offsets()
    parts = []
    focused = []

    def visit(m):
        st = states_of(m["node"])
        if "focused" in st:
            focused.append(m["role"] + ":" + m["name"])
        # Clocks and timers change on their own: left out.
        if m["name"] and not CLOCK.search(m["name"]):
            parts.append("%s|%s|%s" % (m["role"], m["name"], ",".join(s for s in st if s != "focused")))

    for app in apps(opts["app"]):
        walk(app, visit, offsets)
    wins = [(w.get("caption"), w.get("x"), w.get("y"), w.get("w"), w.get("h"), w.get("active"), w.get("minimized"))
            for w in (offsets.windows if offsets.windows is not None else kwin_windows())]
    h = hashlib.sha1("\n".join(sorted(parts)).encode()).hexdigest()[:12]
    hw = hashlib.sha1(json.dumps(wins).encode()).hexdigest()[:12]
    print(json.dumps({"tree": h, "nodes": len(parts), "focused": focused[-1] if focused else "", "windows": hw,
                      "nwindows": len(wins)}))


def main(argv):
    if len(argv) < 2:
        sys.stderr.write(__doc__)
        return 2
    cmd = argv[1]
    opts = parse(argv[2:])
    if cmd == "cursor":
        print(kwin_cursor())
        return 0
    if cmd == "screens":
        print(json.dumps(kwin_screens()))
        return 0
    if cmd == "windows":
        print(json.dumps(kwin_windows()))
        return 0
    if cmd == "digest":
        digest(opts)
        return 0
    if cmd == "dump":
        offsets = Offsets()

        def visit(m):
            # Unnamed sliders too: a control without a name is a finding.
            if (m["name"] or m["role"] in ("slider", "spin button")) and m["rect"]:
                r = m["rect"]
                print("%s\t%s\t%d\t%d\t%d\t%d\t%s" % (m["role"], m["name"].replace("\t", " ").replace("\n", " "),
                                                      r[0], r[1], r[2], r[3], ",".join(states_of(m["node"]))))

        for app in apps(opts["app"]):
            walk(app, visit, offsets)
        return 0
    if cmd in ("find", "press"):
        if opts["name"] is None:
            sys.stderr.write(__doc__)
            return 2
        found = find(opts)
        if not found:
            sys.stderr.write("ui.py: nothing named %r (role %r, app %r)\n" % (opts["name"], opts["role"], opts["app"]))
            return 1
        inter = [x for x in found if x["role"] in INTERACTIVE] or found
        m = inter[-1] if opts["last"] else found[0]
        if cmd == "find":
            print(json.dumps(describe(m)))
            return 0
        act = m["node"].get_action_iface()
        if act is None or act.get_n_actions() == 0:
            sys.stderr.write("ui.py: %r has no action\n" % opts["name"])
            print(json.dumps(describe(m)))
            return 3
        ok = act.do_action(0)
        print(json.dumps(describe(m)))
        return 0 if ok else 3
    sys.stderr.write(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
