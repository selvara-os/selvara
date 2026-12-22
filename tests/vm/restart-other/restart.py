#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
""""Restart into Windows" on an installed system in QEMU (ADR-0483). Run
by tests/vm/test-restart-other.sh, one stage per virtual machine.

Usage: restart.py STAGE

Stages (in this order; each starts the machine, does its part, stops it):
  uefi         another system's disk with the dual-boot stand-ins of
               Windows Boot Manager and OpenCore (fixture.py); Secure Boot
               off, as the stand-ins are unsigned. Installs the packages of
               the files disk, gives the stand-ins their firmware entries as
               their installers would, puts SelvaraOS first in the boot
               order (the user's own choice, so that "once" can be seen),
               then: the helper lists both; pkexec refuses it from a text
               console (not the active session at the screen); the login
               screen's button and question restart into Windows, which
               starts once, the start after is SelvaraOS, the boot order is
               the same and nothing changed on the other disk; the shell's
               confirmation (asked over D-Bus as Search and the Actions menu
               ask it) restarts into macOS (OpenCore) the same way. Then
               prepares the disk to start with BIOS too (a BIOS boot
               partition in the gap before the first partition, GRUB for
               BIOS).
  uefi-broken  the same checks against a deliberately broken helper, which
               writes the boot order instead of BootNext and a byte on the
               other disk: the checks must fail.
  uefi-none    without another system: nothing is listed, the shell knows
               none and the action is not available, the login screen has
               no button; then a broken helper that lists a system anyway
               must make the check fail.
  bios         started with BIOS (SeaBIOS), with an MBR disk holding the
               BIOS stand-in of Windows: GRUB has os-prober's entry for it;
               nothing is offered (ADR-0482) and the login screen has no
               button; the stock grub-reboot is shown to start Windows at
               every start on Btrfs (why nothing is offered); the other disk
               is unchanged; a broken helper that offers Windows anyway must
               make the check fail.
  bios-none    started with BIOS without another system: nothing listed, no
               Windows entry in GRUB.

Environment: isotest.py's (ISOTEST_OVMF_CODE, ISOTEST_OVMF_VARS,
ISOTEST_USER, ISOTEST_PASSWORD, DISTRO_ID), and RESTART_DIR: overlay.qcow2
(the installed system), other-uefi.raw, other-bios.raw, files.img,
fixture.json, greeter-clicks.txt; results go there.
"""

import os
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import isotest as T  # noqa: E402

DIR = Path(os.environ.get("RESTART_DIR", "."))
DISTRO_ID = os.environ.get("DISTRO_ID", "")
HELPER = "/usr/libexec/%s/other-system" % DISTRO_ID
WIDTH, HEIGHT = 1280, 800
BANNER = re.compile(rb"DUALBOOT-STANDIN: ([A-Z ()]+?)\s*[\r\n]")
WINDOWS, OPENCORE, WINDOWS_BIOS = "WINDOWS BOOT MANAGER", "OPENCORE", "WINDOWS (BIOS)"
results = []


def log(message):
    T.log(message)


def save(name, text):
    (DIR / name).write_text(text.rstrip("\n") + "\n")
    return text


def record(check, ok, detail):
    line = "%-48s %-4s %s" % (check, "ok" if ok else "FAIL", detail)
    results.append(line)
    log(line)
    with open(DIR / "report.txt", "a") as handle:
        handle.write(line + "\n")
    return ok


def machine(firmware, name, other):
    disks = []
    if other:
        disks.append((DIR / other, "raw"))
    disks.append((DIR / "files.img", "raw"))
    return T.Machine(firmware, name, disk=DIR / "overlay.qcow2", cdrom=False, bootindex=False, extra_disks=disks)


def wait_start(m, label, timeout=300):
    """What started: a stand-in's banner, or this system (its text console's
    login prompt)."""
    m.serial.buffer = b""
    end = time.time() + timeout
    regex = re.compile(BANNER.pattern + rb"|login: ?$")
    match = m.serial.read_until(regex.pattern, timeout)
    if not match:
        m.fail("%s: nothing started within %d s" % (label, timeout))
    started = match.group(1).decode() if match.group(1) else DISTRO_ID
    time.sleep(2 if match.group(1) else 5)
    m.shot(label)
    log("%s: %s started (%d s left)" % (label, started, end - time.time()))
    return started


