#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drives the live ISO and the system it installs in QEMU (ADR-0184).

Usage: isotest.py live FIRMWARE ENTRY      boot the ISO, choose ENTRY (try or
                                           install) in the boot menu, check the
                                           live session
       isotest.py install FIRMWARE         install on an empty disk, offline
       isotest.py firstboot FIRMWARE       boot the installed system in the
                                           test VM started by devvm.sh, log
                                           in, check Welcome, prepare it for
                                           make smoke and make privacy

FIRMWARE is uefi (OVMF with Secure Boot on and the Microsoft keys) or bios
(SeaBIOS). Files and screenshots go to out/iso-test/<FIRMWARE>/; the test
VM's disk and firmware variables are in out/iso-test/<FIRMWARE>/vm/, where
devvm.sh finds them with DEVVM_INSTANCE=<FIRMWARE>.

The environment gives the ISO (ISOTEST_ISO), the firmware files
(ISOTEST_OVMF_CODE, ISOTEST_OVMF_VARS), the QEMU program (ISOTEST_QEMU,
default qemu-system-x86_64), the graphics card (ISOTEST_DISPLAY, vga or
virtio, default vga), the installed user's name and
password (ISOTEST_USER, ISOTEST_PASSWORD) and the SSH public key that
make smoke uses (ISOTEST_SSH_PUBKEY). Exits non-zero on the first failed
check, after saving a screenshot of it.
"""

import json
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "out" / "iso-test"
LIVE_USER, LIVE_PASSWORD = "user", "live"
ACCENT = (0x2F, 0xAE, 0x85)

# US layout: characters to QEMU qcodes, with Shift when needed.
KEYS = {c: (c, False) for c in "abcdefghijklmnopqrstuvwxyz0123456789"}
KEYS.update({c.upper(): (c, True) for c in "abcdefghijklmnopqrstuvwxyz"})
KEYS.update({
    " ": ("spc", False), "-": ("minus", False), "_": ("minus", True),
    ".": ("dot", False), ",": ("comma", False), "/": ("slash", False),
    "=": ("equal", False), ":": ("semicolon", True), ";": ("semicolon", False),
    "!": ("1", True), "@": ("2", True), "#": ("3", True), "$": ("4", True),
    "?": ("slash", True), "'": ("apostrophe", False), '"': ("apostrophe", True),
    "|": ("backslash", True), "&": ("7", True), "*": ("8", True), "(": ("9", True),
    ")": ("0", True), "{": ("bracket_left", True), "}": ("bracket_right", True),
    "\n": ("ret", False),
})


class Failure(Exception):
    pass


def socket_path(path):
    """A Unix socket path shorter than the kernel's 108 bytes: a working
    copy deep in the home directory gets its sockets in /tmp instead."""
    if len(str(path)) < 100:
        return path
    import hashlib
    short = Path("/tmp") / ("isotest-%s-%s" % (hashlib.sha1(str(path).encode()).hexdigest()[:12], path.name))
    return short


def log(message):
    print("[%s] %s" % (time.strftime("%H:%M:%S"), message), flush=True)


def connect_unix(path):
    """A connected socket to the UNIX socket PATH. A path longer than
    sun_path (108 bytes, reached in deep working copies) is reached through
    its directory's descriptor in /proc/self/fd."""
    sock = socket.socket(socket.AF_UNIX)
    path = str(path)
    if len(path.encode()) < 100:
        sock.connect(path)
        return sock
    directory = os.open(os.path.dirname(path), os.O_RDONLY | os.O_DIRECTORY)
    try:
        sock.connect("/proc/self/fd/%d/%s" % (directory, os.path.basename(path)))
    finally:
        os.close(directory)
    return sock


