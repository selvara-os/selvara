#!/usr/bin/env python3
"""Sample the session KWin's memory by kind of mapping, inside the VM.

Runs as root (the gate starts it with GATE_MEM=1). Every INTERVAL seconds it
appends one line to OUT_DIR/kwin-mem.tsv: the time, KWin's VmRSS+VmSwap, and
resident plus swapped kB of its mappings grouped by kind: heap (the [heap]
and anonymous mappings), memfd (memfd: mappings: client shm buffers, PipeWire
streams), dri (/dev/dri: GPU buffer objects), shm (/dev/shm, /tmp files),
code (shared libraries and executables), other.

Usage: kwin-mem-sampler.py OUT_DIR [INTERVAL]
"""

import os
import sys
import time

KINDS = ("heap", "memfd", "dri", "shm", "code", "other")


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


def kind_of(name):
    if name in ("", "[heap]") or name.startswith("[anon"):
        return "heap"
    if name.startswith("/memfd:") or name.startswith("memfd:"):
        return "memfd"
    if name.startswith("/dev/dri"):
        return "dri"
    if name.startswith("/dev/shm") or name.startswith("/tmp") or name.startswith("/run/user"):
        return "shm"
    if ".so" in name or name.startswith("/usr/bin"):
        return "code"
    return "other"


def sample(pid):
    totals = dict.fromkeys(KINDS, 0)
    count = dict.fromkeys(KINDS, 0)
    kind = "other"
    for line in read(f"/proc/{pid}/smaps").splitlines():
        head = line.split(None, 5)
        if len(head) >= 5 and "-" in head[0] and not head[0].endswith(":"):
            kind = kind_of(head[5].strip() if len(head) > 5 else "")
            count[kind] += 1
        elif line.startswith("Rss:") or line.startswith("Swap:"):
            totals[kind] += int(line.split()[1])
    status = read(f"/proc/{pid}/status")
    total = sum(int(l.split()[1]) for l in status.splitlines() if l.startswith(("VmRSS:", "VmSwap:")))
    return total, totals, count


def main():
    out_dir = sys.argv[1]
    interval = float(sys.argv[2]) if len(sys.argv) > 2 else 60
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "kwin-mem.tsv"), "a", buffering=1) as out:
        out.write("wall\tpid\ttotal_kb\t" + "\t".join(f"{k}_kb" for k in KINDS) + "\t"
                  + "\t".join(f"{k}_maps" for k in KINDS) + "\n")
        while True:
            pid = session_kwin()
            if pid is not None:
                total, totals, count = sample(pid)
                out.write(f"{time.time():.0f}\t{pid}\t{total}\t" + "\t".join(str(totals[k]) for k in KINDS)
                          + "\t" + "\t".join(str(count[k]) for k in KINDS) + "\n")
            time.sleep(interval)


if __name__ == "__main__":
    main()
