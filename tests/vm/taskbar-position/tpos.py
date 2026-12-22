#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A private virtual KWin session with the shell's taskbar, for the tests of a
change of the taskbar's edge (docs/design/dock-return.md).

Nothing of the running desktop is used: a private D-Bus daemon that can start
no service, a copy of kwin_wayland on its own socket with a virtual output and
the QPainter compositor (KWIN_COMPOSE=Q), a private HOME and XDG folders with
invented settings, the shell binary under test and a few plain windows. KWin
logs the whole Wayland conversation with the shell (WAYLAND_DEBUG=server), and
a KWin script logs the taskbar surface's geometry on every change, so a change
of edge can be read step by step: which request came, which size KWin asked
for, which buffer arrived, and what the compositor placed where.

Refuses to run outside a socket named selvara-tpos-*.
"""

import os
import re
import threading
import zlib
import struct
import select
import shutil
import signal
import socket
import subprocess
import tempfile
import time
from pathlib import Path

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

HERE = Path(__file__).resolve().parent
ID = "selvara"

# The KWin script that logs the geometry of every window titled "Taskbar" (and
# the windows of the test applications) whenever it changes.
SAMPLER = r"""
function line(w, why) {
    const f = w.frameGeometry, b = w.bufferGeometry, c = w.clientGeometry;
    const a = workspace.clientArea(KWin.MaximizeArea, w.output ? w.output : workspace.screens[0], workspace.currentDesktop);
    print("TPOS " + Date.now() + " " + why + " [" + w.caption + "|" + w.resourceClass + "|" + w.windowRole + "|" + w.internalId + "] frame=" + f.x + "," + f.y + " " + f.width + "x" + f.height
        + " buffer=" + b.x + "," + b.y + " " + b.width + "x" + b.height
        + " client=" + c.x + "," + c.y + " " + c.width + "x" + c.height
        + " visible=" + (!w.minimized) + " area=" + a.x + "," + a.y + " " + a.width + "x" + a.height);
}
function watch(w) {
    if (w.normalWindow && w.caption.indexOf("TT ") !== 0)
        return;
    line(w, "added");
    w.frameGeometryChanged.connect(() => line(w, "frame"));
    w.bufferGeometryChanged.connect(() => line(w, "buffer"));
    w.clientGeometryChanged.connect(() => line(w, "client"));
    w.captionChanged.connect(() => line(w, "caption"));
}
workspace.windowAdded.connect(watch);
workspace.windowRemoved.connect(w => { if (!w.normalWindow) line(w, "removed"); });
for (const w of workspace.windowList())
    watch(w);
print("TPOS ready");
"""


def _call(bus, service, path, iface, method, signature="", args=(), timeout=5000):
    params = GLib.Variant(f"({signature})", tuple(args)) if signature else None
    reply = bus.call_sync(service, path, iface, method, params, None, Gio.DBusCallFlags.NONE, timeout, None)
    return reply.unpack()


def _u(*values):
    return struct.pack("<" + "I" * len(values), *values)


def _s(text):
    raw = text.encode() + b"\0"
    return _u(len(raw)) + raw + b"\0" * (-len(raw) % 4)


class FakeInput:
    """KWin's org_kde_kwin_fake_input: a pointer, only in the test session."""

    def __init__(self, display, runtime):
        if not display.startswith("selvara-tpos"):
            raise SystemExit("refusing to fake input outside the test compositor")
        import select
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(os.path.join(runtime, display))
        self.last = 1
        self.buffer = b""

        def send(obj, opcode, payload=b""):
            self.sock.sendall(struct.pack("<II", obj, (8 + len(payload)) << 16 | opcode) + payload)

        self.send = send
        registry, done = 2, 3
        send(1, 1, _u(registry))
        send(1, 0, _u(done))
        found = {}
        waiting = True
        while waiting:
            if select.select([self.sock], [], [], 2)[0]:
                self.buffer += self.sock.recv(65536)
            while len(self.buffer) >= 8:
                obj, word = struct.unpack_from("<II", self.buffer)
                size = word >> 16
                if len(self.buffer) < size:
                    break
                body, self.buffer = self.buffer[8:size], self.buffer[size:]
                if obj == registry and word & 0xffff == 0:
                    name, length = struct.unpack_from("<II", body)
                    found[body[8:8 + length - 1].decode()] = name
                elif obj == done:
                    waiting = False
        self.obj = 4
        send(registry, 0, _u(found["org_kde_kwin_fake_input"]) + _s("org_kde_kwin_fake_input") + _u(4, self.obj))
        send(self.obj, 0, _s("tpos") + _s("drives the pointer of the private test session"))
        self.x = self.y = 0.0

    def move(self, x, y):
        self.x, self.y = float(x), float(y)
        self.send(self.obj, 9, struct.pack("<ii", int(x * 256), int(y * 256)))

    def glide(self, x, y, steps=10, pause=0.01):
        x0, y0 = self.x, self.y
        for i in range(1, steps + 1):
            self.move(x0 + (x - x0) * i / steps, y0 + (y - y0) * i / steps)
            time.sleep(pause)


