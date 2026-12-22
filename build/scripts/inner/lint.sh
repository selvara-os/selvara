#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container. Runs lintian on every .changes in a directory.
# Usage: lint.sh RESULT_DIR
set -euo pipefail

result_dir="${1:?usage: lint.sh RESULT_DIR}"
shopt -s nullglob
changes=("${result_dir}"/*.changes)
(( ${#changes[@]} > 0 )) || { echo "no .changes files in ${result_dir}" >&2; exit 1; }
lintian --fail-on error --info --pedantic "${changes[@]}"
