#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container. Shellchecks every shell script in the repository.
set -euo pipefail

cd /src
mapfile -t scripts < <(
    find . \( -path ./out -o -path ./.git \) -prune -o -type f -print0 \
        | xargs -0 grep -lIE '^#!(/usr/bin/env bash|/bin/bash|/bin/sh)' \
        | sort
)
mapfile -t -O "${#scripts[@]}" scripts < <(find . \( -path ./out -o -path ./.git \) -prune -o -type f -name "*.sh" -print | sort)
mapfile -t scripts < <(printf '%s\n' "${scripts[@]}" | sort -u)
printf 'shellcheck %d files\n' "${#scripts[@]}"
shellcheck --external-sources --severity=style "${scripts[@]}"
