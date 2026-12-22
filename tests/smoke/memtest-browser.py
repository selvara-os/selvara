#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The tester's low-memory case (ADR-0418), run in the guest session.

Usage: memtest-browser.py BROWSER_APP_ID TABS TAB_MB APP_MB HOLD_S

A browser (a Flatpak app id) opens TABS heavy local pages, each on its own
loopback address so the browser gives every tab its own process, each
holding TAB_MB of data (one third random, the rest zero, as real pages
compress in zram) and touching part of it every second. Then a heavy
application takes APP_MB and keeps using a tenth of it. The memory stays
that full for HOLD_S seconds. Every 200 ms a method the shell answers on
its main thread is timed (as memtest.py does). Every tab reports a
heartbeat every 5 s to its local server, so a tab that was ended or frozen
is seen.

Prints one JSON object: whether the browser and the app are still running,
how many tabs still answered in the last 30 s, the shell's answer times,
and the memory, swap and pressure extremes.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

from gi.repository import Gio, GLib

PROBE_INTERVAL_S = 0.2
PROBE_TIMEOUT_MS = 5000
PORT = 8471

PAGE = """<!doctype html>
<meta charset="utf-8"><title>Tab {n}</title>
<body style="margin:0;background:#16161c;color:#ddd;font:16px sans-serif">
<canvas id="c" width="640" height="360"></canvas><p id="s">loading</p>
<script>
const MB = {mb}, chunks = [];
for (let i = 0; i < MB; i++) {{
  const a = new Uint8Array(1 << 20);
  crypto.getRandomValues(a.subarray(0, 65536));
  for (let o = 65536; o < (1 << 20) / 3; o += 65536)
    crypto.getRandomValues(a.subarray(o, o + 65536));
  chunks.push(a);
}}
document.getElementById("s").textContent = MB + " MB held";
const g = document.getElementById("c").getContext("2d");
let t = 0;
setInterval(() => {{
  for (let i = 0; i < chunks.length; i += 10) chunks[(i + t) % chunks.length][t % 4096]++;
  g.fillStyle = "#16161c"; g.fillRect(0, 0, 640, 360);
  g.fillStyle = "#2fae85"; g.fillRect((t * 7) % 640, 160, 40, 40); t++;
}}, 1000);
setInterval(() => fetch("/beat?tab={n}&t=" + Date.now()).catch(() => {{}}), 5000);
</script>
"""

APP = r"""
import os, sys, time
mb = int(sys.argv[1])
chunks = []
for i in range(mb // 64):
    buf = bytearray(64 << 20)
    for p in range(0, 64 << 20, 4096):
        buf[p:p + 1365] = os.urandom(1365)
    chunks.append(buf)
    time.sleep(0.25)
print("held", flush=True)
t = 0
while True:
    for c in chunks[t % 10::10]:
        for p in range(0, len(c), 4096):
            c[p] = (c[p] + 1) & 255
    t += 1
    time.sleep(1)
"""


def meminfo():
    values = {}
    with open("/proc/meminfo") as f:
        for line in f:
            name, rest = line.split(":", 1)
            values[name] = int(rest.split()[0]) // 1024
    return values


def pressure():
    with open("/proc/pressure/memory") as f:
        full = f.read().split("\n")[1]
    return float(re.search(r"avg10=([0-9.]+)", full).group(1))


def percentile(values, fraction):
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(len(ordered) * fraction))]


def flatpak_running(app_id):
    out = subprocess.run(["flatpak", "ps", "--columns=application"], capture_output=True,
                         text=True, check=False).stdout
    return app_id in out.split()


def unit_active(unit):
    return subprocess.run(["systemctl", "--user", "is-active", "--quiet", unit],
                          check=False).returncode == 0


