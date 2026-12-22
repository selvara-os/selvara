# SPDX-License-Identifier: GPL-3.0-or-later

import importlib.util
import unittest
from pathlib import Path

TOOL = Path(__file__).with_name("summarize-suspend.py")
spec = importlib.util.spec_from_file_location("summarize_suspend", TOOL)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class SuspendSummaryTests(unittest.TestCase):
    def test_missing_exit_is_unknown_evidence_not_diagnosis(self):
        output = module.render(module.summarize([
            "systemd-logind: The system will suspend now",
            "kernel: PM: suspend entry (deep)",
        ]))
        self.assertIn("Kernel exit: no matching evidence", output)
        self.assertIn("NVIDIA resume: no matching evidence", output)
        self.assertIn("Recovery hook: no matching evidence", output)
        self.assertNotIn("failed", output.lower())

    def test_complete_sequence(self):
        output = module.render(module.summarize([
            "[   10.100000] demo systemd-logind[612]: The system will suspend now!",
            "[   10.200000] demo kernel: PM: suspend entry (deep)",
            "[   20.100000] demo kernel: PM: suspend exit",
            "[   20.200000] demo systemd[1]: Finished nvidia-resume.service - NVIDIA system resume actions.",
            "[   21.000000] demo selvara-wake-check[848]: example-user: the desktop came back after the wake-up",
        ]))
        for text in ("Suspend request: line 1", "Kernel entry: line 2",
                     "Kernel exit: line 3", "NVIDIA resume: line 4",
                     "Recovery hook: line 5"):
            self.assertIn(text, output)

    def test_multiple_attempts_do_not_pair_across_request(self):
        cycles = module.summarize([
            "systemd-logind[612]: The system will suspend now.",
            "kernel: PM: suspend entry (deep)",
            "systemd-logind[612]: The system will suspend now.",
            "kernel: PM: suspend exit",
        ])
        output = module.render(cycles)
        first, second = output.split("Attempt 2", 1)
        self.assertIn("Kernel entry: line 2", first)
        self.assertIn("Kernel exit: no matching evidence", first)
        self.assertIn("Kernel entry: no matching evidence", second)
        self.assertIn("Kernel exit: line 4", second)

    def test_ambiguous_matches_and_out_of_order_are_reported(self):
        output = module.render(module.summarize([
            "systemd-logind[612]: The system will suspend now.",
            "kernel: PM: suspend exit",
            "kernel: PM: suspend entry (deep)",
            "kernel: PM: suspend entry (deep)",
        ]))
        self.assertIn("Kernel entry: ambiguous; lines 3, 4", output)
        self.assertIn("Ordering: out of order", output)

    def test_pre_request_sightings_remain_unpaired(self):
        output = module.render(module.summarize([
            "kernel: PM: suspend entry (deep)",
            "systemd-logind[612]: The system will suspend now.",
            "kernel: PM: suspend exit",
        ]))
        self.assertIn("Unpaired evidence\nSuspend request: no matching evidence\nKernel entry: line 1", output)
        self.assertIn("Kernel entry: no matching evidence", output.split("Attempt 1", 1)[1])

    def test_output_never_contains_raw_lines_or_treats_failure_as_success(self):
        secret = "[   10.000000] PRIVATE-IDENTIFIER systemd-logind[612]: The system will suspend now!"
        output = module.render(module.summarize([
            secret,
            "systemd[1]: Failed to start nvidia-resume.service - NVIDIA system resume actions.",
            "app[58]: kernel: PM: suspend exit",
            "selvara-wake-check[848]: recovery failed; the desktop came back after the wake-up",
        ]))
        self.assertNotIn("PRIVATE-IDENTIFIER", output)
        self.assertNotIn("user=", output)
        self.assertIn("Suspend request: line 1", output)
        self.assertIn("Kernel exit: no matching evidence", output)
        self.assertIn("NVIDIA resume: no matching evidence", output)
        self.assertIn("Recovery hook: no matching evidence", output)

    def test_explicit_reboot_boundary_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "single boot"):
            module.summarize(["-- Reboot --"])


if __name__ == "__main__":
    unittest.main()
