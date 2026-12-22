#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A private virtual KWin session for the tiling scripts, driven from Python.

Nothing of the running desktop is used: a private D-Bus daemon without service
directories (nothing is activated), a copy of kwin_wayland on its own socket
with virtual outputs and software compositing, kglobalacceld started by hand
in the private bus, a private HOME and XDG folders. The tiling script and
effect are rendered from the source tree (branding tokens substituted) into the
private data folder, so the tree under test is what runs, not the installed
package.

The library is used by tiling-survey.py (bugs of the script) and
tiling-suite.py (the regression tests). It refuses to run outside a socket
named selvara-tiling-test-*.
"""

import array
import json
import os
import re
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time
import zlib
from pathlib import Path

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

REPO = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent
ID = "selvara"


def render_package(dest):
    """Renders the tiling script and effect with the branding tokens."""
    dest = Path(dest)
    for part, target in (("script", f"kwin/scripts/{ID}_tiling"), ("effect", f"kwin/effects/{ID}_tiling_motion")):
        source = REPO / "packages/distro-tiling" / part
        out = dest / target
        if out.exists():
            shutil.rmtree(out)
        for path in source.rglob("*"):
            if path.is_dir():
                continue
            rel = path.relative_to(source)
            (out / rel).parent.mkdir(parents=True, exist_ok=True)
            text = path.read_text(encoding="utf-8")
            text = (text.replace("@DISTRO_ID@", ID).replace("@DISTRO_NAME@", "SelvaraOS")
                    .replace("@DISTRO_MAINTAINER@", "Test <test@example.invalid>")
                    .replace("@DISTRO_MAINTAINER_NAME@", "Test").replace("@DISTRO_MAINTAINER_EMAIL@", "test@example.invalid"))
            (out / rel).write_text(text, encoding="utf-8")


class Wire:
    """The Wayland wire protocol, enough to fake input and nothing else."""

    def __init__(self, display, runtime):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(os.path.join(runtime, display))
        self.last = 1
        self.buffer = b""

    def new(self):
        self.last += 1
        return self.last

    def send(self, obj, opcode, payload=b""):
        self.sock.sendall(struct.pack("<II", obj, (8 + len(payload)) << 16 | opcode) + payload)

    def events(self, timeout):
        import select
        if select.select([self.sock], [], [], timeout)[0]:
            chunk = self.sock.recv(65536)
            if not chunk:
                return
            self.buffer += chunk
        while len(self.buffer) >= 8:
            obj, word = struct.unpack_from("<II", self.buffer)
            size = word >> 16
            if len(self.buffer) < size:
                break
            body, self.buffer = self.buffer[8:size], self.buffer[size:]
            yield obj, word & 0xffff, body


def _u(*values):
    return struct.pack("<" + "I" * len(values), *values)


def _s(text):
    raw = text.encode() + b"\0"
    return _u(len(raw)) + raw + b"\0" * (-len(raw) % 4)


def _fixed(value):
    return struct.pack("<i", int(round(value * 256)))


class FakeInput:
    """KWin's org_kde_kwin_fake_input: pointer and keys, only in the test session."""

    def __init__(self, display, runtime):
        if not display.startswith("selvara-tiling-test"):
            raise SystemExit("refusing to fake input outside the test compositor")
        self.wire = Wire(display, runtime)
        registry = self.wire.new()
        self.wire.send(1, 1, _u(registry))
        done = self.wire.new()
        self.wire.send(1, 0, _u(done))
        found = {}
        waiting = True
        while waiting:
            for obj, op, body in self.wire.events(1):
                if obj == registry and op == 0:
                    name, length = struct.unpack_from("<II", body)
                    found[body[8:8 + length - 1].decode()] = name
                elif obj == done:
                    waiting = False
        self.obj = self.wire.new()
        self.wire.send(registry, 0, _u(found["org_kde_kwin_fake_input"]) + _s("org_kde_kwin_fake_input") + _u(4, self.obj))
        self.wire.send(self.obj, 0, _s("tiling test") + _s("drives the pointer of the private test session"))
        self.x = self.y = 0.0
        time.sleep(0.2)

    def move(self, x, y):
        self.x, self.y = float(x), float(y)
        self.wire.send(self.obj, 9, _fixed(x) + _fixed(y))

    def glide(self, x, y, steps=12, pause=0.012):
        x0, y0 = self.x, self.y
        for i in range(1, steps + 1):
            self.move(x0 + (x - x0) * i / steps, y0 + (y - y0) * i / steps)
            time.sleep(pause)

    def button(self, code, down):
        self.wire.send(self.obj, 2, _u(code, 1 if down else 0))

    def key(self, code, down):
        self.wire.send(self.obj, 10, _u(code, 1 if down else 0))

    def click(self, code=272):
        self.button(code, True)
        time.sleep(0.05)
        self.button(code, False)

    def settle(self):
        for _ in self.wire.events(0.05):
            pass