def main():
    app_id, tabs, tab_mb, app_mb, hold_s = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), float(sys.argv[5])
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

    # Pages in Downloads, which the browser's sandbox can read, each served
    # on its own loopback address (127.0.0.2, .3, ...): a site of its own.
    home = os.path.expanduser("~")
    root = tempfile.mkdtemp(prefix="memtest-tabs-", dir=os.path.join(home, "Downloads"))
    logs = []
    servers = []
    for n in range(tabs):
        d = os.path.join(root, str(n))
        os.mkdir(d)
        with open(os.path.join(d, "index.html"), "w") as f:
            f.write(PAGE.format(n=n, mb=tab_mb))
        log = open(os.path.join(root, f"server-{n}.log"), "w")
        logs.append(log.name)
        servers.append(subprocess.Popen(
            ["python3", "-I", "-m", "http.server", "--bind", f"127.0.0.{n + 2}", "--directory", d, str(PORT)],
            stdout=subprocess.DEVNULL, stderr=log))
    time.sleep(1)

    baseline = [probe() for _ in range(10)]
    browser_unit = "app-memtest-browser"
    app_unit = "app-memtest-heavy"
    urls = [f"http://127.0.0.{n + 2}:{PORT}/" for n in range(tabs)]
    subprocess.run(["systemd-run", "--user", "--quiet", "--collect", "--slice=app.slice",
                    f"--unit={browser_unit}", "flatpak", "run", app_id, *urls], check=True)

    started = time.monotonic()
    latencies = []
    min_available = meminfo()["MemAvailable"]
    max_swap = 0
    max_psi = 0.0
    app_started = None
    held_since = None
    browser_ended = app_ended = None
    while True:
        now = time.monotonic() - started
        latencies.append(probe())
        info = meminfo()
        min_available = min(min_available, info["MemAvailable"])
        max_swap = max(max_swap, info["SwapTotal"] - info["SwapFree"])
        max_psi = max(max_psi, pressure())
        # The heavy app starts once the tabs had time to load.
        if app_started is None and now > 90:
            subprocess.run(["systemd-run", "--user", "--quiet", "--collect", "--slice=app.slice",
                            f"--unit={app_unit}", "python3", "-I", "-c", APP, str(app_mb)], check=True)
            app_started = now
        if app_started is not None and held_since is None and now > app_started + app_mb / 64 * 0.4 + 30:
            held_since = now
        if browser_ended is None and now > 20 and not flatpak_running(app_id):
            browser_ended = round(now, 1)
        if app_started is not None and app_ended is None and not unit_active(app_unit):
            app_ended = round(now, 1)
        if held_since is not None and now > held_since + hold_s:
            break
        time.sleep(PROBE_INTERVAL_S)

    # Tabs that reported a heartbeat in the last 30 s.
    end = time.time() * 1000
    alive = 0
    for name in logs:
        with open(name) as f:
            beats = [int(m) for m in re.findall(r"/beat\?tab=\d+&t=(\d+)", f.read())]
        if beats and end - max(beats) < 30000:
            alive += 1

    subprocess.run(["systemctl", "--user", "stop", f"{app_unit}.service", f"{browser_unit}.service"],
                   stderr=subprocess.DEVNULL, check=False)
    subprocess.run(["flatpak", "kill", app_id], stderr=subprocess.DEVNULL, check=False)
    recovery = [probe() for _ in range(10)]
    for s in servers:
        s.terminate()
    shutil.rmtree(root, ignore_errors=True)

    print(json.dumps({
        "tabs": tabs, "tab_mb": tab_mb, "app_mb": app_mb, "hold_s": hold_s,
        "browser_ended_at_s": browser_ended,
        "app_ended_at_s": app_ended,
        "tabs_alive": alive,
        "baseline_ms": round(max(baseline), 1),
        "p50_ms": round(percentile(latencies, 0.5), 1),
        "p95_ms": round(percentile(latencies, 0.95), 1),
        "max_ms": round(max(latencies), 1),
        "recovery_max_ms": round(max(recovery), 1),
        "min_available_mb": min_available,
        "max_swap_used_mb": max_swap,
        "max_full_pressure_avg10": max_psi,
    }))


if __name__ == "__main__":
    main()
