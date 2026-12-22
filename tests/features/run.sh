#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks that the Welcome app and the installer slideshow really build each
# available page and slide from the feature list (ADR-0425): builds nothing, but
# needs the packages of out/packages and a system image (see shots.sh).
#
# Usage: run.sh [MANIFEST]
#   MANIFEST  a feature list to check instead of the one in the repository
#             (the programs still show the installed one: a list with a
#             feature they do not build fails the check)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 -I "${HERE}/test-readiness.py"
# shellcheck source=build/scripts/lib.sh
. "${HERE}/../../build/scripts/lib.sh"

WORK="${OUT_DIR}/features-check"
install -d "${WORK}"
"${HERE}/shots.sh" pages > "${WORK}/welcome-pages.txt" 2>/dev/null
"${HERE}/shots.sh" slide-ids > "${WORK}/slide-ids.txt" 2>/dev/null
args=(--welcome-pages "${WORK}/welcome-pages.txt" --slide-ids "${WORK}/slide-ids.txt")
[[ -n "${1:-}" ]] && args+=(--manifest "$1")
python3 -I "${HERE}/check-features.py" "${args[@]}"
