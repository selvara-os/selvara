#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Analysis side of the frame-time harness: KWin's frame log against the
marks of sequence.sh, per animation.

Usage: frames.py --marks MARKS --csv CSV [--csv CSV...] [--journal JOURNAL]
                 [--label LABEL] --json OUT.json --table OUT.md

CSV is KWin's "kwin perf statistics <output>.csv" (KWIN_LOG_PERFORMANCE_DATA=1;
columns: target pageflip timestamp, pageflip timestamp, render start, render
end, safety margin, refresh duration, vrr, tearing, predicted render time;
times in CLOCK_MONOTONIC nanoseconds). JOURNAL is the shell's journal in
short-monotonic form with the shell.perf probe on (optional): its input
latency and main thread lines are added per animation.

Per animation and output:
  frames         page flips between the trigger and the end of the window
  p50, p99, max  intervals between consecutive page flips inside bursts of
                 frames (a gap over IDLE_GAP_MS ends a burst: the screen was
                 at rest, nothing to draw)
  dropped        intervals over 1.5 times the refresh duration (the display
                 frame budget), inside bursts
  first_frame    trigger to the first page flip: the command reaching the
                 shell or KWin over D-Bus plus the first frame
  render_p99     KWin's own render time per frame (render end - start)
  late           frames whose page flip came more than half a refresh after
                 the flip KWin aimed for