def login(m):
    m.serial.login(os.environ["ISOTEST_USER"], os.environ["ISOTEST_PASSWORD"])


def run(m, command, timeout=120, check=True):
    return m.serial.run(command, timeout=timeout, check=check)[1]


def reset(m):
    """The power button of a computer that runs the other system."""
    m.serial.buffer = b""
    m.qmp.call("system_reset")


def reboot(m):
    m.serial.buffer = b""
    m.serial.send("sudo systemctl reboot\r")


def install_packages(m):
    run(m, "sudo mkdir -p /mnt/files && (mountpoint -q /mnt/files || sudo mount -o ro LABEL=RESTARTFILES /mnt/files)")
    present = run(m, "for p in gdisk grub-pc-bin os-prober pkexec; do dpkg -s $p >/dev/null 2>&1 && echo $p; done; true")
    save("preinstalled.txt", present)
    # Debian's tools the test needs that the image may lack, then ours.
    run(m, "cd /mnt/files && for p in gdisk grub-pc-bin os-prober pkexec; do dpkg -s $p >/dev/null 2>&1 || "
           "sudo dpkg -i ${p}_*.deb >/dev/null; done; true", timeout=300)
    output = run(m, "cd /mnt/files && sudo env DEBIAN_FRONTEND=noninteractive dpkg -i "
                    "%s-base_*.deb %s-design_*.deb %s-shell_*.deb %s-artwork_*.deb 2>&1 | tail -n 5"
                 % ((DISTRO_ID,) * 4), timeout=900)
    save("dpkg.log", output)
    run(m, "dpkg -s %s-base %s-shell %s-design %s-artwork | grep -c 'Status: install ok installed' | grep -qx 4"
        % ((DISTRO_ID,) * 4))
    run(m, "test -x %s" % HELPER)


def autologin(m, on):
    user = os.environ["ISOTEST_USER"] if on else ""
    run(m, "sudo kwriteconfig6 --file /etc/sddm.conf --group Autologin --key User '%s'" % user)


def efi(m):
    text = run(m, "sudo efibootmgr -v", timeout=60)
    order = re.search(r"^BootOrder: (\S+)", text, re.M)
    following = re.search(r"^BootNext: (\S+)", text, re.M)
    entries = {}
    for match in re.finditer(r"^Boot([0-9A-F]{4})\*? (.*)$", text, re.M):
        label = re.split(r"\t|  |\s(?=HD\(|PciRoot|VenHw|FvVol|BBS)", match.group(2))[0].strip()
        entries[label] = match.group(1)
    return {"order": order.group(1) if order else "", "next": following.group(1) if following else None,
            "entries": entries, "text": text}


def disk_sum(m, device):
    return run(m, "sudo sha256sum %s | cut -d' ' -f1" % device, timeout=300).strip()


def listed(m):
    return [line.split("\t") for line in run(m, "%s list" % HELPER).splitlines() if line.count("\t") == 2]


def greeter_clicks(systems=2):
    """Where the offscreen run of the same login screen put the first
    system's button and the question's Restart, with one or two systems."""
    name = "greeter-two-confirm-dark-en" if systems == 2 else "greeter-confirm-dark-en"
    clicks = {}
    for line in (DIR / "greeter-clicks.txt").read_text().splitlines():
        fields = line.split()
        if len(fields) == 4 and fields[0] == name:
            clicks[fields[1]] = (int(fields[2]), int(fields[3]))
    return clicks


def at_login_screen(m, label):
    """The login screen is up once the text console is (both follow the
    graphical target); then its entrance animation."""
    time.sleep(25)
    return m.shot(label)


