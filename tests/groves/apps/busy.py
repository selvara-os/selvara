#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""An app that keeps one processor busy (the frozen app uses no CPU check)."""
x = 0
while True:
    x = (x * 1103515245 + 12345) & 0x7FFFFFFF
