#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The scenario of restore-shots.sh: what a person sees around a going back
(ADR-0949), in the private session of that script. Input and pictures are
those of app-volume-driver.py, run once per step list; the rings' state is a
sample folder (RINGS_RUN_DIR) that this script rewrites between steps, as the
helper would.

Usage: restore-driver.py OUT NAME

Pictures, as OUT/NAME-*.png (full screen):
  result         the notice after a going back, with its Undo action
  pending        the notice while a going back waits for the shutdown
  app-pending    the Rings app's banner for the same request
  undo-closed    the question for the way back, just opened (the going-back button waits)
  undo-armed     the same, 2 seconds later
  undo-enter     after Enter: the question closed, nothing asked of the helper
  refused        the notice after a request that was not carried out
"""
import json
import os
import subprocess
import sys
import time

OUT, NAME = sys.argv[1], sys.argv[2]
RUN = os.environ["RINGS_RUN_DIR"]
# GO_BACK_AT="x,y": where the Go back button of the drivers page is.
BASE = os.environ["BASE_DRIVER"]
PKEXEC_LOG = os.path.join(os.environ["WORK"], "pkexec.log")
KEY_ENTER, KEY_ESC, KEY_SPACE = 28, 1, 57

def base(steps):
    subprocess.run([sys.executable, "-I", BASE, OUT, NAME, json.dumps(steps)], check=True)


def status(*lines):
    text = ["supported=1", "automatic=on", "limit=10", "free=10", "count=3", "oldest=ring-20261209-180000",
            "protected=ring-20261209-180000", "booted=", "available=48318382080", "size=255013683200", "attention=none",
            *lines]
    with open(os.path.join(RUN, "status.new"), "w", encoding="utf-8") as stream:
        stream.write("\n".join(text) + "\n")
    os.replace(os.path.join(RUN, "status.new"), os.path.join(RUN, "status"))
    time.sleep(1.0)


def pkexec_calls():
    with open(PKEXEC_LOG, encoding="utf-8") as stream:
        return [line for line in stream.read().splitlines() if line]


def seconds(date):
    return int(subprocess.run(["date", "-d", date, "+%s"], capture_output=True, text=True, check=True).stdout)


PROCESSES = []


def launch(*arguments):
    """A program of the unpacked packages, in the private session; it is
    ended by kill_apps (only these, never a program of whoever runs this)."""
    env = dict(os.environ)
    env["QT_QUICK_CONTROLS_STYLE"] = "org.selvara.controls"
    env["QT_QPA_PLATFORM"] = "wayland"
    with open(os.path.join(OUT, f"{NAME}-apps.log"), "a", encoding="utf-8") as log:
        PROCESSES.append(subprocess.Popen([os.path.join(os.environ["PKG"], "usr/bin", arguments[0]), *arguments[1:]], env=env,
                                          stdout=log, stderr=log, start_new_session=True))


def kill_apps():
    while PROCESSES:
        process = PROCESSES.pop()
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
    time.sleep(1.0)

# 1. The result of a going back: told once, at the next login.
status("pending=", f"result_kind=went-back", "result_ring=ring-20261211-235141", "result_wayback=ring-20261213-004958",
       f"result_time={seconds('2026-12-13 00:50:30')}", "result_source=drivers")
launch("selvara-rings", "notice")
base([["sleep", 4], ["grab", "result"]])
kill_apps()

# 2. A request waits for the shutdown: the notice that stays.
status("pending=ring-20261211-235141", "pending_source=drivers", f"pending_time={seconds('2026-12-13 00:48:43')}")
launch("selvara-rings", "notice")
base([["sleep", 4], ["grab", "pending"]])

# 3. The app's banner for it.
launch("selvara-rings")
base([["sleep", 6], ["grab", "app-pending"]])
kill_apps()

# 4. The question for the way back, opened from the notice's Undo.
status("pending=", "result_kind=went-back", "result_ring=ring-20261211-235141", "result_wayback=ring-20261213-004958",
       f"result_time={seconds('2026-12-13 00:50:30')}", "result_source=drivers")
launch("selvara-rings", "undo")
base([["sleep", 1.0], ["grab", "undo-t1"], ["sleep", 0.5], ["grab", "undo-t2"], ["sleep", 0.5], ["grab", "undo-t3"],
      ["sleep", 3], ["grab", "undo-armed"]])
# Enter, as a held or repeated key would send it: the answer is Cancel.
# (A click on the window's title first gives it the keyboard.)
base([["click", 700, 217], ["sleep", 0.5], ["key", KEY_ENTER, 1.5], ["grab", "undo-enter"]])
# Space presses the focused button, which is Cancel: the question closes.
# (It shows that the keys do reach the question, so Enter's nothing is its own.)
base([["key", KEY_SPACE, 1.5], ["grab", "undo-space"]])
calls = [c for c in pkexec_calls() if " schedule" in c or " cancel" in c or c.endswith(" cancel")]
if calls:
    raise SystemExit(f"FAIL: Enter asked the helper: {calls}")
print("Enter on the question: nothing asked of the helper")
kill_apps()

# 5. A request that was not carried out.
status("pending=", "result_kind=refused", "result_reason=too-old", "result_ring=ring-20261211-235141",
       f"result_time={seconds('2026-12-13 00:50:30')}", "result_source=app")
launch("selvara-rings")
base([["sleep", 6], ["grab", "app-refused"]])
kill_apps()

# 5b. A failed driver change that could not be cleaned: the way back is
# offered (nothing is scheduled): the notice, the app's banner, the page.
status("pending=", "offer=ring-20261211-235141", f"offer_time={seconds('2026-12-11 23:52:06')}")
launch("selvara-rings", "notice")
launch("selvara-rings")
base([["sleep", 6], ["grab", "app-offer"]])
kill_apps()

# 6. Settings > System Drivers: the same question before Go back.
status("pending=", "offer=ring-20261211-235141", f"offer_time={seconds('2026-12-11 23:52:06')}")
launch("selvara-settings", "kcm_selvara_drivers")
base([["sleep", 8], ["move", 800, 400], ["wheel", 150], ["sleep", 1.0], ["grab", "drivers-page"]])
GO_BACK = os.environ.get("GO_BACK_AT")
if GO_BACK:
    x, y = (int(v) for v in GO_BACK.split(","))
    base([["click", x, y], ["sleep", 1.0], ["grab", "drivers-dialog-t1"], ["sleep", 3], ["grab", "drivers-dialog"],
          ["key", KEY_ENTER, 1.5], ["grab", "drivers-enter"]])
    calls = [c for c in pkexec_calls() if " schedule" in c or " cancel" in c]
    if calls:
        raise SystemExit(f"FAIL: Enter on the drivers question asked the helper: {calls}")
    print("Enter on the drivers question: nothing asked of the helper")
kill_apps()
print("restore scenario done:", NAME)
