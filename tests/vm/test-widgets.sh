#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3 Block 3 item 5: the desktop widgets, with real input in a VM.
# A reflink copy of a Nightly 2.2.1 system gets the shell of this branch,
# restarts, and the widgets are added from the desktop's own Add Widget menu
# with the pointer, one kind twice, a setting and a size changed on one
# instance, the session restarted, and all of it looked at again, in the dark,
# the light and the Italian theme.
#
# The menu opens at the pointer and its rows are 30 px tall (device pixels):
# "Add Widget" 21 px under the pointer, the twelve kinds from 50 px, 30 px
# apart (tests/vm/diag-menu.sh photographed it). It opens over the empty right
# side of the desktop, never over a card.
#
# Checks:
#   add-all       every kind of the directive is added and saved
#   resize        one instance keeps its own size (Shift and an arrow key)
#   setting       one instance keeps its own setting (World Clock, seconds)
#   second        Notes twice, each with its own text and its own file
#   persist       after a restart the same widgets, places, sizes and settings
#   themes        the pictures in the dark and the light theme differ
#   italian       the widget menu comes out in Italian
#   memory        what the shell uses with every widget on the desktop
# Usage:
#   W_DIR=/scratch W_BASE=/base W_DEBS=/debs tests/vm/test-widgets.sh
# shellcheck disable=SC2016,SC2317
set -uo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${W_DIR:?W_DIR: the scratch folder}"
BASE_DIR="${W_BASE:?W_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${W_DEBS:?W_DEBS: a folder with the built packages}"
LOG="${DIR}/log"
SHOTS="${LOG}/shots"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${DEVVM_SH:-${MAIN_ROOT}/../selvara-worktrees/n3-og/build/devvm/devvm.sh}"
OWN="${DISTRO_ID}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
compgen -G "${DEBS}/${OWN}-shell_*.deb" >/dev/null || die "W_DEBS: no ${OWN}-shell_*.deb"
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}" "${SHOTS}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
START="$(date +%s)"

vm() { timeout "${VM_TIMEOUT:-900}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" key shift >/dev/null 2>&1; sleep 0.4; "${DEVVM}" screenshot "${SHOTS}/$1.png" >/dev/null 2>&1 || true; }
config() { vm "sed -n '/^\[Widgets\]/,\$p' \$HOME/.config/${OWN}-shellrc"; }

results=()
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${name}")
        printf 'PASS %s\n' "${name}"
    else
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 14
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
    fi
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap '"${DEVVM}" stop >/dev/null 2>&1' EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() { for _ in $(seq 60); do vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }

if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
wait_ssh || die "no SSH"
wait_session || die "no session"

