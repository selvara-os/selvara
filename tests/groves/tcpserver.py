#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The host side of the TCP check (tests/groves/apps/tcpclient.py), on
127.0.0.1 (QEMU user networking forwards the guest's 10.0.2.2 here).

chat:     a numbered line every 200 ms; logs every echo and the longest
          wait for one, and whether the connection ever dropped.
download: sends as fast as TCP takes it until STOP_FILE exists, then holds
          the connection open quietly."""
import os
import socket
import sys
import threading
import time

port, log_path, stop_file = int(sys.argv[1]), sys.argv[2], sys.argv[3]
log = open(log_path, "a", buffering=1)


def serve(conn):
    f = conn.makefile("rwb", buffering=0)
    mode = f.readline().decode().strip()
    log.write(f"client {mode} {time.monotonic():.3f}\n")
    if mode == "chat":
        def reader():
            for line in f:
                log.write(f"{line.decode().strip()} {time.monotonic():.3f}\n")
            log.write(f"dropped {time.monotonic():.3f}\n")
        threading.Thread(target=reader, daemon=True).start()
        n = 0
        try:
            while True:
                n += 1
                f.write(f"{n}\n".encode())
                time.sleep(0.2)
        except OSError as e:
            log.write(f"send-failed {e} {time.monotonic():.3f}\n")
    else:
        block = os.urandom(65536)
        sent = 0
        try:
            while not os.path.exists(stop_file):
                conn.sendall(block)
                sent += len(block)
                time.sleep(0.02)
            log.write(f"download stopped after {sent} {time.monotonic():.3f}\n")
            while True:
                time.sleep(1)
        except OSError as e:
            log.write(f"send-failed {e} {time.monotonic():.3f}\n")


server = socket.create_server(("127.0.0.1", port))
while True:
    c, _ = server.accept()
    threading.Thread(target=serve, args=(c,), daemon=True).start()
