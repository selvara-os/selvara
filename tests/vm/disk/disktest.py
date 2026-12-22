#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Installs through the Disk page as a user would and starts what was
installed (ADR-0421). Run by tests/vm/test-disk.sh.

Usage: disktest.py install CASE   boot the ISO with the case's disks (SATA,
                                  with the fixture's models), restart the
                                  installer with the accessibility bus on,
                                  go through its pages by role and
                                  accessible name, read the Disk page,
                                  choose the case's way, install
       disktest.py check CASE     start the installed disks without the ISO
                                  and check that the system reaches its
                                  login screen (and, next to the stand-in
                                  Windows, that it still starts first and
                                  that GRUB lists it)

CASE is one of diskcheck.CASES. The environment is the one of isotest.py
(ISOTEST_ISO, ISOTEST_OVMF_CODE, ISOTEST_OVMF_VARS, ISOTEST_USER,
ISOTEST_PASSWORD, DISTRO_ID, DISTRO_NAME) plus DISKTEST_DIR, the case's
directory (disk<N>.raw, the results), and DISKTEST_FIXTURE, the fixture's
directory (fixture.json).
"""

import base64
import contextlib
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE.parent / "dualboot"))
sys.path.insert(0, str(HERE))
import isotest as T  # noqa: E402
import dualboot as D  # noqa: E402
import diskcheck as C  # noqa: E402

CASE_DIR = Path(os.environ.get("DISKTEST_DIR", "."))
FIXTURE_DIR = Path(os.environ.get("DISKTEST_FIXTURE", "."))
DISTRO_ID = os.environ.get("DISTRO_ID", "")
PRODUCT = os.environ.get("DISTRO_NAME", "")
CONTINUE, INSTALL = "Continue", "Install"


def log(message):
    T.log(message)


def save(name, text):
    path = CASE_DIR / name
    path.write_text(text.rstrip("\n") + "\n")
    return text


class DiskMachine:
    """QEMU with the live ISO (or not) and the case's disks on the
    machine's SATA controller, each with its model, as a computer's disks
    are named; the same console, QMP and serial sockets as isotest.Machine,
    whose shot() and fail() it shares."""

    def __init__(self, firmware, name, disks, cdrom=True, bootindex=True):
        self.firmware = firmware
        self.dir = CASE_DIR / firmware
        self.dir.mkdir(parents=True, exist_ok=True)
        self.name = name
        self.qmp_path = T.socket_path(self.dir / ("%s.qmp" % name))
        self.serial_path = T.socket_path(self.dir / ("%s.serial" % name))
        self.serial_log = self.dir / ("%s-serial.log" % name)
        for path in (self.qmp_path, self.serial_path):
            if path.exists():
                path.unlink()
        args = ["qemu-system-x86_64", "-name", "disktest-" + name,
                "-machine", "q35,accel=kvm" + (",smm=on" if firmware == "uefi" else ""),
                "-cpu", "host", "-smp", "2", "-m", "4096",
                "-device", "VGA,edid=on,xres=1280,yres=800",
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
                     "-drive", "if=pflash,format=raw,unit=0,readonly=on,file=%s" % os.environ["ISOTEST_OVMF_CODE"],
                     "-drive", "if=pflash,format=raw,unit=1,file=%s" % vars_path]
        if cdrom:
            args += ["-drive", "if=none,id=cd,format=raw,media=cdrom,readonly=on,file=%s" % os.environ["ISOTEST_ISO"],
                     "-device", "virtio-scsi-pci", "-device", "scsi-cd,drive=cd,bootindex=1"]
        for index, (path, model, serial) in enumerate(disks):
            # q35's AHCI controller: the disks are /dev/sda, /dev/sdb in the
            # guest, and report their model as a real disk does.
            device = "ide-hd,drive=disk%d,bus=ide.%d,model=%s,serial=%s" % (index, index, model, serial)
            if bootindex and index == 0:
                device += ",bootindex=2"
            args += ["-drive", "if=none,id=disk%d,format=raw,cache=unsafe,file=%s" % (index, path),
                     "-device", device]
        log("starting %s (%s, %d disks)" % (name, firmware, len(disks)))
        self.process = subprocess.Popen(args, stdout=subprocess.DEVNULL,
                                        stderr=open(self.dir / ("%s-qemu.log" % name), "w"))
        try:
            self.qmp = T.Qmp(self.qmp_path)
            self.serial = T.Serial(self.serial_path)
        except T.Failure:
            self.process.kill()
            self.process.wait(30)
            raise

    def shot(self, label):
        return T.Machine.shot(self, label)

    def fail(self, message):
        return T.Machine.fail(self, message)

    def stop(self):
        T.Machine.stop(self)

    def poweroff(self, timeout=180):
        """A clean shutdown, so that the disks are what the system wrote."""
        if self.process.poll() is not None:
            return
        self.serial.send("sudo systemctl poweroff\r")
        try:
            self.process.wait(timeout)
            log("%s powered off" % self.name)
        except subprocess.TimeoutExpired:
            log("%s did not power off within %d s, stopped" % (self.name, timeout))
            self.stop()


def upload(machine, source, target, mode="644"):
    """A file into the live system, through the serial console."""
    data = Path(source).read_bytes()
    encoded = base64.b64encode(data).decode()
    machine.serial.run("rm -f /tmp/upload.b64", check=True)
    for start in range(0, len(encoded), 2000):
        machine.serial.run("printf '%%s' '%s' >> /tmp/upload.b64" % encoded[start:start + 2000], check=True)
    _, digest = machine.serial.run("base64 -d /tmp/upload.b64 > %s && chmod %s %s && sha256sum %s | cut -d' ' -f1"
                                   % (target, mode, target, target), check=True)
    if digest.strip() != hashlib.sha256(data).hexdigest():
        machine.fail("%s did not arrive whole in the live system" % target)


RESTART = r"""#!/bin/sh
# Test instrumentation (ADR-0421): the installer the live session opened is
# started again by the same helper, with the accessibility bus on, in a
# session bus of its own whose address the test reads.
set -eu
helper=/usr/bin/%(id)s-install
pid=$(pgrep -o -u "$(id -u)" -f "$helper")
tr '\0' '\n' < /proc/"$pid"/environ \
    | grep -E '^(DISPLAY|XAUTHORITY|LANG|LANGUAGE|LC_ALL|XDG_RUNTIME_DIR|DBUS_SESSION_BUS_ADDRESS|WAYLAND_DISPLAY|HOME|USER|PATH)=' \
    | sed "s/'/'\\\\''/g; s/=/='/; s/\$/'/" > /tmp/disktest-env
