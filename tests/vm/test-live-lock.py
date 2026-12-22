#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check live locking in a disposable amd64 VM with no writable disks."""

import argparse
import base64
import os
from pathlib import Path
import re
import tempfile
import time

import isotest


def wait_for(predicate, timeout, message):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if result := predicate():
            return result
        time.sleep(1)
    raise isotest.Failure(message)


def session(serial):
    _, output = serial.run(
        'for sid in $(loginctl list-sessions --no-legend | awk -v user="$(id -un)" '
        '\'$3 == user {print $1}\'); do '
        '[ "$(loginctl show-session "$sid" -p Type --value)" = wayland ] && '
        '[ "$(loginctl show-session "$sid" -p State --value)" = active ] && '
        'echo "$sid"; done; true'
    )
    for candidate in output.splitlines():
        if re.fullmatch(r"[A-Za-z0-9_-]+", candidate):
            return candidate
    return ""


def apply_fixture(serial, script):
    with (isotest.REPO / "branding.env").open() as branding:
        identity = dict(
            re.findall(r'^(DISTRO_(?:ID|NAME))="([^"]+)"$', branding.read(), re.MULTILINE)
        )
    contents = script.read_text()
    for key, value in identity.items():
        contents = contents.replace(f"@{key}@", value)
    encoded = base64.b64encode(contents.encode()).decode()
    serial.run('umask 077; live_script=$(mktemp)', check=True)
    for start in range(0, len(encoded), 256):
        chunk = encoded[start:start + 256]
        serial.run(f'printf %s {chunk} | base64 -d >> "$live_script"', check=True)
    serial.run('sudo env LIVE_USERNAME="$(id -un)" sh "$live_script"', check=True)
    serial.run('rm -- "$live_script"', check=True)
    serial.run(
        'busctl --address="unix:path=/run/user/$(id -u)/bus" call '
        'org.kde.screensaver /ScreenSaver org.kde.screensaver configure',
        check=True,
    )


def verify(machine, fixture):
    serial, qmp = machine.serial, machine.qmp
    isotest.choose_boot_entry(machine, "try")
    serial.login(isotest.LIVE_USER, isotest.LIVE_PASSWORD)
    sid = wait_for(lambda: session(serial), 180, "live Wayland session did not start")
    isotest.log(f"Live Wayland session {sid} started")

    def screensaver(method, check=True):
        return serial.run(
            'busctl --address="unix:path=/run/user/$(id -u)/bus" call '
            f'org.freedesktop.ScreenSaver /ScreenSaver org.freedesktop.ScreenSaver {method}',
            check=check,
        )

    def wait_for_locker():
        status, output = screensaver("GetActive", check=False)
        return status == 0 and output == "b false"

    def locked():
        _, output = screensaver("GetActive")
        if output not in ("b true", "b false"):
            machine.fail(f"unexpected screensaver state {output!r}")
        return output == "b true"

    wait_for(wait_for_locker, 90, "screen locker did not become available")
    if fixture:
        apply_fixture(serial, fixture)

    settings = ("Autolock", "LockOnResume", "RequirePassword")
    for key in settings:
        _, value = serial.run(
            f"kreadconfig6 --file kscreenlockerrc --group Daemon --key {key} --default true",
            check=True,
        )
        if value != "false":
            machine.fail(f"live lock setting {key} is {value!r}, expected false")
    isotest.log("Live lock settings are in effect")

    screensaver("Lock")
    wait_for(locked, 25, "manual lock did not engage")
    wait_for(
        lambda: isotest.variation(qmp.screenshot(machine.dir / "lock-probe.png")) > 4,
        30,
        "manual lock window stayed blank",
    )
    machine.shot("manual-lock")
    qmp.keys("spc")
    wait_for(lambda: not locked(), 20, "manual lock did not open after input")
    isotest.log("PASS: manual lock opens without a password")

    # Let the serial shell return its status before the guest stops responding.
    serial.run("(sleep 2; sudo -n systemctl suspend) >/tmp/live-lock-suspend.log 2>&1 & true", check=True)
    wait_for(
        lambda: qmp.call("query-status")["status"] == "suspended",
        35,
        "VM never entered suspend",
    )
    qmp.call("system_wakeup")
    # The emulated serial port can drop input during early kernel resume.
    time.sleep(5)
    wait_for(lambda: session(serial) == sid, 45, "same live session did not resume")
    time.sleep(5)
    if locked():
        machine.fail("live session locked after resume")
    isotest.log("PASS: live session remains unlocked after suspend and resume")

    isotest.log("Checking automatic lock over 330 seconds without input")
    deadline = time.monotonic() + 330
    while True:
        if locked():
            machine.fail("live session locked while idle")
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        time.sleep(min(remaining, 10))
    isotest.log("PASS: live session remains unlocked while idle")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("iso", type=Path)
    parser.add_argument("--fixture", type=Path, help="Apply a live-config script in the guest and reload the locker")
    args = parser.parse_args()
    os.environ["ISOTEST_ISO"] = str(args.iso.resolve(strict=True))
    isotest.OUT.mkdir(parents=True, exist_ok=True)
    isotest.OUT = Path(tempfile.mkdtemp(prefix="live-lock-", dir=isotest.OUT))
    isotest.log(f"Evidence directory: {isotest.OUT}")
    machine = isotest.Machine("bios", "live-lock")
    try:
        verify(machine, args.fixture)
    finally:
        machine.stop()


if __name__ == "__main__":
    try:
        main()
    except isotest.Failure as error:
        isotest.log(f"FAIL: {error}")
        raise SystemExit(1) from error