def greeter_restart(m, label, systems=2):
    """The login screen's button and the question's Restart, where the
    offscreen run of the same screen at the same size puts them
    (tests/restart-other/shots.sh): the button, a picture, then Enter (the
    Restart button has the focus) or a click on it."""
    clicks = greeter_clicks(systems)
    image = at_login_screen(m, label + "-login")
    if image.size != (WIDTH, HEIGHT):
        m.fail("the login screen is %dx%d, the clicks are for %dx%d" % (image.size + (WIDTH, HEIGHT)))
    m.qmp.click(*clicks["button"], WIDTH, HEIGHT)
    time.sleep(2)
    m.shot(label + "-question")
    m.serial.buffer = b""
    m.qmp.click(*clicks["restart"], WIDTH, HEIGHT)


def button_visible(m, image):
    """A round button left of Sleep in the power row (the row is anchored
    at the right edge, so Sleep is at the same place with or without
    other systems): a 20 px square clearly brighter than the backdrop above
    the row."""
    gray = image.convert("L")
    mean = lambda box: sum(gray.crop(box).getdata()) / ((box[2] - box[0]) * (box[3] - box[1]))
    backdrop = mean((600, 660, 1010, 680))
    return any(mean((x, 709, x + 20, 729)) - backdrop > 12 for x in range(600, 1000, 8))


def check_once(m, label, expect, before, other_device, other_sum):
    """After the other system started: reset; this system must start, with
    the boot order as before and nothing changed on the other disk."""
    reset(m)
    started = wait_start(m, label + "-after")
    ok = record("%s: the start after is %s" % (label, DISTRO_ID), started == DISTRO_ID,
                "started %s" % started)
    if started != DISTRO_ID:
        return False
    login(m)
    after = efi(m)
    save("efibootmgr-%s-after.txt" % label, after["text"])
    ok &= record("%s: boot order unchanged" % label, after["order"] == before["order"],
                 "%s -> %s" % (before["order"], after["order"]))
    ok &= record("%s: BootNext used up" % label, after["next"] is None, "BootNext %s" % after["next"])
    now = disk_sum(m, other_device)
    ok &= record("%s: the other system's disk unchanged" % label, now == other_sum, now[:16])
    return ok


# Stages ------------------------------------------------------------------

