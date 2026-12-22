#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Installs next to another boot manager and checks that it still starts
the computer (ADR-0320, ADR-0324). Run by tests/vm/test-dualboot.sh.

Usage: dualboot.py install CASE    boot the ISO with the case's disk, give
                                   the other boot manager its firmware entry,
                                   install through the installer's pages
       dualboot.py check CASE      start the installed disk without the ISO
                                   and check what the firmware starts

CASE is opencore-entry, opencore-removable, windows or none (fixture.py).
The environment is the one of isotest.py (ISOTEST_ISO, ISOTEST_OVMF_CODE,
ISOTEST_OVMF_VARS, ISOTEST_USER, ISOTEST_PASSWORD, DISTRO_ID) plus
DUALBOOT_DIR, the case's directory: disk.qcow2, fixture.json, and the
results (logs, firmware boot entries, checksums, screenshots in uefi/).
DUALBOOT_GRUB_SHOTS=1 also photographs GRUB's menu and its "Other systems"
submenu in English and Italian and starts the other system from it.
"""

import base64
import hashlib
import json
import os
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import isotest as T  # noqa: E402

CASE_DIR = Path(os.environ.get("DUALBOOT_DIR", "."))
DISTRO_ID = os.environ.get("DISTRO_ID", "")
BANNERS = {"opencore-entry": "OPENCORE", "opencore-removable": "OPENCORE BOOTSTRAP",
           "windows": "WINDOWS BOOT MANAGER", "none": None}
# The other boot manager's firmware entry, given in the live session as its
# own installer would have (none for opencore-removable: the firmware
# starts it from the removable media path).
ENTRIES = {"opencore-entry": ("OpenCore", "\\EFI\\OC\\OpenCore.efi"),
           "windows": ("Windows Boot Manager", "\\EFI\\Microsoft\\Boot\\bootmgfw.efi")}
BETA_LABEL = (424, 260)


def log(message):
    T.log(message)


def save(name, text):
    path = CASE_DIR / name
    path.write_text(text.rstrip("\n") + "\n")
    log("saved %s" % path)
    return text


def esp_sums(serial, device_or_dir, mount=True):
    """sha256sum of every file on the EFI system partition, sorted by name."""
    if mount:
        command = ("sudo mkdir -p /mnt/dualboot-esp && sudo mount -o ro %s /mnt/dualboot-esp && "
                   "(cd /mnt/dualboot-esp && sudo find . -type f -exec sha256sum {} +) | sort -k2; "
                   "sudo umount /mnt/dualboot-esp" % device_or_dir)
    else:
        # The EFI system partition is readable by root only.
        command = "sudo sh -c 'cd %s && find . -type f -exec sha256sum {} +' | sort -k2" % device_or_dir
    _, output = serial.run(command, timeout=120)
    sums = {}
    for line in output.splitlines():
        parts = line.split(None, 1)
        if len(parts) == 2 and len(parts[0]) == 64:
            sums[parts[1].strip()[2:]] = parts[0]
    return output, sums


def efi_entries(text):
    """BootOrder and {number: (label, line)} from efibootmgr -v."""
    order = []
    entries = {}
    for line in text.splitlines():
        if line.startswith("BootOrder:"):
            order = [item for item in line.split(":", 1)[1].strip().split(",") if item]
        match = re.match(r"Boot([0-9A-Fa-f]{4})(\*?) (.*)", line)
        if match:
            label = re.split(r"\t|  |\s(?=HD\(|PciRoot|VenHw|FvVol|BBS)", match.group(3))[0].strip()
            entries[match.group(1).upper()] = (label, line)
    return order, entries


def same_files(fixture, sums, where):
    """Every file the other system put on the EFI system partition is still
    there, byte for byte; matched without case, as FAT does."""
    lower = {name.lower(): digest for name, digest in sums.items()}
    for name, digest in fixture.get("files", {}).items():
        current = lower.get(name.lower())
        if current != digest:
            raise T.Failure("%s: %s is %s, the other system's file is %s"
                            % (where, name, current or "missing", digest))
    log("%s: the other system's %d files are unchanged" % (where, len(fixture.get("files", {}))))


# Installation ---------------------------------------------------------------

def upload_helper(machine):
    """DUALBOOT_HELPER: a newer boot-entries than the ISO's, put in the live
    system before the installer runs (the test then checks the tree's
    helper with the ISO's installer)."""
    source = os.environ.get("DUALBOOT_HELPER")
    if not source:
        return
    data = Path(source).read_bytes()
    encoded = base64.b64encode(data).decode()
    machine.serial.run("rm -f /tmp/boot-entries.b64", check=True)
    for start in range(0, len(encoded), 2000):
        machine.serial.run("printf '%%s' '%s' >> /tmp/boot-entries.b64" % encoded[start:start + 2000],
                           check=True)
    target = "/usr/share/%s/installer/boot-entries" % DISTRO_ID
    _, digest = machine.serial.run("base64 -d /tmp/boot-entries.b64 | sudo tee %s >/dev/null && "
                                   "sudo chmod 755 %s && sha256sum %s | cut -d' ' -f1"
                                   % (target, target, target), check=True)
    if digest.strip() != hashlib.sha256(data).hexdigest():
        machine.fail("the helper did not arrive whole in the live system")
    log("live system: %s replaced by %s" % (target, source))


def repair_live_session(machine):
    """Test-only workaround for a defect of the image, not of this test:
    the image leaves /usr/share/plasma/look-and-feel/org.kde.breeze.desktop
    empty (dpkg path-exclude), and Plasma 6.3.6's look-and-feel structure
    then loads that package as the fallback of ours again and again until
    startplasma-wayland overflows its stack (SIGSEGV), so the live session
    never starts. When the directory has no metadata, a minimal one is put
    in the live system's memory and the display manager restarted. Nothing
    reaches the disk being installed. Reported to the lead (boot report)."""
    machine.serial.login(T.LIVE_USER, T.LIVE_PASSWORD)
    directory = "/usr/share/plasma/look-and-feel/org.kde.breeze.desktop"
    status, _ = machine.serial.run("test -e %s/metadata.json || test ! -d %s" % (directory, directory))
    if status != 0:
        metadata = ('{"KPackageStructure": "Plasma/LookAndFeel", '
                    '"KPlugin": {"Id": "org.kde.breeze.desktop", "Name": "Breeze"}}')
        machine.serial.run("printf '%%s\\n' %s | sudo tee %s/metadata.json >/dev/null && "
                           "sudo systemctl restart sddm" % (T.sh_quote(metadata), directory),
                           timeout=60, check=True)
        log("WORKAROUND: %s had no metadata (startplasma-wayland crashes); "
            "a minimal one was put in the live system" % directory)
    machine.serial.send("exit\r")
    time.sleep(3)


def give_entry(machine, case):
    if case not in ENTRIES:
        return
    label, loader = ENTRIES[case]
    machine.serial.run("sudo efibootmgr -q -c -d /dev/vda -p 1 -L %s -l %s"
                       % (T.sh_quote(label), T.sh_quote(loader)), timeout=60, check=True)
    log("firmware entry %r for %s, first in the boot order" % (label, loader))


def choose_disk(machine, case):
    """The disk page: an empty disk is erased (the test-install path);
    next to another system, the free space is used and the EFI system
    partition is shared, as on the Dell."""
    time.sleep(4)
    machine.shot("installer-partition-empty")
    # Our Disk page (ADR-0410): on the empty disk "Erase the whole disk" is
    # the only way and already chosen; next to another system nothing is
    # chosen, and the first way is "Install next to <system>" in the free
    # space (the stand-in system is too small to be shrunk or replaced).
    T.click(machine, T.DISK_FIRST_OPTION)
    time.sleep(3)
    machine.shot("installer-partition-chosen")
    T.calamares_next(machine, "partition", wait=3)


def cmd_install(case):
    disk = CASE_DIR / "disk.qcow2"
    fixture = json.loads((CASE_DIR / "fixture.json").read_text())
    user, password = os.environ["ISOTEST_USER"], os.environ["ISOTEST_PASSWORD"]
    machine = T.Machine("uefi", "install", disk=disk)
    try:
        T.choose_boot_entry(machine, "install")
        repair_live_session(machine)
        T.live_session(machine, "install")
        upload_helper(machine)
        give_entry(machine, case)
        _, before = machine.serial.run("sudo efibootmgr -v", timeout=60)
        save("efibootmgr-before.txt", before)
        if case != "none":
            text, sums = esp_sums(machine.serial, "/dev/vda1")
            save("esp-before.txt", text)
            same_files(fixture, sums, "before the installation")
        time.sleep(10)
        T.calamares_next(machine, "welcome")
        time.sleep(3)
        # The label of the beta notice's check box (clicking it checks the
        # box): the box itself is not drawn by the current widget style.
        T.click(machine, BETA_LABEL)
        T.calamares_next(machine, "beta", wait=2)
        T.calamares_next(machine, "location")
        T.calamares_next(machine, "keyboard")
        T.calamares_next(machine, "systems", wait=8)
        choose_disk(machine, case)
        if os.environ.get("DUALBOOT_EXPLORE") == "disk":
            time.sleep(3)
            machine.shot("installer-after-disk")
            return
        time.sleep(3)
        machine.shot("installer-users-empty")
        T.click(machine, T.FULL_NAME)
        machine.qmp.type(user)
        T.click(machine, T.PASSWORD)
        machine.qmp.type(password)
        T.click(machine, T.REPEAT_PASSWORD)
        machine.qmp.type(password)
        T.calamares_next(machine, "users", wait=2)
        T.calamares_next(machine, "apps", wait=3)
        time.sleep(3)
        machine.shot("installer-confirm")
        T.click(machine, T.NEXT)
        wait_for_installation(machine)
        machine.serial.run("sudo cp /root/.cache/calamares/session.log /tmp/session.log && "
                           "sudo chmod 644 /tmp/session.log")
        _, lines = machine.serial.run("grep -E 'boot-entries:|UEFI Fallback|efibootmgr|grub-install' "
                                      "/tmp/session.log | cut -c1-300", timeout=60)
        _, helper = machine.serial.run("sudo cat /run/%s-installer/boot/boot-entries.log 2>/dev/null "
                                       "| cut -c1-300" % DISTRO_ID, timeout=60)
        save("installer-boot-entries.log", lines + "\n" + helper)
        _, after = machine.serial.run("sudo efibootmgr -v", timeout=60)
        save("efibootmgr-after-install.txt", after)
        text, sums = esp_sums(machine.serial, "/dev/vda1")
        save("esp-after-install.txt", text)
        same_files(fixture, sums, "after the installation")
        T.add_serial_console(machine)
    finally:
        machine.stop()


def wait_for_installation(machine):
    log_path = "/root/.cache/calamares/session.log"
    deadline = time.time() + 1800
    moment = 0
    while time.time() < deadline:
        time.sleep(20)
        moment += 1
        if moment <= 3:
            machine.shot("installer-progress-%d" % moment)
        failed, _ = machine.serial.run("sudo grep -q -i -E 'installation failed|Job .* failed' %s" % log_path)
        if failed == 0:
            machine.serial.run("sudo cp %s /tmp/session.log && sudo chmod 644 /tmp/session.log" % log_path)
            _, session = machine.serial.run("tail -n 120 /tmp/session.log", timeout=60)
            save("calamares-session-tail.log", session)
            machine.fail("the installer reported a failure, see calamares-session-tail.log")
        if moment == 6:
            started, _ = machine.serial.run("sudo grep -q -E 'Starting job' %s" % log_path)
            if started != 0:
                machine.fail("the installation did not start: a page of the installer was not passed")
        done, _ = machine.serial.run("sudo grep -q -E 'Starting job .*(Unmount|unmount)' %s" % log_path)
        if done == 0:
            time.sleep(30)
            machine.shot("installer-finished")
            return
    machine.fail("the installation did not finish within 30 minutes")


# The installed system --------------------------------------------------------

def wait_boot(machine, expect, label, timeout=240):
    """Waits for what the firmware started: the stand-in's banner or the
    installed system's login prompt. EXPECT is the banner, or None for the
    installed system."""
    machine.serial.buffer = b""
    match = machine.serial.read_until(rb"DUALBOOT-STANDIN: ([A-Z ]+?)\s*[\r\n]|login: ?$", timeout)
    if not match:
        machine.fail("%s: neither another boot manager nor the login prompt within %d s" % (label, timeout))
    started = match.group(1).decode() if match.group(1) else None
    time.sleep(2 if started else 15)
    machine.shot(label)
    if started != expect:
        machine.fail("%s: started %s, expected %s" % (label, started or DISTRO_ID, expect or DISTRO_ID))
    log("%s: the firmware started %s" % (label, started or DISTRO_ID))


def start_ours_from_standin(machine, label):
    """The stand-in's second entry, as OpenCore's picker or Windows' menu."""
    # The menu is driven through the serial terminal (VT100 arrow keys),
    # which the stand-in reads besides the keyboard: keys sent through
    # QEMU's keyboard before GRUB's menu is drawn are lost.
    if not machine.serial.read_until(rb"Start " + DISTRO_ID.encode(), 60):
        machine.fail("%s: the other boot manager's menu did not appear" % label)
    # GRUB redraws its menu slowly on the serial terminal; a key that comes
    # while it draws is lost. Down until the second entry is highlighted
    # (drawn in reverse video with a "*"), then Enter.
    time.sleep(5)
    for _ in range(5):
        machine.serial.buffer = b""
        machine.serial.send("\x1b[B")
        if machine.serial.read_until(rb"\*Start " + DISTRO_ID.encode(), 10):
            break
    else:
        machine.fail("%s: the other boot manager's second entry could not be chosen" % label)
    time.sleep(3)
    machine.serial.buffer = b""
    machine.serial.send("\r")
    # A GRUB menu left waiting by an interrupted earlier run (the menu
    # override of the GRUB screenshots) is answered with Enter.
    if not machine.serial.read_until(rb"login: ?$", 120):
        machine.qmp.keys("ret")
    if not machine.serial.read_until(rb"login: ?$", 300):
        machine.fail("%s: %s did not start from the other boot manager" % (label, DISTRO_ID))
    time.sleep(15)
    machine.shot(label)
    log("%s: %s started from the other boot manager" % (label, DISTRO_ID))


def login(machine):
    user, password = os.environ["ISOTEST_USER"], os.environ["ISOTEST_PASSWORD"]
    machine.serial.login(user, password)
    # Test instrumentation: sudo without a password for the checks.
    machine.serial.run("echo %s | sudo -S -p '' sh -c 'echo \"%s ALL=(ALL) NOPASSWD:ALL\" > "
                       "/etc/sudoers.d/90-dualboot && chmod 440 /etc/sudoers.d/90-dualboot'"
                       % (T.sh_quote(password), user), check=True)


def state(machine, case, fixture, name):
    """The firmware's entries and the EFI system partition, saved as NAME."""
    _, efi = machine.serial.run("sudo efibootmgr -v", timeout=60)
    save("efibootmgr-%s.txt" % name, efi)
    text, sums = esp_sums(machine.serial, "/boot/efi", mount=False)
    save("esp-%s.txt" % name, text)
    if case != "none":
        same_files(fixture, sums, name)
    order, entries = efi_entries(efi)
    ours = [num for num, (label, line) in entries.items()
            if label.lower() == DISTRO_ID or ("\\efi\\%s\\" % DISTRO_ID) in line.lower()]
    if not ours:
        machine.fail("%s: no firmware entry of %s" % (name, DISTRO_ID))
    if not any(num in order for num in ours):
        machine.fail("%s: the entry of %s is not in the boot order" % (name, DISTRO_ID))
    first = entries.get(order[0], ("?", ""))[0] if order else "?"
    if case == "none":
        if order[0] not in ours:
            machine.fail("%s: %s is not first (%s is)" % (name, DISTRO_ID, first))
        removable = {n.lower(): d for n, d in sums.items()}.get("efi/boot/bootx64.efi")
        _, shim = machine.serial.run("sha256sum /usr/lib/shim/shimx64.efi.signed | cut -d' ' -f1")
        if removable != shim.strip():
            machine.fail("%s: the removable media path does not hold our signed boot loader" % name)
    else:
        others = [num for num in order
                  if entries.get(num, ("", ""))[0].lower() in ("opencore", "windows boot manager")]
        if not others or order[0] != others[0]:
            machine.fail("%s: the first firmware entry is %s, not the other boot manager" % (name, first))
        if any(order.index(num) < order.index(others[-1]) for num in ours if num in order):
            machine.fail("%s: %s comes before the other boot manager" % (name, DISTRO_ID))
    log("%s: boot order %s, first %r, %s %s" % (name, ",".join(order), first, DISTRO_ID, ",".join(ours)))
    return order, sums


def grub_checks(machine, case):
    _, menu = machine.serial.run("sudo grep -n -E \"^(menuentry|submenu)|^\\s+menuentry\" /boot/grub/grub.cfg "
                                 "| cut -c1-160", timeout=60)
    save("grub-menu.txt", menu)
    has_other = "--id '%s-other'" % DISTRO_ID in menu
    if case == "none" and has_other:
        machine.fail("GRUB shows Other systems with no other system")
    if case != "none" and not has_other:
        machine.fail("GRUB has no Other systems submenu")
    _, debconf = machine.serial.run("sudo debconf-show grub-efi-amd64 | grep -E 'update_nvram|extra_removable'")
    save("debconf.txt", debconf)
    expected = "false" if case != "none" else "true"
    if "update_nvram: %s" % expected not in debconf.replace("* ", ""):
        machine.fail("grub2/update_nvram is not %s" % expected)


def package_updates(machine):
    """What a GRUB or shim update runs: their postinst scripts, with this
    system's debconf answers (grub-install, update-grub)."""
    _, output = machine.serial.run(
        "sudo env DEBIAN_FRONTEND=noninteractive dpkg-reconfigure shim-signed 2>&1 | tail -n 20; "
        "sudo env DEBIAN_FRONTEND=noninteractive dpkg-reconfigure grub-efi-amd64 2>&1 | tail -n 20",
        timeout=600)
    save("package-updates.log", output)


def grub_menu(machine, case, language):
    """GRUB's menu and its Other systems submenu, photographed; the first
    entry of the submenu is started and must be the other boot manager."""
    # The firmware starting our entry, so that the console of the system
    # going down is not taken for the menu.
    if not machine.serial.read_until(rb"BdsDxe: starting Boot", 180):
        machine.fail("the computer did not restart into the firmware")
    end = time.time() + 120
    while time.time() < end:
        image = machine.qmp.screenshot(machine.dir / "probe.png")
        if T.variation(image) > 1.5 and T.menu_visible(image, max_width=None):
            break
        time.sleep(0.5)
    else:
        machine.fail("GRUB's menu did not appear")
    time.sleep(1)
    machine.shot("grub-menu-%s" % language)
    # SelvaraOS, Recovery mode, Other versions, Other systems, Firmware settings.
    for _ in range(3):
        machine.qmp.keys("down")
        time.sleep(0.3)
    machine.shot("grub-menu-%s-selected" % language)
    machine.qmp.keys("ret")
    time.sleep(1.5)
    machine.shot("grub-other-systems-%s" % language)
    machine.serial.buffer = b""
    machine.qmp.keys("ret")
    wait_boot(machine, "OPENCORE" if case.startswith("opencore") else BANNERS[case],
              "grub-other-started-%s" % language, timeout=60)


def reboot(machine, next_entry=None):
    if next_entry:
        machine.serial.run("sudo efibootmgr -q -n %s" % next_entry, check=True)
    machine.serial.buffer = b""
    machine.serial.send("sudo systemctl reboot\r")


def cmd_check(case):
    disk = CASE_DIR / "disk.qcow2"
    fixture = json.loads((CASE_DIR / "fixture.json").read_text())
    expect = BANNERS[case]
    machine = T.Machine("uefi", "installed", disk=disk, cdrom=False, bootindex=False)
    try:
        wait_boot(machine, expect, "1-default-boot")
        if expect:
            start_ours_from_standin(machine, "2-ours-from-other")
        login(machine)
        order, sums = state(machine, case, fixture, "installed")
        grub_checks(machine, case)

        package_updates(machine)
        order_after, sums_after = state(machine, case, fixture, "after-updates")
        if order_after != order:
            machine.fail("the boot order changed with the package updates: %s -> %s"
                         % (",".join(order), ",".join(order_after)))
        removable = "efi/boot/bootx64.efi"
        if {k.lower(): v for k, v in sums_after.items()}.get(removable) != \
                {k.lower(): v for k, v in sums.items()}.get(removable):
            machine.fail("the removable media path changed with the package updates")
        log("package updates: boot order and removable media path unchanged")

        _, entries = efi_entries(machine.serial.run("sudo efibootmgr", timeout=60)[1])
        ours = sorted(num for num, (label, _) in entries.items() if label.lower() == DISTRO_ID)
        if os.environ.get("DUALBOOT_GRUB_SHOTS") == "1" and case != "none":
            machine.serial.run("printf 'GRUB_TIMEOUT_STYLE=menu\\nGRUB_TIMEOUT=20\\n' | "
                               "sudo tee /etc/default/grub.d/zz-dualboot-menu.cfg >/dev/null && "
                               "sudo update-grub 2>/dev/null", timeout=300, check=True)
            reboot(machine, ours[0])
            grub_menu(machine, case, "en")
            start_ours_from_standin(machine, "3-ours-from-other-again")
            login(machine)
            machine.serial.run("sudo cp /etc/default/locale /etc/default/locale.dualboot && "
                               "echo LANG=it_IT.UTF-8 | sudo tee /etc/default/locale >/dev/null && "
                               "sudo update-grub 2>/dev/null", timeout=300, check=True)
            _, menu_it = machine.serial.run("sudo grep -E \"^(menuentry|submenu)|^\\s+menuentry\" "
                                            "/boot/grub/grub.cfg | cut -c1-120", timeout=60)
            save("grub-menu-it.txt", menu_it)
            reboot(machine, ours[0])
            grub_menu(machine, case, "it")
            start_ours_from_standin(machine, "4-ours-from-other-it")
            login(machine)
            machine.serial.run("sudo mv /etc/default/locale.dualboot /etc/default/locale && "
                               "sudo rm -f /etc/default/grub.d/zz-dualboot-menu.cfg && "
                               "sudo update-grub 2>/dev/null", timeout=300, check=True)
        elif ours:
            # Our entry, chosen once in the firmware (BootNext), starts us.
            reboot(machine, ours[0])
            wait_boot(machine, None, "3-ours-from-firmware")
            login(machine)

        # After all of it, the other boot manager still starts by default.
        reboot(machine)
        wait_boot(machine, expect, "5-default-boot-at-the-end")
    finally:
        machine.stop()


def main(argv):
    if len(argv) != 3 or argv[1] not in ("install", "check") or argv[2] not in BANNERS:
        sys.stderr.write(__doc__)
        return 2
    T.OUT = CASE_DIR
    try:
        cmd_install(argv[2]) if argv[1] == "install" else cmd_check(argv[2])
    except T.Failure as error:
        log("FAIL: %s" % error)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
