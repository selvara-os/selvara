#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Changes the taskbar's edge again and again in a private virtual KWin
(tpos.py) and checks that every change is one step: the requirement of
docs/design/dock-return.md.

Usage: position-cycle.py OUT [--shell BINARY] [--probe DIR] [--cycles N]
           [--scenario NAME ...] [--dwell MS,MS,...] [--keep-going]

Scenarios (each runs in a session of its own): plain, settings (a window of
the Settings application in front), attach (a maximized window, the bar
attached to the edge), noattach (the same with attaching off), snap (snapped
to the edges), autohide (the bar hidden), hover (the pointer rests on the
bar), apps (pinned and running applications), full (a full-screen window).

What is checked, from what KWin logs of the Wayland conversation
(WAYLAND_DEBUG=server), what a KWin script logs of the surface's geometry and
what the frame probe (frame-probe.cpp) records of every frame:

 1. protocol: at every commit of the taskbar's surface the size of the buffer
    in the surface equals the surface's size (the viewport's destination), so
    a stale picture is never stretched or cropped to a new size;
 2. compositor: the geometry of the surface is, at every moment it lasts
    (more than SHORT ms), one of the four places of the four edges, learned
    from a first visit to each edge: never a new size at an old place or the
    other way round;
 3. frames: the bar of every frame is on the edge of the window's own
    orientation (a bar along the long side of a lying window and along the
    long side of an upright one), within its gap of the edge, and the
    picture is still once the motion has had its time (no icons on their
    way), where TRAVEL_MS is the longest motion of a position change.