vm "mkdir -p /tmp/wdebs"
for deb in "${DEBS}"/*.deb; do
    "${DEVVM}" ssh "cat > /tmp/wdebs/$(basename "${deb}")" < "${deb}"
done
vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/wdebs/*.deb" > "${LOG}/install.txt" 2>&1 || {
    tail -n 20 "${LOG}/install.txt"; die "the built shell did not install"
}
vm "dpkg-query -W ${OWN}-shell" | tee "${LOG}/installed.txt"
# The Welcome is not under test and comes back whenever the shell restarts on this
# base: its program is replaced by a no-op (dpkg-divert), for this VM copy only.
vm "sudo dpkg-divert --local --rename --divert /usr/bin/${OWN}-welcome.real --add /usr/bin/${OWN}-welcome >/dev/null 2>&1; printf '#!/bin/sh\nexit 0\n' | sudo tee /usr/bin/${OWN}-welcome >/dev/null; sudo chmod 755 /usr/bin/${OWN}-welcome"

REBOOT() {
    vm "sudo systemctl reboot" >/dev/null 2>&1
    sleep 25
    wait_ssh && wait_session || return 1
    sleep 50
    "${DEVVM}" ssh "cat > /tmp/widget-press.py" < "${HERE}/widget-press.py"
    sed "s/@DISTRO_ID@/${OWN}/g" "${HERE}/widget-geometry.py" | "${DEVVM}" ssh "cat > /tmp/widget-geometry.py"
    vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    sleep 2
    # Whatever the session opened by itself is closed: the desktop is the stage.
    # On a fresh install of a new build that is the Welcome "what is new" window.
    vm "pkill -f /usr/bin/${OWN}-settings; pkill -x ${OWN}-welcome" >/dev/null 2>&1
    sleep 3
    return 0
}
REBOOT || die "the session did not come back"
shot 01-session

click_at() { "${DEVVM}" pointer "$1" "$2" >/dev/null 2>&1; sleep 0.6; "${DEVVM}" click "${3:-left}" >/dev/null 2>&1; sleep 1.5; }
key() { "${DEVVM}" key "$1" >/dev/null 2>&1; sleep 0.4; }
# The cards' places, worked out from the saved layout (the cards are not in
# the accessibility tree: their labels exist, AT-SPI shows nothing under the
# Desktop pane — an open finding, see the summary).
rects() { session "python3 -I /tmp/widget-geometry.py" > "${LOG}/rects.txt" 2>&1; }
press() { session "python3 -I /tmp/widget-press.py '$1' ${2:-12}"; }
# The x y of the centre of the nth card of a kind: rect_of KIND [N]
rect_of() {
    local kind="$1" nth="${2:-1}"
    awk -F'\t' -v k="${kind}" -v n="${nth}" '$1 == k {c++; if (c == n) {print $7, $8; exit}}' "${LOG}/rects.txt"
}
# Out of the cards' way: the menu opens here, the rows follow under it.
MENU_X=1600
MENU_Y=150
add_at() { # add_at KIND_INDEX
    click_at "${MENU_X}" "${MENU_Y}" right || return 1
    sleep 1
    click_at "$((MENU_X + 60))" "$((MENU_Y + 22))" left || return 1
    sleep 1
    click_at "$((MENU_X + 60))" "$((MENU_Y + 62 + 30 * $1))" left || return 1
    sleep 2
}
# the kinds in the order of the menu
I_WORLDCLOCK=0 I_CALENDAR=1 I_TIMER=2 I_STOPWATCH=3 I_SYSTEM=4 I_BATTERIES=5
I_DISK=6 I_PHOTOS=7 I_CALCULATOR=8 I_MUSIC=9 I_NOTES=10

# --- the widgets, from the desktop's own menu --------------------------
add_all() {
    local i name at
    add_at "${I_WORLDCLOCK}" || { echo "World Clock"; return 1; }
    shot 02-worldclock
    # Its own size, while nothing stands beside it: three cells wider.
    rects
    at="$(rect_of worldclock 1)"
    [[ -n "${at}" ]] || { echo "no World Clock card to resize"; return 1; }
    click_at ${at} left
    sleep 1
    key shift-right; key shift-right; key shift-right
    sleep 2
    shot 04-worldclock-resized
    # Its own setting, from its own menu: the menu opens at the pointer, its
    # second row is "Show Seconds" (the first is "Add City").
    local attempt
    for attempt in 1 2 3; do
        rects
        at="$(rect_of worldclock 1)"
        [[ -n "${at}" ]] || { echo "no World Clock card"; return 1; }
        click_at ${at} right
        sleep 1
        click_at "$(( ${at% *} + 40 ))" "$(( ${at#* } + 53 ))" left
        sleep 2
        config > "${LOG}/setting-try.txt"
        grep -q '"seconds":"1"' "${LOG}/setting-try.txt" && break
        echo "  the setting is not saved yet (attempt ${attempt})"
        key esc
        sleep 1
    done
    shot 03-worldclock-seconds
    for i in "${I_CALENDAR}:Calendar" "${I_TIMER}:Timer" "${I_STOPWATCH}:Stopwatch" \
             "${I_SYSTEM}:System Monitor" "${I_BATTERIES}:Batteries" "${I_DISK}:Disk Space" \
             "${I_PHOTOS}:Photos" "${I_CALCULATOR}:Calculator" "${I_MUSIC}:Music"; do
        name="${i#*:}"
        local before after
        before="$(config | grep -o '"type":' | wc -l)"
        add_at "${i%%:*}" || { echo "could not add ${name}"; return 1; }
        sleep 1
        after="$(config | grep -o '"type":' | wc -l)"
        if [[ "${after}" -le "${before}" ]]; then
            echo "  ${name} did not land, trying once more"
            add_at "${i%%:*}" || { echo "could not add ${name}"; return 1; }
            sleep 1
        fi
        shot "05-added-${name}"
    done
    local notes_before notes_after
    notes_before="$(config | grep -o '"type":"notes"' | wc -l)"
    add_at "${I_NOTES}" || { echo "first Notes"; return 1; }
    add_at "${I_NOTES}" || { echo "second Notes"; return 1; }
    sleep 1
    notes_after="$(config | grep -o '"type":"notes"' | wc -l)"
    if [[ "${notes_after}" -lt $((notes_before + 2)) ]]; then
        echo "  the two Notes did not both land (${notes_after}), adding again"
        add_at "${I_NOTES}" || true
        sleep 1
    fi
    sleep 2
    config > "${LOG}/config-after-add.txt"
    for name in worldclock calendar timer stopwatch system batteries disk photos calculator music notes; do
        grep -q "\"type\":\"${name}\"" "${LOG}/config-after-add.txt" || { echo "missing ${name}"; return 1; }
    done
    [[ "$(grep -o '"id":"notes' "${LOG}/config-after-add.txt" | wc -l)" -eq 2 ]] || { echo "not two Notes"; return 1; }
    sleep 2
    shot 06-all
    # Are the cards in the accessibility tree, and do they appear once the
    # keyboard is on them? (Their labels exist in the code; this records what
    # a screen reader would see.)
    session "python3 -I /tmp/widget-press.py --dump" > "${LOG}/a11y-before-focus.txt" 2>&1
    key Tab; key Tab; key Tab
    sleep 1
    session "python3 -I /tmp/widget-press.py --dump" > "${LOG}/a11y-after-focus.txt" 2>&1
}

# --- its own size, before its neighbours box it in ---------------------
resize() {
    config > "${LOG}/size.txt"
    shot 04b-worldclock-size
    local columns
    columns="$(grep -o '"columns":[0-9]*' "${LOG}/size.txt" | head -n 1 | cut -d: -f2)"
    echo "the World Clock is ${columns} cells wide (5 when it was added)"
    [[ "${columns:-0}" -gt 5 ]]
}

# --- its own setting ---------------------------------------------------
setting() {
    config > "${LOG}/setting.txt"
    grep -q '"seconds":"1"' "${LOG}/setting.txt"
}

# --- the same kind twice, each with its own note ----------------------
second_notes() {
    local at
    config > "${LOG}/config-notes.txt"
    grep -o '"id":"notes[^"]*"' "${LOG}/config-notes.txt" | sort -u > "${LOG}/notes-ids.txt"
    [[ "$(grep -c . "${LOG}/notes-ids.txt")" -eq 2 ]] || { echo "not two notes widgets"; return 1; }
    rects
    at="$(rect_of notes 1)"
    [[ -n "${at}" ]] || { echo "no first Notes card"; return 1; }
    click_at ${at} left
    sleep 1
    key n; key o; key t; key e
    sleep 3
    at="$(rect_of notes 2)"
    [[ -n "${at}" ]] || { echo "no second Notes card"; return 1; }
    click_at ${at} left
    sleep 1
    key a; key l; key t; key r; key o
    sleep 3
    shot 07-two-notes
    vm "ls \$HOME/.local/share/${OWN}/widgets/notes/" | tee "${LOG}/note-files.txt"
    vm "cat \$HOME/.local/share/${OWN}/widgets/notes/*.txt" | tee "${LOG}/note-texts.txt"
    [[ "$(grep -c . "${LOG}/note-files.txt")" -eq 2 ]] || { echo "not two note files"; return 1; }
    grep -q "note" "${LOG}/note-texts.txt" || { echo "the first note holds nothing"; return 1; }
    grep -q "altro" "${LOG}/note-texts.txt" || { echo "the second note holds nothing"; return 1; }
}

# --- restart, and everything is where it was ---------------------------
persist() {
    config > "${LOG}/config-before.txt"
    shot 08-before-restart
    REBOOT || return 1
    sleep 5
    shot 09-after-restart
    config > "${LOG}/config-after.txt"
    diff "${LOG}/config-before.txt" "${LOG}/config-after.txt" || { echo "the widgets changed"; return 1; }
    grep -q '"seconds":"1"' "${LOG}/config-after.txt"
    [[ "$(grep -o '"type":' "${LOG}/config-after.txt" | wc -l)" -ge 12 ]]
}

themes() {
    session "plasma-apply-colorscheme ${DISTRO_NAME}Light" >/dev/null 2>&1
    sleep 8
    shot 10-light
    session "plasma-apply-colorscheme ${DISTRO_NAME}Dark" >/dev/null 2>&1
    sleep 8
    shot 11-dark
    ! cmp -s "${SHOTS}/10-light.png" "${SHOTS}/11-dark.png"
}

# --- the same widgets in Italian --------------------------------------
italian() {
    session "systemctl --user set-environment LANGUAGE=it LC_ALL=it_IT.UTF-8 LANG=it_IT.UTF-8" >/dev/null 2>&1
    vm "systemctl --user restart ${OWN}-shell" >/dev/null 2>&1
    sleep 10
    shot 12-italian-desktop
    click_at "${MENU_X}" "${MENU_Y}" right
    sleep 2
    shot 13-italian-menu
    # The kinds' own names are the proof that the catalogue carries the
    # widgets, not only the menu title: open the group and read them.
    press "Aggiungi widget" 5 || true
    sleep 2
    shot 14-italian-kinds
    session "python3 -I /tmp/widget-press.py --dump" > "${LOG}/italian-tree.txt" 2>&1
    grep -q "Aggiungi widget" "${LOG}/italian-tree.txt" || { echo "the menu title is not Italian"; return 1; }
    grep -q "Orologio mondiale" "${LOG}/italian-tree.txt" || { echo "the widget names are not Italian (the catalogue is missing them)"; return 1; }
}

memory() {
    local rss
    rss="$(vm "ps -o rss= -C ${OWN}-shell" | awk '{print $1}')"
    echo "the shell uses ${rss} kB with every widget on the desktop" | tee "${LOG}/memory.txt"
    [[ "${rss:-0}" -gt 0 ]]
}

check add-all add_all
check resize resize
check setting setting
check second-notes second_notes
check persist persist
check themes themes
check italian italian
check memory memory
finish
