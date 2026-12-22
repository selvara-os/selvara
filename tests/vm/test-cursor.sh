#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The cursor finder of tests/vm/cursor.py, on pictures made here: it is what
# tells a test where the pointer really landed when a session's scale makes
# the absolute pointer land somewhere other than asked (found the hard way
# while checking the Trash's drag and drop). Needs no VM and no network.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 -I "${here}/cursor.py" --selftest
