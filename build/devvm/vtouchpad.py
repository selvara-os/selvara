#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Dev VM only: a virtual multitouch trackpad through uinput, so KWin sees a
# touchpad and its settings can be tested (Settings > Trackpad). Needs
# python3-evdev in the guest. Use: copy it to the guest, then
#   sudo setsid python3 vtouchpad.py &   and   sudo pkill -f vtouchpad.py
import time
from evdev import UInput, ecodes as e, AbsInfo

caps = {
    e.EV_KEY: [e.BTN_LEFT, e.BTN_TOOL_FINGER, e.BTN_TOUCH, e.BTN_TOOL_DOUBLETAP,
               e.BTN_TOOL_TRIPLETAP, e.BTN_TOOL_QUADTAP],
    e.EV_ABS: [
        (e.ABS_X, AbsInfo(0, 0, 1200, 0, 0, 12)),
        (e.ABS_Y, AbsInfo(0, 0, 800, 0, 0, 12)),
        (e.ABS_MT_SLOT, AbsInfo(0, 0, 4, 0, 0, 0)),
        (e.ABS_MT_POSITION_X, AbsInfo(0, 0, 1200, 0, 0, 12)),
        (e.ABS_MT_POSITION_Y, AbsInfo(0, 0, 800, 0, 0, 12)),
        (e.ABS_MT_TRACKING_ID, AbsInfo(0, 0, 65535, 0, 0, 0)),
    ],
}
ui = UInput(caps, name="Dev VM Virtual Trackpad", vendor=0x1234, product=0x5678,
            input_props=[e.INPUT_PROP_POINTER, e.INPUT_PROP_BUTTONPAD])
while True:
    time.sleep(3600)
