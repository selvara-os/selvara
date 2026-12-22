# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The result of the corner check: totals per renderer, every failing
corner, and a non-zero exit when a corner failed or a run did not finish.

Usage: summary.py OUT   (the directory check.sh wrote)
"""

import pathlib
import re
import sys

# Failures accepted as they are, each with its one-line reason.
KNOWN = (
    # Nightly 3 fails on the same wallpaper thumbnails, which look round in the screenshots (Davide, 26 Nov).
    re.compile(r"^FAIL settings-wallpaper-(dark|light) \S+ ShadowedTexture "),
)


def main() -> int:
    out = pathlib.Path(sys.argv[1])
    failed = False
    for render in sorted(p for p in out.iterdir() if p.is_dir()):
        shapes = corners = failures = runs = known = 0
        lines = []
        for report in sorted(render.glob("*.txt")):
            if report.name.startswith("log-"):
                continue
            text = report.read_text(encoding="utf-8", errors="replace").splitlines()
            summary = [line for line in text if line.startswith("SUMMARY ")]
            if not summary:
                lines.append(f"UNFINISHED {report.stem}")
                failed = True
                continue
            runs += 1
            fields = dict(part.split("=", 1) for part in summary[-1].split()[2:])
            shapes += int(fields["shapes"])
            corners += int(fields["corners"])
            failures += int(fields["failures"])
            for line in text:
                if not line.startswith("FAIL "):
                    continue
                if any(pattern.match(line) for pattern in KNOWN):
                    known += 1
                    failures -= 1
                else:
                    lines.append(line)
        print(f"corner check, {render.name}: {runs} runs, {shapes} shapes, {corners} corners, {failures} failing corners ({known} known)")
        for line in lines:
            print(f"  {line}")
        failed |= failures > 0
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
