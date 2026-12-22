#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Focus and window moves (Nightly 2, P1-3 and P1-20), on an installed system
# in the dev VM. Two Alacritty windows run with WAYLAND_DEBUG=1, and a KWin
# script logs every activation (with the window's class and whether it is a
# layer surface of the shell) and every geometry change of the two windows.
#   1. Clicks activate the two windows in turn while the screen is
#      recorded: no geometry change of either window, and no surface of
#      the shell takes the keyboard.
#   2. The first window is dragged by its title bar, then keys are typed:
#      the window is still active, its client got no wl_keyboard.leave
#      after the drag, and it got the key presses.
#   3. The same with both windows almost as large as the screen, so that
#      every frame costs more to draw under llvmpipe.
#   4. A click on the Activity Island's place at the top edge (where a
#      window dragged to the top ends) leaves the keyboard to the window;
#      the Island opened with its shortcut and closed with Escape gives the
#      keyboard back to the window.
# Alacritty binds two wl_keyboard objects: every key is counted on each.
# Writes its logs and the recordings to OUT (default out/test/focus-move).
# Usage: DEVVM_INSTANCE=uefi [DEVVM_VM_DIR=...] tests/vm/test-focus-move.sh [OUT]
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OUT="${1:-${REPO_ROOT}/out/test/focus-move}"
mkdir -p "${OUT}"
WIDTH="${DEVVM_RESOLUTION%x*}"
HEIGHT="${DEVVM_RESOLUTION#*x}"
# Expanded in the guest.
# shellcheck disable=SC2016
SESSION='export XDG_RUNTIME_DIR=/run/user/$(id -u) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus;'
failures=0

expect() {
    local what="$1" got="$2" want="$3"
    if [[ "${got}" == "${want}" ]]; then
        log "ok: ${what}: ${got}"
    else
        log "FAIL: ${what}: got '${got}', expected '${want}'"
        failures=$((failures + 1))
    fi
}

# kwin JS: runs a short KWin script and prints its print() lines.
kwin() {
    local tag="focusmove$RANDOM"
    printf '%s\n' "$1" | "${DEVVM}" ssh "cat > /tmp/${tag}.js"
    "${DEVVM}" ssh "${SESSION}
        since=\$(date '+%Y-%m-%d %H:%M:%S')
        id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/${tag}.js ${tag} | awk '{print \$2}')
        busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run
        sleep 1
        busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s ${tag} >/dev/null
        rm -f /tmp/${tag}.js
        journalctl --user --since \"\${since}\" -o cat --no-pager | sed -n 's/^js: //p'"
}

# The watcher stays loaded for the whole test; its lines start with "watch".
WATCH='
function name(w) {
    return w ? (w.resourceClass + (w.caption ? " \"" + w.caption + "\"" : "") + (w.normalWindow ? "" : " layer=" + w.layer)) : "none";
}
function follow(w) {
    if (w.resourceClass !== "Alacritty")
        return;
    w.frameGeometryChanged.connect(function (old) {
        const g = w.frameGeometry;
        print("watch geometry " + w.caption + " " + old.x + "," + old.y + " " + old.width + "x" + old.height + " -> " + g.x + "," + g.y + " " + g.width + "x" + g.height + (w.move ? " moving" : ""));
    });
    w.interactiveMoveResizeStarted.connect(function () { print("watch move-start " + w.caption); });
    w.interactiveMoveResizeFinished.connect(function () { print("watch move-end " + w.caption); });
}
workspace.windowList().forEach(follow);
workspace.windowAdded.connect(follow);
workspace.windowActivated.connect(function (w) { print("watch active " + name(w)); });
print("watch ready");
'

watch_start() {
    printf '%s\n' "${WATCH}" | "${DEVVM}" ssh "cat > /tmp/focusmove-watch.js"
    "${DEVVM}" ssh "${SESSION}
        id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/focusmove-watch.js focusmovewatch | awk '{print \$2}')
        busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run"
}

watch_stop() {
    "${DEVVM}" ssh "${SESSION} busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s focusmovewatch >/dev/null; rm -f /tmp/focusmove-watch.js" || true
}

# The watcher's lines since the guest time SINCE.
watch_lines() {
    "${DEVVM}" ssh "${SESSION} journalctl --user --since '$1' -o cat --no-pager | sed -n 's/^js: watch //p'"
}

guest_now() {
    "${DEVVM}" ssh "date '+%Y-%m-%d %H:%M:%S'"
}

# Two windows, titled one and two, logging their Wayland traffic.
"${DEVVM}" ssh "pkill -x alacritty || true; rm -f /tmp/focusmove-*.wl"
watch_start
for t in one two; do
    "${DEVVM}" ssh "${SESSION} systemd-run --user --quiet --collect --unit=focusmove-${t} --setenv=WAYLAND_DEBUG=1 sh -c 'exec alacritty --title ${t} 2>/tmp/focusmove-${t}.wl'"
done
sleep 5

# place W X Y WIDTH HEIGHT
place() {
    kwin "for (const c of workspace.windowList()) if (c.resourceClass === 'Alacritty' && c.caption === '$1') c.frameGeometry = {x: $2, y: $3, width: $4, height: $5};" >/dev/null
}
active() {
    kwin "print(workspace.activeWindow ? workspace.activeWindow.resourceClass + ' ' + workspace.activeWindow.caption : 'none');"
}
# Number of lines matching PATTERN in the Wayland log of window T after
# line FROM.
wl_count() {
    "${DEVVM}" ssh "tail -n +$(( $3 + 1 )) /tmp/focusmove-$1.wl | grep -c -E '$2' || true"
}
wl_lines() {
    "${DEVVM}" ssh "wc -l < /tmp/focusmove-$1.wl"
}

