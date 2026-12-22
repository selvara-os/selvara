#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Side by side of frame-time runs (frames.json of tests/perf/frames.sh, or the
baseline file docs/research/perf/baseline-2.2.1.json with --gpu) as one
Markdown table: per animation p50, p99, max and dropped of each run.

Usage: compare.py [--gpu virgl|software] NAME=FILE [NAME=FILE...]
The first run is the reference; a number that is worse than the reference by
more than the noise margin (5 ms or 20 %, and one dropped frame) is marked
with a plus sign (worse) or a minus sign (better).
"""

import argparse
import json


def load(path, gpu):
    data = json.load(open(path))
    if "runs" in data:
        data = data["runs"][gpu]
    rows = {}
    for output in data["outputs"].values():
        for row in output:
            rows[row["animation"]] = row
    return rows, data.get("shell_main_thread_blocked_over_33ms")


def mark(value, ref, absolute, relative):
    if value is None or ref is None:
        return ""
    if value > ref + max(absolute, ref * relative):
        return "+"
    if value < ref - max(absolute, ref * relative):
        return "-"
    return ""


def fmt(value, flag=""):
    return "-" if value is None else f"{value:g}{flag}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--gpu", default="virgl")
    parser.add_argument("runs", nargs="+")
    args = parser.parse_args()
    runs = []
    for item in args.runs:
        name, path = item.split("=", 1)
        runs.append((name, *load(path, args.gpu)))
    names = [name for name, _, _ in runs]
    animations = []
    for _, rows, _ in runs:
        for animation in rows:
            if animation not in animations:
                animations.append(animation)
    head = ["Animation"]
    for name in names:
        head += [f"{name} p50", f"{name} p99", f"{name} max", f"{name} dropped"]
    print("| " + " | ".join(head) + " |")
    print("|---|" + "---:|" * (len(head) - 1))
    for animation in animations:
        cells = [animation]
        ref = runs[0][1].get(animation)
        for index, (_, rows, _) in enumerate(runs):
            row = rows.get(animation)
            if not row or not row.get("frames"):
                cells += ["-"] * 4
                continue
            flags = ["", "", "", ""]
            if index and ref and ref.get("frames"):
                flags = [
                    mark(row["p50_ms"], ref["p50_ms"], 2, 0.1),
                    mark(row["p99_ms"], ref["p99_ms"], 5, 0.2),
                    mark(row["max_ms"], ref["max_ms"], 5, 0.2),
                    mark(row["dropped"], ref["dropped"], 1, 0.0),
                ]
            cells += [fmt(row["p50_ms"], flags[0]), fmt(row["p99_ms"], flags[1]), fmt(row["max_ms"], flags[2]), fmt(row["dropped"], flags[3])]
        print("| " + " | ".join(cells) + " |")
    totals = ["Dropped, all animations"]
    for _, rows, _ in runs:
        totals += ["", "", "", str(sum(row.get("dropped") or 0 for row in rows.values()))]
    print("| " + " | ".join(totals) + " |")
    blocked = ["Shell main thread blocked over 33 ms"]
    for _, _, count in runs:
        blocked += ["", "", "", "-" if count is None else str(count)]
    print("| " + " | ".join(blocked) + " |")


if __name__ == "__main__":
    main()