KEYS = {"meta": 125, "shift": 42, "ctrl": 29, "alt": 56, "q": 16, "h": 35, "j": 36, "k": 37, "l": 38,
        "left": 105, "right": 106, "up": 103, "down": 108, "enter": 28, "1": 2, "2": 3, "3": 4,
        "f": 33, "t": 20, "g": 34, "v": 47, "e": 18, "s": 31, "p": 25, "r": 19, "tab": 15, "m": 50, "w": 17,
        "minus": 12, "equal": 13, "n": 49, "d": 32}


def png(path, width, height, stride, data, fmt):
    """Writes a PNG from KWin's raw screenshot (Format_ARGB32_Premultiplied or RGB32)."""
    rows = []
    for y in range(height):
        row = data[y * stride:y * stride + width * 4]
        # QImage ARGB32 is B G R A bytes on little endian.
        out = bytearray(width * 3)
        out[0::3] = row[2::4]
        out[1::3] = row[1::4]
        out[2::3] = row[0::4]
        rows.append(b"\0" + bytes(out))
    raw = zlib.compress(b"".join(rows), 6)

    def chunk(kind, body):
        c = struct.pack(">I", len(body)) + kind + body
        return c + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff)

    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                           + chunk(b"IDAT", raw) + chunk(b"IEND", b""))