def stage_uefi():
    m = machine("uefi", "uefi", "other-uefi.raw")
    try:
        # Fresh firmware variables: the firmware starts the disk from its
        # removable media path, which holds our signed boot loader.
        started = wait_start(m, "1-first")
        if started != DISTRO_ID:
            m.fail("the first start was %s" % started)
        login(m)
        install_packages(m)
        autologin(m, False)
        esp = run(m, "lsblk -lnpo PATH,PARTTYPE /dev/vda | awk '$2==\"c12a7328-f81f-11d2-ba4b-00a0c93ec93b\"{print $1}'").strip()
        number = re.search(r"(\d+)$", esp).group(1)
        run(m, "sudo efibootmgr -q -c -d /dev/vdb -p 1 -L 'Windows Boot Manager' -l '\\EFI\\Microsoft\\Boot\\bootmgfw.efi'")
        run(m, "sudo efibootmgr -q -c -d /dev/vdb -p 1 -L OpenCore -l '\\EFI\\OC\\OpenCore.efi'")
        run(m, "sudo efibootmgr -q -c -d /dev/vda -p %s -L %s -l '\\EFI\\%s\\shimx64.efi'" % (number, DISTRO_ID, DISTRO_ID))
        state = efi(m)
        ours, windows, opencore = (state["entries"][label] for label in (DISTRO_ID, "Windows Boot Manager", "OpenCore"))
        rest = [n for n in state["order"].split(",") if n not in (ours, windows, opencore)]
        run(m, "sudo efibootmgr -q -o %s" % ",".join([ours, windows, opencore] + rest))
        before = efi(m)
        save("efibootmgr-before.txt", before["text"])
        other_sum = disk_sum(m, "/dev/vdb")

        found = listed(m)
        save("list-uefi.txt", "\n".join("\t".join(f) for f in found))
        record("uefi: Windows and macOS are listed", [f[1:] for f in found] == [["windows", "Windows"], ["macos", "macOS"]],
               "; ".join(" ".join(f) for f in found))
        status, output = m.serial.run("pkexec %s restart-into efi-%s" % (HELPER, windows), timeout=60)
        record("uefi: refused from a text console", status != 0 and efi(m)["next"] is None,
               "pkexec exit %d: %s" % (status, output.strip().splitlines()[-1] if output.strip() else ""))
        status, _ = m.serial.run("sudo %s restart-into efi-%s" % (HELPER, ours), timeout=60)
        record("uefi: refuses a system it did not find", status != 0 and efi(m)["next"] is None, "exit %d" % status)

        # The login screen: Restart into Windows.
        reboot(m)
        started = wait_start(m, "2-login-screen")
        if started != DISTRO_ID:
            m.fail("SelvaraOS did not start first: %s" % started)
        greeter_restart(m, "3-windows")
        started = wait_start(m, "4-windows", timeout=180)
        record("uefi: login screen -> Windows starts", started == WINDOWS, "started %s" % started)
        check_once(m, "uefi-windows", WINDOWS, before, "/dev/vdb", other_sum)

        # The shell: its confirmation for macOS, asked over D-Bus as Search
        # and the Actions menu ask it.
        autologin(m, True)
        reboot(m)
        wait_start(m, "5-session")
        login(m)
        bus = "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus"
        for _ in range(60):
            status, _ = m.serial.run("%s busctl --user status org.%s.Shell >/dev/null 2>&1" % (bus, DISTRO_ID))
            if status == 0:
                break
            time.sleep(2)
        time.sleep(10)
        ids = run(m, "%s busctl --user call org.%s.Shell /OtherSystems org.%s.OtherSystems ids" % (bus, DISTRO_ID, DISTRO_ID))
        record("uefi: the shell knows both", ("efi-%s" % windows) in ids and ("efi-%s" % opencore) in ids, ids.strip())
        known = run(m, "%s busctl --user call org.%s.Shell /Actions org.%s.Actions known" % (bus, DISTRO_ID, DISTRO_ID))
        save("actions-known.txt", known)
        record("uefi: the action is available, not in the menu", '\\"restart-other-system\\"' in known
               and re.search(r'restart-other-system[^}]*\\"shown\\":false', known) is not None, "see actions-known.txt")
        m.shot("6-desktop")
        run(m, "%s busctl --user call org.%s.Shell /OtherSystems org.%s.OtherSystems askRestart s efi-%s"
            % (bus, DISTRO_ID, DISTRO_ID, opencore))
        time.sleep(3)
        m.shot("7-macos-question")
        m.serial.buffer = b""
        m.qmp.keys("ret")
        started = wait_start(m, "8-macos", timeout=240)
        record("uefi: shell -> macOS (OpenCore) starts", started == OPENCORE, "started %s" % started)
        check_once(m, "uefi-macos", OPENCORE, before, "/dev/vdb", other_sum)

        # For the BIOS stage: GRUB for BIOS in a BIOS boot partition in the
        # free MiB before the first partition.
        autologin(m, False)
        run(m, "sudo sgdisk -a 1 -n 0:2048:4095 -t 0:ef02 -c 0:bios /dev/vda && sudo partprobe /dev/vda", timeout=60)
        output = run(m, "sudo grub-install --target=i386-pc /dev/vda 2>&1 | tail -n 3", timeout=300)
        save("grub-install-bios.log", output)
        run(m, "sync")
    finally:
        m.stop()


