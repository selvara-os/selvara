#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Low-memory test of make perf-memory (ADR-0173), run in the guest session.

Usage: memtest.py TIMEOUT_S

Starts an application that keeps allocating memory, 64 MiB every quarter
of a second (a heavy app loading, not a runaway loop), in its own app scope
as the desktop starts applications, until something ends it. The pages it
fills are one third random and two thirds zero, so they compress in zram
about as well as real application memory does. Meanwhile, every 200 ms,
it calls a method that the shell answers on its main thread
(org.freedesktop.Notifications.GetServerInformation) and times the answer:
that is how long the desktop takes to respond while memory runs out.

Prints one JSON object: the answer times, how the application ended and
the memory and swap extremes seen.
"""

import json
import os
import signal
import subprocess
import sys
import time

from gi.repository import Gio, GLib

PROBE_INTERVAL_S = 0.2
PROBE_TIMEOUT_MS = 5000
UNIT = "app-smoke-memory-fill"

HOG = r"""
import os, sys, time
PAGE = 4096
CHUNK_PAGES = 16384  # 64 MiB
RANDOM_BYTES = PAGE // 3
chunks = []
while True:
    buf = bytearray(PAGE * CHUNK_PAGES)
    for page in range(CHUNK_PAGES):
        start = page * PAGE
        buf[start:start + RANDOM_BYTES] = os.urandom(RANDOM_BYTES)
    chunks.append(buf)
    print(len(chunks) * 64, flush=True)
    time.sleep(0.25)
"""


def meminfo():
    values = {}
    with open("/proc/meminfo") as f:
        for line in f:
            name, rest = line.split(":", 1)
            values[name] = int(rest.split()[0]) // 1024
    return values


def percentile(values, fraction):
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(len(ordered) * fraction))]


def main():
    timeout_s = float(sys.argv[1])
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)

    def probe():
        start = time.monotonic()
        try:
            bus.call_sync("org.freedesktop.Notifications", "/org/freedesktop/Notifications",
                          "org.freedesktop.Notifications", "GetServerInformation",
                          None, None, Gio.DBusCallFlags.NONE, PROBE_TIMEOUT_MS, None)
        except GLib.Error:
            return float(PROBE_TIMEOUT_MS)
        return (time.monotonic() - start) * 1000

    baseline = [probe() for _ in range(10)]

    hog = subprocess.Popen(
        ["systemd-run", "--user", "--scope", "--quiet", "--collect",
         f"--unit={UNIT}", "--slice=app.slice", "python3", "-I", "-c", HOG],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    os.set_blocking(hog.stdout.fileno(), False)

    started = time.monotonic()
    latencies = []
    allocated_mb = 0
    min_available = meminfo()["MemAvailable"]
    max_swap_used = 0
    ended = None
    while time.monotonic() - started < timeout_s:
        latencies.append(probe())
        try:
            for line in hog.stdout.readlines():
                allocated_mb = int(line)
        except (TypeError, ValueError):
            pass
        info = meminfo()
        min_available = min(min_available, info["MemAvailable"])
        max_swap_used = max(max_swap_used, info["SwapTotal"] - info["SwapFree"])
        if hog.poll() is not None:
            ended = time.monotonic() - started
            break
        time.sleep(PROBE_INTERVAL_S)

    if ended is None:
        hog.send_signal(signal.SIGTERM)
        subprocess.run(["systemctl", "--user", "stop", f"{UNIT}.scope"],
                       stderr=subprocess.DEVNULL, check=False)
        hog.wait()

    # Answers after the application ended show how fast the desktop recovers.
    recovery = [probe() for _ in range(10)]

    print(json.dumps({
        "baseline_ms": round(max(baseline), 1),
        "probes": len(latencies),
        "p50_ms": round(percentile(latencies, 0.5), 1),
        "p95_ms": round(percentile(latencies, 0.95), 1),
        "max_ms": round(max(latencies), 1),
        "recovery_max_ms": round(max(recovery), 1),
        "ended_after_s": None if ended is None else round(ended, 1),
        "exit_status": hog.returncode,
        "allocated_mb": allocated_mb,
        "min_available_mb": min_available,
        "max_swap_used_mb": max_swap_used,
    }))


if __name__ == "__main__":
    main()