# The accessibility bus must be on, and its registry running, before the
# installer starts: otherwise Qt never registers the application.
cat > /tmp/disktest-launch <<'LAUNCH'
#!/bin/sh
echo "$DBUS_SESSION_BUS_ADDRESS" > /run/disktest-bus
busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true
address=$(busctl --user call org.a11y.Bus /org/a11y/bus org.a11y.Bus GetAddress | cut -d'"' -f2)
busctl --address "$address" tree org.a11y.atspi.Registry > /dev/null
exec calamares "$@"
LAUNCH
chmod 755 /tmp/disktest-launch
sed 's|^    calamares$|    QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 dbus-run-session -- /tmp/disktest-launch|' "$helper" > /tmp/disktest-install
grep -q disktest-launch /tmp/disktest-install
sudo rm -f /run/disktest-bus
sudo pkill -x calamares || true
while kill -0 "$pid" 2>/dev/null; do sleep 0.5; done
setsid sh -c 'set -a; . /tmp/disktest-env; set +a; exec sh /tmp/disktest-install' \
    > /tmp/disktest-install.log 2>&1 < /dev/null &
for _ in $(seq 60); do [ -s /run/disktest-bus ] && exit 0; sleep 1; done
echo "the installer did not start" >&2
exit 1
"""


def restart_installer(machine):
    script = CASE_DIR / "restart-installer.sh"
    script.write_text(RESTART % {"id": DISTRO_ID})
    upload(machine, script, "/tmp/disktest-restart", "755")
    script.unlink()
    status, output = machine.serial.run("/tmp/disktest-restart", timeout=120)
    if status != 0:
        _, launch = machine.serial.run("cat /tmp/disktest-install.log 2>/dev/null | tail -n 30")
        machine.fail("the installer could not be restarted with accessibility: %s %s" % (output, launch))
    log("installer restarted with the accessibility bus on")


def overlay_branding(machine):
    """DISKTEST_BRANDING_OVERLAY=DIR: files of the installer's branding
    (DIR/ui/CheckRow.qml, ...) put over the ISO's in the live session, to
    test a change before the ISO is rebuilt (the product's name written in
    as the package build does). Not used for a release run."""
    directory = os.environ.get("DISKTEST_BRANDING_OVERLAY")
    if not directory:
        return
    for index, source in enumerate(sorted(Path(directory).rglob("*.qml"))):
        relative = source.relative_to(directory)
        target = "/usr/share/calamares/branding/%s/%s" % (DISTRO_ID, relative)
        staged = "/tmp/overlay-%d.qml" % index
        # The package build writes the product's name into the sources.
        prepared = CASE_DIR / ("overlay-%d.qml" % index)
        prepared.write_text(source.read_text().replace("@DISTRO_NAME@", PRODUCT).replace("@DISTRO_ID@", DISTRO_ID))
        upload(machine, prepared, staged)
        prepared.unlink()
        status, output = machine.serial.run("sudo mount --bind %s %s" % (staged, target))
        log("branding overlay %s (%s)" % (relative, "ok" if status == 0 else output))
        if status != 0:
            machine.fail("could not put %s over the installer's branding" % relative)


def save_installer_log(machine):
    """The installer's log as it stands, for a failure: what the Disk page
    and the partitioning engine said."""
    _, session = machine.serial.run(
        "sudo grep -a -v AtSpiAdaptor /root/.cache/calamares/session.log | grep -a -E 'Disk page|nextStatus|Job|WARNING|ERROR|ViewManager|Disk|resiz|Resiz|PartUtils|canBe|partition' "
        "| cut -c1-240 | tail -n 200", timeout=120)
    save("calamares-at-failure.log", session)


class Page:
    """The installer's controls, by role and accessible name (pagectl.py in
    the live system)."""

    def __init__(self, machine):
        self.machine = machine

    def ctl(self, *args, timeout=120):
        command = "sudo python3 /tmp/pagectl.py " + " ".join(T.sh_quote(str(a)) for a in args)
        status, output = self.machine.serial.run(command, timeout=timeout)
        lines = [line for line in output.splitlines() if line.startswith("{")]
        return status, lines

    def find(self, role, name):
        status, lines = self.ctl("find", role, re.escape(name))
        return json.loads(lines[-1]) if status == 0 and lines else None

    def wait(self, role, name, seconds=60, enabled=False, pattern=False):
        args = ["wait", role, name if pattern else re.escape(name), seconds] + (["enabled"] if enabled else [])
        status, lines = self.ctl(*args, timeout=seconds + 60)
        if status != 0 or not lines:
            self.dump("missing")
            save_installer_log(self.machine)
            self.machine.fail("no %s %r on the installer's page within %d s" % (role, name, seconds))
        return json.loads(lines[-1])

    def dump(self, label):
        status, lines = self.ctl("dump", timeout=300)
        save("page-%s.jsonl" % label, "\n".join(lines))
        return [json.loads(line) for line in lines]

    def click(self, node, where=(0.5, 0.5)):
        x, y, width, height = node["extents"]
        T.click(self.machine, (x + width * where[0], y + height * where[1]))

    def press(self, role, name, seconds=60, pattern=False):
        """Presses the control: its accessible action, as assistive
        technology does, or a click on it when it has none."""
        node = self.wait(role, name, seconds, enabled=True, pattern=pattern)
        if node["actions"]:
            status, _ = self.ctl("press", role, name if pattern else re.escape(name))
            if status != 0:
                self.machine.fail("could not press %s %r" % (role, name))
        else:
            self.click(node)
        log("pressed %s %r" % (role, node["name"]))
        return node

    def type_into(self, role, name, text, clear=False, where=(0.5, 0.5)):
        node = self.wait(role, name)
        self.click(node, where)
        time.sleep(0.5)
        if clear:
            self.machine.qmp.keys("ctrl", "a")
            self.machine.qmp.keys("delete")
        self.machine.qmp.type(text)
        time.sleep(0.3)
        return node

    def names(self):
        return [(n["role"], n["name"]) for n in self.dump("probe")]

    def advance(self, label, button=CONTINUE):
        """Continue to the next page once it is enabled; waits until the
        page has changed."""
        before = self.dump(label)
        time.sleep(1)
        self.machine.shot("installer-" + label)
        self.press("push button", button, 120)
        fingerprint = sorted((n["role"], n["name"]) for n in before)
        deadline = time.time() + 120
        while time.time() < deadline:
            time.sleep(3)
            if sorted(self.names()) != fingerprint:
                return
        self.machine.fail("the page did not change after %s on %s" % (button, label))


def check_page(nodes, case, fixture, label, order=None):
    """diskcheck.py's page checks, written to the case's checks file."""
    report = C.Report()
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        C.check_page(report, case, nodes, fixture, order)
    with open(CASE_DIR / "checks.txt", "a") as handle:
        handle.write("# Disk page (%s)\n%s" % (label, buffer.getvalue()))
    for line in buffer.getvalue().splitlines():
        log(line)
    return report.failed


def scroll_page(machine, place, ticks=3):
    """The mouse wheel turned down over a place on the screen."""
    width, height = T.SCREEN
    machine.qmp.call("input-send-event", {"events": [
        {"type": "abs", "data": {"axis": "x", "value": int(place[0] * 32767 / width)}},
        {"type": "abs", "data": {"axis": "y", "value": int(place[1] * 32767 / height)}}]})
    for _ in range(ticks):
        for down in (True, False):
            machine.qmp.call("input-send-event", {"events": [{"type": "btn", "data": {"down": down, "button": "wheel-down"}}]})
        time.sleep(0.2)


def check_choice(nodes, disk, fixture):
    """The page's state for the disk it shows, written to the checks file;
    returns the number of failed checks."""
    report = C.Report()
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        C.check_choice(report, disk, nodes, fixture["disks"], " (after choosing the disk)")
    with open(CASE_DIR / "checks.txt", "a") as handle:
        handle.write(buffer.getvalue())
    log(buffer.getvalue().strip())
    return report.failed


def move_slider(page, machine):
    """Drags the size slider by clicking on its track at two fifths, as a
    user would; returns the size the page then holds (bytes)."""
    name = "Space for %s" % PRODUCT
    # Into view: the slider is under the chosen way, below the fold when the
    # way is far down the page, and a control that is not on screen is not
    # listed: turn the mouse wheel over the page until it shows, whole and
    # above the buttons.
    proceed = page.wait("push button", CONTINUE)
    for _ in range(12):
        slider = page.find("slider", name)
        if slider:
            x, y, width, height = slider["extents"]
            if y + height < proceed["extents"][1] - 16 and y > 0:
                break
        scroll_page(machine, (700, 400))
        time.sleep(1)
    else:
        page.dump("slider-missing")
        machine.fail("no slider %r came into view after scrolling the page" % name)
    # The card that holds the slider opens with an animation: click where
    # the slider is once its position has stopped changing.
    previous = None
    for _ in range(20):
        slider = page.wait("slider", name)
        if slider["extents"] == previous:
            break
        previous = slider["extents"]
        time.sleep(0.7)
    before = slider["value"]
    log("slider %s: value %s, extents %s" % (name, before, slider["extents"]))
    machine.shot("installer-slider-before")
    page.click(slider, (0.4, 0.5))
    time.sleep(1.5)
    after = page.wait("slider", name)["value"]
    log("slider after the click: %s" % after)
    if not after or not before or abs(after[0] - before[0]) < 1e9:
        machine.fail("the size slider did not move (before %s, after %s)" % (before, after))
    machine.shot("installer-slider")
    return int(round(after[0]))


def manual_layout(page, machine, choice):
    """Calamares' own editor (Advanced, "Divide the disk yourself"): a GPT
    table, a 512 MiB FAT32 EFI system partition at /boot/efi with the boot
    flag, and a Btrfs root in the rest."""
    page.press("push button", "New Partition Table")
    page.press("radio button", "GUID Partition Table (GPT)")
    page.press("push button", "OK")
    time.sleep(2)
    machine.shot("manual-table")
    esp_mib = 512
    for index, (fs, mount, size) in enumerate((("fat32", "/boot/efi", esp_mib), (None, "/", None))):
        cell = page.wait("table cell", "Free Space")
        page.click(cell)
        time.sleep(0.5)
        page.press("push button", "Create")
        page.wait("dialog", "Create a Partition", pattern=False)
        if size:
            page.type_into("spin button", "Size:", str(size), clear=True)
        if fs:
            combo = page.wait("combo box", "File System:")
            page.click(combo)
            time.sleep(1)
            item = page.wait("list item", fs)
            page.click(item)
            time.sleep(0.5)
        # The editable combo box: a click on its text puts the cursor there.
        page.type_into("combo box", "Mount Point:", mount, clear=True, where=(0.3, 0.5))
        if mount == "/boot/efi":
            flag = page.wait("list item", "boot")
            page.click(flag)
            machine.qmp.keys("spc")
            time.sleep(0.5)
            if "checked" not in page.wait("list item", "boot")["states"]:
                page.dump("manual-flags")
                machine.fail("the boot flag could not be set in the partition dialog")
        machine.shot("manual-dialog-%d" % index)
        page.dump("manual-dialog-%d" % index)
        page.press("push button", "OK")
        time.sleep(2)
    machine.shot("manual-layout")
    page.dump("manual-layout")
    choice["esp_size"] = esp_mib * 1024 * 1024


def cmd_install(case):
    spec = C.CASES[case]
    fixture = json.loads((FIXTURE_DIR / "fixture.json").read_text())
    disks = [(CASE_DIR / d["file"], d["model"], d["serial"]) for d in fixture["disks"]]
    user, password = os.environ["ISOTEST_USER"], os.environ["ISOTEST_PASSWORD"]
    machine = DiskMachine(spec["firmware"], "install", disks)
    failed = 0
    choice = {"case": case, "disk": spec["disk"], "option": spec["title"]}
    try:
        T.choose_boot_entry(machine, "install")
        T.live_session(machine, "install")
        upload(machine, HERE / "pagectl.py", "/tmp/pagectl.py")
        overlay_branding(machine)
        restart_installer(machine)
        page = Page(machine)
        _, lsblk = machine.serial.run("lsblk -d -o NAME,MODEL,SIZE,TYPE")
        save("lsblk.txt", lsblk)
        _, order_text = machine.serial.run("lsblk -d -n -P -o NAME,MODEL,TYPE")
        save("disk-order.txt", order_text)
        order = C.guest_order(order_text)
        # Welcome (the requirements first), beta notice, location, keyboard,
        # other systems, then the Disk page.
        page.wait("push button", CONTINUE, 180, enabled=True)
        page.advance("welcome")
        page.press("check box", "I understand")
        page.advance("beta")
        page.advance("location")
        page.advance("keyboard")
        page.advance("systems")
        page.wait("radio button", ".+", 180, pattern=True)
        time.sleep(3)
        machine.shot("installer-disk")
        nodes = page.dump("disk")
        failed += check_page(nodes, case, fixture, "as it opens", order)
        if failed:
            save_installer_log(machine)
        if len(fixture["disks"]) > 1:
            # Every disk in turn, as a user clicks through them: what it holds
            # decides what is chosen; then the case's disk.
            first = C.selected_disk(nodes, fixture["disks"])
            case_disk = fixture["disks"][spec["disk"]]
            for number, disk in enumerate(C.in_guest_order(fixture["disks"], order)):
                if disk is not first and disk is not case_disk:
                    page.press("radio button", C.disk_label(disk))
                    time.sleep(3)
                    machine.shot("installer-disk-%d" % number)
                    failed += check_choice(page.dump("disk-%d" % number), disk, fixture)
            page.press("radio button", C.disk_label(case_disk))
            time.sleep(3)
            machine.shot("installer-disk-case")
            if check_choice(page.dump("disk-case"), case_disk, fixture):
                save_installer_log(machine)
                machine.fail("the page did not choose the case's disk as an assistive technology asked")
            chosen_label = [n for n in page.dump("disk-case-buttons")
                            if n["role"] == "radio button" and n["name"] == C.disk_label(case_disk)]
            ok = bool(chosen_label) and "checked" in chosen_label[0]["states"]
            with open(CASE_DIR / "checks.txt", "a") as handle:
                handle.write("%-4s page: the disk chosen on the page is marked chosen: %s\n"
                             % ("ok" if ok else "FAIL", C.disk_label(case_disk)))
            failed += 0 if ok else 1
        if spec["action"] == "manual":
            page.press("push button", "Advanced")
            time.sleep(1)
            page.press("radio button", spec["title"])
            page.advance("disk-manual-chosen")
            manual_layout(page, machine, choice)
            page.advance("manual")
        else:
            if spec["action"] != "erase" or spec["disk"] == 0:
                page.press("radio button", spec["title"])
            time.sleep(2)
            if spec["action"] in ("alongside", "shrink"):
                choice["size"] = move_slider(page, machine)
            page.dump("disk-chosen")
            page.advance("disk-chosen-continue")
        save("choice.json", json.dumps(choice, indent=1))
        log("chose %s" % json.dumps(choice))
        page.type_into("text", "Full name", user)
        # Qt gives a password field no accessible name (the screen shows the
        # labels "Password" and "Repeat password"): the first of the two
        # unnamed text fields, then Tab to the next as a user does.
        page.type_into("(password )?text", "", password)
        machine.qmp.keys("tab")
        time.sleep(0.5)
        machine.qmp.type(password)
        time.sleep(0.5)
        page.advance("users")
        page.advance("apps")
        time.sleep(2)
        page.advance("summary", INSTALL)
        log("installing")
        D.CASE_DIR = CASE_DIR
        D.wait_for_installation(machine)
        machine.serial.run("sudo cp /root/.cache/calamares/session.log /tmp/session.log && "
                           "sudo chmod 644 /tmp/session.log")
        _, session = machine.serial.run("grep -n -E 'Disk page|Job|resize|Resize|shrink|partition' "
                                        "/tmp/session.log | cut -c1-240 | tail -n 300", timeout=120)
        save("calamares-partition.log", session)
        _, errors = machine.serial.run("grep -c -E 'Job .* failed|Installation Failed|job failed' /tmp/session.log")
        if errors.strip() not in ("", "0"):
            machine.fail("the installer reported a failed job, see calamares-partition.log")
        T.add_serial_console(machine)
    except T.Failure:
        try:
            save_installer_log(machine)
        except T.Failure:
            pass
        raise
    finally:
        machine.stop()
    return 1 if failed else 0


def greeter(machine, label):
    """The login screen: the display manager's greeter runs and the screen
    shows it."""
    _, running = machine.serial.run("pgrep -a -f sddm-greeter | head -n 2")
    machine.shot(label)
    if not running.strip():
        machine.fail("the login screen (sddm-greeter) is not running")
    log("login screen up: %s" % running.strip().splitlines()[0][:120])


def cmd_check(case):
    spec = C.CASES[case]
    fixture = json.loads((FIXTURE_DIR / "fixture.json").read_text())
    disks = [(CASE_DIR / d["file"], d["model"], d["serial"]) for d in fixture["disks"]]
    machine = DiskMachine(spec["firmware"], "installed", disks, cdrom=False,
                          bootindex=spec["firmware"] == "bios")
    windows = spec["fixture"] == "gpt"
    lines = []
    try:
        D.CASE_DIR = CASE_DIR
        if windows:
            # The stand-in Windows Boot Manager still starts first (ADR-0320),
            # and starts us from its menu.
            D.wait_boot(machine, "WINDOWS BOOT MANAGER", "1-default-boot")
            lines.append("ok   the other system still starts by default (Windows Boot Manager stand-in)")
            D.start_ours_from_standin(machine, "2-ours-from-windows")
        else:
            D.wait_boot(machine, None, "1-default-boot")
        D.login(machine)
        greeter(machine, "login-screen")
        lines.append("ok   the installed system starts to its login screen")
        if spec["firmware"] == "uefi":
            state = T.secure_boot_state(machine.serial)
            expected = "1" if spec.get("secureboot") else "0"
            if state != expected:
                machine.fail("Secure Boot is %s, expected %s" % (state, expected))
            lines.append("ok   Secure Boot %s" % ("on" if expected == "1" else "off"))
        _, mounts = machine.serial.run("findmnt -n -o TARGET,SOURCE,FSTYPE / ; findmnt -n -o TARGET,SOURCE,FSTYPE /boot/efi")
        save("mounts.txt", mounts)
        if "btrfs" not in mounts.splitlines()[0]:
            machine.fail("/ is not Btrfs: %s" % mounts)
        _, menu = machine.serial.run("sudo grep -E \"^(menuentry|submenu)|^\\s+menuentry\" /boot/grub/grub.cfg "
                                     "| cut -c1-160", timeout=60)
        save("grub-menu.txt", menu)
        if windows:
            D.grub_checks(machine, "windows")
            lines.append("ok   GRUB lists the other system under Other systems")
        elif case in ("bios-next", "shrink-ntfs"):
            # Legacy BIOS: "Other systems" is UEFI only (ADR-0321); what GRUB
            # lists is recorded, not checked.
            lines.append("info GRUB entries on BIOS: %s" % "; ".join(
                re.sub(r"\s+", " ", l.split("'")[1]) for l in menu.splitlines() if "'" in l))
        machine.poweroff()
    finally:
        machine.stop()
    with open(CASE_DIR / "checks.txt", "a") as handle:
        handle.write("# Installed system\n" + "\n".join(lines) + "\n")
    return 0


def main(argv):
    if len(argv) != 3 or argv[1] not in ("install", "check") or argv[2] not in C.CASES:
        sys.stderr.write(__doc__)
        return 2
    T.OUT = CASE_DIR
    try:
        return cmd_install(argv[2]) if argv[1] == "install" else cmd_check(argv[2])
    except T.Failure as error:
        log("FAIL: %s" % error)
        with open(CASE_DIR / "checks.txt", "a") as handle:
            handle.write("FAIL %s: %s\n" % (argv[1], error))
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