class Session:
    def __init__(self, work, shell="/usr/bin/selvara-shell", apps=5, width=1920, height=1080, compose="Q",
                 settings="", shell_env=None, protocol_log=True, log_prefix="s", probe=None):
        self.work = Path(work).resolve()
        self.work.mkdir(parents=True, exist_ok=True)
        self.shell_bin = shell
        self.width, self.height = width, height
        self.runtime = tempfile.mkdtemp(prefix="tp.", dir=os.environ["XDG_RUNTIME_DIR"])
        self.display = f"selvara-tpos-{os.getpid()}"
        self.procs = []
        self.clients = []
        self.shell = None
        for name in ("config", "cache", "data/applications", "state", "home"):
            (self.work / name).mkdir(parents=True, exist_ok=True)
        shutil.copyfile("/usr/bin/kwin_wayland", self.work / "kwin_wayland")
        os.chmod(self.work / "kwin_wayland", 0o755)
        shutil.copyfile("/usr/share/color-schemes/SelvaraOSDark.colors", self.work / "config/kdeglobals")
        self.app_ids = [f"ttapp{i}" for i in range(1, apps + 1)]
        for i, app in enumerate(self.app_ids, 1):
            (self.work / f"data/applications/{app}.desktop").write_text(
                f"[Desktop Entry]\nType=Application\nName=Test App {i}\nExec=qml6 {HERE}/client.qml -- title=TT\\sapp{i}\n"
                f"Icon={['firefox', 'folder', 'utilities-terminal', 'accessories-calculator', 'internet-mail', 'applications-games'][i % 6]}\n"
                f"StartupWMClass=ttapp{i}\n")
        (self.work / "config/selvararc").write_text(
            "[Appearance]\nAnimationLevel=Full\n\n[Dock]\nStyle=taskbar\nTaskbarLayout=true\n\n"
            "[Taskbar]\nPosition=bottom\n\n[Island]\nEnabled=false\n" + settings)
        (self.work / "config/selvara-shellrc").write_text(
            "[Dock]\nLaunchers=" + ",".join(f"applications:{a}.desktop" for a in self.app_ids) + "\n")
        (self.work / "bus.conf").write_text(
            f"""<busconfig><type>session</type><listen>unix:tmpdir={self.runtime}</listen>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>""")
        self.env = {
            "PATH": os.environ["PATH"], "LANG": "C.UTF-8", "HOME": str(self.work / "home"),
            "XDG_RUNTIME_DIR": self.runtime, "XDG_CONFIG_HOME": str(self.work / "config"),
            "XDG_CACHE_HOME": str(self.work / "cache"), "XDG_DATA_HOME": str(self.work / "data"),
            "XDG_STATE_HOME": str(self.work / "state"),
            "XDG_DATA_DIRS": f"{self.work / 'data'}:/usr/local/share:/usr/share",
            "XDG_CURRENT_DESKTOP": "KDE", "XDG_SESSION_TYPE": "wayland", "DESKTOP_SESSION": "selvara",
            "XDG_MENU_PREFIX": "plasma-", "KDE_FULL_SESSION": "true", "KDE_SESSION_VERSION": "6",
            "QT_FORCE_STDERR_LOGGING": "1", "KWIN_WAYLAND_NO_PERMISSION_CHECKS": "1", "KWIN_SCREENSHOT_NO_PERMISSION_CHECKS": "1",
            "QT_LOGGING_RULES": "kwin_scripting.debug=true;js.debug=true;qml.debug=true;kwin_*.warning=true",
            "QT_QUICK_CONTROLS_STYLE": "org.selvara.controls",
        }
        if compose == "Q":
            self.env["KWIN_COMPOSE"] = "Q"
        self.protocol_log = protocol_log
        # The frame probe plugin (frame-probe.cpp, built by build-probe.sh): a folder holding generic/libtaskbarframes.so.
        self.probe = Path(probe).resolve() if probe else None
        self.frames = self.work / "frames"
        self.frames.mkdir(exist_ok=True)
        self.shell_env = shell_env or {}
        self.kwinlog = self.work / f"{log_prefix}-kwin.log"
        self.shelllog = self.work / f"{log_prefix}-shell.log"
        self.start_bus()
        subprocess.run(["kbuildsycoca6"], env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        self.start_kwin()
        self.fake = FakeInput(self.display, self.runtime)

    # ------------------------------------------------------------------ processes
    def start_bus(self):
        p = subprocess.Popen(["dbus-daemon", "--config-file", str(self.work / "bus.conf"), "--print-address", "--nofork"],
                             stdout=subprocess.PIPE, text=True, env=self.env, start_new_session=True)
        self.procs.append(p)
        self.env["DBUS_SESSION_BUS_ADDRESS"] = p.stdout.readline().strip()
        self.bus = Gio.DBusConnection.new_for_address_sync(
            self.env["DBUS_SESSION_BUS_ADDRESS"],
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)

    def name_has_owner(self, name):
        return _call(self.bus, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", "s", (name,))[0]

    def start_kwin(self):
        env = dict(self.env)
        if self.protocol_log:
            env["WAYLAND_DEBUG"] = "server"
        args = [str(self.work / "kwin_wayland"), "--virtual", "--socket", self.display, "--width", str(self.width),
                "--height", str(self.height), "--no-lockscreen"]
        self.kwinfile = open(self.kwinlog, "w")
        self.kwin = subprocess.Popen(args, env=env, stdout=self.kwinfile, stderr=subprocess.STDOUT, start_new_session=True)
        self.procs.append(self.kwin)
        for _ in range(150):
            if (Path(self.runtime) / self.display).exists() and self.name_has_owner("org.kde.KWin"):
                break
            time.sleep(0.1)
        else:
            raise SystemExit("kwin did not start: " + self.kwinlog.read_text()[-2000:])
        self.env["WAYLAND_DISPLAY"] = self.display
        path = self.work / "sampler.js"
        path.write_text(SAMPLER)
        sid = _call(self.bus, "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "loadScript", "ss", (str(path), "tpos-sampler"))[0]
        _call(self.bus, "org.kde.KWin", f"/Scripting/Script{sid}", "org.kde.kwin.Script", "run")

    def start_shell(self, wait=True, timeout=60):
        env = dict(self.env)
        env.update({"QT_QPA_PLATFORM": "wayland", "MALLOC_ARENA_MAX": "2", "selvara_SURFACE_TRACE": "1",
                    "__EGL_VENDOR_LIBRARY_FILENAMES": "/usr/share/glvnd/egl_vendor.d/50_mesa.json", "LIBGL_ALWAYS_SOFTWARE": "1"})
        if self.probe:
            env.update({"QT_PLUGIN_PATH": str(self.probe), "QT_QPA_GENERIC_PLUGINS": "taskbarframes", "FRAME_PROBE": str(self.frames)})
        env.update(self.shell_env)
        self.shellfile = open(self.shelllog, "w")
        self.shell = subprocess.Popen([self.shell_bin], env=env, stdout=self.shellfile, stderr=subprocess.STDOUT, start_new_session=True)
        self.procs.append(self.shell)
        if wait:
            self.wait_log(self.shelllog, r"desktop shown", timeout)
            time.sleep(1.0)

    def client(self, title, color="#336699", size=(900, 560), maximized=False, full_screen=False, app=None):
        env = dict(self.env)
        env["QT_QPA_PLATFORM"] = "wayland"
        env["QT_QUICK_BACKEND"] = "software"
        binary = "qml6"
        if app:
            # The window's application id is the program's file name: a copy of
            # that name (a link would be resolved to qml6 by Qt).
            link = self.work / "bin" / app
            link.parent.mkdir(exist_ok=True)
            if not link.exists():
                shutil.copy2(os.path.realpath(shutil.which("qml6")), link)
            binary = str(link)
        args = [binary, str(HERE / "client.qml"), "--", f"title={title}", f"color={color}", f"w={size[0]}", f"h={size[1]}",
                f"max={int(maximized)}", f"full={int(full_screen)}"]
        p = subprocess.Popen(args, env=env, stdout=open(self.work / f"client-{len(self.clients)}.log", "w"),
                             stderr=subprocess.STDOUT, start_new_session=True)
        self.clients.append(p)
        return p

    def wait_log(self, path, pattern, timeout):
        end = time.time() + timeout
        while time.time() < end:
            if re.search(pattern, Path(path).read_text(errors="replace")):
                return True
            time.sleep(0.2)
        raise RuntimeError(f"{pattern!r} not in {path} after {timeout} s")

    def set_config(self, group, key, value):
        subprocess.run(["kwriteconfig6", "--file", "selvararc", "--group", group, "--key", key, "--notify", str(value)], env=self.env, check=True)

    def frames_start(self):
        """From now on the probe keeps a record of every frame of the taskbar's surface."""
        for old in list(self.frames.glob("f*.png")) + [self.frames / "done", self.frames / "frames.txt"]:
            old.unlink(missing_ok=True)
        (self.frames / "on").write_text("")
        time.sleep(0.05)

    def frames_stop(self, name):
        """Stops the recording and moves the records into the folder frames-<name>."""
        (self.frames / "on").unlink()
        end = time.time() + 60
        while time.time() < end and not (self.frames / "done").exists():
            time.sleep(0.1)
        if not (self.frames / "done").exists():
            raise RuntimeError("the frame probe did not finish")
        target = self.work / f"frames-{name}"
        if target.exists():
            shutil.rmtree(target)
        target.mkdir()
        for path in self.frames.iterdir():
            if path.name not in ("on", "done"):
                shutil.move(str(path), target / path.name)
        return target

    def mark(self, text):
        """A line in KWin's log: the protocol lines after it belong to this step."""
        self.marks = getattr(self, "marks", 0) + 1
        path = self.work / f"mark{self.marks}.js"
        path.write_text(f'print("TPOS-MARK {text}");')
        name = f"tpos-mark{self.marks}"
        sid = _call(self.bus, "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "loadScript", "ss", (str(path), name))[0]
        _call(self.bus, "org.kde.KWin", f"/Scripting/Script{sid}", "org.kde.kwin.Script", "run")
        _call(self.bus, "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", "s", (name,))

    def screenshot(self, name):
        """The whole virtual screen as the compositor drew it, into <name>.png. Returns the PNG's path, or None
        when the compositor cannot (the QPainter compositor gives no picture)."""
        read_end, write_end = os.pipe()
        fds = Gio.UnixFDList()
        index = fds.append(write_end)
        os.close(write_end)
        msg = Gio.DBusMessage.new_method_call("org.kde.KWin", "/org/kde/KWin/ScreenShot2", "org.kde.KWin.ScreenShot2", "CaptureWorkspace")
        msg.set_body(GLib.Variant("(a{sv}h)", ({"native-resolution": GLib.Variant("b", True)}, index)))
        msg.set_unix_fd_list(fds)
        box = {}

        holder = [msg, fds]
        del msg, fds

        def send():
            box["reply"], _ = self.bus.send_message_with_reply_sync(holder[0], Gio.DBusSendMessageFlags.NONE, 8000, None)
            # Our copy of the write end must go, or the read below never ends.
            holder.clear()

        thread = threading.Thread(target=send)
        thread.start()
        chunks = []
        with os.fdopen(read_end, "rb") as f:
            while True:
                block = f.read(1 << 20)
                if not block:
                    break
                chunks.append(block)
        thread.join()
        reply = box["reply"]
        if reply.get_message_type() == Gio.DBusMessageType.ERROR:
            self.last_screenshot_error = str(reply.get_body())
            return None
        meta = reply.get_body().unpack()[0]
        data = b"".join(chunks)
        width, height, stride = meta["width"], meta["height"], meta["stride"]
        rows = []
        for y in range(height):
            row = data[y * stride:y * stride + width * 4]
            out = bytearray(width * 3)
            out[0::3], out[1::3], out[2::3] = row[2::4], row[1::4], row[0::4]
            rows.append(b"\0" + bytes(out))

        def chunk(kind, body):
            c = struct.pack(">I", len(body)) + kind + body
            return c + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff)

        path = self.work / f"{name}.png"
        path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                         + chunk(b"IDAT", zlib.compress(b"".join(rows), 3)) + chunk(b"IEND", b""))
        return path

    def close(self):
        for c in self.clients:
            try:
                os.killpg(c.pid, signal.SIGKILL)
            except Exception:
                pass
        for p in reversed(self.procs):
            try:
                os.killpg(p.pid, signal.SIGTERM)
            except Exception:
                pass
        time.sleep(0.5)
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
