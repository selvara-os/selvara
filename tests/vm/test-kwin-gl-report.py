#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import runpy
import unittest

summarize = runpy.run_path(str(Path(__file__).with_name("kwin-gl-report.py")))["summarize"]
MESSAGES = (
    "GL_INVALID_VALUE <width> and <height>",
    "GL_FRAMEBUFFER_INCOMPLETE_ATTACHMENT",
    "kwin_effect_blur: Failed to create an offscreen framebuffer",
)


def line(stage, stamp, pid="1", boot="a"):
    return {
        "_COMM": "kwin_wayland", "_PID": pid, "_BOOT_ID": boot,
        "__MONOTONIC_TIMESTAMP": str(stamp), "MESSAGE": MESSAGES[stage],
    }


class GlReport(unittest.TestCase):
    def test_complete_sequence(self):
        rows = [line(i, 1000 + i) for i in range(3)]
        rows.append(dict(line(0, 1005), MESSAGE="GL_INVALID_OPERATION"))
        report = summarize(rows, 5000)
        self.assertEqual(report["ordered_blur_triplets"], 1)
        self.assertEqual(report["longest_triplet_us"], 2)
        self.assertEqual(report["counts"]["invalid_operation"], 1)

    def test_do_not_mix_boots_processes_or_distances(self):
        for last in (line(2, 3, pid="2"), line(2, 3, boot="b"), line(2, 7000), line(2, 0)):
            with self.subTest(last=last):
                report = summarize([line(0, 1), line(1, 2), last], 5000)
                self.assertEqual(report["ordered_blur_triplets"], 0)

    def test_missing_metadata_and_interleaved_errors(self):
        for middle in (dict(line(1, 2), __MONOTONIC_TIMESTAMP=""),
                       dict(line(1, 2), MESSAGE="GL_INVALID_OPERATION")):
            report = summarize([line(0, 1), middle, line(1, 3), line(2, 4)], 5000)
            self.assertEqual(report["ordered_blur_triplets"], 0)

    def test_ignore_unrelated_client(self):
        report = summarize([dict(line(0, 1), _COMM="other")], 5000)
        self.assertEqual(report["counts"], {})


if __name__ == "__main__":
    unittest.main()
