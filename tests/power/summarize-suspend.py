#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Summarize a chronological, single-boot journalctl -o short-monotonic export."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Iterable


JOURNAL_PREFIX = re.compile(r"^\[\s*\d+(?:\.\d+)?\]\s+\S+\s+")
MILESTONES = (
    ("Suspend request", re.compile(
        r"^systemd-logind(?:\[\d+\])?:\s*The system will suspend now[.!]?\s*$"
    )),
    ("Kernel entry", re.compile(r"^kernel:\s*PM: suspend entry(?: \([^)]*\))?\s*$")),
    ("Kernel exit", re.compile(r"^kernel:\s*PM: suspend exit\s*$")),
    ("NVIDIA resume", re.compile(r"^systemd\[1\]: Finished nvidia-resume\.service(?:\s|$)")),
    ("Recovery hook", re.compile(
        r"^selvara-wake-check(?:\[\d+\])?:\s+[^:\n]+: the desktop came back after the wake-up\s*$"
    )),
)


def summarize(lines: Iterable[str]) -> tuple[list[list[list[int]]], list[list[int]]]:
    """Return cycles and pre-request sightings as line numbers only."""
    cycles: list[list[list[int]]] = []
    unpaired = [[] for _ in MILESTONES]
    current: list[list[int]] | None = None
    for number, text in enumerate(lines, 1):
        if text.rstrip() == "-- Reboot --":
            raise ValueError("input must contain a single boot")
        message = JOURNAL_PREFIX.sub("", text)
        matches = [i for i, (_, pattern) in enumerate(MILESTONES) if pattern.match(message)]
        if 0 in matches:
            current = [[] for _ in MILESTONES]
            cycles.append(current)
        if current is None:
            for i in matches:
                unpaired[i].append(number)
        else:
            for i in matches:
                current[i].append(number)
    return cycles, unpaired


def _milestone_lines(out: list[str], values: list[list[int]]) -> None:
    for i, (label, _) in enumerate(MILESTONES):
        lines = values[i]
        if not lines:
            value = "no matching evidence"
        elif len(lines) > 1:
            value = "ambiguous; lines " + ", ".join(map(str, lines))
        else:
            value = f"line {lines[0]}"
        out.append(f"{label}: {value}")


def render(summary: tuple[list[list[list[int]]], list[list[int]]]) -> str:
    out: list[str] = []
    cycles, unpaired = summary
    if any(unpaired):
        out.append("Unpaired evidence")
        _milestone_lines(out, unpaired)
    if not cycles and not any(unpaired):
        _milestone_lines(out, [[] for _ in MILESTONES])
    for index, cycle in enumerate(cycles, 1):
        out.append(f"Attempt {index}")
        _milestone_lines(out, cycle)
        violations = [(min(cycle[j]), min(cycle[i]))
                      for i in range(len(cycle)) for j in range(i + 1, len(cycle))
                      if cycle[i] and cycle[j] and min(cycle[j]) < min(cycle[i])]
        if violations:
            first = min(violations)
            out.append(f"Ordering: out of order; lines {first[0]}, {first[1]}")
    return "\n".join(out)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__,
        epilog="Use a sender-prefixed export. Missing matches do not establish where a resume failed.",
    )
    parser.add_argument("journal", nargs="?", help="exported journal text file; reads stdin if omitted")
    args = parser.parse_args(argv)
    try:
        if args.journal:
            with Path(args.journal).open(encoding="utf-8", errors="replace") as source:
                report = summarize(source)
        else:
            report = summarize(sys.stdin)
        print(render(report))
    except OSError as exc:
        print(f"Unable to read input: {exc.strerror or 'I/O error'}", file=sys.stderr)
        return 2
    except ValueError as exc:
        print(exc, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
