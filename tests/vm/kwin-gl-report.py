#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Summarize KWin GL errors from journalctl -o json on stdin.

Match only consecutive rendering-error milestones from the same boot and
process. Report timing associations without assigning other GL errors a cause.
Output contains counts and relative intervals, with no raw journal messages.
"""

import argparse
from collections import Counter
import json
import sys


def classify(message):
    if "GL_INVALID_VALUE" in message and "<width>" in message and "<height>" in message:
        return "zero_dimensions"
    if "GL_FRAMEBUFFER_INCOMPLETE_ATTACHMENT" in message:
        return "incomplete_attachment"
    if "kwin_effect_blur:" in message and "Failed to create an offscreen framebuffer" in message:
        return "blur_failure"
    if "GL_INVALID_OPERATION" in message:
        return "invalid_operation"
    if "Could not delete texture because no context is current" in message:
        return "no_current_context"
    return None


def summarize(records, window_us):
    counts = Counter()
    pending = {}
    triplets = []
    for row in records:
        if row.get("_COMM") != "kwin_wayland":
            continue
        message = row.get("MESSAGE")
        kind = classify(message) if isinstance(message, str) else None
        if not kind:
            continue
        counts[kind] += 1
        boot, pid = row.get("_BOOT_ID"), row.get("_PID")
        stamp = row.get("__MONOTONIC_TIMESTAMP")
        if not all(isinstance(value, str) and value for value in (boot, pid, stamp)) or not stamp.isdecimal():
            counts["missing_metadata"] += 1
            if isinstance(boot, str) and isinstance(pid, str):
                pending.pop((boot, pid), None)
            else:
                pending.clear()
            continue
        key = (boot, pid)
        now = int(stamp)
        previous = pending.pop(key, None)
        if kind == "zero_dimensions":
            pending[key] = (now, now, kind)
        elif previous:
            start, last, stage = previous
            if not start <= last <= now <= start + window_us:
                continue
            if stage == "zero_dimensions" and kind == "incomplete_attachment":
                pending[key] = (start, now, kind)
            elif stage == "incomplete_attachment" and kind == "blur_failure":
                triplets.append(now - start)
    return {
        "counts": dict(counts),
        "ordered_blur_triplets": len(triplets),
        "longest_triplet_us": max(triplets, default=None),
        "correlation_window_us": window_us,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--window-us", type=int, default=5000)
    args = parser.parse_args()
    if args.window_us <= 0:
        parser.error("--window-us must be positive")
    try:
        records = (json.loads(line) for line in sys.stdin if line.strip())
        result = summarize(records, args.window_us)
    except (ValueError, AttributeError):
        parser.exit(2, "Expected journal JSON objects, one per line.\n")
    print(json.dumps(result, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
