# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Area "menus" of tests/vm/test-n22.sh (sourced): item 1, the top bar's
# application, Window and Help menus drawn with the shell's own menu rows
# (steps of combined-checks.md of wip/n22-menus). Files is the application.
#   menus-open      the application name in the top bar opens a menu with rows
#   menus-next      Right moves to the next title, still one menu
#   menus-escape    Escape closes it
#   menus-window    the Window menu opens with rows
#   menus-help      the Help menu opens with a search field
#   menus-minimal   at the Minimal animation level the menu opens in fewer
#                   frames than at Full (60 fps recording)
# The corner shape of these menus is checked by the corners area.

menu_rows() { names | grep -cE '^menu item'; }
bar_button() { # bar_button PREFIX: the exact name of the first top bar button that starts with PREFIX
    names | awk -F'\t' -v p="$1" '$1 ~ /button/ && index($2, p) == 1 {print $2; exit}'
}
open_bar_menu() { # open_bar_menu PREFIX
    local name
    name="$(bar_button "$1")"
    [[ -n "${name}" ]] || { echo "no top bar button starting with '$1'"; names | head -40; return 1; }
    session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' '${name}' 10" || return 1
    sleep 1.5
}
menus_files_up() {
    unit_start n22-menus-files "dolphin /home/${ISOTEST_USER}"
    sleep 12
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'dolphin') workspace.activeWindow = c;" > /dev/null
    sleep 2
}
menus_files_down() {
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'dolphin') c.closeWindow();" > /dev/null
    unit_stop n22-menus-files
    sleep 2
}

menus_open() {
    open_bar_menu "Application menu of" || return 1
    shot menus-open
    local n
    n="$(menu_rows)"
    echo "menu rows: ${n}"
    ((n > 3))
}
menus_next() {
    names | sort > "${LOG}/menus-before-right.txt"
    "${DEVVM}" key right
    sleep 1.2
    shot menus-next
    names | sort > "${LOG}/menus-after-right.txt"
    ! cmp -s "${LOG}/menus-before-right.txt" "${LOG}/menus-after-right.txt" || { echo "Right changed nothing"; return 1; }
    [[ "$(menu_rows)" -gt 0 ]]
}
menus_escape() {
    "${DEVVM}" key esc
    sleep 1.2
    [[ "$(menu_rows)" == 0 ]]
}
menus_window() {
    open_bar_menu "Window" || return 1
    shot menus-window
    local n
    n="$(menu_rows)"
    echo "menu rows: ${n}"
    "${DEVVM}" key esc
    sleep 1
    ((n > 0))
}
menus_help() {
    open_bar_menu "Help" || return 1
    shot menus-help
    names > "${LOG}/menus-help-names.txt"
    "${DEVVM}" key esc
    sleep 1
    grep -qiE '^(text|entry|search|password text)' "${LOG}/menus-help-names.txt"
}
menus_minimal() {
    record_start menu-full 4
    open_bar_menu "Application menu of" || { record_stop; return 1; }
    record_stop
    "${DEVVM}" key esc
    sleep 1
    vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key AnimationLevel Minimal"
    sleep 3
    record_start menu-minimal 4
    open_bar_menu "Application menu of" || { record_stop; return 1; }
    record_stop
    "${DEVVM}" key esc
    vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key AnimationLevel --delete"
    sleep 2
    python3 -I - "${LOG}/rec-menu-full" "${LOG}/rec-menu-minimal" <<'PY'
import sys
import numpy as np

def frames(name):
    a = np.load(name + ".npy", mmap_mode="r")
    t = np.loadtxt(name + ".times")
    a = a[:len(t)]
    t = t - t[0]
    return sum(1 for i in range(1, len(a)) if t[i] > 1.0 and float(np.abs(a[i].astype(np.int16) - a[i - 1].astype(np.int16)).mean()) > 0.15)

full, minimal = frames(sys.argv[1]), frames(sys.argv[2])
print("frames that changed: Full %d, Minimal %d" % (full, minimal))
sys.exit(0 if minimal < full else 1)
PY
}

menus_checks() {
    push_helpers
    menus_files_up
    check menus-open menus_open
    check menus-next menus_next
    check menus-escape menus_escape
    check menus-window menus_window
    check menus-help menus_help
    check menus-minimal menus_minimal
    menus_files_down
}

menus_grid() {
    menus_files_up
    open_bar_menu "Application menu of" > /dev/null 2>&1
    grid_shot menus app
    "${DEVVM}" key esc
    sleep 1
    open_bar_menu "Window" > /dev/null 2>&1
    grid_shot menus window
    "${DEVVM}" key esc
    sleep 1
    menus_files_down
}