# round NAME AX AY BX BY W H
round() {
    local label="$1" ax="$2" ay="$3" bx="$4" by="$5" w="$6" h="$7" since
    place one "${ax}" "${ay}" "${w}" "${h}"
    place two "${bx}" "${by}" "${w}" "${h}"
    sleep 2
    since="$(guest_now)"
    sleep 1
    # 1. Activation by clicks, recorded. A click inside each window's area
    # that the other does not cover.
    "${DEVVM}" record "${OUT}/${label}-activate" 14 &
    local rec=$!
    sleep 1

    for _ in 1 2 3; do
        "${DEVVM}" pointer $((bx + w - 60)) $((by + h - 60)); "${DEVVM}" click; sleep 2
        "${DEVVM}" pointer $((ax + 60)) $((ay + 80)); "${DEVVM}" click; sleep 2
    done
    wait "${rec}" || true
    local lines
    lines="$(watch_lines "${since}")"
    printf '%s\n' "${lines}" > "${OUT}/${label}-activate.watch"
    expect "${label}: no geometry change on activation" "$(grep -c '^geometry' <<<"${lines}" || true)" "0"
    expect "${label}: no shell surface took the keyboard" "$(grep -c '^active .*-shell' <<<"${lines}" || true)" "0"
    expect "${label}: window one active after the clicks" "$(active)" "Alacritty one"

    # 2. Drag window one by its title bar, then type.
    local before
    before="$(wl_lines one)"
    since="$(guest_now)"
    sleep 1
    "${DEVVM}" record "${OUT}/${label}-drag" 8 &
    rec=$!
    sleep 0.5
    "${DEVVM}" drag $((ax + w / 2)) $((ay + 14)) $((ax + w / 2 + 150)) $((ay + 120))
    sleep 1
    local k
    for k in e c h o spc o k; do
        "${DEVVM}" key "${k}"
    done
    "${DEVVM}" key ret
    sleep 2
    wait "${rec}" || true
    lines="$(watch_lines "${since}")"
    printf '%s\n' "${lines}" > "${OUT}/${label}-drag.watch"
    "${DEVVM}" ssh "tail -n +$(( before + 1 )) /tmp/focusmove-one.wl | grep -E 'wl_keyboard|xdg_toplevel[#@][0-9]+\.configure|wl_pointer[#@][0-9]+\.(enter|leave|button)'" > "${OUT}/${label}-drag.wl" || true
    expect "${label}: the drag moved window one" "$(grep -c '^move-end one' <<<"${lines}" || true)" "1"
    expect "${label}: no shell surface took the keyboard during the drag" "$(grep -c '^active .*-shell' <<<"${lines}" || true)" "0"
    expect "${label}: window one still active after the drag" "$(active)" "Alacritty one"
    expect "${label}: window one kept the keyboard (no wl_keyboard.leave)" "$(wl_count one 'wl_keyboard[#@][0-9]+\.leave' "${before}")" "0"
    # Eight presses: e c h o space o k Return, on each of the two keyboards.
    expect "${label}: window one got the keys" "$(wl_count one 'wl_keyboard[#@][0-9]+\.key\(.*, 1\)' "${before}")" "16"
}

# type_reaches LABEL: four keys typed now reach window one.
type_reaches() {
    local before k
    before="$(wl_lines one)"
    for k in e c h o; do
        "${DEVVM}" key "${k}"
    done
    sleep 1
    expect "$1: active window" "$(active)" "Alacritty one"
    expect "$1: window one got the keys" "$(wl_count one 'wl_keyboard[#@][0-9]+\.key\(.*, 1\)' "${before}")" "8"
}

# Normal windows, then two that cover almost the whole screen (the drag
# then starts near the top edge, where the Island and the top bar are).
round small 120 140 760 380 900 520
round large 40 60 140 120 $((WIDTH - 200)) $((HEIGHT - 260))

# 4. The Activity Island.
place one 300 200 900 520
"${DEVVM}" pointer 700 500; "${DEVVM}" click; sleep 1
"${DEVVM}" pointer $((WIDTH / 2)) 2; "${DEVVM}" click; sleep 1
"${DEVVM}" pointer 700 500; sleep 1.5
type_reaches "click on the Island's place"
# Meta+Alt+I (ADR-0498).
"${DEVVM}" key meta_l-alt-i
sleep 1.5
expect "Island opened with its shortcut has the keyboard" "$(active | cut -d' ' -f1)" "${DISTRO_ID}-shell"
"${DEVVM}" key esc
sleep 1
type_reaches "Island opened and closed with Escape"

watch_stop
"${DEVVM}" ssh "systemctl --user stop focusmove-one focusmove-two 2>/dev/null || true"
"${DEVVM}" ssh "cat /tmp/focusmove-one.wl" > "${OUT}/one.wl" || true
"${DEVVM}" ssh "cat /tmp/focusmove-two.wl" > "${OUT}/two.wl" || true

(( failures == 0 )) || die "${failures} focus check(s) failed"
log "focus and window moves: all checks passed"
