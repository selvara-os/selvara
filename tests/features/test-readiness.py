#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Fixtures for manifest visibility rules in the Welcome and installer."""

import importlib.util
import unittest
from pathlib import Path

CHECKER = Path(__file__).with_name("check-features.py")
SPEC = importlib.util.spec_from_file_location("check_features", CHECKER)
CHECK_FEATURES = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECK_FEATURES)


class FeatureReadinessTest(unittest.TestCase):
    def test_unimplemented_features_are_excluded_from_both_consumers(self):
        for feature in ("pulse", "seed", "groves", "leaves", "veil", "disk-scan", "clearer", "cutting",
                        "try", "guest", "explain", "adaptive-smoothness"):
            for consumer in ("welcome", "slideshow"):
                with self.subTest(feature=feature, consumer=consumer):
                    self.assertIsNone(CHECK_FEATURES.consumer_flag_error(feature, consumer, False))
                    self.assertIsNotNone(CHECK_FEATURES.consumer_flag_error(feature, consumer, True))

    def test_undo_remains_available_in_both_consumers(self):
        for consumer in ("welcome", "slideshow"):
            with self.subTest(consumer=consumer):
                self.assertIsNone(CHECK_FEATURES.consumer_flag_error("undo", consumer, True))
                self.assertIsNotNone(CHECK_FEATURES.consumer_flag_error("undo", consumer, False))

    def test_an_available_feature_needs_its_proof(self):
        self.assertIsNone(CHECK_FEATURES.evidence_error("undo"))
        self.assertIsNotNone(CHECK_FEATURES.evidence_error("newthing"))

    def test_removed_things_are_not_named(self):
        for text in ("The dock", "Drop it on the Activity Island", "Open the top bar", "Keep Groves apart"):
            with self.subTest(text=text):
                self.assertEqual(len(CHECK_FEATURES.gone_words("x", [text])), 1)
        self.assertEqual(CHECK_FEATURES.gone_words("x", ["The taskbar", "The Migration Assistant leaves it"]), [])


if __name__ == "__main__":
    unittest.main()