class Session:
    def __init__(self, work, outputs=1, width=1920, height=1080, tiling="off", extra_kwinrc="", xwayland=True,
                 desktops=4, compose="q", log_prefix="kwin"):
        self.work = Path(work).resolve()
        self.work.mkdir(parents=True, exist_ok=True)
        self.outputs = outputs
        self.runtime = tempfile.mkdtemp(prefix="tt.", dir=os.environ["XDG_RUNTIME_DIR"])
        self.display = f"selvara-tiling-test-{os.getpid()}"
        self.procs = []
        self.clients = []
        self.callid = 0
        self.logpos = 0
        self.fake = None
        self.width, self.height = width, height
        for name in ("config", "cache", "data", "home"):
            (self.work / name).mkdir(exist_ok=True)
        render_package(self.work / "data")
        shutil.copyfile("/usr/bin/kwin_wayland", self.work / "kwin_wayland")
        os.chmod(self.work / "kwin_wayland", 0o755)
        (self.work / "bus.conf").write_text(
            f"""<busconfig><type>session</type><listen>unix:tmpdir={self.runtime}</listen>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>""")
        # kwinrc: our script on, the compositor's effects that need a GPU off.
        (self.work / "config/kwinrc").write_text(f"""[Plugins]
{ID}_tilingEnabled=true
{ID}_tiling_motionEnabled=false
blurEnabled=false
scaleEnabled=false
magiclampEnabled=false
squashEnabled=false
fadeEnabled=false
glideEnabled=false
slidingpopupsEnabled=false

[Script-{ID}_tiling]
Enabled={'true' if tiling == 'on' else 'false'}

[Windows]
FocusPolicy=ClickToFocus

[Desktops]
Number={desktops}
Rows=1
{extra_kwinrc}
""")
        # Desktop names, as in the installed system.
        self.env = dict(os.environ)
        self.env.update({
            "XDG_RUNTIME_DIR": self.runtime, "XDG_CONFIG_HOME": str(self.work / "config"),
            "XDG_CACHE_HOME": str(self.work / "cache"), "XDG_DATA_HOME": str(self.work / "data"),
            "XDG_DATA_DIRS": f"{self.work / 'data'}:/usr/local/share:/usr/share",
            "HOME": str(self.work / "home"),  "QT_FORCE_STDERR_LOGGING": "1",
            "KWIN_WAYLAND_NO_PERMISSION_CHECKS": "1", "QT_LOGGING_RULES": "kwin_scripting.debug=true;js.debug=true;qml.debug=true;kwin_*.warning=true",
            "QT_QUICK_BACKEND": "software", "KDE_FULL_SESSION": "", "XDG_SESSION_TYPE": "wayland",
        })
        # "q": QPainter, fully software, no effects and no screenshots (the
        # default for every behaviour test). "gpu": KWin's own choice, which on
        # this computer is the NVIDIA EGL: used only for the few runs that need
        # effects or a picture (Mesa's software GL cannot start the virtual
        # backend here, docs/research/f54-virtual-kwin.md).
        if compose == "q":
            self.env["KWIN_COMPOSE"] = "Q"
        for name in ("WAYLAND_DISPLAY", "DISPLAY", "QT_QPA_PLATFORM", "DBUS_SESSION_BUS_ADDRESS", "XDG_CURRENT_DESKTOP",
                     "KDE_SESSION_VERSION", "XDG_SESSION_ID", "DESKTOP_SESSION"):
            self.env.pop(name, None)
        self.kwinlog = self.work / f"{log_prefix}.log"
        self.start_bus()
        self.start_kglobalaccel()
        self.start_kwin(xwayland)
        self.fake = FakeInput(self.display, self.runtime)
        # Let the script load.
        time.sleep(0.8)

    # ------------------------------------------------------------------ processes
    def start_bus(self):
        p = subprocess.Popen(["dbus-daemon", "--config-file", str(self.work / "bus.conf"), "--print-address", "--nofork"],
                             stdout=subprocess.PIPE, text=True, env=self.env, start_new_session=True)
        self.procs.append(p)
        self.address = p.stdout.readline().strip()
        self.env["DBUS_SESSION_BUS_ADDRESS"] = self.address
        self.bus = Gio.DBusConnection.new_for_address_sync(
            self.address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)

    def start_kglobalaccel(self):
        log = open(self.work / "kglobalacceld.log", "w")
        p = subprocess.Popen(["/usr/lib/x86_64-linux-gnu/libexec/kglobalacceld"], env=self.env, stdout=log, stderr=log, start_new_session=True)
        self.procs.append(p)
        for _ in range(60):
            if self.name_has_owner("org.kde.kglobalaccel"):
                break
            time.sleep(0.1)

    def start_kwin(self, xwayland):
        before = {p.name for p in Path("/tmp/.X11-unix").glob("X*")}
        args = [str(self.work / "kwin_wayland"), "--virtual", "--socket", self.display, "--width", str(self.width),
                "--height", str(self.height), "--no-lockscreen", "--output-count", str(self.outputs)]
        if xwayland:
            args.append("--xwayland")
        self.kwinfile = open(self.kwinlog, "w")
        p = subprocess.Popen(args, env=self.env, stdout=self.kwinfile, stderr=subprocess.STDOUT, start_new_session=True)
        self.procs.append(p)
        self.kwin = p
        for _ in range(150):
            if (Path(self.runtime) / self.display).exists() and self.name_has_owner("org.kde.KWin"):
                break
            time.sleep(0.1)
        else:
            raise SystemExit("kwin did not start: " + self.kwinlog.read_text()[-2000:])
        self.env["WAYLAND_DISPLAY"] = self.display
        self.xdisplay = None
        if xwayland:
            for _ in range(80):
                new = {p.name for p in Path("/tmp/.X11-unix").glob("X*")} - before
                if new:
                    self.xdisplay = ":" + sorted(new)[0][1:]
                    break
                time.sleep(0.1)

    def name_has_owner(self, name):
        r = self.bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                               GLib.Variant("(s)", (name,)), None, Gio.DBusCallFlags.NONE, 2000, None)
        return r.unpack()[0]

    def close(self):
        for c in self.clients:
            try:
                c.kill()
            except Exception:
                pass
        for p in reversed(self.procs):
            try:
                os.killpg(p.pid, signal.SIGTERM)
            except Exception:
                pass
        time.sleep(0.3)
        for p in reversed(self.procs):
            try:
                os.killpg(p.pid, signal.SIGKILL)
            except Exception:
                pass
        shutil.rmtree(self.runtime, ignore_errors=True)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    # ------------------------------------------------------------------ D-Bus
    def call(self, service, path, iface, method, signature="", args=(), timeout=5000):
        params = GLib.Variant(f"({signature})", tuple(args)) if signature else None
        r = self.bus.call_sync(service, path, iface, method, params, None, Gio.DBusCallFlags.NONE, timeout, None)
        return r.unpack()

    def eval(self, js, wait=3.0):
        """Runs a KWin script and returns the lines it printed with RES."""
        self.callid += 1
        tag = f"RES{self.callid}"
        path = self.work / f"eval{self.callid}.js"
        path.write_text(js.replace("@TAG@", tag))
        name = f"tt{self.callid}"
        sid = self.call("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "loadScript", "ss", (str(path), name))[0]
        self.call("org.kde.KWin", f"/Scripting/Script{sid}", "org.kde.kwin.Script", "run")
        deadline = time.time() + wait
        out = []
        while time.time() < deadline:
            text = self.kwinlog.read_text(errors="replace")
            out = [line.split(tag + " ", 1)[1] for line in text.splitlines() if tag + " " in line]
            if any(line == "END" for line in out):
                break
            time.sleep(0.03)
        try:
            self.call("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", "s", (name,))
        except Exception:
            pass
        return [line for line in out if line != "END"]

    SNAPSHOT = r"""
const out = {windows: [], screens: [], areas: {}, current: workspace.currentDesktop.x11DesktopNumber,
             active: workspace.activeWindow ? String(workspace.activeWindow.internalId) : null,
             desktops: workspace.desktops.map(d => d.x11DesktopNumber), cursor: [workspace.cursorPos.x, workspace.cursorPos.y]};
for (const w of workspace.windowList()) {
    if (w.deleted) continue;
    const g = w.frameGeometry;
    out.windows.push({id: String(w.internalId), caption: w.caption, cls: w.resourceClass, normal: w.normalWindow,
        dialog: w.dialog, dock: w.dock, special: w.specialWindow, transient: w.transient, modal: w.modal,
        x: g.x, y: g.y, width: g.width, height: g.height, output: w.output ? w.output.name : "",
        desktops: w.desktops.map(d => d.x11DesktopNumber), allDesktops: w.onAllDesktops,
        minimized: w.minimized, fullScreen: w.fullScreen, maximize: w.maximizeMode, active: w.active, above: w.keepAbove,
        resizeable: w.resizeable, moveable: w.moveable, min: [w.minSize.width, w.minSize.height], max: [w.maxSize.width, w.maxSize.height],
        stack: workspace.stackingOrder.indexOf(w), skipTaskbar: w.skipTaskbar, managed: w.managed, pid: w.pid});
}
for (const s of workspace.screens) {
    const g = s.geometry;
    out.screens.push({name: s.name, x: g.x, y: g.y, width: g.width, height: g.height});
    for (const d of workspace.desktops) {
        const a = workspace.clientArea(KWin.MaximizeArea, s, d);
        out.areas[s.name + "|" + d.x11DesktopNumber] = {x: a.x, y: a.y, width: a.width, height: a.height};
    }
}
print("@TAG@ " + JSON.stringify(out));
print("@TAG@ END");
"""

    def snapshot(self):
        lines = self.eval(self.SNAPSHOT)
        if not lines:
            raise RuntimeError("no snapshot from KWin")
        return json.loads(lines[0])

    def windows(self, only_clients=True):
        snap = self.snapshot()
        wins = snap["windows"]
        if only_clients:
            wins = [w for w in wins if w["caption"].startswith("TT ") or w["pid"] in [c.pid for c in self.clients]]
        return snap, wins

    def js(self, body):
        """Runs a script body (it may print with out(value)) and returns parsed values."""
        lines = self.eval("const out = v => print('@TAG@ ' + JSON.stringify(v));\n" + body + "\nprint('@TAG@ END');")
        return [json.loads(line) for line in lines]

    def kwin_set(self, group, key, value):
        subprocess.run(["kwriteconfig6", "--file", "kwinrc", "--group", group, "--key", key, str(value)], env=self.env, check=True)

    def reconfigure(self):
        self.call("org.kde.KWin", "/KWin", "org.kde.KWin", "reconfigure")

    def tiling(self, on):
        self.kwin_set(f"Script-{ID}_tiling", "Enabled", "true" if on else "false")
        self.reconfigure()
        time.sleep(0.5)

    def shortcut(self, name, component="kwin"):
        path = "/component/" + re.sub(r"[^A-Za-z0-9]", "_", component)
        self.call("org.kde.kglobalaccel", path, "org.kde.kglobalaccel.Component", "invokeShortcut", "s", (name,))
        time.sleep(0.25)

    def registered(self, component="kwin"):
        path = "/component/" + re.sub(r"[^A-Za-z0-9]", "_", component)
        return self.call("org.kde.kglobalaccel", path, "org.kde.kglobalaccel.Component", "shortcutNames")[0]

    def key_chord(self, *names):
        codes = [KEYS[n] for n in names]
        for c in codes:
            self.fake.key(c, True)
            time.sleep(0.02)
        for c in reversed(codes):
            self.fake.key(c, False)
            time.sleep(0.02)
        time.sleep(0.3)

    # ------------------------------------------------------------------ clients
    def client(self, title, kind="normal", platform="wayland", minsize=None, size=(640, 400), color="#4a90d9",
               extra=None, wait=True):
        env = dict(self.env)
        args = ["title=TT " + title, "kind=" + kind, f"w={size[0]}", f"h={size[1]}", "color=" + color]
        if minsize:
            args += [f"minw={minsize[0]}", f"minh={minsize[1]}"]
        for k, v in (extra or {}).items():
            args.append(f"{k}={v}")
        if platform == "xcb":
            env["QT_QPA_PLATFORM"] = "xcb"
            env["DISPLAY"] = self.xdisplay or ":1"
            env.pop("WAYLAND_DISPLAY", None)
        else:
            env["QT_QPA_PLATFORM"] = "wayland"
        p = subprocess.Popen(["qml6", str(HERE / "client.qml"), "--"] + args, env=env,
                             stdout=open(self.work / f"client-{len(self.clients)}.log", "w"),
                             stderr=subprocess.STDOUT, start_new_session=True)
        self.clients.append(p)
        if wait:
            self.wait_window("TT " + title)
        return p

    def wait_window(self, caption, timeout=8.0):
        end = time.time() + timeout
        while time.time() < end:
            snap = self.snapshot()
            for w in snap["windows"]:
                if w["caption"] == caption and w["managed"]:
                    time.sleep(0.4)
                    return w
            time.sleep(0.15)
        raise RuntimeError(f"window {caption!r} did not appear")

    def by_caption(self, snap, caption):
        for w in snap["windows"]:
            if w["caption"] == "TT " + caption:
                return w
        return None

    SHOT = r"""
import os, sys
import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib
bus = Gio.DBusConnection.new_for_address_sync(os.environ["DBUS_SESSION_BUS_ADDRESS"],
    Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
fdlist = Gio.UnixFDList()
r, w = os.pipe()
idx = fdlist.append(w)
os.close(w)
msg = Gio.DBusMessage.new_method_call("org.kde.KWin", "/org/kde/KWin/ScreenShot2", "org.kde.KWin.ScreenShot2", "CaptureWorkspace")
msg.set_body(GLib.Variant("(a{sv}h)", ({"native-resolution": GLib.Variant("b", True)}, idx)))
msg.set_unix_fd_list(fdlist)
import threading
box = {}
def send():
    box["reply"], _ = bus.send_message_with_reply_sync(msg, Gio.DBusSendMessageFlags.NONE, 8000, None)
t = threading.Thread(target=send)
t.start()
chunks = []
with os.fdopen(r, "rb") as f:
    while True:
        b = f.read(1 << 20)
        if not b:
            break
        chunks.append(b)
t.join()
reply = box["reply"]
if reply.get_message_type() == Gio.DBusMessageType.ERROR:
    sys.exit(str(reply.get_body()))
meta = reply.get_body().unpack()[0]
open(sys.argv[1], "wb").write(b"".join(chunks))
open(sys.argv[1] + ".meta", "w").write(repr({k: v for k, v in meta.items() if isinstance(v, (int, str))}))
"""

    def shot(self, name):
        """A PNG of the whole virtual screen into the work folder (needs compose='gpu')."""
        helper = self.work / "pyshot"
        if not helper.exists():
            shutil.copyfile(os.path.realpath(sys.executable), helper)
            os.chmod(helper, 0o755)
            apps = self.work / "data/applications"
            apps.mkdir(parents=True, exist_ok=True)
            (apps / "tt-shot.desktop").write_text(
                f"[Desktop Entry]\nType=Application\nName=tt shot\nExec={helper}\nX-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2\nNoDisplay=true\n")
            (self.work / "shot.py").write_text(self.SHOT)
        raw = self.work / f"{name}.raw"
        r = subprocess.run([str(helper), "-I", str(self.work / "shot.py"), str(raw)], env=self.env, capture_output=True, text=True, timeout=30)
        if r.returncode != 0:
            raise RuntimeError("screenshot: " + (r.stderr or r.stdout)[-400:])
        meta = eval(raw.with_suffix(".raw.meta").read_text())
        png(self.work / f"{name}.png", meta["width"], meta["height"], meta["stride"], raw.read_bytes(), meta.get("format"))
        raw.unlink()
        raw.with_suffix(".raw.meta").unlink()
        return self.work / f"{name}.png"
