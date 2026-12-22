#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drives the Terminal in the private session of terminal-shots.sh.

Usage: terminal-driver.py OUT NAME MODE

MODE shots: starts kitty with the files of the package, types a colour test
through kitty's remote control (turned on for this run only), presses the
real shortcuts (new tab, splits) through KWin's fake input protocol (spoken
directly, no client library), and takes pictures of the screen (the X server
KWin is a window of). MODE timing: times the start of kitty, with and without
the shell integration, and of Alacritty, to a first prompt.
"""
import os
import shutil
import socket
import statistics
import struct
import subprocess
import sys
import time
from pathlib import Path

OUT, NAME, MODE = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
WORK = Path(os.environ["WORK"])
KITTY = os.environ["KITTY"]
STAGE = WORK / "stage"
SOCKET = Path(os.environ["XDG_RUNTIME_DIR"]) / "kitty.sock"
KITTEN = str(Path(KITTY).parent / "kitten")

KEY = {"ctrl": 29, "shift": 42, "alt": 56, "t": 20, "d": 32, "c": 46, "v": 47, "w": 17, "n": 49, "1": 2, "2": 3}


class Input:
    """KWin's fake input protocol, as in tests/shell/app-volume-driver.py."""

    def __init__(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
        self.buffer = b""
        self.send(1, 1, struct.pack("I", 2))
        found = {}
        for obj, opcode, body in self.roundtrip(3):
            if obj == 2 and opcode == 0:
                name, length = struct.unpack_from("II", body)
                interface = body[8:8 + length - 1].decode()
                version = struct.unpack_from("I", body, 8 + (length + 3) // 4 * 4)[0]
                found[interface] = (name, version)
        name, version = found["org_kde_kwin_fake_input"]
        self.send(2, 0, struct.pack("I", name) + self.string("org_kde_kwin_fake_input") + struct.pack("II", min(version, 4), 4))
        self.send(4, 0, self.string("test") + self.string("test"))
        self.roundtrip(5)

    @staticmethod
    def string(text):
        data = text.encode() + b"\0"
        return struct.pack("I", len(data)) + data + b"\0" * (-len(data) % 4)

    def send(self, obj, opcode, body):
        self.sock.sendall(struct.pack("II", obj, (8 + len(body)) << 16 | opcode) + body)

    def roundtrip(self, callback):
        self.send(1, 0, struct.pack("I", callback))
        events = []
        while True:
            while len(self.buffer) >= 8:
                obj, word = struct.unpack_from("II", self.buffer)
                size = word >> 16
                if len(self.buffer) < size:
                    break
                body, self.buffer = self.buffer[8:size], self.buffer[size:]
                if obj == 1 and word & 0xFFFF == 0:
                    raise SystemExit(f"wayland error: {body!r}")
                if obj == callback:
                    return events
                events.append((obj, word & 0xFFFF, body))
            self.buffer += self.sock.recv(4096)

    def move(self, x, y):
        self.send(4, 9, struct.pack("ii", x * 256, y * 256))

    def click(self, x, y):
        self.move(x, y)
        time.sleep(0.15)
        self.send(4, 2, struct.pack("II", 0x110, 1))
        time.sleep(0.05)
        self.send(4, 2, struct.pack("II", 0x110, 0))
        time.sleep(0.5)

    def chord(self, *names, pause=1.2):
        codes = [KEY[name] for name in names]
        for code in codes:
            self.send(4, 10, struct.pack("II", code, 1))
            time.sleep(0.03)
        for code in reversed(codes):
            self.send(4, 10, struct.pack("II", code, 0))
            time.sleep(0.03)
        time.sleep(pause)


POINTER = None


def grab(name):
    # A window of a private KWin on an X server in memory is not asked for a
    # new frame while nothing moves: a small movement of the pointer does.
    if POINTER:
        POINTER.move(684, 401)
        time.sleep(0.6)
        POINTER.move(683, 400)
        time.sleep(1.2)
    if SOCKET.exists():
        (OUT / f"{NAME}-{name}.txt").write_text(remote("get-text").stdout)
    subprocess.run(["import", "-display", os.environ["XDISPLAY"], "-window", "root", str(OUT / f"{NAME}-{name}.png")], check=True)


def remote(*args, match=None):
    command = [KITTEN, "@", "--to", f"unix:{SOCKET}", *args]
    return subprocess.run(command, capture_output=True, text=True, timeout=30)


def type_text(text, match=None):
    args = ["send-text"]
    if match:
        args += ["--match", match]
    result = remote(*args, "--", text)
    if result.returncode != 0:
        print("send-text failed:", result.stderr.strip())
    time.sleep(0.8)


COLOUR_TEST = r"""clear
printf '\033[1mNormal and bright colours\033[0m\n'
for i in 0 1 2 3 4 5 6 7; do printf '\033[4%sm   \033[0m' $i; done; printf '  '
for i in 0 1 2 3 4 5 6 7; do printf '\033[10%sm   \033[0m' $i; done; printf '\n'
for i in 1 2 3 4 5 6; do printf '\033[3%smText\033[0m \033[9%smText\033[0m  ' $i $i; done; printf '\n'
printf '\033[1mBold\033[0m \033[3mItalic\033[0m \033[4mUnderline\033[0m \033[4:3mCurly\033[0m \033[9mStrike\033[0m \033[2mDim\033[0m \033[7mReverse\033[0m\n'
awk 'BEGIN{for(i=0;i<72;i++){r=int(255-i*3.4);g=int(i*3.5);b=int(120+i*1.8);printf "\033[48;2;%d;%d;%dm \033[0m",r,g,b};print ""}'
printf 'Box: ┌─┬─┐ │ │ │ └─┴─┘   Arrows: -> => != >= <=   Emoji: 🌿 🌲   Accents: àèìòù é ü ñ\n'
printf 'The quick brown fox jumps over the lazy dog 0123456789 {}[]()<>\n'
ls --color=auto -l /usr/share | head -n 5
"""


def start_kitty(extra=(), command=(), home=None):
    env = dict(os.environ, SHELL="/bin/bash")
    if home:
        env["HOME"] = str(home)
    return subprocess.Popen([KITTY, "--config", str(STAGE / "kitty.conf"), "--title", "Terminal", "-o", "allow_remote_control=socket-only",
                             "--listen-on", f"unix:{SOCKET}", *extra, *command], env=env, stdout=subprocess.DEVNULL, stderr=open(OUT / f"{NAME}-kitty.log", "a"))


def shots():
    if SOCKET.exists():
        SOCKET.unlink()
    (WORK / "home" / "colors.sh").write_text(COLOUR_TEST)
    # The font cache of this private session starts empty: one start fills it,
    # as the first start of a new system does, so that the pictures show a
    # terminal that is not busy with it.
    subprocess.run([KITTY, "--config", "NONE", "sh", "-c", "true"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
    # A window of another colour behind, to show what the glass lets through.
    behind = subprocess.Popen([KITTY, "--config", "NONE", "-o", "background=#ff7a00", "-o", "foreground=#ffffff", "-o", "initial_window_width=200c",
                               "-o", "initial_window_height=60c", "-o", "remember_window_size=no", "--class", "behind", "sh", "-c", "yes 'o o o o o o o o' | head -n 400; sleep 600"],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(6)
    global POINTER
    pointer = POINTER = Input()
    kitty = start_kitty()
    for _ in range(100):
        if SOCKET.exists():
            break
        time.sleep(0.2)
    time.sleep(8)  # the greeting of the system summary
    pointer.click(683, 400)
    grab("1-first-window")
    type_text("bash \"$HOME/colors.sh\"\r")
    time.sleep(6)
    grab("2-colour-test")
    pointer.chord("ctrl", "shift", "t")
    type_text("cd /usr/share && pwd\r")
    pointer.chord("ctrl", "shift", "t")
    type_text("echo third tab\r")
    grab("3-tabs")
    pointer.chord("ctrl", "shift", "d")
    type_text("echo split right && pwd\r")
    pointer.chord("ctrl", "shift", "alt", "d")
    type_text("echo split below\r")
    time.sleep(1)
    grab("4-splits")
    type_text("false; sleep 1; echo after a failed command\r")
    time.sleep(2)
    grab("5-after")
    kitty.terminate()
    behind.terminate()


def timing():
    results = {}
    ready = WORK / "ready"
    home2 = WORK / "home2"
    home2.mkdir(exist_ok=True)
    (home2 / ".bashrc").write_text(f"PROMPT_COMMAND='date +%s%N > {ready}; exit'\nPS1='$ '\n")
    kitty_base = [KITTY, "--config", str(STAGE / "kitty.conf")]
    cases = {
        "kitty with the shell integration": (kitty_base, {"HOME": str(home2), "SHELL": "/bin/bash"}),
        "kitty, the command given": (kitty_base + ["env", f"PROMPT_COMMAND=date +%s%N > {ready}; exit", "bash", "--norc", "-i"], {}),
    }
    alacritty = os.environ.get("ALACRITTY")
    if alacritty:
        cases["alacritty, the command given"] = ([alacritty, "--config-file", "/etc/xdg/alacritty/alacritty.toml", "-e", "env",
                                                  f"PROMPT_COMMAND=date +%s%N > {ready}; exit", "bash", "--norc", "-i"], {})
    cases["kitty --single-instance, second window"] = (kitty_base + ["--single-instance", "env", f"PROMPT_COMMAND=date +%s%N > {ready}; exit", "bash", "--norc", "-i"], {})
    primary = None
    for label, (command, extra_env) in cases.items():
        if "single-instance" in label:
            # The first window stays open; the ones measured join it.
            primary = subprocess.Popen(kitty_base + ["--single-instance", "sleep", "900"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(6)
        times = []
        for round_number in range(9):  # the first is the cold one: nothing of this session is cached
            if ready.exists():
                ready.unlink()
            started = time.time_ns()
            process = subprocess.Popen(command, env=dict(os.environ, **extra_env), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for _ in range(300):
                if ready.exists() and ready.read_text().strip():
                    break
                time.sleep(0.01)
            else:
                process.kill()
                continue
            times.append((int(ready.read_text().strip()) - started) / 1e6)
            process.wait(timeout=20)
            time.sleep(0.3)
        results[label] = times
    if primary:
        primary.terminate()
    lines = []
    for label, times in results.items():
        if times:
            lines.append(f"{label}: first {times[0]:.0f} ms; later runs median {statistics.median(times[1:]):.0f} ms, min {min(times[1:]):.0f}, max {max(times[1:]):.0f} ({len(times)} runs)")
    (OUT / f"{NAME}-timing.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


def probe():
    """What fastfetch leaves unread in the terminal (its terminal-version query)."""
    leftover = WORK / "leftover"
    script = ("fastfetch > /dev/null; sleep 2; stty raw -echo -F /dev/tty; "
              f"timeout 2 dd bs=1 count=120 of={leftover} 2>/dev/null; stty sane")
    process = subprocess.Popen([KITTY, "--config", str(STAGE / "kitty.conf"), "sh", "-c", script], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    process.wait(timeout=60)
    data = leftover.read_bytes() if leftover.exists() else b""
    (OUT / f"{NAME}-probe.txt").write_text(repr(data) + "\n")
    print("left unread:", repr(data))


MOCK = r"""
import sys
import dbus, dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib
DBusGMainLoop(set_as_default=True)
log = open(sys.argv[1], "a", buffering=1)
class Notifications(dbus.service.Object):
    @dbus.service.method("org.freedesktop.Notifications", out_signature="as")
    def GetCapabilities(self):
        return ["body", "actions", "icon-static"]
    @dbus.service.method("org.freedesktop.Notifications", out_signature="ssss")
    def GetServerInformation(self):
        return ("mock", "test", "1", "1.2")
    @dbus.service.method("org.freedesktop.Notifications", in_signature="susssasa{sv}i", out_signature="u")
    def Notify(self, app, replaces, icon, summary, body, actions, hints, timeout):
        log.write(f"Notify app={str(app)!r} summary={str(summary)!r} body={str(body)!r} icon={str(icon)!r} entry={str(hints.get('desktop-entry'))!r}\n")
        return 7
    @dbus.service.method("org.freedesktop.Notifications", in_signature="u")
    def CloseNotification(self, ident):
        pass
bus = dbus.SessionBus()
name = dbus.service.BusName("org.freedesktop.Notifications", bus)
Notifications(bus, "/org/freedesktop/Notifications")
GLib.MainLoop().run()
"""


def notify():
    """A long command that ends in a window nobody looks at is announced through the notification service."""
    log = WORK / "notifications.log"
    mock = subprocess.Popen([sys.executable, "-c", MOCK, str(log)])
    time.sleep(2)
    if SOCKET.exists():
        SOCKET.unlink()
    subprocess.run([KITTY, "--config", "NONE", "sh", "-c", "true"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
    behind = subprocess.Popen([KITTY, "--config", "NONE", "-o", "initial_window_width=200c", "-o", "initial_window_height=60c", "-o", "remember_window_size=no", "--class", "behind", "sh", "-c", "sleep 600"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(4)
    pointer = Input()
    home = WORK / "g-notify"
    home.mkdir(exist_ok=True)
    (home / ".bashrc").write_text("PS1='$ '\n")
    kitty = start_kitty(home=home)
    for _ in range(100):
        if SOCKET.exists():
            break
        time.sleep(0.2)
    time.sleep(6)
    type_text("echo ready-to-wait\r")
    pointer.click(100, 400)  # a click in the window of the other one: this one is not in use
    time.sleep(1)
    remote("send-text", "--", "sleep 22; echo finished\r")
    time.sleep(32)
    text = log.read_text() if log.exists() else ""
    (OUT / f"{NAME}-notify.txt").write_text(text)
    print("notifications received:\n" + (text or "(none)"))
    kitty.terminate()
    behind.terminate()
    mock.terminate()


def old_graphics():
    """kitty on graphics that stop at OpenGL 3.0 (Mesa told to say so): it must refuse, which is what the first login checks."""
    result = subprocess.run([KITTY, "--config", "NONE", "sh", "-c", "true"], env=dict(os.environ, MESA_GL_VERSION_OVERRIDE="3.0", MESA_GLSL_VERSION_OVERRIDE="130"),
                            capture_output=True, text=True, timeout=120)
    lines = [line for line in (result.stdout + result.stderr).splitlines() if "systemd scope" not in line and "portal" not in line and "Notifications" not in line][-6:]
    (OUT / f"{NAME}-gl30.txt").write_text(f"exit {result.returncode}\n" + "\n".join(lines) + "\n")
    print(f"exit {result.returncode}", *lines, sep="\n")


def blur():
    """Whether kitty asks the compositor for the blur behind the window (the Wayland requests of its first seconds)."""
    trace = OUT / f"{NAME}-wayland.txt"
    with open(trace, "w") as handle:
        subprocess.run([KITTY, "--config", str(STAGE / "kitty.conf"), "sh", "-c", "sleep 3"], env=dict(os.environ, WAYLAND_DEBUG="client"), stdout=subprocess.DEVNULL, stderr=handle, timeout=120)
    lines = [line.strip()[:160] for line in trace.read_text(errors="replace").splitlines() if "kwin_blur" in line]
    (OUT / f"{NAME}-blur.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines) or "(no blur request)")
    trace.unlink()


def garbage():
    """Whether the first prompt shows anything nobody typed, with and without the shell integration."""
    lines = []
    variants = []
    for name, body in (("plain", "fastfetch -s Terminal --logo none"), ("after 1 s", "sleep 1; fastfetch -s Terminal --logo none"), ("no version", "fastfetch -s Terminal --logo none --detect-version false")):
        folder = WORK / ("g-" + name.replace(" ", "-"))
        folder.mkdir(exist_ok=True)
        (folder / ".bashrc").write_text(f"echo \"V=$TERM_PROGRAM_VERSION\"\n{body}\nPS1='$ '\n")
        variants.append((f"integration on, {name}", [], folder))
    variants = [(label, extra, home) for label, extra, home in variants if "plain" in label]
    variants.append(("plain with TERM_PROGRAM", ["-o", "env=TERM_PROGRAM=kitty", "-o", "env=TERM_PROGRAM_VERSION=0.41.1"], WORK / "g-plain"))
    variants.append(("plain with TERM_PROGRAM_VERSION only", ["-o", "env=TERM_PROGRAM_VERSION=0.41.1"], WORK / "g-plain"))
    variants.append(("plain again", [], WORK / "g-plain"))
    for label, extra, home in variants:
        if SOCKET.exists():
            SOCKET.unlink()
        process = start_kitty(extra, home=home)
        for _ in range(100):
            if SOCKET.exists():
                break
            time.sleep(0.2)
        time.sleep(8)
        text = remote("get-text").stdout
        prompt = [line for line in text.splitlines() if line.strip()][-5:]
        lines.append(f"{label}: {prompt}")
        process.terminate()
        process.wait(timeout=20)
    (OUT / f"{NAME}-garbage.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


if MODE == "shots":
    shots()
elif MODE == "timing":
    timing()
elif MODE == "blur":
    blur()
elif MODE == "gl30":
    old_graphics()
elif MODE == "notify":
    notify()
elif MODE == "garbage":
    garbage()
elif MODE == "probe":
    probe()
else:
    raise SystemExit(f"mode {MODE}")
