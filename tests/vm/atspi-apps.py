#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Prints the name of every application on the accessibility bus, one per
# line (tests/vm/test-settings-close.sh: the shell must stay on it).
import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi  # noqa: E402

desktop = Atspi.get_desktop(0)
for i in range(desktop.get_child_count()):
    app = desktop.get_child_at_index(i)
    if app is not None and app.get_name():
        print(app.get_name())
