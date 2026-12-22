#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Shows that the unit tests of Settings > Battery can fail: a copy of the
# rendered tree gets three deliberate breaks, and test-settings-unit.sh must
# report each of the three test programs as failed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BROKEN="${ROOT}/out/build/src/distro-settings-broken"
rm -rf "${BROKEN}"
cp -a "${ROOT}/out/build/src/distro-settings" "${BROKEN}"

break_with() {
    local file="${BROKEN}/battery/$1" expression="$2"
    sed -i -e "${expression}" "${file}"
    cmp -s "${file}" "${ROOT}/out/build/src/distro-settings/battery/$1" && { echo "NOT APPLIED: $1"; exit 1; }
    return 0
}
# 80 % is "Fair" instead of "Good".
break_with batteryhealth.cpp 's/percent >= 80/percent >= 85/'
# A helper that offers nothing is still "supported".
break_with chargelimit.cpp 's/if (probe.supported \&\& probe.choices.isEmpty())/if (false)/'
# An app opened before today counts all its time.
break_with energytoday.cpp 's/counted \*= double(todayMicroseconds) \/ double(age);/counted *= 1.0;/'

if UNIT_SOURCE=distro-settings-broken "${ROOT}/tests/battery/test-settings-unit.sh" >"${BROKEN}.log" 2>&1; then
    echo "NOT CAUGHT: the broken tree passes"
    exit 1
fi
grep -E "FAILED|^FAIL|Actual|Expected" "${BROKEN}.log" | head -20
