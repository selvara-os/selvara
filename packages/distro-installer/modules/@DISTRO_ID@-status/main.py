#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
"""Marks the installation step that is starting (ADR-0358).

Each instance has a `step` (disk, copy, setup, apps, finish) and stores it
in Calamares' global storage as `installStep`; the slideshow reads it and
shows its own short sentence for it, translated, instead of the names of
Calamares' jobs.
"""

import libcalamares


def pretty_name():
    return ""


def run():
    step = libcalamares.job.configuration.get("step", "")
    libcalamares.globalstorage.insert("installStep", step)
    return None
