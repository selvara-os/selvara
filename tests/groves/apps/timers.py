#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Two timers of one second each, logged with the monotonic clock: a sleep
loop and a periodic timerfd (os.timerfd_*, Python 3.13). After a thaw the
timerfd reports the missed expirations in one read, as timerfd_create(2)
says, and both timers go on at one second."""
import os
import sys
import threading
import time

log_path = sys.argv[1]
log = open(log_path, "a", buffering=1)


def sleeper():
    while True:
        time.sleep(1.0)
        log.write(f"sleep {time.monotonic():.3f}\n")


def timerfd():
    fd = os.timerfd_create(time.CLOCK_MONOTONIC)
    os.timerfd_settime(fd, initial=1.0, interval=1.0)
    while True:
        data = os.read(fd, 8)
        log.write(f"timerfd {time.monotonic():.3f} {int.from_bytes(data, sys.byteorder)}\n")


threading.Thread(target=timerfd, daemon=True).start()
sleeper()
