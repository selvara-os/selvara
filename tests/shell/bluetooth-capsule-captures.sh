#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The pictures of Bluetooth in the taskbar's status capsule (ADR-0947): the
# four positions of the taskbar, English and Italian, dark; the bottom and
# the left bar also in the light theme. One private session each
# (bluetooth-capsule-shots.sh), then a close-up of the bar's end, three
# times larger, from every full-screen picture.
#
# Usage: bluetooth-capsule-captures.sh [OUT]
# OUT defaults to out/screens/bluetooth-capsule. Environment: DEB, as for
# bluetooth-capsule-shots.sh; ONLY (names such as "right-en-dark") to run some.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
out="${1:-${here}/../../out/screens/bluetooth-capsule}"
mkdir -p "${out}"
out="$(cd "${out}" && pwd)"

# A copy of the package, so that a rebuild that replaces the file does not
# stop the run half way.
source_deb="${DEB:-$(find "${here}/../../out/packages/distro-shell" -maxdepth 1 -name 'selvara-shell_*.deb' | sort | tail -n 1)}"
[[ -r "${source_deb}" ]] || { echo "no shell package: set DEB" >&2; exit 1; }
# (One fixed file, overwritten by each run.)
cp -f -- "${source_deb}" "${out}/shell-under-test.deb"
export DEB="${out}/shell-under-test.deb"

# The bar's end, where the status group is: x, y, width, height of the
# close-up for each position (the screen is 1366 x 768).
declare -A crop=(
    [bottom]="560x130+806+638"
    [top]="560x130+806+0"
    [left]="150x420+0+348"
    [right]="150x420+1216+348"
)

shoot() {
    local position="$1" language="$2" theme="$3" name
    name="${position}-${language}-${theme}"
    echo "== ${name}"
    POSITION="${position}" LANGUAGE_CODE="${language}" THEME="${theme}" \
        "${here}/bluetooth-capsule-shots.sh" "${out}" "${name}" | tail -n 1
    local shot
    for shot in "${out}/${name}"-*.png; do
        case "${shot}" in
            *-close.png) continue ;;
        esac
        magick "${shot}" -crop "${crop[${position}]}" +repage -filter Lanczos -resize 300% "${shot%.png}-close.png"
    done
}

# ONLY="right-en-dark bottom-en-light" runs just those.
wanted() {
    [[ -z "${ONLY:-}" || " ${ONLY} " == *" $1-$2-$3 "* ]]
}
for position in bottom top left right; do
    for language in en it; do
        if wanted "${position}" "${language}" dark; then shoot "${position}" "${language}" dark; fi
    done
done
for position in bottom left; do
    if wanted "${position}" en light; then shoot "${position}" en light; fi
done
echo "pictures in ${out}"
