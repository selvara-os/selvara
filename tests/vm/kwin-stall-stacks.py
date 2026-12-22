#!/usr/bin/env python3
"""Take KWin's thread stacks while its main thread is stuck, inside the VM.

Runs as root next to kwin-stall-probe.py. It watches the session KWin's main
thread every 50 ms; when the thread has been off the CPU and out of its event
loop (not in poll) for 400 ms while it uses the CPU itself, or while KWin's
other threads do (Mesa's llvmpipe workers rendering for it), or blocked in
the kernel for 400 ms, it
runs gdb once to print every thread's stack, then waits 20 s before it may
take another. At most MAX captures, in OUT_DIR/stacks-N.txt.

Usage: kwin-stall-stacks.py OUT_DIR [MAX]
"""

import os
import subprocess
import sys
import time


def read(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return ""


def session_kwin():
    for entry in os.listdir("/proc"):
        if entry.isdigit() and read(f"/proc/{entry}/comm").strip() == "kwin_wayland" \
                and read(f"/proc/{entry}/loginuid").strip() == "1000":
            return int(entry)
    return None


def others_run_ns(pid):
    total = 0
    try:
        for tid in os.listdir(f"/proc/{pid}/task"):
            if tid != str(pid):
                total += int((read(f"/proc/{pid}/task/{tid}/schedstat").split() or ["0"])[0])
    except OSError:
        pass
    return total


def main():
    out_dir = sys.argv[1]
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 3
    os.makedirs(out_dir, exist_ok=True)
    taken = 0
    stuck_since = None
    others_at = 0
    while taken < limit:
        pid = session_kwin()
        if pid is None:
            time.sleep(0.5)
            continue
        stat = read(f"/proc/{pid}/stat").rsplit(")", 1)[-1].split()
        wchan = read(f"/proc/{pid}/wchan").strip()
        main_run = int((read(f"/proc/{pid}/schedstat").split() or ["0"])[0])
        # Out of its event loop: running, or waiting anywhere but in poll.
        stuck = bool(stat) and wchan not in ("do_sys_poll", "do_poll", "ep_poll")
        now = time.monotonic()
        if stuck and stuck_since is None:
            stuck_since, others_at, main_at = now, others_run_ns(pid), main_run
        elif not stuck:
            stuck_since = None
        if stuck_since is not None and now - stuck_since >= 0.4:
            busy = (others_run_ns(pid) - others_at) / 1e9 / (now - stuck_since)
            own = (main_run - main_at) / 1e9 / (now - stuck_since)
            if stat[0] == "D" or busy > 0.5 or own > 0.7:
                taken += 1
                path = os.path.join(out_dir, f"stacks-{taken}.txt")
                with open(path, "w") as out:
                    out.write(f"{time.time():.3f} pid {pid} state {stat[0]} wchan {wchan} "
                              f"main thread busy {own:.2f}, other threads {busy:.2f} CPUs, for {now - stuck_since:.2f} s\n")
                    out.flush()
                    subprocess.run(["gdb", "-p", str(pid), "-batch", "-ex", "thread apply all bt 40"],
                                   stdout=out, stderr=subprocess.DEVNULL, timeout=60, check=False)
                stuck_since = None
                time.sleep(20)
                continue
        time.sleep(0.05)


if __name__ == "__main__":
    main()
