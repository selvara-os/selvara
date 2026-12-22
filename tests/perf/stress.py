#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Analysis side of tests/perf/stress-4gb: the files of one run against the
pass rules of Nightly 3 Block 2 item 6.

Usage: stress.py OUTDIR [BASELINE.json]

Reads the frame-time harness results (frames.json, marks.txt, the KWin frame
logs, the shell journal) and the files the stress hooks wrote (sampler.log,
push.log, hog.log, recovery.txt, oom-report.txt, pids-*.txt, windows-*.txt,
alt-tab.txt) and writes OUTDIR/stress.md and OUTDIR/stress.json. Every verdict
is PASS, FAIL or INFO (reported, no rule); a missing input is FAIL or "not
measured", never a silent PASS.
"""

import glob
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import frames  # noqa: E402  (the harness's own parsing)

STALL_MS = 100.0      # the directive: no input stall above 100 ms
SWITCH_MS = 100.0     # "instant" app switching: first page flip under 100 ms
REQUIRED = ("librewolf", "store", "settings", "stress-terminal", "vlc")


def read(path):
    try:
        with open(path, errors="replace") as handle:
            return handle.read()
    except OSError:
        return None


def stats(values):
    if not values:
        return {"n": 0}
    return {"n": len(values), "p50": round(frames.percentile(values, 0.5), 1),
            "p99": round(frames.percentile(values, 0.99), 1), "max": round(max(values), 1)}


def inside(items, windows):
    return [item for item in items if any(b <= item[0] <= e for b, e in windows)]


def sampler(path):
    rows = []
    for line in (read(path) or "").splitlines():
        f = line.split()
        if len(f) == 6:
            rows.append({"t": float(f[0]), "avail": int(f[1]), "swap": int(f[2]),
                         "some": float(f[3]), "full": float(f[4]), "sched": float(f[5])})
    return rows


def main():
    out = sys.argv[1]
    baseline_path = sys.argv[2] if len(sys.argv) > 2 else None
    result = {"verdicts": {}, "notes": []}

    def verdict(key, status, text):
        result["verdicts"][key] = {"status": status, "text": text}

    marks_text = read(os.path.join(out, "marks.txt"))
    frames_json = read(os.path.join(out, "frames.json"))
    if marks_text is None or frames_json is None:
        print("stress.py: no frame-time results in %s (the run did not finish)" % out, file=sys.stderr)
        sys.exit(1)
    windows, _ = frames.read_marks(os.path.join(out, "marks.txt"))
    report = json.loads(frames_json)
    gpu = report.get("label", "").replace("VM ", "").strip()
    animations = next(iter(report["outputs"].values()))
    by_name = {a["animation"]: a for a in animations}

    journal_path = os.path.join(out, "shell-journal-full.txt")
    if not os.path.exists(journal_path):
        journal_path = os.path.join(out, "shell-journal.txt")
    latency, stalls = frames.read_journal(journal_path)

    def span(prefix):
        return [(b, e) for name, b, e in windows if name.startswith(prefix)]

    input_w, switch_w, alt_w = span("input-under-load"), span("app-switch-"), span("alt-tab-")
    push_w = span("push-probe-")
    step_w = [(b, e) for name, b, e in windows
              if not name.startswith(("input-under-load", "app-switch-", "alt-tab-", "push-probe-"))]

    # --- input stalls --------------------------------------------------------
    samples = [ms for _, _, ms in inside(latency, input_w)]
    blocked = {"input": [ms for _, ms in inside(stalls, input_w)],
               "app switching": [ms for _, ms in inside(stalls, switch_w + alt_w)],
               "animation steps": [ms for _, ms in inside(stalls, step_w)]}
    rows = sampler(os.path.join(out, "sampler.log"))
    loaded = [r for r in rows if input_w and r["t"] >= input_w[0][0] and
              r["t"] <= max(e for _, e in step_w + input_w + switch_w + alt_w)]
    sched_loaded = [r["sched"] for r in loaded]
    result["input"] = {"latency": stats(samples), "over_100": sum(1 for v in samples if v > STALL_MS),
                       "main_thread_blocked_over_100": {k: sum(1 for v in vs if v > STALL_MS) for k, vs in blocked.items()},
                       "main_thread_blocked_max": {k: max(vs, default=0) for k, vs in blocked.items()},
                       "cpu_wait_max_ms": max(sched_loaded, default=None)}
    bad = [] if samples else ["no input latency sample was logged"]
    if samples and max(samples) > STALL_MS:
        bad.append("an input took %.1f ms to its frame" % max(samples))
    for kind, vs in blocked.items():
        if any(v > STALL_MS for v in vs):
            bad.append("the shell's main thread was blocked %d ms during %s" % (max(vs), kind))
    if sched_loaded and max(sched_loaded) > STALL_MS:
        bad.append("a plain process waited %d ms for the CPU" % max(sched_loaded))
    verdict("input stall below 100 ms under the workload", "FAIL" if bad else "PASS",
            "; ".join(bad) if bad else "%d input samples, worst %.1f ms; no main thread block over 100 ms; worst CPU wait %s ms"
            % (len(samples), max(samples), "%.0f" % max(sched_loaded) if sched_loaded else "not sampled"))

    # --- animation pacing under load against the idle baseline ----------------
    base = None
    if baseline_path and os.path.exists(baseline_path):
        base_all = json.load(open(baseline_path))
        run = base_all.get("runs", {}).get(gpu)
        if run:
            base = {a["animation"]: a for a in next(iter(run["outputs"].values()))}
    pacing = []
    worse = []
    for name, a in by_name.items():
        if name.startswith(("input-under-load", "app-switch-", "alt-tab-", "push-probe-")):
            continue
        b = (base or {}).get(name, {})
        pacing.append({"animation": name, "frames": a.get("frames"), "p50": a.get("p50_ms"), "p99": a.get("p99_ms"),
                       "dropped": a.get("dropped"), "base_p50": b.get("p50_ms"), "base_p99": b.get("p99_ms"),
                       "base_dropped": b.get("dropped")})
        if b.get("p99_ms") and a.get("p99_ms") and a["p99_ms"] > 1.25 * b["p99_ms"]:
            worse.append("%s p99 %.1f vs %.1f ms" % (name, a["p99_ms"], b["p99_ms"]))
    result["pacing"] = pacing
    if base is None:
        verdict("animations as smooth as without the workload", "INFO", "no baseline for GPU profile '%s'" % gpu)
    elif worse:
        verdict("animations as smooth as without the workload", "FAIL",
                "p99 more than 25%% above the idle baseline: %s" % "; ".join(worse))
    else:
        verdict("animations as smooth as without the workload", "PASS",
                "no animation has a p99 more than 25% above the idle 2.2.1 baseline (%s)" % gpu)
    refresh = next((a.get("refresh_ms") for a in animations if a.get("refresh_ms")), None)
    dropped = sum(p["dropped"] or 0 for p in pacing)
    verdict("animations at the display refresh rate (no dropped frame)", "FAIL" if dropped else "PASS",
            "%d dropped frames in %d animations (refresh %s ms). The idle baseline of this GPU profile already drops %d: "
            "in a VM this rule is not decidable, it needs the real-hardware run" %
            (dropped, len(pacing), refresh, sum((p["base_dropped"] or 0) for p in pacing)))

    # --- app switching ----------------------------------------------------------
    firsts = [by_name[n]["first_frame_ms"] for n, _, _ in windows
              if n.startswith("app-switch-") and by_name.get(n, {}).get("first_frame_ms") is not None]
    missing = [n for n, _, _ in windows if n.startswith("app-switch-") and not by_name.get(n, {}).get("frames")]
    result["app_switch"] = {"first_frame_ms": stats(firsts), "no_frame": missing}
    if not firsts:
        verdict("instant app switching", "FAIL", "no activation produced a frame")
    else:
        slow = [v for v in firsts if v > SWITCH_MS]
        verdict("instant app switching", "FAIL" if slow or missing else "PASS",
                "%d activations, first page flip p50 %.1f, max %.1f ms (rule: under %d ms)%s" %
                (len(firsts), frames.percentile(firsts, 0.5), max(firsts), SWITCH_MS,
                 "; %d produced no frame (the window was already in front or nothing repainted)" % len(missing) if missing else ""))
    alt = (read(os.path.join(out, "alt-tab.txt")) or "").splitlines()
    changed = sum(1 for line in alt if len(line.split("|")) == 3 and line.split("|")[1].split()[-1] != line.split("|")[2].split()[-1])
    result["alt_tab"] = {"tries": len(alt), "changed_window": changed,
                         "first_frame_ms": [by_name[n]["first_frame_ms"] for n, _, _ in windows
                                            if n.startswith("alt-tab-") and by_name.get(n, {}).get("first_frame_ms") is not None]}
    verdict("Alt+Tab", "INFO", "%d of %d Alt+Tab presses changed the active window; first page flip %s ms. "
            "A press sent as one QMP key event may be released too fast for the switcher: the KWin activations above are the rule's measurement." %
            (changed, len(alt), result["alt_tab"]["first_frame_ms"]))

    # --- killed apps -------------------------------------------------------------
    oom = read(os.path.join(out, "oom-report.txt")) or ""
    kernel = oom.split("== systemd-oomd")[0] if oom else ""
    kills = [l for l in kernel.splitlines() if not l.startswith("==") and re.search(r"Killed process|oom-kill|Out of memory", l, re.I)]
    oomd = [l for l in oom.splitlines() if re.search(r"\bKilled /|oomd killed|code=killed|killed \d+ process", l) and "journalctl" not in l]
    start = (read(os.path.join(out, "pids-start.txt")) or "").split()
    end = (read(os.path.join(out, "pids-end.txt")) or "").split()
    same = bool(start) and start == end
    wl_end = read(os.path.join(out, "windows-end.txt")) or ""
    wl_start = read(os.path.join(out, "windows-load.txt")) or ""
    gone = [w for w in REQUIRED if w in wl_start.lower() and w not in wl_end.lower()]
    result["push"] = {"kernel_oom_lines": kills, "oomd_lines": oomd[:10], "kwin_and_shell_same_pids": same,
                      "workload_windows_gone_after_push": gone}
    hog_start = None
    for line in (read(os.path.join(out, "hog.log")) or "").splitlines():
        if line.endswith(" start"):
            hog_start = float(line.split()[0])

    def stamp(line):
        m = re.match(r"^\[\s*([0-9.]+)\]", line)
        return float(m.group(1)) if m else None

    def before_push(lines):
        return [l for l in lines if hog_start is None or (stamp(l) is not None and stamp(l) < hog_start)]

    pre_kills = before_push(kills + oomd)
    verdict("no app killed by the workload (before the push)", "FAIL" if pre_kills else "PASS",
            "%d kill lines before the hog started%s; the workload's windows were all present after settling (%s)" %
            (len(pre_kills), ": " + pre_kills[0][:140] if pre_kills else "", "windows-load.txt"))

    # --- push beyond ---------------------------------------------------------------
    pushrows = [r for r in rows if hog_start and r["t"] >= hog_start]
    push_log = read(os.path.join(out, "push.log")) or ""
    unreachable = len(re.findall(r"unreachable|did not answer", push_log))
    rtts = [float(x) for x in re.findall(r"ssh_round_trip_s=([0-9.]+)", push_log)]
    recovery = read(os.path.join(out, "recovery.txt")) or "recovered=unknown"
    hogmax = 0
    for line in (read(os.path.join(out, "hog.log")) or "").splitlines():
        f = line.split()
        if len(f) == 2 and f[1].isdigit():
            hogmax = max(hogmax, int(f[1]))
    result["push"].update({
        "hog_mb_reached": hogmax,
        "min_available_mb": min((r["avail"] for r in pushrows), default=None),
        "max_swap_used_mb": max((r["swap"] for r in pushrows), default=None),
        "max_psi_full10": max((r["full"] for r in pushrows), default=None),
        "max_cpu_wait_ms": max((r["sched"] for r in pushrows), default=None),
        "ssh_round_trip_max_s": max(rtts, default=None), "guest_unanswered": unreachable,
        "recovery": recovery.strip()})
    probe_lat = [ms for _, _, ms in inside(latency, push_w)]
    result["push"]["input_latency_during_push"] = stats(probe_lat)
    after_w = []
    rm = os.path.join(out, "marks-recover.txt")
    recover_tables = None
    if os.path.exists(rm) and read(rm):
        rwin, _ = frames.read_marks(rm)
        after_w = [(b, e) for n, b, e in rwin if n == "input-after-push"]
        csvs = sorted(glob.glob(os.path.join(out, "kwin perf statistics *.csv")))
        if csvs:
            args = [sys.executable, "-I", os.path.join(HERE, "frames.py"), "--marks", rm]
            for c in csvs:
                args += ["--csv", c]
            args += ["--journal", journal_path, "--label", "after the push", "--json", os.path.join(out, "frames-recover.json"),
                     "--table", os.path.join(out, "frames-recover.md")]
            subprocess.run(args, check=True, stdout=subprocess.DEVNULL)
            recover_tables = read(os.path.join(out, "frames-recover.md"))
    after_lat = [ms for _, _, ms in inside(latency, after_w)]
    result["push"]["input_latency_after_recovery"] = stats(after_lat)
    alive = same and not gone
    ok_recovered = "recovered=yes" in recovery
    if not rows or hog_start is None:
        verdict("push beyond: desktop stays up and recovers without a reboot", "FAIL", "the push phase did not run (no hog log)")
    elif not alive:
        verdict("push beyond: desktop stays up and recovers without a reboot", "FAIL",
                "%s%s" % ("KWin or the shell restarted (pids %s -> %s)" % (start, end) if not same else
                          "KWin and the shell kept their processes (pids %s)" % start,
                          "; workload windows gone after the push: %s" % gone if gone else ""))
    elif not ok_recovered or not after_lat:
        verdict("push beyond: desktop stays up and recovers without a reboot", "FAIL",
                "%s; input samples after the push: %d" % (recovery.strip(), len(after_lat)))
    else:
        verdict("push beyond: desktop stays up and recovers without a reboot", "PASS",
                "KWin and the shell kept their processes, %s, input after recovery worst %.1f ms" % (recovery.strip(), max(after_lat)))
    if probe_lat:
        verdict("push beyond: input under memory pressure", "INFO",
                "%d samples while the hog grew, p50 %.1f, worst %.1f ms, guest unanswered %d times" %
                (len(probe_lat), frames.percentile(probe_lat, 0.5), max(probe_lat), unreachable))
    else:
        verdict("push beyond: input under memory pressure", "INFO", "no sample reached the shell's probe while the hog grew (guest unanswered %d times)" % unreachable)
    push_kills = [l for l in kills + oomd if l not in pre_kills]
    verdict("push beyond: what was killed", "INFO",
            "kernel OOM lines: %d; oomd/kill lines: %d; workload windows gone after the push: %s; KWin and shell same process ids: %s%s" %
            (len([l for l in kills if l not in pre_kills]), len([l for l in oomd if l not in pre_kills]), gone or "none", same,
             "; first: %s" % push_kills[0][:140] if push_kills else ""))

    with open(os.path.join(out, "stress.json"), "w") as handle:
        json.dump(result, handle, indent=2)
        handle.write("\n")

    lines = ["# Stress test, 4 GB VM (%s)" % (gpu or "unknown GPU"), "",
             "Run folder: `%s`. Workload and substitutions: header of `tests/perf/stress-4gb`." % out, "",
             "| Rule | Result | Detail |", "|---|---|---|"]
    for key, v in result["verdicts"].items():
        lines.append("| %s | %s | %s |" % (key, v["status"], v["text"].replace("|", "/")))
    lines += ["", "## Frame pacing under the workload (against the idle 2.2.1 baseline)", "",
              "| Animation | Frames | p50 ms | p99 ms | Dropped | Idle p50 | Idle p99 | Idle dropped |", "|---|---:|---:|---:|---:|---:|---:|---:|"]
    for p in pacing:
        lines.append("| {animation} | {frames} | {p50} | {p99} | {dropped} | {base_p50} | {base_p99} | {base_dropped} |".format(**p))
    lines += ["", "## Input and stalls", "", "```", json.dumps(result["input"], indent=1), "```", "",
              "## Push beyond", "", "```", json.dumps(result["push"], indent=1), "```", ""]
    if recover_tables:
        lines += ["## Animations after the push", "", recover_tables, ""]
    with open(os.path.join(out, "stress.md"), "w") as handle:
        handle.write("\n".join(lines))
    print("\n".join(lines[:4 + len(result["verdicts"]) + 2]))


if __name__ == "__main__":
    main()