def stage_uefi_broken():
    m = machine("uefi", "broken", "other-uefi.raw")
    failures = []
    try:
        if wait_start(m, "1-start") != DISTRO_ID:
            m.fail("SelvaraOS did not start")
        login(m)
        # The packaged helper, whatever an earlier run left.
        install_packages(m)
        before = efi(m)
        other_sum = disk_sum(m, "/dev/vdb")
        windows = before["entries"]["Windows Boot Manager"]
        # The broken helper: the boot order instead of BootNext, and a byte
        # written on the other disk (past the end of its file system's data).
        run(m, "sudo cp %s /var/tmp/other-system.good && sudo sed -i 's/\"--bootnext\"/\"--bootorder\"/' %s && "
               "sudo sed -i 's|^def efi_restart_into(number):|def efi_restart_into(number):\\n    "
               "d = open(\"/dev/vdb\", \"r+b\"); b = d.read(1); d.seek(0); d.write(bytes([b[0] ^ 0xFF])); d.close()|' %s"
            % (HELPER, HELPER, HELPER))
        status, output = m.serial.run("sudo %s restart-into efi-%s" % (HELPER, windows), timeout=60)
        log("broken helper: exit %d %s" % (status, output))
        reboot(m)
        started = wait_start(m, "2-windows", timeout=240)
        log("broken: %s started" % started)
        reset(m)
        started = wait_start(m, "3-after")
        if started != DISTRO_ID:
            failures.append("the start after is %s, not %s" % (started, DISTRO_ID))
            # Back to SelvaraOS from the stand-in's own menu.
            sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "dualboot"))
            import dualboot as D  # noqa: E402
            m.serial.buffer = b""
            reset(m)
            D.start_ours_from_standin(m, "4-back-to-ours")
        login(m)
        after = efi(m)
        if after["order"] != before["order"]:
            failures.append("boot order %s -> %s" % (before["order"], after["order"]))
        if disk_sum(m, "/dev/vdb") != other_sum:
            failures.append("the other disk changed")
        # Put everything back for the next stages.
        run(m, "sudo efibootmgr -q -o %s && sudo cp /var/tmp/other-system.good %s" % (before["order"], HELPER))
        run(m, "sync")
    finally:
        m.stop()
    record("uefi-broken: the checks catch a broken helper", len(failures) == 3, "; ".join(failures) or "nothing caught")


def stage_uefi_none():
    m = machine("uefi", "none", None)
    try:
        if wait_start(m, "1-login-screen") != DISTRO_ID:
            m.fail("SelvaraOS did not start")
        image = at_login_screen(m, "2-login-screen")
        login(m)
        found = listed(m)
        record("none: nothing listed", found == [], repr(found))
        record("none: no button on the login screen", not button_visible(m, image), "see none/2-login-screen")
        # Broken: a helper that lists a system that is not there.
        run(m, "sudo cp %s /var/tmp/other-system.good && printf '#!/bin/sh\\nprintf \"efi-0001\\\\twindows\\\\tWindows\\\\n\"\\n' "
               "| sudo tee %s >/dev/null" % (HELPER, HELPER))
        found = listed(m)
        run(m, "sudo systemctl restart sddm")
        broken_image = at_login_screen(m, "3-login-screen-broken")
        caught = found != [] and button_visible(m, broken_image)
        record("none-broken: the checks catch a listed ghost", caught, "listed %r, button %s" % (found, button_visible(m, broken_image)))
        run(m, "sudo cp /var/tmp/other-system.good %s && sync" % HELPER)
    finally:
        m.stop()


def back_from_grub_menu(m, label):
    """This system from GRUB's menu (shown for 10 s by the test's
    instrumentation) after a stuck one-time choice: its first entry."""
    reset(m)
    # The menu (its highlight in the accent), after the error GRUB prints
    # about its environment.
    end = time.time() + 90
    while time.time() < end:
        if T.menu_visible(m.qmp.screenshot(m.dir / "probe.png"), max_width=None):
            break
        time.sleep(0.5)
    time.sleep(1)
    m.shot(label)
    m.qmp.keys("home")
    time.sleep(0.5)
    m.serial.buffer = b""
    m.qmp.keys("ret")
    if wait_start(m, label + "-back") != DISTRO_ID:
        m.fail("could not get back to SelvaraOS")


