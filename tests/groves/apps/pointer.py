#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Moves the pointer in circles through a uinput mouse (linux/uinput.h):
RATE events a second for SECONDS seconds. Run as root."""
import fcntl
import math
import os
import struct
import sys
import time

rate, seconds = int(sys.argv[1]), float(sys.argv[2])
EV_SYN, EV_KEY, EV_REL = 0x00, 0x01, 0x02
REL_X, REL_Y, BTN_LEFT, SYN_REPORT = 0x00, 0x01, 0x110, 0
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_RELBIT = 0x40045564, 0x40045565, 0x40045566
UI_DEV_SETUP, UI_DEV_CREATE, UI_DEV_DESTROY = 0x405c5503, 0x5501, 0x5502

fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
fcntl.ioctl(fd, UI_SET_KEYBIT, BTN_LEFT)
fcntl.ioctl(fd, UI_SET_EVBIT, EV_REL)
fcntl.ioctl(fd, UI_SET_RELBIT, REL_X)
fcntl.ioctl(fd, UI_SET_RELBIT, REL_Y)
# struct uinput_setup { struct input_id id; char name[80]; __u32 ff_effects_max; }
setup = struct.pack("HHHH80sI", 0x03, 0x1234, 0x5678, 1, b"groves-test-mouse", 0)
fcntl.ioctl(fd, UI_DEV_SETUP, setup)
fcntl.ioctl(fd, UI_DEV_CREATE)
time.sleep(1.0)  # libinput picks the device up


def emit(kind, code, value):
    now = time.time()
    os.write(fd, struct.pack("llHHi", int(now), int((now % 1) * 1e6), kind, code, value))


end = time.monotonic() + seconds
i = 0
while time.monotonic() < end:
    angle = i * 0.05
    emit(EV_REL, REL_X, int(round(6 * math.cos(angle))))
    emit(EV_REL, REL_Y, int(round(6 * math.sin(angle))))
    emit(EV_SYN, SYN_REPORT, 0)
    i += 1
    time.sleep(1.0 / rate)
fcntl.ioctl(fd, UI_DEV_DESTROY)
os.close(fd)
print(i)