Exits with 1 when a check fails. The picture of the failing frame is kept
in OUT.
"""

import argparse
import json
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tpos  # noqa: E402

SHORT = 6          # ms a state may last without a frame being painted from it
TRAVEL_MS = 1200   # the spring that brings the bar in settles well before this
GAP = 12 + 2       # the bar's gap to its edge, with a little room

EDGES = ["bottom", "left", "bottom", "top", "right", "bottom"]

SCENARIOS = {
    "plain": {},
    "settings": {"settings_window": True},
    "attach": {"settings_window": True, "maximized": True, "attach": True},
    "noattach": {"settings_window": True, "maximized": True, "attach": False},
    "snap": {"snap": True},
    "autohide": {"autohide": True},
    "hover": {"hover": True},
    "apps": {"settings_window": True, "running": 3},
    "full": {"full_screen": True},
    # Not a change of edge: the size slider also resizes the surface. Only
    # the protocol check applies (the places and the frames are those of the
    # edges).
    "iconsize": {"icon_size": True},
}


# ---------------------------------------------------------------- protocol


def protocol_events(log, scope="dock"):
    """The requests of the shell's surface of the given layer-shell scope, as
    (time ms, text), and the commits with the state each had."""
    text = log.read_text(errors="replace").splitlines()
    surface = None
    viewport = None
    layer = None
    buffers = {}
    attached = None
    dest = None
    size_req = None
    anchors = None
    commits = []
    pattern = re.compile(r"^\[\s*(\d+\.\d+)\]\s+(?:->\s+)?(.*)$")
    for line in text:
        m = pattern.match(line)
        if not m:
            continue
        t, body = float(m.group(1)), m.group(2)
        g = re.match(r'zwlr_layer_shell_v1#\d+\.get_layer_surface\(new id zwlr_layer_surface_v1#(\d+), wl_surface#(\d+), .*, "(.*)"\)', body)
        if g and g.group(3) == scope:
            layer, surface = g.group(1), g.group(2)
            viewport = attached = dest = size_req = anchors = None
            continue
        if surface is None:
            continue
        g = re.match(r"wl_shm_pool#\d+\.create_buffer\(new id wl_buffer#(\d+), \d+, (\d+), (\d+),", body)
        if g:
            buffers[g.group(1)] = (int(g.group(2)), int(g.group(3)))
            continue
        g = re.match(rf"wp_viewporter#\d+\.get_viewport\(new id wp_viewport#(\d+), wl_surface#{surface}\)", body)
        if g:
            viewport = g.group(1)
            continue
        if viewport and (g := re.match(rf"wp_viewport#{viewport}\.set_destination\((-?\d+), (-?\d+)\)", body)):
            dest = (int(g.group(1)), int(g.group(2)))
            continue
        if (g := re.match(rf"zwlr_layer_surface_v1#{layer}\.set_size\((\d+), (\d+)\)", body)):
            size_req = (int(g.group(1)), int(g.group(2)))
            continue
        if (g := re.match(rf"zwlr_layer_surface_v1#{layer}\.set_anchor\((\d+)\)", body)):
            anchors = int(g.group(1))
            continue
        if (g := re.match(rf"wl_surface#{surface}\.attach\(wl_buffer#(\d+), ", body)):
            attached = buffers.get(g.group(1))
            continue
        if body.startswith(f"wl_surface#{surface}.commit()"):
            commits.append({"t": t, "buffer": attached, "dest": dest, "size": size_req, "anchors": anchors})
    return commits


def check_protocol(commits):
    bad = []
    for c in commits:
        if c["buffer"] is None or c["dest"] is None:
            continue
        if tuple(c["buffer"]) != tuple(c["dest"]):
            bad.append(c)
    return bad


# ---------------------------------------------------------------- compositor geometry


GEO = re.compile(r"TPOS (\d+) (\w+) \[([^|]*)\|([^|]*)\|([^|]*)\|([^\]]*)\] frame=(-?\d+),(-?\d+) (\d+)x(\d+) .* area=(-?\d+),(-?\d+) (\d+)x(\d+)")


def dock_shaped(rect, width, height):
    x, y, w, h = rect
    return (w == width and h < height / 2) or (w < width / 2 and h == height)


def geometry_timeline(log, width, height):
    """The frame rectangles over time of the windows of the shell that have
    the shape of the taskbar's surface (the full-width strip, the full-height
    strip): per window id, a list of (time, rectangle or None once removed)."""
    per = {}
    for line in log.read_text(errors="replace").splitlines():
        m = GEO.search(line)
        if not m:
            continue
        t, why, wid = int(m.group(1)), m.group(2), m.group(6)
        if m.group(4) != "selvara-shell":
            continue
        rect = tuple(map(int, m.group(7, 8, 9, 10)))
        if why == "removed":
            per.setdefault(wid, []).append((t, None))
        elif why in ("frame", "added"):
            per.setdefault(wid, []).append((t, rect))
    docks = {}
    for wid, events in per.items():
        if any(r is not None and dock_shaped(r, width, height) for _, r in events):
            docks[wid] = events
    return docks


def window_steps(log, caption):
    """The frame rectangles of an application window over time."""
    steps = []
    for line in log.read_text(errors="replace").splitlines():
        m = GEO.search(line)
        if m and m.group(2) == "frame" and m.group(3) == caption:
            steps.append((int(m.group(1)), tuple(map(int, m.group(7, 8, 9, 10)))))
    return steps


def check_geometry(docks, refs, end_ms):
    """Intervals in which a surface's rectangle is none of the four places."""
    bad = []
    for wid, events in docks.items():
        for i, (t, rect) in enumerate(events):
            if rect is None:
                continue
            until = events[i + 1][0] if i + 1 < len(events) else end_ms
            if rect not in refs:
                bad.append((t, until - t, rect))
    return bad


# ---------------------------------------------------------------- frames


def read_frames(folder):
    out = []
    for line in (folder / "frames.txt").read_text().splitlines():
        n, t, win, shot, box, digest = line.split()
        w, h = map(int, win.split("x"))
        left, top, right, bottom = map(int, box.split(","))
        out.append({"n": int(n), "t": int(t), "w": w, "h": h, "box": (left, top, right, bottom), "hash": digest,
                    "empty": right <= left or bottom <= top})
    return out


