#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Shows that test-battery-care.sh can fail: each deliberate break of the
# helper below must make it fail, and the unbroken helper must pass.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER="${HERE}/../../packages/distro-base/battery-care/battery-care"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

"${HERE}/test-battery-care.sh" "${HELPER}" >/dev/null || { echo "the unbroken helper fails"; exit 1; }
echo "unbroken: passes"

declare -A BREAKS=(
    ["start level written after a lowered end"]='s/"\${new_end}" -lt "\${cur_end}"/"${new_end}" -gt "${cur_end}"/'
    ["off leaves the firmware start level out"]='s/new_start="\$(state_get "orig\.\${name}\.start")"/new_start=""/'
    ["off keeps the remembered choice"]='s/^        rm -f "\${STATE}"$/        :/'
    ["apply writes although nothing was chosen"]='s/\[\[ "\${limit}" == "off" \]\] \&\& exit 0/:/'
    ["a fixed-value driver offers every choice"]='s/^FIXED_DRIVERS=(.*)$/FIXED_DRIVERS=(none_such)/'
    ["Custom mode is not selected"]='s/mode="Custom"/mode=""/'
    ["a mouse battery counts"]='s/\&\& continue$/\&\& :/'
)
status=0
for name in "${!BREAKS[@]}"; do
    sed -e "${BREAKS[${name}]}" "${HELPER}" >"${WORK}/broken"
    if cmp -s "${HELPER}" "${WORK}/broken"; then
        echo "NOT APPLIED: ${name}"
        status=1
        continue
    fi
    chmod +x "${WORK}/broken"
    if "${HERE}/test-battery-care.sh" "${WORK}/broken" >"${WORK}/log" 2>&1; then
        echo "NOT CAUGHT: ${name}"
        status=1
    else
        echo "caught: ${name} ($(grep -c '^FAIL' "${WORK}/log") failing checks)"
    fi
done
exit "${status}"
