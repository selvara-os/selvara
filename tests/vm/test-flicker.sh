#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Flicker of Spotlight and the Activity Island (Nightly 2 tester report), on
# an installed system in the dev VM. Three application windows cover the
# screen; the screen is recorded at up to 60 frames a second (QMP
# screendumps on the observer monitor, devvm.sh record) while
#   1. Spotlight opens and closes 20 times (Meta+Space, Escape),
#   2. the Island's panel opens and closes 20 times (two clicks on it),
#   3. the Island shows 20 on-screen displays (org.kde.osdService),
#   4. a media player appears and goes away 10 times (MPRIS).
# flicker-analyse.py counts the frames where the surface went missing and
# came back. A KWin script logs every stacking change in which a normal
# window ends up above a shell surface of the overlay layer.
# Pass: zero drops and zero stacking faults.
# Usage: DEVVM_INSTANCE=uefi DEVVM_VM_DIR=... tests/vm/test-flicker.sh OUT
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
ANALYSE="${REPO_ROOT}/tests/vm/flicker-analyse.py"
OUT="${1:?usage: test-flicker.sh OUT}"
mkdir -p "${OUT}"
# Expanded in the guest.
# shellcheck disable=SC2016
SESSION='export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus;'
SHELL_BIN="${DISTRO_ID}-shell"
failures=0

# The watcher: a stacking fault is a normal window above a shell surface
# of the overlay layer (KWin's layer 9, OverlayLayer in KWin 6.3.6).
WATCH="
function faults() {
    const order = workspace.stackingOrder;
    let highestNormal = -1;
    for (let i = 0; i < order.length; ++i)
        if (order[i].normalWindow && !order[i].minimized && !order[i].deleted)
            highestNormal = i;
    const out = [];
    for (let i = 0; i < order.length; ++i) {
        const w = order[i];
        if (w.resourceClass === '${SHELL_BIN}' && w.layer === 9 && i < highestNormal)
            out.push(w.caption + '@' + i + '<' + highestNormal);
    }
    return out;
}
workspace.stackingOrderChanged.connect(function () {
    const f = faults();
    if (f.length > 0)
        print('flickerwatch fault ' + f.join(' '));
});
print('flickerwatch ready');
"

watch_start() {
    printf '%s\n' "${WATCH}" | "${DEVVM}" ssh "cat > /tmp/flicker-watch.js"
    "${DEVVM}" ssh "${SESSION}
        busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s flickerwatch >/dev/null 2>&1 || true
        id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/flicker-watch.js flickerwatch | awk '{print \$2}')
        busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run"
}

watch_stop() {
    "${DEVVM}" ssh "${SESSION} busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s flickerwatch >/dev/null 2>&1; rm -f /tmp/flicker-watch.js" || true
}

kwin() {
    local tag="flicker$RANDOM"
    printf '%s\n' "$1" | "${DEVVM}" ssh "cat > /tmp/${tag}.js"
    "${DEVVM}" ssh "${SESSION}
        id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/${tag}.js ${tag} | awk '{print \$2}')
        busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run
        sleep 1
        busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s ${tag} >/dev/null
        rm -f /tmp/${tag}.js"
}

# analyse NAME X0 Y0 X1 Y1: counts the drops in the recording NAME.
analyse() {
    local name="$1" result drops
    result="$(python3 -I "${ANALYSE}" "${OUT}/${name}" "$2" "$3" "$4" "$5")" || true
    printf '%s\n' "${result}" > "${OUT}/${name}.drops"
    drops="$(sed -n 's/^drops \([0-9]*\).*/\1/p' <<<"${result}")"
    log "${name}: $(head -1 <<<"${result}"); drops ${drops:-?}"
    if [[ "${drops:-x}" != 0 ]]; then
        failures=$((failures + 1))
    fi
}

