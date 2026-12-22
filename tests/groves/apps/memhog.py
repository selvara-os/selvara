#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""An app holding SIZE MiB, one third random (what real pages compress like,
as tests/smoke/memtest-browser.py does) and two thirds text-like, touching a
tenth of it every second while it runs. Writes READY_FILE when it holds all.
With LOG, writes how long each round of touching took (a round after a thaw
shows the time to bring pages back from swap)."""
import os
import sys
import time

size_mib, ready_file = int(sys.argv[1]), sys.argv[2]
log = open(sys.argv[3], "a", buffering=1) if len(sys.argv) > 3 else None
page = 4096
chunk = 1 << 20
blocks = []
phrase = b"The quick brown fox jumps over the lazy dog. "
text = (phrase * (chunk // len(phrase) + 1))[:chunk]
for i in range(size_mib):
    if i % 3 == 0:
        blocks.append(bytearray(os.urandom(chunk)))
    else:
        b = bytearray(text)
        b[0:8] = i.to_bytes(8, "little")
        blocks.append(b)
open(ready_file, "w").write(f"{os.getpid()}\n")
step = 0
while True:
    start = time.monotonic()
    n = max(1, len(blocks) // 10)
    for b in blocks[step:step + n]:
        for off in range(0, chunk, page):
            b[off] = (b[off] + 1) & 0xFF
    step = (step + n) % len(blocks)
    if log:
        log.write(f"round {start:.3f} {time.monotonic() - start:.4f}\n")
    time.sleep(1)
