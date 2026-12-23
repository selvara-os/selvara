#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Started by KWin (run.sh): the test itself, with its output kept.
set -euo pipefail
export QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME=kde
python3 -I "$(dirname "${BASH_SOURCE[0]}")/session.py" "$@" > "$1/session.log" 2>&1
