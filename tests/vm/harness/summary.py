#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds DIR/summary.md from DIR/<item>/result.txt: one row per item,
PASS / FAIL-product / FAIL-test with the counts and the failing lines.
Usage: summary.py DIR"""
import os
import sys

root = sys.argv[1]
rows = []
for item in sorted(os.listdir(root)):
    res = os.path.join(root, item, "result.txt")
    if not os.path.isfile(res):
        continue
    lines = open(res, errors="replace").read().splitlines()
    p = [l for l in lines if l.startswith("PASS ")]
    fp = [l for l in lines if l.startswith("FAIL-product ")]
    ft = [l for l in lines if l.startswith("FAIL-test ") or l.startswith("OVERALL FAIL-test") or l.startswith("INVALID")]
    installed = [l.split("\t")[-1] for l in lines if l.startswith("installed: ") or l.startswith("base installed: ")]
    verdict = "FAIL-product" if fp else ("FAIL-test" if ft else ("PASS" if p else "NO RESULT"))
    # A reviewed verdict written into result.txt wins over the line count.
    for l in lines:
        if l.startswith("NOTE verdict "):
            verdict = l.split()[2].rstrip(",:")
    detail = "; ".join(x.split(" ", 1)[1][:160] for x in (fp + ft)[:4])
    rows.append("| %s | %s | %d pass, %d product, %d test | %s | %s | out/verify2/%s/ |" % (
        item, verdict, len(p), len(fp), len(ft), " ".join(installed[:2]), detail.replace("|", "/"), item))
with open(os.path.join(root, "summary.md"), "w") as f:
    f.write("| item | verdict | checks | installed (base, shell) | failures | evidence |\n|---|---|---|---|---|---|\n")
    f.write("\n".join(rows) + "\n")
print("\n".join(rows))
