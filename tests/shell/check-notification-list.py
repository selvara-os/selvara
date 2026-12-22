#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The notification history places its cards again once they are still: a
height that changes during a move is otherwise lost and cards overlap."""

import sys
from pathlib import Path

source = (Path(__file__).parents[2] / "packages/distro-shell/src/qml/NotificationHistory.qml").read_text()
missing = [needle for needle in ("id: settle", "onHeightChanged: settle.restart()", "list.forceLayout()",
                                 "spacing: Tokens.spacing.s + nudge") if needle not in source]
if missing:
    sys.exit("notification history: missing " + ", ".join(missing))
print("notification history places its cards again after moving")
