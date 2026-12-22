#!/usr/bin/env python3
"""Memory hog of the push-beyond phase of tests/perf/stress-4gb.

Usage: hog.py STEP_MB INTERVAL_S CAP_MB HOLD_S LOG
Allocates STEP_MB of incompressible memory every INTERVAL_S seconds up to
CAP_MB, holds it for HOLD_S seconds and exits. Each allocation is logged as
"<monotonic seconds> <total MB>"; MemoryError is logged and ends the growth.
"""
import os
import sys
import time

step, interval, cap, hold = (float(v) for v in sys.argv[1:5])
log = open(sys.argv[5], "a", buffering=1)
chunks = []
total = 0
log.write("%.3f start\n" % time.monotonic())
while total < cap:
    try:
        chunks.append(bytearray(os.urandom(int(step * 1048576))))
    except MemoryError:
        log.write("%.3f memoryerror %d\n" % (time.monotonic(), total))
        break
    total += int(step)
    log.write("%.3f %d\n" % (time.monotonic(), total))
    time.sleep(interval)
log.write("%.3f hold %d\n" % (time.monotonic(), total))
time.sleep(hold)
log.write("%.3f done %d\n" % (time.monotonic(), total))