def check_frames(frames, changes, start_clock):
    """changes: the times (ms since the start of the recording) of the changes."""
    bad = []
    for f in frames:
        left, top, right, bottom = f["box"]
        if f["empty"]:
            continue
        lying = f["w"] > f["h"]
        if lying:
            if bottom - top > 140 or right - left < 1000:
                bad.append((f, "the bar is not a long bar along the window's long side"))
            if not (top <= GAP or bottom >= f["h"] - GAP):
                bad.append((f, "the bar is away from the top and the bottom edge"))
        else:
            if right - left > 140 or bottom - top < 700:
                bad.append((f, "the bar is not a long bar along the window's long side"))
            if not (left <= GAP or right >= f["w"] - GAP):
                bad.append((f, "the bar is away from the left and the right edge"))
    # Still once the motion is over: after TRAVEL_MS from the last change of a
    # quiet stretch the picture stops changing (a few frames of difference are
    # allowed for a clock or a blink).
    for i, change in enumerate(changes):
        quiet_from = change + TRAVEL_MS
        quiet_to = changes[i + 1] if i + 1 < len(changes) else 10 ** 9
        run = [f for f in frames if quiet_from <= f["t"] < quiet_to]
        if len(run) >= 8:
            distinct = len({f["hash"] for f in run})
            if distinct > 4:
                bad.append((run[0], f"{distinct} different pictures in {len(run)} frames after the motion should have ended"))
    return bad


# ---------------------------------------------------------------- the run


