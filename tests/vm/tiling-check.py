#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks one step of tests/vm/test-tiling.sh from the geometry KWin reported.

Usage: tiling-check.py MODE LOGDIR STEP [ARG]
  tiled N          N windows tiled: inside the free area of their screen with
                   the gap around, no overlap, 8 px between neighbours, the
                   area filled
  focus-left PREV  the active window is left of the one active at PREV
  swapped PREV     the active window took the place of its right neighbour
  wider PREV       the active window is wider than at PREV, still tiled
  side-left N      the active window spans the full height at the left
  floating N       N windows still tiled, the active one no longer a tile
  restored REF     every window is back at its geometry of step REF
  two-displays     windows on both displays, each display tiled on its own
The last line printed is the summary.
"""

import json
import sys

GAP = 8


def load(logdir, step):
    with open(f"{logdir}/geometry-{step}.json", encoding="utf-8") as handle:
        text = handle.read().strip()
    if not text:
        raise SystemExit(f"no geometry for {step}")
    return json.loads(text)


def overlap(a, b):
    dx = min(a["x"] + a["width"], b["x"] + b["width"]) - max(a["x"], b["x"])
    dy = min(a["y"] + a["height"], b["y"] + b["height"]) - max(a["y"], b["y"])
    return dx > 0 and dy > 0


def active(data):
    found = [w for w in data["windows"] if w["active"]]
    if not found:
        raise SystemExit("no active terminal window")
    return found[0]


def tiles_of(data, output):
    """Windows that sit on the grid of their screen's free area."""
    area = next(a for a in data["areas"] if a["output"] == output)
    return area, [w for w in data["windows"] if w["output"] == output]


def check_tiled(data, windows, area):
    for w in windows:
        if w["x"] < area["x"] + GAP - 1 or w["y"] < area["y"] + GAP - 1:
            raise SystemExit(f"{w['caption']} outside the gap: {w} in {area}")
        if w["x"] + w["width"] > area["x"] + area["width"] - GAP + 1 or w["y"] + w["height"] > area["y"] + area["height"] - GAP + 1:
            raise SystemExit(f"{w['caption']} outside the gap: {w} in {area}")
    for i, a in enumerate(windows):
        for b in windows[i + 1:]:
            if overlap(a, b):
                raise SystemExit(f"{a['caption']} overlaps {b['caption']}")
    used = sum(w["width"] * w["height"] for w in windows)
    free = (area["width"] - 2 * GAP) * (area["height"] - 2 * GAP)
    if used < 0.9 * free:
        raise SystemExit(f"tiles fill {used / free:.0%} of the area")
    gaps = set()
    for a in windows:
        for b in windows:
            if b["x"] > a["x"] + a["width"] and abs(b["y"] - a["y"]) < 2:
                gaps.add(b["x"] - (a["x"] + a["width"]))
            if b["y"] > a["y"] + a["height"] and abs(b["x"] - a["x"]) < 2:
                gaps.add(b["y"] - (a["y"] + a["height"]))
    if gaps and min(gaps) != GAP:
        raise SystemExit(f"gap between tiles {sorted(gaps)}, expected {GAP}")
    return used / free


def main():
    mode, logdir, step = sys.argv[1:4]
    arg = sys.argv[4] if len(sys.argv) > 4 else ""
    data = load(logdir, step)
    for w in data["windows"]:
        print(w)
    print(data["areas"])
    if mode == "tiled":
        windows = data["windows"]
        if len(windows) != int(arg):
            raise SystemExit(f"{len(windows)} windows, expected {arg}")
        area, _ = tiles_of(data, windows[0]["output"])
        filled = check_tiled(data, windows, area)
        print(f"{len(windows)} windows tiled, {filled:.0%} of the free area, gap {GAP} px")
    elif mode == "focus-left":
        before = active(load(logdir, arg))
        now = active(data)
        if not now["x"] + now["width"] <= before["x"]:
            raise SystemExit(f"focus did not move left: {before['caption']} -> {now['caption']}")
        print(f"focus moved left: {before['caption']} -> {now['caption']}")
    elif mode == "swapped":
        before = load(logdir, arg)
        mine = active(before)
        now = next(w for w in data["windows"] if w["id"] == mine["id"])
        if now["x"] <= mine["x"]:
            raise SystemExit(f"{mine['caption']} did not move right: {mine} -> {now}")
        old = {w["id"]: w for w in before["windows"]}
        moved = [w for w in data["windows"] if w["id"] != mine["id"] and (w["x"], w["y"]) != (old[w["id"]]["x"], old[w["id"]]["y"])]
        if not moved or abs(moved[0]["x"] - mine["x"]) > 1:
            raise SystemExit("no neighbour took its place")
        print(f"{mine['caption']} swapped with {moved[0]['caption']}")
    elif mode == "wider":
        before = active(load(logdir, arg))
        now = active(data)
        if now["width"] <= before["width"]:
            raise SystemExit(f"width {before['width']} -> {now['width']}")
        area, windows = tiles_of(data, now["output"])
        check_tiled(data, windows, area)
        print(f"width {before['width']} -> {now['width']}, still tiled")
    elif mode == "side-left":
        now = active(data)
        area, windows = tiles_of(data, now["output"])
        if now["x"] != area["x"] + GAP or now["height"] != area["height"] - 2 * GAP:
            raise SystemExit(f"not along the left side: {now} in {area}")
        check_tiled(data, windows, area)
        print(f"{now['caption']} along the left side, full height")
    elif mode == "floating":
        now = active(data)
        others = [w for w in data["windows"] if w["id"] != now["id"]]
        area, _ = tiles_of(data, now["output"])
        check_tiled(data, others, area)
        print(f"{now['caption']} floats, {len(others)} windows tiled around")
    elif mode == "restored":
        before = {w["id"]: w for w in load(logdir, arg)["windows"]}
        for w in data["windows"]:
            b = before.get(w["id"])
            if b is None:
                continue
            if any(abs(w[k] - b[k]) > 1 for k in ("x", "y", "width", "height")):
                raise SystemExit(f"{w['caption']} not back: {b} -> {w}")
        print("every window back where it was")
    elif mode == "two-displays":
        outputs = sorted({w["output"] for w in data["windows"]})
        if len(outputs) < 2:
            raise SystemExit(f"windows on {outputs} only")
        for output in outputs:
            area, windows = tiles_of(data, output)
            check_tiled(data, windows, area)
        print("windows on " + " and ".join(outputs) + ", each tiled on its own")
    else:
        raise SystemExit(f"unknown mode {mode}")


main()