class Qmp:
    def __init__(self, path, timeout=60):
        end = time.time() + timeout
        while True:
            try:
                self.sock = connect_unix(path)
                break
            except OSError as error:
                if time.time() > end:
                    raise Failure("no QMP socket at %s (%s)" % (path, error))
                time.sleep(0.5)
        self.stream = self.sock.makefile("rw")
        self.stream.readline()
        self.call("qmp_capabilities")

    def call(self, command, arguments=None):
        message = {"execute": command}
        if arguments is not None:
            message["arguments"] = arguments
        self.stream.write(json.dumps(message) + "\n")
        self.stream.flush()
        while True:
            reply = json.loads(self.stream.readline())
            if "event" in reply:
                continue
            if "error" in reply:
                raise Failure("QMP %s: %s" % (command, reply["error"]))
            return reply.get("return")

    def key(self, code, down):
        self.call("input-send-event", {"events": [{"type": "key", "data": {
            "down": down, "key": {"type": "qcode", "data": code}}}]})

    def keys(self, *qcodes):
        """A key combination: each key pressed in order, released in reverse.
        Separate down and up events: send-key loses keys in Xwayland
        windows."""
        for code in qcodes:
            self.key(code, True)
            time.sleep(0.04)
        for code in reversed(qcodes):
            self.key(code, False)
            time.sleep(0.02)
        time.sleep(0.06)

    def click(self, x, y, width, height):
        """A left click at screen pixel x, y through the absolute pointer."""
        events = [{"type": "abs", "data": {"axis": "x", "value": int(x * 32767 / width)}},
                  {"type": "abs", "data": {"axis": "y", "value": int(y * 32767 / height)}}]
        self.call("input-send-event", {"events": events})
        time.sleep(0.2)
        for down in (True, False):
            self.call("input-send-event", {"events": [{"type": "btn", "data": {"down": down, "button": "left"}}]})
            time.sleep(0.1)
        time.sleep(0.6)

    def type(self, text):
        for char in text:
            code, shift = KEYS[char]
            self.keys("shift", code) if shift else self.keys(code)

    def screenshot(self, path):
        ppm = Path(str(path) + ".ppm")
        self.call("screendump", {"filename": str(ppm)})
        for _ in range(50):
            if ppm.exists() and ppm.stat().st_size > 0:
                break
            time.sleep(0.1)
        time.sleep(0.2)
        image = Image.open(ppm).convert("RGB")
        image.save(path)
        ppm.unlink()
        return image


class Serial:
    """A shell on the guest's first serial port, through QEMU's socket."""

    def __init__(self, path, timeout=60):
        end = time.time() + timeout
        while True:
            try:
                self.sock = connect_unix(path)
                break
            except OSError as error:
                if time.time() > end:
                    raise Failure("no serial socket at %s (%s)" % (path, error))
                time.sleep(0.5)
        self.sock.settimeout(0.5)
        self.buffer = b""

    def read_until(self, pattern, timeout):
        end = time.time() + timeout
        regex = re.compile(pattern)
        while time.time() < end:
            try:
                data = self.sock.recv(65536)
                if data:
                    self.buffer += data
            except socket.timeout:
                pass
            match = regex.search(self.buffer)
            if match:
                return match
        return None

    def send(self, text):
        self.sock.sendall(text.encode())

    def login(self, user, password, timeout=600):
        self.buffer = b""
        self.send("\r")
        if not self.read_until(rb"login: ?$", timeout):
            raise Failure("no login prompt on the serial console")
        for _ in range(3):
            self.buffer = b""
            self.send(user + "\r")
            if self.read_until(rb"[Pp]assword: ?$", 20):
                self.buffer = b""
                self.send(password + "\r")
                if self.read_until(rb"[$#] ?$", 30):
                    self.run("stty -echo cols 250; export TERM=dumb PAGER=cat SYSTEMD_PAGER=")
                    return
            self.send("\r")
            self.read_until(rb"login: ?$", 30)
        raise Failure("could not log in as %s on the serial console" % user)

    def run(self, command, timeout=120, check=False):
        marker = "__ISOTEST_%d__" % int(time.time() * 1000)
        self.buffer = b""
        self.send("%s; echo %s$?\r" % (command, marker))
        match = self.read_until((marker + r"(\d+)").encode(), timeout)
        if not match:
            raise Failure("command timed out: %s" % command)
        output = self.buffer[:match.start()].decode(errors="replace")
        output = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", output).replace("\r", "")
        # Drop the echoed command line when echo was still on.
        lines = [line for line in output.split("\n") if marker not in line]
        status = int(match.group(1))
        self.read_until(rb"[$#] ?$", 5)
        if check and status != 0:
            raise Failure("command failed (%d): %s\n%s" % (status, command, "\n".join(lines)))
        return status, "\n".join(lines).strip()


