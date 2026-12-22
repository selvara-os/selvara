# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Area "corners" of tests/vm/test-n22.sh (sourced): item 2, rounded corners of
# the shell's menus and popups and of the windows. tests/vm/corners/audit.py
# opens each target over a plain light and a plain dark wallpaper with real
# input and counts the wrong pixels outside the rounded shape in the four
# corners (corners.py): every target must show 0, and the title bar's top
# edge outline is one pixel. It runs last because it changes the wallpaper.

corners_checks() {
    local audit="${REPO_ROOT}/tests/vm/corners/audit.py"
    corners_audit() {
        [[ -r "${audit}" ]] || { echo "no ${audit}"; return 1; }
        python3 -I "${audit}" "${DIR}/corners/grid" || return 1
        tail -n 3 "${DIR}/corners/grid/result.txt"
    }
    check corners corners_audit
}

corners_grid() {
    local f
    for f in "${DIR}/corners/grid/"*-"${SCHEME,,}".png; do
        [[ -r "${f}" ]] || continue
        cp "${f}" "${GRID}/${SCHEME,,}-corners-$(basename "${f}" "-${SCHEME,,}.png").png"
    done
}