"""

import argparse
import csv
import json
import os
import re
import statistics

IDLE_GAP_MS = float(os.environ.get("PERF_IDLE_GAP_MS", "500"))
DROP_FACTOR = 1.5


def percentile(values, fraction):
    if not values:
        return None
    ordered = sorted(values)
    index = min(len(ordered) - 1, max(0, round(fraction * (len(ordered) - 1))))
    return ordered[index]


def read_marks(path):
    windows, notes, begins = [], [], {}
    for line in open(path):
        parts = line.split()
        if not parts:
            continue
        if parts[0] == "note":
            notes.append(" ".join(parts[1:]))
            continue
        if len(parts) != 3:
            continue
        name, edge, when = parts[0], parts[1], float(parts[2])
        if edge == "begin":
            begins[name] = when
        elif edge == "end" and name in begins:
            windows.append((name, begins.pop(name), when))
    return windows, notes


def read_csv(path):
    rows = []
    with open(path, newline="") as handle:
        for row in csv.reader(handle):
            if len(row) < 6 or not row[0].strip().isdigit():
                continue
            target, flip, start, end, _, refresh = (int(v) for v in row[:6])
            rows.append({"target": target / 1e9, "flip": flip / 1e9,
                         # Without GPU timer queries (virgl) KWin logs no
                         # usable render times: left out, not guessed.
                         "render_ms": (end - start) / 1e6 if 0 < start <= end and end - start < 1e9 else None,
                         "refresh_ms": refresh / 1e6})
    rows.sort(key=lambda r: r["flip"])
    return rows


def read_journal(path):
    latency, stalls = [], []
    time_re = re.compile(r"^\[\s*([0-9.]+)\]")
    input_re = re.compile(r"input latency (press|key) ([0-9.]+) ms")
    stall_re = re.compile(r"main thread blocked (\d+) ms")
    for line in open(path, errors="replace"):
        m = time_re.match(line)
        if not m:
            continue
        when = float(m.group(1))
        if i := input_re.search(line):
            latency.append((when, i.group(1), float(i.group(2))))
        elif s := stall_re.search(line):
            stalls.append((when, int(s.group(1))))
    return latency, stalls


def analyse(rows, begin, end):
    window = [r for r in rows if begin <= r["flip"] <= end]
    result = {"frames": len(window)}
    if not window:
        return result
    refresh = statistics.median(r["refresh_ms"] for r in window)
    intervals = []
    for previous, current in zip(window, window[1:]):
        gap = (current["flip"] - previous["flip"]) * 1000
        if gap <= IDLE_GAP_MS:
            intervals.append(gap)
    renders = [r["render_ms"] for r in window if r["render_ms"] is not None]
    late = sum(1 for r in window if (r["flip"] - r["target"]) * 1000 > refresh / 2)
    result.update({
        "refresh_ms": round(refresh, 2),
        "intervals": len(intervals),
        "p50_ms": round(percentile(intervals, 0.50), 1) if intervals else None,
        "p95_ms": round(percentile(intervals, 0.95), 1) if intervals else None,
        "p99_ms": round(percentile(intervals, 0.99), 1) if intervals else None,
        "max_ms": round(max(intervals), 1) if intervals else None,
        "dropped": sum(1 for gap in intervals if gap > DROP_FACTOR * refresh),
        "first_frame_ms": round((window[0]["flip"] - begin) * 1000, 1),
        "render_p50_ms": round(percentile(renders, 0.50), 2) if renders else None,
        "render_p99_ms": round(percentile(renders, 0.99), 2) if renders else None,
        "late": late,
    })
    return result


def fmt(value):
    return "-" if value is None else str(value)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--marks", required=True)
    parser.add_argument("--csv", action="append", required=True)
    parser.add_argument("--journal")
    parser.add_argument("--label", default="")
    parser.add_argument("--json", required=True)
    parser.add_argument("--table", required=True)
    args = parser.parse_args()

    windows, notes = read_marks(args.marks)
    latency, stalls = read_journal(args.journal) if args.journal else ([], [])
    outputs = {}
    for path in args.csv:
        name = re.sub(r"^kwin perf statistics |\.csv$", "", os.path.basename(path))
        outputs[name] = read_csv(path)

    report = {"label": args.label, "drop_rule": f"interval > {DROP_FACTOR} x refresh duration",
              "idle_gap_ms": IDLE_GAP_MS, "notes": notes, "outputs": {}}
    for output, rows in outputs.items():
        animations = []
        for name, begin, end in windows:
            entry = {"animation": name, **analyse(rows, begin, end)}
            inputs = [ms for when, _, ms in latency if begin <= when <= end]
            if inputs:
                entry["shell_input_to_frame_ms"] = max(inputs)
            blocked = [ms for when, ms in stalls if begin <= when <= end]
            if blocked:
                entry["shell_main_thread_blocked_max_ms"] = max(blocked)
            animations.append(entry)
        report["outputs"][output] = animations
    if args.journal:
        report["shell_main_thread_blocked_over_33ms"] = sum(1 for _, ms in stalls if ms > 33)

    with open(args.json, "w") as handle:
        json.dump(report, handle, indent=2)
        handle.write("\n")

    lines = []
    for output, animations in report["outputs"].items():
        refresh = next((a["refresh_ms"] for a in animations if a.get("refresh_ms")), None)
        title = f"{args.label} - " if args.label else ""
        lines.append(f"### {title}{output} (refresh {fmt(refresh)} ms, dropped = interval > {DROP_FACTOR} x refresh)")
        lines.append("")
        lines.append("| Animation | Frames | p50 ms | p95 ms | p99 ms | Max ms | Dropped | First frame ms | Render p99 ms | Late | Shell input to frame ms |")
        lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
        for a in animations:
            lines.append("| {} | {} | {} | {} | {} | {} | {} | {} | {} | {} | {} |".format(
                a["animation"], a["frames"], fmt(a.get("p50_ms")), fmt(a.get("p95_ms")), fmt(a.get("p99_ms")), fmt(a.get("max_ms")),
                fmt(a.get("dropped")), fmt(a.get("first_frame_ms")), fmt(a.get("render_p99_ms")),
                fmt(a.get("late")), fmt(a.get("shell_input_to_frame_ms"))))
        lines.append("")
    if notes:
        lines.append("Notes: " + "; ".join(notes))
        lines.append("")
    with open(args.table, "w") as handle:
        handle.write("\n".join(lines))
    print("\n".join(lines))


if __name__ == "__main__":
    main()