def stage_bios():
    m = machine("bios", "bios", "other-bios.raw")
    try:
        if wait_start(m, "1-first") != DISTRO_ID:
            # An interrupted earlier run left grub-reboot's choice behind.
            back_from_grub_menu(m, "1-menu")
        login(m)
        run(m, "sudo grub-editenv /boot/grub/grubenv unset next_entry && sudo rm -f /etc/default/grub.d/zz-restart-menu.cfg")
        # The menu as update-grub makes it on BIOS (os-prober on).
        output = run(m, "sudo update-grub 2>&1 | tail -n 8", timeout=600)
        save("update-grub-bios.log", output)
        menu = run(m, "sudo grep -n -E \"^menuentry|^submenu|^set default\" /boot/grub/grub.cfg | cut -c1-200")
        save("grub-menu-bios.txt", menu)
        entries = re.findall(r"'(osprober-chain-[0-9A-Za-z-]+)'", menu)
        ok = record("bios: GRUB has os-prober's Windows entry", len(entries) == 1, ", ".join(entries))
        if not ok:
            m.fail("no Windows entry in GRUB")
        entry = entries[0]
        other_sum = disk_sum(m, "/dev/vdb")
        found = listed(m)
        record("bios: nothing offered on BIOS", found == [], repr(found))

        # Why: Debian's one-time choice on Btrfs, with the menu shown for 10
        # seconds (test instrumentation) to get back afterwards.
        run(m, "printf 'GRUB_TIMEOUT_STYLE=menu\\nGRUB_TIMEOUT=10\\n' | sudo tee /etc/default/grub.d/zz-restart-menu.cfg >/dev/null && "
               "sudo update-grub >/dev/null 2>&1 && sudo grub-reboot %s" % entry, timeout=600)
        reboot(m)
        first = wait_start(m, "2-grub-reboot", timeout=240)
        reset(m)
        second = wait_start(m, "3-grub-reboot-again", timeout=240)
        record("bios: stock grub-reboot starts Windows every time on Btrfs", first == second == WINDOWS_BIOS,
               "first %s, then %s" % (first, second))
        if second != DISTRO_ID:
            back_from_grub_menu(m, "4-menu")
        login(m)
        run(m, "sudo grub-editenv /boot/grub/grubenv unset next_entry && sudo rm /etc/default/grub.d/zz-restart-menu.cfg && "
               "sudo update-grub >/dev/null 2>&1", timeout=600)

        # The login screen offers nothing.
        reboot(m)
        if wait_start(m, "6-login-screen") != DISTRO_ID:
            m.fail("SelvaraOS did not start")
        image = at_login_screen(m, "7-login-screen")
        record("bios: no button on the login screen", not button_visible(m, image), "see bios/bios-7-login-screen")
        login(m)
        now = disk_sum(m, "/dev/vdb")
        record("bios: the other system's disk unchanged", now == other_sum, now[:16])

        # Broken: a helper that offers the Windows entry on BIOS anyway.
        run(m, "sudo cp %s /var/tmp/other-system.good && printf '#!/bin/sh\\nprintf \"grub-%s\\\\twindows\\\\tWindows\\\\n\"\\n' "
               "| sudo tee %s >/dev/null" % (HELPER, entry, HELPER))
        found = listed(m)
        run(m, "sudo systemctl restart sddm")
        broken_image = at_login_screen(m, "8-login-screen-broken")
        caught = found != [] and button_visible(m, broken_image)
        record("bios-broken: the checks catch an offer on BIOS", caught,
               "listed %r, button %s" % (found, button_visible(m, broken_image)))
        run(m, "sudo cp /var/tmp/other-system.good %s && sync" % HELPER)
    finally:
        m.stop()


def stage_bios_none():
    m = machine("bios", "bios-none", None)
    try:
        if wait_start(m, "1-start") != DISTRO_ID:
            m.fail("SelvaraOS did not start with BIOS")
        login(m)
        run(m, "sudo update-grub >/dev/null 2>&1", timeout=600)
        found = listed(m)
        record("bios-none: nothing listed", found == [], repr(found))
        record("bios-none: no Windows entry in GRUB", run(m, "sudo grep -c osprober-chain /boot/grub/grub.cfg", check=False).strip() == "0", "")
    finally:
        m.stop()


STAGES = {"uefi": stage_uefi, "uefi-broken": stage_uefi_broken, "uefi-none": stage_uefi_none,
          "bios": stage_bios, "bios-none": stage_bios_none}


def main(argv):
    if len(argv) != 2 or argv[1] not in STAGES:
        sys.stderr.write(__doc__)
        return 2
    T.OUT = DIR
    try:
        STAGES[argv[1]]()
    except T.Failure as error:
        record("%s: stage" % argv[1], False, str(error))
        return 1
    return 0 if all(" FAIL " not in line for line in results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