# Three windows that cover the screen behind Spotlight and the Island.
"${DEVVM}" ssh "${SESSION} pkill -x alacritty || true
    systemd-run --user --quiet --collect dolphin
    systemd-run --user --quiet --collect ${DISTRO_ID}-text-editor
    systemd-run --user --quiet --collect alacritty --title flicker"
sleep 8
kwin "
let i = 0;
for (const c of workspace.windowList()) {
    if (!c.normalWindow) continue;
    c.frameGeometry = {x: 40 + i * 220, y: 50 + i * 60, width: 1300, height: 820};
    ++i;
}"
sleep 2
"${DEVVM}" pointer 960 900
"${DEVVM}" click
sleep 1
since="$("${DEVVM}" ssh "date '+%Y-%m-%d %H:%M:%S'")"
watch_start
"${DEVVM}" screenshot "${OUT}/windows.png"

# 1. Spotlight: the search bar, centred, 20 % down the screen, 760 by 60.
"${DEVVM}" record "${OUT}/spotlight" 48 &
rec=$!
sleep 2
for _ in $(seq 20); do
    "${DEVVM}" key meta_l-spc
    sleep 1.0
    "${DEVVM}" key esc
    sleep 1.1
done
wait "${rec}" || true
analyse spotlight 620 222 1300 270

# 2. The Island's panel: a click on the notch opens it with the keyboard,
# a second click closes it. The panel's content sits under the notch.
for half in 1 2; do
    "${DEVVM}" record "${OUT}/island-panel-${half}" 40 &
    rec=$!
    sleep 2
    for _ in $(seq 10); do
        "${DEVVM}" pointer 960 6
        sleep 0.4
        "${DEVVM}" click
        sleep 1.4
        "${DEVVM}" pointer 960 12
        "${DEVVM}" click
        sleep 0.3
        "${DEVVM}" pointer 960 900
        sleep 1.4
    done
    wait "${rec}" || true
    analyse "island-panel-${half}" 720 60 1200 200
done

# 3. On-screen displays in the Island.
"${DEVVM}" record "${OUT}/island-osd" 50 &
rec=$!
sleep 2
for n in $(seq 20); do
    "${DEVVM}" ssh "${SESSION} busctl --user call org.kde.plasmashell /org/kde/osdService org.kde.osdService volumeChanged i $((n * 5)) >/dev/null"
    sleep 2.2
done
wait "${rec}" || true
analyse island-osd 830 4 1090 28

# 4. A media player in the Island.
"${DEVVM}" ssh "cat > /tmp/fake-mpris-player.py" < "${REPO_ROOT}/build/devvm/fixtures/fake-mpris-player.py"
"${DEVVM}" record "${OUT}/island-media" 50 &
rec=$!
sleep 2
for _ in $(seq 10); do
    "${DEVVM}" ssh "${SESSION} systemd-run --user --quiet --collect --unit=flicker-player python3 /tmp/fake-mpris-player.py"
    sleep 2.4
    "${DEVVM}" ssh "${SESSION} systemctl --user stop flicker-player >/dev/null 2>&1 || true"
    sleep 2.2
done
wait "${rec}" || true
analyse island-media 830 4 1090 28

watch_stop
"${DEVVM}" ssh "${SESSION} journalctl --user --since '${since}' -o cat --no-pager | sed -n 's/^js: flickerwatch //p'" > "${OUT}/stacking.log" || true
"${DEVVM}" ssh "${SESSION} journalctl --user --since '${since}' -o cat --no-pager -u ${DISTRO_ID}-shell" > "${OUT}/shell.log" || true
faults="$(grep -c '^fault' "${OUT}/stacking.log" || true)"
log "stacking faults (normal window above an overlay shell surface): ${faults}"
if [[ "${faults}" != 0 ]]; then
    failures=$((failures + 1))
fi
if (( failures > 0 )); then
    log "FAIL: ${failures} checks failed (evidence in ${OUT})"
    exit 1
fi
log "PASS: no drops, no stacking faults (evidence in ${OUT})"
