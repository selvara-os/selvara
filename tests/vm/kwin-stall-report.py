#!/usr/bin/env python3
"""Explain each KWin "main thread was hanging" line from a gate run.

Reads the whole journal the gate kept (<profile>-journal.txt.gz, written with
-o short-iso-precise) and the samples of tests/vm/kwin-stall-probe.py
(<profile>-probe.tar.gz), and prints, for the 1.5 s before every hang line:

  gap      the longest pause between two probe samples (taken every 100 ms):
           far above 0.1 s means the whole VM stopped running, not KWin
  run      CPU time the KWin main thread got (and its other threads: Mesa's
           llvmpipe workers render for it when there is no GPU)
  wait     time it was runnable but waiting for a CPU
  majflt   major page faults (reads from disk under memory pressure)
  states   the thread states seen (R running, S sleeping, D blocked in the
           kernel), with the kernel wait channels
  psi      memory full, I/O full and CPU some stall time of the whole VM
  ping     the slowest D-Bus call answered by KWin's main thread around it

Usage: kwin-stall-report.py RESULTS_DIR PROFILE
"""

import collections
import datetime
import gzip
import io
import os
import sys
import tarfile

WINDOW = 1.5


def parse_time(stamp):
    return datetime.datetime.fromisoformat(stamp).timestamp()


def hang_lines(path):
    with gzip.open(path, "rt", errors="replace") as journal:
        for line in journal:
            if "main thread was hanging" in line:
                stamp, rest = line.split(" ", 1)
                yield parse_time(stamp), rest.split(":", 1)[0].split(" ", 1)[-1]


def load_probe(path):
    samples = collections.defaultdict(list)
    pings = []
    with tarfile.open(path) as tar:
        for member in tar.getmembers():
            name = os.path.basename(member.name)
            if name not in ("samples.tsv", "pings.tsv"):
                continue
            rows = io.TextIOWrapper(tar.extractfile(member), errors="replace")
            for row in rows:
                cols = row.rstrip("\n").split("\t")
                if cols[0] == "wall":
                    continue
                if name == "samples.tsv" and len(cols) >= 14:
                    samples[int(cols[1])].append(cols)
                elif name == "pings.tsv" and len(cols) == 3:
                    pings.append((float(cols[0]), float(cols[1]), cols[2]))
    return samples, pings


def num(value):
    try:
        return int(value)
    except ValueError:
        return 0


def describe(t, samples, pings):
    walls = sorted({float(s[0]) for rows in samples.values() for s in rows if t - WINDOW - 1 <= float(s[0]) <= t + 0.2})
    near = [w for w in walls if w <= t]
    gap = max((b - a for a, b in zip(near, near[1:])), default=float("nan"))
    lines = [f"  gap      longest pause between probe samples before the line: {gap:.2f} s"]
    for pid, rows in sorted(samples.items()):
        window = [r for r in rows if t - WINDOW <= float(r[0]) <= t + 0.15]
        if len(window) < 2:
            continue
        first, last = window[0], window[-1]
        span = float(last[0]) - float(first[0])
        run = (num(last[7]) - num(first[7])) / 1e6
        wait = (num(last[8]) - num(first[8])) / 1e6
        majflt = num(last[5]) - num(first[5])
        states = collections.Counter(r[3] for r in window)
        wchans = collections.Counter(r[9] for r in window if r[3] != "R")
        mem = (num(last[10]) - num(first[10])) / 1e3
        iop = (num(last[11]) - num(first[11])) / 1e3
        cpu = (num(last[12]) - num(first[12])) / 1e3
        threads = (num(last[14]) - num(first[14])) / 1e6 if len(last) > 14 else float("nan")
        lines.append(
            f"  kwin {pid} (loginuid {first[2]}) over {span:.2f} s: run {run:.0f} ms, wait {wait:.0f} ms, "
            f"majflt {majflt}, other threads run {threads:.0f} ms, states {dict(states)}, "
            f"wchan {dict(wchans.most_common(3))}")
        lines.append(f"  psi      memory full {mem:.0f} ms, io full {iop:.0f} ms, cpu some {cpu:.0f} ms, "
                     f"MemAvailable {num(last[13]) // 1024} MiB")
    slow = [p for p in pings if t - WINDOW - 1 <= p[0] <= t + 0.5]
    if slow:
        worst = max(slow, key=lambda p: p[1])
        lines.append(f"  ping     slowest KWin D-Bus answer around the line: {worst[1]:.0f} ms ({worst[2]})")
    else:
        lines.append("  ping     no KWin D-Bus answer slower than 100 ms around the line")
    return lines


def main():
    results, profile = sys.argv[1], sys.argv[2]
    samples, pings = load_probe(os.path.join(results, f"{profile}-probe.tar.gz"))
    count = 0
    for t, source in hang_lines(os.path.join(results, f"{profile}-journal.txt.gz")):
        count += 1
        print(f"{datetime.datetime.fromtimestamp(t).isoformat(timespec='milliseconds')} {source}")
        print("\n".join(describe(t, samples, pings)))
    slow = [p for p in pings if p[1] >= 1000]
    print(f"{profile}: {count} hang line(s); KWin D-Bus answers of 1 s or more: {len(slow)}")
    for p in slow:
        print(f"  {datetime.datetime.fromtimestamp(p[0]).isoformat(timespec='milliseconds')} {p[1]:.0f} ms {p[2]}")


if __name__ == "__main__":
    main()