def secure_boot_state(serial):
    """The last byte of the SecureBoot EFI variable: "1" when it is on."""
    _, state = serial.run("od -An -t u1 /sys/firmware/efi/efivars/SecureBoot-* | awk '{print $NF}'")
    log("Secure Boot: %s" % (state.strip() or "unknown"))
    return state.strip()


def accent_pixels(image):
    count = 0
    for r, g, b in image.getdata():
        if abs(r - ACCENT[0]) < 40 and abs(g - ACCENT[1]) < 45 and abs(b - ACCENT[2]) < 45:
            count += 1
    return count


def menu_visible(image, max_width=1024):
    """Our boot menus show a long horizontal line in the accent: the border
    of GRUB's highlighted entry, or isolinux's highlight bar. The splash's
    logo has none."""
    width, height = image.size
    # Boot menus draw at 800x600 (GRUB) or 640x480 (isolinux); the login
    # screen's password field has an accent border too, on the full screen.
    if max_width and width > max_width:
        return False
    if width > 1024:
        image = image.resize((width // 2, height // 2))
        width, height = image.size
        run_length = 100
    else:
        run_length = 200
    pixels = image.load()
    for y in range(0, height, 2):
        run = 0
        for x in range(width):
            r, g, b = pixels[x, y]
            if abs(r - ACCENT[0]) < 50 and abs(g - ACCENT[1]) < 60 and abs(b - ACCENT[2]) < 60:
                run += 1
                if run >= run_length:
                    return True
            else:
                run = 0
    return False


def variation(image):
    small = image.convert("L").resize((160, 90))
    values = list(small.get_flattened_data()) if hasattr(small, "get_flattened_data") else list(small.getdata())
    mean = sum(values) / len(values)
    return sum(abs(v - mean) for v in values) / len(values)


def display_device():
    """The guest's graphics card. ISOTEST_DISPLAY=virtio gives it a
    virtio-gpu card with VGA compatibility (the boot menus still show)
    instead of the standard VGA card, to tell a fault of the bochs driver
    from one of the session start (ADR-0433)."""
    display = os.environ.get("ISOTEST_DISPLAY", "vga")
    if display == "vga":
        return "VGA,edid=on,xres=1280,yres=800"
    if display == "virtio":
        return "virtio-vga,edid=on,xres=1280,yres=800"
    raise Failure("ISOTEST_DISPLAY must be vga or virtio, not %s" % display)


class Machine:
    """QEMU started by this script: the live ISO, optionally with a disk."""

    def __init__(self, firmware, name, disk=None, cdrom=True, bootindex=True, extra_disks=()):
        self.firmware = firmware
        self.dir = OUT / firmware
        self.dir.mkdir(parents=True, exist_ok=True)
        self.name = name
        self.qmp_path = socket_path(self.dir / ("%s.qmp" % name))
        self.serial_path = socket_path(self.dir / ("%s.serial" % name))
        self.serial_log = self.dir / ("%s-serial.log" % name)
        for path in (self.qmp_path, self.serial_path):
            if path.exists():
                path.unlink()
        args = [os.environ.get("ISOTEST_QEMU", "qemu-system-x86_64"), "-name", "isotest-" + name,
                "-machine", "q35,accel=kvm" + (",smm=on" if firmware == "uefi" else ""),
                "-cpu", "host", "-smp", "2", "-m", "4096",
                "-device", display_device(),
                "-device", "qemu-xhci", "-device", "usb-tablet", "-device", "usb-kbd",
                "-nic", "none", "-display", "none",
                "-qmp", "unix:%s,server=on,wait=off" % self.qmp_path,
                "-chardev", "socket,id=serial0,path=%s,server=on,wait=off,logfile=%s"
                % (self.serial_path, self.serial_log),
                "-serial", "chardev:serial0"]
        if firmware == "uefi":
            vars_path = self.dir / "vm" / "efivars.fd"
            vars_path.parent.mkdir(parents=True, exist_ok=True)
            if not vars_path.exists():
                vars_path.write_bytes(Path(os.environ["ISOTEST_OVMF_VARS"]).read_bytes())
            args += ["-global", "driver=cfi.pflash01,property=secure,value=on",
                     "-drive", "if=pflash,format=raw,unit=0,readonly=on,file=%s"
                     % os.environ["ISOTEST_OVMF_CODE"],
                     "-drive", "if=pflash,format=raw,unit=1,file=%s" % vars_path]
        if cdrom:
            args += ["-drive", "if=none,id=cd,format=raw,media=cdrom,readonly=on,file=%s"
                     % os.environ["ISOTEST_ISO"],
                     "-device", "virtio-scsi-pci", "-device", "scsi-cd,drive=cd,bootindex=1"]
        if disk:
            # Without a boot index the firmware follows its own boot order
            # (the dual-boot test, ADR-0324); with one, OVMF sorts the order
            # by the devices' indexes at every start.
            args += ["-drive", "if=none,id=disk0,format=qcow2,file=%s" % disk,
                     "-device", "virtio-blk-pci,drive=disk0" + (",bootindex=2" if bootindex else "")]
        # More disks after it, (path, format) each, never with a boot index
        # (tests/vm/restart-other: another system's disk, a disk of files).
        for number, (path, image_format) in enumerate(extra_disks, 1):
            args += ["-drive", "if=none,id=extra%d,format=%s,file=%s" % (number, image_format, path),
                     "-device", "virtio-blk-pci,drive=extra%d" % number]
        log("starting %s (%s)" % (name, firmware))
        self.process = subprocess.Popen(args, stdout=subprocess.DEVNULL,
                                        stderr=open(self.dir / ("%s-qemu.log" % name), "w"))
        try:
            self.qmp = Qmp(self.qmp_path)
            self.serial = Serial(self.serial_path)
        except Failure:
            # Callers stop the machine only once it is constructed.
            self.process.kill()
            self.process.wait(30)
            raise

    def shot(self, label):
        path = self.dir / ("%s-%s.png" % (self.name, label))
        image = self.qmp.screenshot(path)
        log("screenshot %s" % path.relative_to(REPO))
        return image

    def fail(self, message):
        try:
            self.shot("failure")
        except Exception:
            pass
        raise Failure(message)

    def stop(self):
        if self.process.poll() is None:
            try:
                self.qmp.call("quit")
            except Exception:
                self.process.kill()
            self.process.wait(30)


def choose_boot_entry(machine, entry, timeout=60):
    """Wait for our boot menu (the accent of the highlight and the logo),
    photograph it, and start ENTRY by its hotkey (Try starts by itself)."""
    end = time.time() + timeout
    while time.time() < end:
        image = machine.qmp.screenshot(machine.dir / "probe.png")
        if menu_visible(image):
            time.sleep(0.7)
            machine.shot("boot-menu")
            if entry == "install":
                machine.qmp.keys("i")
                time.sleep(0.4)
                if machine.firmware == "bios":
                    machine.qmp.keys("ret")
            return
        time.sleep(0.3)
    machine.fail("the boot menu did not appear within %d s" % timeout)


def watch_splash(machine, timeout=60):
    """Photograph the boot splash: the first screen after the menu that is
    not blank and is no longer the menu."""
    time.sleep(2)
    end = time.time() + timeout
    while time.time() < end:
        image = machine.qmp.screenshot(machine.dir / "probe.png")
        if variation(image) > 1.5:
            machine.shot("splash")
            return
        time.sleep(0.5)
    log("no splash seen (the boot may have been too fast to catch it)")


def live_session(machine, entry):
    machine.serial.login(LIVE_USER, LIVE_PASSWORD)
    deadline = time.time() + 240
    # The live session opens only the installer, from either entry (ADR-0205).
    process = "calamares"
    while time.time() < deadline:
        _, shell = machine.serial.run("pgrep -u %s -x %s-shell" % (LIVE_USER, os.environ["DISTRO_ID"]))
        _, app = machine.serial.run("pgrep -f %s" % process)
        if shell and app:
            break
        time.sleep(5)
    else:
        _, state = machine.serial.run("export XDG_RUNTIME_DIR=/run/user/$(id -u); "
                                      "systemctl --user status %s-shell --no-pager | head -8; "
                                      "journalctl --user -b --no-pager | tail -n 60; pgrep -a -u %s"
                                      % (os.environ["DISTRO_ID"], LIVE_USER), timeout=60)
        # The session may never have started (no autologin): the display
        # manager's side and the system's warnings too.
        _, system = machine.serial.run("loginctl list-sessions --no-legend; "
                                       "sudo journalctl -b -u sddm --no-pager | tail -n 80; "
                                       "sudo journalctl -b -p warning --no-pager | tail -n 120; "
                                       "free -m; uptime", timeout=90)
        # What the session itself printed before it ended, and the live
        # user and boot set-up it depends on.
        _, own = machine.serial.run("tail -n 80 ~%s/.local/share/sddm/wayland-session.log; "
                                    "id %s; ls -la ~%s | head -20; "
                                    "sudo journalctl -b --no-pager -o short-monotonic | grep -E 'live-config|adduser|sddm|zram|user@' | head -n 80"
                                    % (LIVE_USER, LIVE_USER, LIVE_USER), timeout=90)
        (machine.dir / ("%s-session.log" % machine.name)).write_text(state + "\n" + system + "\n" + own + "\n")
        # The whole boot's journal and the display manager's settings, for
        # a failure that shows only in some boots (ADR-0433).
        _, journal = machine.serial.run("sudo journalctl -b --no-pager -o short-monotonic; "
                                        "grep -r . /etc/sddm.conf /etc/sddm.conf.d; "
                                        "ls -la /var/lib/live/config ~%s/.local/share/sddm; "
                                        "systemctl status live-config sddm --no-pager"
                                        % LIVE_USER, timeout=300)
        (machine.dir / ("%s-journal.log" % machine.name)).write_text(journal + "\n")
        machine.shot("session-failure")
        machine.fail("the live session did not show %s (see %s-session.log)" % (process, machine.name))
    if os.environ.get("ISOTEST_LIVE_TRACE") == "1":
        # The order in which the live user, the text consoles and the login
        # screen came up, kept for every boot of test-live-loop.sh (ADR-0433).
        _, trace = machine.serial.run("sudo journalctl -b --no-pager -o short-monotonic | "
                                      "grep -E 'live-config|getty@|autovt@|sddm|New session|Removed session|tty[0-9]' | head -n 120",
                                      timeout=90)
        (machine.dir / ("%s-trace.log" % machine.name)).write_text(trace + "\n")
    time.sleep(15)
    machine.shot("desktop-" + entry)
    _, kernel = machine.serial.run("cat /proc/cmdline")
    for word in ("quiet", "splash"):
        if word not in kernel.split():
            machine.fail("the live boot is not silent: %s" % kernel)
    log("live session up with %s" % process)


def cmd_live(firmware, entry):
    # ISOTEST_LIVE_LIKE_INSTALL=1 starts the live system as the install
    # phase does: with an empty disk, logging in on the serial console as
    # soon as it asks, without waiting for the splash (test-live-loop.sh).
    like_install = os.environ.get("ISOTEST_LIVE_LIKE_INSTALL") == "1"
    disk = None
    if like_install:
        disk = OUT / firmware / "vm" / "live-loop-disk.qcow2"
        disk.parent.mkdir(parents=True, exist_ok=True)
        if disk.exists():
            disk.unlink()
        subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", str(disk), "32G"], check=True)
    machine = Machine(firmware, "live-" + entry, disk=disk)
    try:
        choose_boot_entry(machine, entry)
        if not like_install:
            watch_splash(machine)
        live_session(machine, entry)
        if firmware == "uefi" and secure_boot_state(machine.serial) != "1":
            machine.fail("Secure Boot is not on in the live system")
    finally:
        machine.stop()
        if disk and disk.exists():
            disk.unlink()


# Calamares on the test VM's 1280x800 screen, driven by clicks at the places
# of its controls (its window opens centred, the same on every run) and by
# typing: Next and Install share the place at the bottom right.
SCREEN = (1280, 800)
# The installer's own pages (ADR-0257), measured at 1280x800.
NEXT = (1075, 663)
# The label of the check box: clicking it ticks the box wherever the style
# draws the indicator (since the Kvantum style the label sits at 380-470, 260).
BETA_CONFIRM = (424, 261)
# Our Disk page (ADR-0410): the first way to install, under the disk's
# drawing and its one-line legend. On an empty disk it is "Erase the whole
# disk", already chosen; next to another system it is "Install next to".
DISK_FIRST_OPTION = (600, 317)
# ISOTEST_ENCRYPT=1: the encryption card under the chosen way (empty disk),
# then the two password fields it reveals (the page scrolls them and their
# warning into view).
ENCRYPT = (726, 493)
DISK_PASSWORD = (546, 524)
DISK_REPEAT = (936, 524)
FULL_NAME = (838, 190)
PASSWORD = (690, 342)
REPEAT_PASSWORD = (985, 342)


def encrypted():
    """ISOTEST_ENCRYPT=1 installs an encrypted system, with the user's
    password as the disk password (ADR-0411)."""
    return os.environ.get("ISOTEST_ENCRYPT") == "1"


def click(machine, place):
    machine.qmp.click(place[0], place[1], *SCREEN)


def calamares_next(machine, label, wait=4):
    time.sleep(wait)
    machine.shot("installer-" + label)
    click(machine, NEXT)


def cmd_install(firmware):
    disk = OUT / firmware / "vm" / "disk.qcow2"
    disk.parent.mkdir(parents=True, exist_ok=True)
    if disk.exists():
        disk.unlink()
    subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", str(disk), "32G"], check=True)
    user, password = os.environ["ISOTEST_USER"], os.environ["ISOTEST_PASSWORD"]
    machine = Machine(firmware, "install", disk=disk)
    try:
        choose_boot_entry(machine, "install")
        live_session(machine, "install")
        # The welcome page checks the requirements first.
        time.sleep(15)
        calamares_next(machine, "welcome")
        time.sleep(3)
        machine.shot("installer-beta-empty")
        click(machine, BETA_CONFIRM)
        calamares_next(machine, "beta", wait=2)
        calamares_next(machine, "location")
        calamares_next(machine, "keyboard")
        calamares_next(machine, "systems", wait=6)
        time.sleep(4)
        machine.shot("installer-partition-empty")
        click(machine, DISK_FIRST_OPTION)
        if encrypted():
            time.sleep(2)
            click(machine, ENCRYPT)
            time.sleep(2)
            click(machine, DISK_PASSWORD)
            machine.qmp.type(password)
            click(machine, DISK_REPEAT)
            machine.qmp.type(password)
        calamares_next(machine, "partition", wait=4)
        time.sleep(3)
        machine.shot("installer-users-empty")
        # The full name first (the login and computer names follow from
        # it), then the password twice.
        click(machine, FULL_NAME)
        machine.qmp.type(user)
        click(machine, PASSWORD)
        machine.qmp.type(password)
        click(machine, REPEAT_PASSWORD)
        machine.qmp.type(password)
        calamares_next(machine, "users", wait=2)
        calamares_next(machine, "apps", wait=3)
        time.sleep(3)
        # The summary's main button is Install; there is no confirmation
        # dialog (prompt-install: false).
        machine.shot("installer-confirm")
        # The User and Apps choices must have reached the installer's job files.
        job_files = "/tmp/%s-installer" % os.environ["DISTRO_ID"]
        saved, _ = machine.serial.run("sudo python3 -c 'import json, sys; [json.load(open(f)) for f in sys.argv[1:]]' %s/user.json %s/apps.json" % (job_files, job_files))
        if saved != 0:
            machine.fail("the installer did not save the User or Apps choices")
        click(machine, NEXT)
        log("installing")
        log_path = "/root/.cache/calamares/session.log"
        deadline = time.time() + 1800
        last = ""
        moment = 0
        while time.time() < deadline:
            time.sleep(20)
            # Several moments of the installation: slideshow, progress, status.
            moment += 1
            if moment <= 6:
                machine.shot("installer-progress-%d" % moment)
            _, tail = machine.serial.run("sudo tail -n 1 %s | cut -c1-160" % log_path)
            if tail != last:
                log("installer: %s" % tail.strip())
                last = tail
            # The last job unmounts the new system; a failure shows a message.
            failed, _ = machine.serial.run("sudo grep -q -i -E 'installation failed|Job .* failed' %s" % log_path)
            if failed == 0:
                machine.serial.run("sudo cp %s /tmp/session.log && sudo chmod 644 /tmp/session.log" % log_path)
                _, session = machine.serial.run("tail -n 80 /tmp/session.log", timeout=60)
                (machine.dir / "calamares-session-tail.log").write_text(session + "\n")
                machine.fail("the installer reported a failure, see calamares-session-tail.log")
            done, _ = machine.serial.run("sudo grep -q -E 'Starting job .*(Unmount|unmount)' %s" % log_path)
            if done == 0:
                time.sleep(30)
                break
        else:
            machine.fail("the installation did not finish within 30 minutes")
        time.sleep(5)
        machine.shot("installer-finished")
        _, errors = machine.serial.run("sudo grep -n -i -E 'error|failed|traceback' %s | grep -v -i -E 'no error|errors=remount|0 errors' | tail -n 40" % log_path)
        (machine.dir / "calamares-errors.txt").write_text(errors + "\n")
        machine.serial.run("sudo cp %s /tmp/session.log && sudo chmod 644 /tmp/session.log" % log_path)
        _, session = machine.serial.run("cat /tmp/session.log | tail -n 400", timeout=60)
        (machine.dir / "calamares-session-tail.log").write_text(session + "\n")
        _, failed = machine.serial.run("sudo grep -c -E 'Job .* failed|Installation Failed|job failed' %s" % log_path)
        if failed.strip() not in ("", "0"):
            machine.fail("the installer reported a failed job, see calamares-errors.txt")
        add_serial_console(machine)
    finally:
        machine.stop()
    log("installed on %s" % disk.relative_to(REPO))


def add_serial_console(machine):
    """Test instrumentation, before the first boot: the installed system
    gets a shell on the serial port (kernel console), so the test can log
    in without a network; nothing else changes."""
    unlock = ""
    if encrypted():
        # The installer leaves the new system's mapping open; otherwise it
        # is opened with the password.
        unlock = ("if ! ls /dev/mapper/luks-* >/dev/null 2>&1; then "
                  "luks=$(sudo blkid -t TYPE=crypto_LUKS -o device | head -n1); "
                  "printf %%s %s | sudo cryptsetup open \"$luks\" isotest-root -; fi; " % sh_quote(os.environ["ISOTEST_PASSWORD"]))
    script = (
        "set -e; " + unlock + "root=$(sudo blkid -t TYPE=btrfs -o device | head -n1); "
        "sudo mkdir -p /mnt/target; sudo mount -o subvol=@ \"$root\" /mnt/target; "
        "for d in dev proc sys run; do sudo mount --rbind /$d /mnt/target/$d; done; "
        "[ -d /sys/firmware/efi ] && sudo mount -t efivarfs efivarfs /mnt/target/sys/firmware/efi/efivars 2>/dev/null || true; "
        "sudo chroot /mnt/target sh -c 'mount -a 2>/dev/null; "
        "printf \"%s\\n\" \"GRUB_CMDLINE_LINUX=\\\"\\$GRUB_CMDLINE_LINUX console=ttyS0,115200 console=tty0 plymouth.ignore-serial-consoles\\\"\" > /etc/default/grub.d/99-isotest.cfg; "
        "update-grub'"
    )
    machine.serial.run("bash -c %s" % sh_quote(script), timeout=300, check=True)
    machine.serial.run("sync; sudo umount -R /mnt/target", timeout=120)
    if encrypted():
        machine.serial.run("[ ! -e /dev/mapper/isotest-root ] || sudo cryptsetup close isotest-root", timeout=60)


def sh_quote(text):
    return "'" + text.replace("'", "'\\''") + "'"


def cmd_firstboot(firmware):
    """The installed system in the test VM (devvm.sh start, network
    attached): GRUB menu, splash, login, Welcome; then what make smoke and
    make privacy need on it."""
    vm = OUT / firmware / "vm"
    qmp = Qmp(vm / "qmp.sock")
    serial = Serial(vm / "serial.sock")
    machine = type("Started", (), {})()
    machine.dir, machine.name, machine.qmp, machine.serial = OUT / firmware, "installed", qmp, serial
    machine.firmware = firmware
    machine.shot = lambda label: Machine.shot(machine, label)
    machine.fail = lambda message: Machine.fail(machine, message)
    user, password = os.environ["ISOTEST_USER"], os.environ["ISOTEST_PASSWORD"]
    if encrypted():
        # GRUB opens the encrypted system itself and asks for its password
        # in text mode before anything else (ADR-0411).
        time.sleep(25)
        machine.shot("grub-password")
        qmp.type(password)
        qmp.keys("ret")
        log("disk password typed in GRUB")
    # The menu is hidden on the installed system (ADR-0164) and GRUB starts
    # the system at once; it is photographed when it shows, which it does
    # not by default. The boot itself is checked by the splash, the login
    # screen and the session below.
    end = time.time() + 8
    while time.time() < end:
        time.sleep(0.5)
        image = qmp.screenshot(machine.dir / "probe.png")
        if variation(image) > 1.5 and menu_visible(image, max_width=None):
            machine.shot("grub")
            qmp.keys("ret")
            break
    else:
        log("boot menu hidden, as by default")
    watch_splash(machine)
    serial.read_until(rb"login: ?$", 300)
    time.sleep(20)
    machine.shot("login")
    qmp.type(password)
    qmp.keys("ret")
    serial.login(user, password)
    deadline = time.time() + 180
    while time.time() < deadline:
        _, welcome = serial.run("pgrep -u %s -f %s-welcome" % (user, os.environ["DISTRO_ID"]))
        if welcome:
            break
        time.sleep(5)
    else:
        machine.fail("Welcome did not open at the first login")
    time.sleep(10)
    machine.shot("welcome")
    if firmware == "uefi" and secure_boot_state(serial) != "1":
        machine.fail("Secure Boot is not on in the installed system")
    # The swap file below zram that the installer makes (ADR-0418).
    _, swaps = serial.run("awk 'NR > 1 {print $1, $5}' /proc/swaps")
    if "/swap/swapfile 10" not in swaps:
        machine.fail("no swap file at priority 10 in the installed system: %s" % " ".join(swaps.split()))
    log("swap file active below zram")
    prepare_for_tests(serial, user, password)


def prepare_for_tests(serial, user, password):
    """What make smoke and make privacy need, as on the dev VM
    (guest-provision.sh): SSH with the test key, sudo without a password,
    automatic login, no screen locking, and the AT-SPI and D-Bus helpers of
    the smoke test. Test instrumentation only."""
    key = os.environ["ISOTEST_SSH_PUBKEY"].strip()
    distro = os.environ["DISTRO_ID"]
    steps = [
        "echo %s | sudo -S -p '' sh -c 'echo \"%s ALL=(ALL) NOPASSWD:ALL\" > /etc/sudoers.d/90-isotest && chmod 440 /etc/sudoers.d/90-isotest'" % (sh_quote(password), user),
        # The test tools come from Debian only: our public source may not
        # be online yet, and make test-apt-channel checks it separately.
        "rm -rf /tmp/isotest-apt && mkdir /tmp/isotest-apt && for f in /etc/apt/sources.list.d/*; do [ \"$(basename $f)\" = %s.sources ] || cp $f /tmp/isotest-apt/; done" % distro,
        "sudo env DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Etc::sourceparts=/tmp/isotest-apt update -q",
        "sudo env DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Etc::sourceparts=/tmp/isotest-apt install -y -q --no-install-recommends openssh-server gir1.2-atspi-2.0 python3-dbus python3-gi rsync wl-clipboard",
        "mkdir -p ~/.ssh && echo %s >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys" % sh_quote(key),
        # The installer writes /etc/sddm.conf, which SDDM reads after
        # sddm.conf.d, so automatic login goes there.
        "sudo kwriteconfig6 --file /etc/sddm.conf --group Autologin --key User %s && sudo kwriteconfig6 --file /etc/sddm.conf --group Autologin --key Session %s.desktop" % (user, distro),
        "mkdir -p ~/.config && printf '[Daemon]\\nAutolock=false\\nLockOnResume=false\\n' > ~/.config/kscreenlockerrc",
        "sudo mkdir -p /etc/%s/firewall.d && echo 'tcp dport 22 accept' | sudo tee /etc/%s/firewall.d/isotest-ssh.nft && sudo systemctl reload %s-firewall" % (distro, distro, distro),
        "sudo systemctl enable --now ssh",
    ]
    for step in steps:
        serial.run(step, timeout=900, check=True)
    log("installed system prepared for make smoke and make privacy")


def main(argv):
    if len(argv) < 3 or argv[1] not in ("live", "install", "firstboot") or argv[2] not in ("uefi", "bios"):
        sys.stderr.write(__doc__)
        return 2
    try:
        if argv[1] == "live":
            cmd_live(argv[2], argv[3] if len(argv) > 3 else "try")
        elif argv[1] == "install":
            cmd_install(argv[2])
        else:
            cmd_firstboot(argv[2])
    except Failure as error:
        log("FAIL: %s" % error)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
