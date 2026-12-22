#!/usr/bin/env python3
"""Once a second: available memory, swap in use, memory pressure (PSI) and the
longest delay of a 50 ms sleep, which is how long a plain user process waited
for the CPU. One line per second to the log named by the argument:
"<monotonic> avail_mb swap_used_mb psi_some10 psi_full10 sched_delay_ms".
"""
import sys
import time


def meminfo():
    values = {}
    for line in open("/proc/meminfo"):
        key, rest = line.split(":", 1)
        values[key] = int(rest.split()[0])
    return values


def psi():
    some = full = 0.0
    for line in open("/proc/pressure/memory"):
        kind, *fields = line.split()
        avg10 = float(dict(f.split("=") for f in fields)["avg10"])
        if kind == "some":
            some = avg10
        else:
            full = avg10
    return some, full


log = open(sys.argv[1], "a", buffering=1)
while True:
    worst = 0.0
    end = time.monotonic() + 1.0
    while time.monotonic() < end:
        before = time.monotonic()
        time.sleep(0.05)
        worst = max(worst, (time.monotonic() - before - 0.05) * 1000)
    info = meminfo()
    some, full = psi()
    log.write("%.3f %d %d %.2f %.2f %.0f\n" % (
        time.monotonic(), info["MemAvailable"] // 1024,
        (info["SwapTotal"] - info["SwapFree"]) // 1024, some, full, worst))
