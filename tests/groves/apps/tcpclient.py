#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A TCP client of the host-side server (tests/groves/tcpserver.py), through
QEMU user networking (the host is 10.0.2.2).

chat:     reads numbered lines and answers each with "echo <n>"; logs the
          local port once, so a new connection would show.
download: reads as fast as the server sends; logs the bytes every second."""
import socket
import sys
import time

host, port, mode, log_path = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
log = open(log_path, "a", buffering=1)
sock = socket.create_connection((host, port))
log.write(f"connected {sock.getsockname()[1]} {time.monotonic():.3f}\n")
sock.sendall(f"{mode}\n".encode())
if mode == "chat":
    f = sock.makefile("rwb", buffering=0)
    for line in f:
        n = line.decode().strip()
        log.write(f"got {n} {time.monotonic():.3f}\n")
        f.write(f"echo {n}\n".encode())
    log.write("closed\n")
else:
    total = 0
    last = time.monotonic()
    while True:
        data = sock.recv(65536)
        if not data:
            log.write(f"closed {total}\n")
            break
        total += len(data)
        if time.monotonic() - last >= 1:
            last = time.monotonic()
            log.write(f"bytes {total} {last:.3f}\n")
    time.sleep(3600)
