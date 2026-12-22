#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The NVIDIA Kepler path of the installer in a virtual machine (ADR-0310).

Usage: kepler.py install SB          install from the ISO, offline, on a
                                     machine whose graphics card reads as
                                     the test id
       kepler.py installed SB        boot the installed disk, offline, and
                                     check everything up to loading the
                                     module
       kepler.py enroll              (Secure Boot on) approve the driver key
                                     on the firmware's key screen and check
                                     that the module's signature is then
                                     accepted
       kepler.py detect ID           boot the live ISO with graphics card ID
                                     and print the driver it chooses

SB is on or off. The graphics cards come from ISOTEST_TEST_GPU (default
10de:11b7, the Quadro K4100M of the Dell M6800 alone; 8086:0416,10de:11b7 is
its switchable mode, the HD 4600 starting the machine), handed to the guest
as the QEMU firmware configuration item opt/org.<id>/test-gpu, which
gpu-detect honours only in a virtual machine. The machine has no network at
all.
Files and screenshots go to out/iso-test-kepler/<uefi|uefi-nosb>/.

Reuses isotest.py (the installer's pages, the serial console, screenshots);
its QEMU command line gets the firmware configuration item, its output
directory is moved here so the regular install test keeps its own.
NVIDIA's module cannot drive a card in a virtual machine: the checks stop
at the module loading (Secure Boot refuses it before the key is approved,
accepts it after; without Secure Boot it loads and finds no card).
"""

import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import isotest  # noqa: E402

DISTRO = os.environ["DISTRO_ID"]
TEST_GPU = os.environ.get("ISOTEST_TEST_GPU", "10de:11b7")
# The NVIDIA card of the list, and the mode gpu-detect must find.
NV_GPU = next((pair for pair in TEST_GPU.split(",") if pair.startswith("10de:")), "")
MODE = "discrete" if TEST_GPU.startswith("10de:") else ("hybrid" if NV_GPU else "none")
BASE_OUT = isotest.REPO / "out" / ("iso-test-kepler" if MODE == "discrete" else "iso-test-kepler-" + MODE)


def fw_cfg(value):
    # QEMU reads a comma inside an option value as ",,".
    return ["-fw_cfg", "name=opt/org.%s/test-gpu,string=%s" % (DISTRO, value.replace(",", ",,"))]


FW_CFG = fw_cfg(TEST_GPU)
LOG = "/var/log/%s-drivers.log" % DISTRO

_popen = subprocess.Popen


def popen_with_gpu(args, *rest, **kwargs):
    """isotest starts QEMU through subprocess.Popen: add the test card."""
    if args and str(args[0]).startswith("qemu-system"):
        args = list(args) + FW_CFG
    return _popen(args, *rest, **kwargs)


def setup(sb):
    subprocess.Popen = popen_with_gpu
    isotest.subprocess.Popen = popen_with_gpu
    isotest.OUT = BASE_OUT
    return "uefi" if sb == "on" else "uefi-nosb"


class Checks:
    def __init__(self, directory):
        self.lines = []
        self.failed = 0
        self.path = directory / "checks.txt"

    def check(self, ok, what, detail=""):
        line = "%-4s %s%s" % ("ok" if ok else "FAIL", what, (": " + detail) if detail else "")
        isotest.log(line)
        self.lines.append(line)
        if not ok:
            self.failed += 1
        self.path.write_text("\n".join(self.lines) + "\n")


def sudo(serial, command, timeout=120):
    password = os.environ["ISOTEST_PASSWORD"]
    return serial.run("echo %s | sudo -S -p '' sh -c %s" % (isotest.sh_quote(password), isotest.sh_quote(command)),
                      timeout=timeout)


def cmd_detect(test_id):
    global FW_CFG
    FW_CFG = fw_cfg(test_id)
    setup("on")
    isotest.OUT = BASE_OUT / "detect"
    # A short machine name: QEMU refuses socket paths of 108 bytes or more.
    m = isotest.Machine("uefi", "l-" + test_id.replace(":", "").replace(",", "+"))
    try:
        isotest.choose_boot_entry(m, "try")
        m.serial.login(isotest.LIVE_USER, isotest.LIVE_PASSWORD)
        # As root, like the services that call it: the firmware's test item
        # is readable by root only.
        _, out = m.serial.run("echo %s | sudo -S -p '' /usr/libexec/%s/gpu-detect"
                              % (isotest.sh_quote(isotest.LIVE_PASSWORD), DISTRO))
        print(out, flush=True)
    finally:
        m.stop()


def cmd_install(sb):
    # isotest.Machine places its files in OUT/<firmware>: with OUT moved,
    # "uefi" is out/iso-test-kepler/<uefi|uefi-nosb>/uefi. The firmware
    # variables start fresh: their file decides Secure Boot.
    isotest.OUT = BASE_OUT / setup(sb)
    efivars = isotest.OUT / "uefi" / "vm" / "efivars.fd"
    if efivars.exists():
        efivars.unlink()
    isotest.cmd_install("uefi")


def disk_of(firmware):
    return BASE_OUT / firmware / "uefi" / "vm" / "disk.qcow2"


def cmd_installed(sb):
    firmware = setup(sb)
    directory = BASE_OUT / firmware / "uefi"
    checks = Checks(directory)
    user, password = os.environ["ISOTEST_USER"], os.environ["ISOTEST_PASSWORD"]
    isotest.OUT = BASE_OUT / firmware
    m = isotest.Machine("uefi", "installed", disk=disk_of(firmware), cdrom=False)
    try:
        isotest.watch_splash(m)
        if not m.serial.read_until(rb"login: ?$", 300):
            m.fail("no login prompt on the serial console")
        time.sleep(20)
        m.shot("login")
        m.qmp.type(password)
        m.qmp.keys("ret")
        m.serial.login(user, password)
        deadline = time.time() + 240
        while time.time() < deadline:
            _, shell = m.serial.run("pgrep -u %s -x %s-shell" % (user, DISTRO))
            if shell:
                break
            time.sleep(5)
        else:
            m.fail("the shell did not start after the login")
        time.sleep(25)
        m.shot("first-login")

        state = isotest.secure_boot_state(m.serial)
        checks.check(state == ("1" if sb == "on" else "0"), "Secure Boot %s" % sb, "SecureBoot variable %s" % state)
        _, route = m.serial.run("ip -o route; ip -o link | grep -v ' lo:' | wc -l")
        checks.check("default" not in route, "no network in the machine", route.replace("\n", " | "))

        _, log = sudo(m.serial, "cat %s" % LOG)
        (directory / "drivers.log").write_text(log + "\n")
        checks.check("installer: graphics card %s" % NV_GPU in log and "nvidia-470" in log,
                      "installer detected the card and chose nvidia-470 (logged)")
        checks.check("mode %s" % MODE in log, "installer found the %s mode (logged)" % MODE)
        checks.check("from the installation medium" in log, "installed from the installation medium (logged)")
        checks.check("nvidia-470 installed; the free driver is turned off" in log, "installer job finished (logged)")
        checks.check(" boot: " in log, "boot check logged a line")
        checks.check("the login screen starts the x11 session: test override" in log,
                     "boot check chose the X11 session for the Kepler card (logged)")
        _, journal = sudo(m.serial, "journalctl -b --no-pager -t %s-drivers" % DISTRO)
        checks.check("boot:" in journal, "boot check line in the journal", journal.splitlines()[-1] if journal else "")

        _, kernel = m.serial.run("uname -r")
        _, dkms = sudo(m.serial, "dkms status")
        checks.check("nvidia-tesla-470/470.256.02, %s, x86_64: installed" % kernel.strip() in dkms,
                     "DKMS built nvidia-tesla-470 for the installed kernel", dkms.replace("\n", " | "))
        _, signer = sudo(m.serial, "modinfo -F signer nvidia-tesla-470; modinfo -F sig_key nvidia-tesla-470")
        _, key = sudo(m.serial, "openssl x509 -inform DER -in /var/lib/dkms/mok.pub -noout -serial -subject")
        serial_hex = key.split("serial=")[-1].split()[0] if "serial=" in key else "?"
        checks.check("DKMS module signing key" in signer and serial_hex.upper() == signer.splitlines()[-1].replace(":", "").upper(),
                     "module signed with this computer's own key", "%s / %s" % (signer.replace("\n", " "), key.replace("\n", " ")))
        _, image_key = sudo(m.serial, "ls /var/lib/dkms/mok.key && stat -c %a /var/lib/dkms/mok.key")
        checks.check(image_key.strip().endswith("600"), "private key only readable by root", image_key.replace("\n", " "))

        _, blacklist = sudo(m.serial, "cat /etc/modprobe.d/nvidia-blacklists-nouveau.conf; lsinitramfs /boot/initrd.img-$(uname -r) | grep -E 'modprobe.d/(nvidia|%s)'" % DISTRO)
        checks.check("blacklist nouveau" in blacklist and "etc/modprobe.d/nvidia-blacklists-nouveau.conf" in blacklist,
                     "nouveau blacklisted, also in the initramfs", blacklist.replace("\n", " | "))
        _, options = m.serial.run("cat /etc/modprobe.d/%s-nvidia.conf /etc/modules-load.d/nvidia.conf" % DISTRO)
        checks.check("options nvidia-tesla-470-drm modeset=1" in options and "nvidia-drm" in options,
                     "modesetting on, nvidia-drm loaded at boot", options.replace("\n", " | "))
        # The login screen's state is readable by root and sddm only.
        _, sddm = sudo(m.serial, "cat /var/lib/sddm/state.conf /etc/%s/x11-reason" % DISTRO)
        checks.check("Session=/usr/share/xsessions/%s-x11.desktop" % DISTRO in sddm and "Quadro K4100M" in sddm,
                     "X11 session is the login default, reason names the card", sddm.replace("\n", " | "))
        checks.check("mode=%s" % MODE in sddm, "x11-reason records the %s mode" % MODE)
        _, xorg = m.serial.run("cat /etc/X11/xorg.conf.d/20-%s-nvidia.conf" % DISTRO)
        checks.check('MatchDriver "nvidia-drm"' in xorg and "ForceFullCompositionPipeline" in xorg,
                     "tear-free NVIDIA X configuration only for NVIDIA's driver")
        _, smi = m.serial.run("readlink -f /usr/bin/nvidia-smi")
        checks.check(smi.strip() == "/usr/lib/nvidia/tesla-470/nvidia-smi", "nvidia-smi installed", smi)

        _, session = m.serial.run("loginctl show-session $(loginctl list-sessions --no-legend | awk '$3==\"%s\" && $5!=\"ttyS0\" {print $1}' | head -n1) -p Type -p Desktop" % user)
        checks.check("Type=x11" in session, "the graphical login opened the X11 session", session.replace("\n", " "))

        # The module's version from modinfo: the kernel log's own version
        # line can fall out of a short tail.
        _, modprobe = sudo(m.serial, "modinfo -F version nvidia-tesla-470; modprobe nvidia-tesla-470 2>&1; echo status $?; "
                           "dmesg | grep -E 'NVRM|nvidia' | tail -n 5")
        (directory / "modprobe.txt").write_text(modprobe + "\n")
        if sb == "on":
            checks.check("Key was rejected" in modprobe or "Required key not available" in modprobe,
                         "Secure Boot refuses the module until the key is approved", modprobe.splitlines()[0])
        else:
            checks.check("No such device" in modprobe and "470.256.02" in modprobe,
                         "the module loads into this kernel and finds no NVIDIA card", modprobe.replace("\n", " | "))
        _, graphics = m.serial.run("cat /run/%s/graphics" % DISTRO)
        expected = "free-driver-key" if sb == "on" else "free-driver"
        checks.check(graphics.strip() == expected, "boot check fell back to the free driver", graphics)
        if sb == "on":
            _, waiting = m.serial.run("/usr/libexec/%s/driver-key check; echo status $?" % DISTRO)
            checks.check(waiting.strip().endswith("status 0"), "the driver key notice is due at login")

        _, report = sudo(m.serial, "/usr/lib/%s/system-report /tmp/report.txt; chmod 644 /tmp/report.txt; wc -l < /tmp/report.txt" % DISTRO, timeout=180)
        _, text = m.serial.run("cat /tmp/report.txt", timeout=120)
        (directory / "system-report.txt").write_text(text + "\n")
        checks.check("===== NVIDIA" in text and "nvidia-tesla-470" in text, "system-report writes its file", report.strip())

        # What the user sees: the login notices, then About.
        m.serial.run("pkill -u %s -f %s-welcome" % (user, DISTRO))
        time.sleep(4)
        m.shot("desktop")
        env = ("pid=$(pgrep -u %s -x %s-shell | head -n1); "
               "for v in $(tr '\\0' '\\n' < /proc/$pid/environ | grep -E '^(DISPLAY|XAUTHORITY|DBUS_SESSION_BUS_ADDRESS|XDG_RUNTIME_DIR|XDG_SESSION_TYPE|LANG)='); do export \"$v\"; done" % (user, DISTRO))
        m.serial.run(env + "; (setsid %s-settings kcm_%s_about >/dev/null 2>&1 &)" % (DISTRO, DISTRO))
        time.sleep(12)
        m.shot("about")
        m.serial.run(env + "; (setsid %s-settings kcm_%s_drivers >/dev/null 2>&1 &)" % (DISTRO, DISTRO))
        time.sleep(12)
        m.shot("drivers")
        m.serial.run("pkill -u %s -f %s-settings" % (user, DISTRO))
        if sb == "on":
            # Ask the firmware to offer the key at the next start, as the
            # notice's Approve button does; the code is kept for enroll.
            _, code = sudo(m.serial, "/usr/libexec/%s/driver-key approve" % DISTRO)
            (directory / "mok-code").write_text(code.strip().splitlines()[-1] + "\n")
            _, pending = sudo(m.serial, "mokutil --list-new | head -n 3")
            checks.check("Certificate" in pending or "SHA1 Fingerprint" in pending, "key queued for approval", pending.replace("\n", " "))
        m.serial.run("sync")
    finally:
        m.stop()
    return checks.failed


def cmd_enroll():
    """The firmware's key screen (shim's MokManager) after driver-key
    approve: Enroll MOK, Continue, Yes, the code, Reboot. Then the module's
    signature is accepted with Secure Boot on."""
    firmware = setup("on")
    directory = BASE_OUT / firmware / "uefi"
    checks = Checks(directory)
    checks.lines = directory.joinpath("checks.txt").read_text().splitlines()
    code = (directory / "mok-code").read_text().strip()
    user, password = os.environ["ISOTEST_USER"], os.environ["ISOTEST_PASSWORD"]
    isotest.OUT = BASE_OUT / firmware
    m = isotest.Machine("uefi", "enroll", disk=disk_of(firmware), cdrom=False)
    try:
        # MokManager waits 10 s for a key before it boots on.
        end = time.time() + 60
        while time.time() < end:
            image = m.qmp.screenshot(m.dir / "probe.png")
            if isotest.variation(image) > 1.0:
                break
            time.sleep(0.5)
        time.sleep(1)
        m.shot("mok-1-press-key")
        m.qmp.keys("ret")
        time.sleep(2)
        m.shot("mok-2-menu")
        m.qmp.keys("down")
        m.qmp.keys("ret")
        time.sleep(2)
        m.shot("mok-3-enroll")
        m.qmp.keys("down")
        m.qmp.keys("ret")
        time.sleep(2)
        m.shot("mok-4-confirm")
        m.qmp.keys("down")
        m.qmp.keys("ret")
        time.sleep(2)
        m.shot("mok-5-password")
        m.qmp.type(code)
        m.qmp.keys("ret")
        time.sleep(3)
        m.shot("mok-6-done")
        m.qmp.keys("ret")
        if not m.serial.read_until(rb"login: ?$", 300):
            m.fail("no login prompt after the key screen")
        m.serial.login(user, password)
        _, enrolled = sudo(m.serial, "mokutil --test-key /var/lib/dkms/mok.pub")
        checks.check("already enrolled" in enrolled, "driver key approved on the key screen", enrolled.strip())
        _, modprobe = sudo(m.serial, "modinfo -F version nvidia-tesla-470; modprobe nvidia-tesla-470 2>&1; echo status $?; "
                           "dmesg | grep -E 'NVRM' | tail -n 3")
        (directory / "modprobe-enrolled.txt").write_text(modprobe + "\n")
        checks.check("No such device" in modprobe and "470.256.02" in modprobe and "Key was rejected" not in modprobe,
                     "with the key approved Secure Boot accepts the module (no card in a virtual machine)",
                     modprobe.replace("\n", " | "))
        time.sleep(30)
        m.shot("after-enroll-login")
    finally:
        m.stop()
    return checks.failed


def main(argv):
    try:
        if len(argv) == 3 and argv[1] in ("install", "installed") and argv[2] in ("on", "off"):
            if argv[1] == "install":
                cmd_install(argv[2])
                return 0
            return 1 if cmd_installed(argv[2]) else 0
        if len(argv) == 2 and argv[1] == "enroll":
            return 1 if cmd_enroll() else 0
        if len(argv) == 3 and argv[1] == "detect":
            cmd_detect(argv[2])
            return 0
    except isotest.Failure as error:
        isotest.log("FAIL: %s" % error)
        return 1
    sys.stderr.write(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