def run(args, name, opts):
    work = Path(args.out) / name
    settings = ""
    if "attach" in opts:
        settings += f"\n[Taskbar]\nAttachOnMaximize={'true' if opts['attach'] else 'false'}\n"
    if opts.get("snap"):
        settings += "\n[Taskbar]\nSnapToEdges=true\n"
    if opts.get("autohide"):
        settings += "\n[Dock]\nAutoHide=true\n"
    session = tpos.Session(work, shell=args.shell, probe=args.probe, settings=settings)
    verdict = {"name": name, "problems": []}
    try:
        session.start_shell()
        if opts.get("settings_window"):
            session.client("TT Settings", maximized=bool(opts.get("maximized")), size=(1000, 640))
        for i in range(opts.get("running", 0)):
            session.client(f"TT Application {i + 1}", app=f"ttapp{i + 1}", color=["#8a4fbf", "#bf6a4f", "#4fbf8a"][i % 3])
        if opts.get("full_screen"):
            session.client("TT Full", full_screen=True)
        time.sleep(2.0)
        if opts.get("hover"):
            session.fake.move(900, 1000)
            session.fake.glide(900, 1060)
        if opts.get("icon_size"):
            record_start = time.monotonic()
            for size in [24, 128, 60, 100, 40, 128, 60] * args.cycles:
                session.set_config("Dock", "IconSize", size)
                time.sleep(0.6)
            time.sleep(1.0)
            session.mark("end")
            end_ms = int(time.time() * 1000)
            session.close()
            commits = protocol_events(work / "s-kwin.log")
            verdict["commits"] = len(commits)
            verdict["geometry_events"] = verdict["frames"] = 0
            for c in check_protocol(commits):
                verdict["problems"].append(("protocol", c))
            (work / "verdict.json").write_text(json.dumps(verdict, indent=1, default=str))
            return verdict
        # A first visit to every edge: the four places the surface may be in.
        for edge in ("left", "top", "right", "bottom"):
            session.set_config("Taskbar", "Position", edge)
            time.sleep(1.8)
        session.mark("recording")
        base_ms = time.monotonic()
        session.frames_start()
        record_start = time.monotonic()
        changes = []
        changes_wall = []
        dwell = [int(x) for x in args.dwell.split(",")]
        n = 0
        for cycle in range(args.cycles):
            for edge in EDGES:
                session.mark(f"to-{edge}-{n}")
                changes.append(int((time.monotonic() - record_start) * 1000))
                changes_wall.append(int(time.time() * 1000))
                session.set_config("Taskbar", "Position", edge)
                pause = dwell[n % len(dwell)]
                n += 1
                if opts.get("hover"):
                    session.fake.move(900 + (n % 7), 1050 + (n % 5))
                time.sleep(pause / 1000)
        time.sleep(TRAVEL_MS / 1000 + 0.8)
        folder = session.frames_stop("cycle")
        session.mark("end")
        time.sleep(0.3)
        end_ms = int(time.time() * 1000)
    finally:
        session.close()

    commits = protocol_events(work / "s-kwin.log")
    verdict["commits"] = len(commits)
    for c in check_protocol(commits):
        verdict["problems"].append(("protocol", c))
    docks = geometry_timeline(work / "s-kwin.log", 1920, 1080)
    # The four places, from the quiet stretches of the first visit: every
    # rectangle of the right shape that lasted over half a second.
    lasting = {}
    for events in docks.values():
        for i, (t, rect) in enumerate(events):
            if rect is None or not dock_shaped(rect, 1920, 1080):
                continue
            until = events[i + 1][0] if i + 1 < len(events) else end_ms
            lasting[rect] = max(lasting.get(rect, 0), until - t)
    refs = {r for r, d in lasting.items() if d >= 500}
    verdict["places"] = sorted(refs)
    verdict["geometry_events"] = sum(len(e) for e in docks.values())
    if len(refs) != 4:
        verdict["problems"].append(("places", f"expected four places, found {sorted(refs)}"))
    for t, duration, rect in check_geometry(docks, refs, end_ms):
        verdict["problems"].append(("geometry", {"t": t, "ms": duration, "rect": rect}))
    if opts.get("maximized"):
        # A maximized window is resized once for each change of edge (the
        # work area changes once), not first to the whole screen and then
        # to what is left.
        steps = window_steps(work / "s-kwin.log", "TT Settings")
        counts = []
        for i, t0 in enumerate(changes_wall):
            t1 = changes_wall[i + 1] if i + 1 < len(changes_wall) else end_ms
            # Only changes that wait long enough for the first one to settle.
            counts.append(sum(1 for t, _ in steps if t0 <= t < t1))
        verdict["window_resizes_per_change"] = counts
        for i, count in enumerate(counts):
            if count > 1 and (changes_wall[i + 1] - changes_wall[i] if i + 1 < len(changes_wall) else 9999) >= 600:
                verdict["problems"].append(("window", {"change": i, "resizes": count}))
    frames = read_frames(folder)
    verdict["frames"] = len(frames)
    for frame, why in check_frames(frames, changes, 0):
        verdict["problems"].append(("frame", {"n": frame["n"], "t": frame["t"], "window": (frame["w"], frame["h"]), "box": frame["box"], "why": why}))
    (work / "verdict.json").write_text(json.dumps(verdict, indent=1, default=str))
    return verdict


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("out")
    parser.add_argument("--shell", default="/usr/bin/selvara-shell")
    parser.add_argument("--probe", default=None)
    parser.add_argument("--cycles", type=int, default=3)
    parser.add_argument("--scenario", action="append")
    parser.add_argument("--dwell", default="1500,40,300,0,800,120")
    args = parser.parse_args()
    names = args.scenario or list(SCENARIOS)
    failed = False
    for name in names:
        verdict = run(args, name, SCENARIOS[name])
        kinds = {}
        for kind, _ in verdict["problems"]:
            kinds[kind] = kinds.get(kind, 0) + 1
        print(f"{name}: commits={verdict['commits']} geometry events={verdict['geometry_events']} frames={verdict['frames']} "
              f"problems={kinds or 'none'}")
        for kind, detail in verdict["problems"][:6]:
            print("   ", kind, detail)
        failed = failed or bool(verdict["problems"])
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
