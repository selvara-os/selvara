#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Battery care (ADR-0484 to ADR-0486): the unit tests of Settings > Battery
# (health wording, the helper's answer, the app list), run in the build
# container with the real helper script on fake /sys trees, which the package
# build cannot do: it does not see the base package's files.
#
# Usage: tests/battery/test-settings-unit.sh
# Needs the rendered tree out/build/src/distro-settings (build-packages.sh
# build distro-settings renders it) and the build container image.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NAME="${UNIT_SOURCE:-distro-settings}"
SOURCE="${ROOT}/out/build/src/${NAME}"
[[ -d "${SOURCE}" ]] || { echo "render distro-settings first: build/scripts/build-packages.sh build distro-settings" >&2; exit 1; }

HELPER_DIR="${ROOT}/out/build/battery-helper"
install -d "${HELPER_DIR}"
sed -e 's/@DISTRO_ID@/selvara/g' -e 's/@DISTRO_MAINTAINER@/Selvara/g' \
    "${ROOT}/packages/distro-base/battery-care/battery-care" >"${HELPER_DIR}/battery-care"
chmod +x "${HELPER_DIR}/battery-care"

"${ROOT}/build/scripts/container.sh" run bash -c '
set -euo pipefail
work="$(mktemp -d)"
cp -a /src/out/build/src/'"${NAME}"' "${work}/src"
cd "${work}/src"
apt-get update -q >/dev/null
apt-get build-dep -y --no-install-recommends ./ >/dev/null
cmake -S . -B "${work}/build" -DBUILD_TESTING=ON -Wno-dev >/dev/null 2>&1
cmake --build "${work}/build" --target battery-batteryhealth battery-chargelimit battery-energytoday -j4 >/dev/null
export BATTERY_CARE_HELPER=/src/out/build/battery-helper/battery-care
export QT_QPA_PLATFORM=offscreen
status=0
for test in battery-batteryhealth battery-chargelimit battery-energytoday; do
    if out="$("${work}/build/bin/${test}" -v1 2>&1)"; then
        echo "${test}: $(grep -E "^Totals" <<<"${out}")"
        grep -E "^SKIP" <<<"${out}" || true
    else
        echo "${test}: FAILED"
        echo "${out}" | tail -25
        status=1
    fi
done
exit "${status}"
'
