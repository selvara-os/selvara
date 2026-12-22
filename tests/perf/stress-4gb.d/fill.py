#!/usr/bin/env python3
"""Keeps the machine's memory nearly full for a fixed time (tests/vm/test-memory-full.sh).

Usage: fill.py TARGET_AVAIL_PCT SECONDS LOG
Once a second it compares MemAvailable with TARGET_AVAIL_PCT of MemTotal:
above it, it allocates 16 MB more; well below it (half the target), it gives
16 MB back. The pages are half random and half zero, so zram compresses them
about two to one, like the memory of ordinary applications. Each second is
logged as "<monotonic> held_mb avail_mb".
"""
import os
import sys
import time

CHUNK = 16 * 1048576


def available_and_total():
    values = {}
    for line in open("/proc/meminfo"):
        key, rest = line.split(":", 1)
        values[key] = int(rest.split()[0])
    return values["MemAvailable"] * 1024, values["MemTotal"] * 1024


def chunk():
    page = bytearray(CHUNK)
    for offset in range(0, CHUNK, 4096):
        page[offset:offset + 2048] = os.urandom(2048)
    return page


target_pct, seconds = float(sys.argv[1]), float(sys.argv[2])
log = open(sys.argv[3], "a", buffering=1)
held = []
end = time.monotonic() + seconds
log.write("%.3f start target %.1f%%\n" % (time.monotonic(), target_pct))
while time.monotonic() < end:
    avail, total = available_and_total()
    target = total * target_pct / 100
    if avail > target:
        try:
            held.append(chunk())
        except MemoryError:
            log.write("%.3f memoryerror\n" % time.monotonic())
    elif avail < target / 2 and held:
        held.pop()
    log.write("%.3f %d %d\n" % (time.monotonic(), len(held) * 16, avail // 1048576))
    time.sleep(1)
log.write("%.3f done %d\n" % (time.monotonic(), len(held) * 16))
