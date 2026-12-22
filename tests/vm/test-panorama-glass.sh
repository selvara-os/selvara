#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The glass of the bar stays identical while Panorama opens, is open and
# closes. Runs against a running dev VM (build/devvm/devvm.sh start) with a
# session open, the packages under test installed, a login after that
# installation (KWin keeps the Panorama it loaded) and no full-screen
# window. The bar's area is recorded inside the guest through KWin
# (glass-capture.py: a frame every few tens of milliseconds, on virgl too)
# while Meta+W opens Panorama and Escape closes it; every frame, before,
# during and right after, is compared with the first one
# (panorama-glass-compare.py). It must fail with the Panorama of Nightly 3,
# which fades the bar out.
#
# What it can tell: with software rendering KWin loads no blur and the shell
# draws opaque glass, so the check sees a bar that fades, vanishes, moves or
# changes colour, but not a missing blur. With DEVVM_GPU=virgl and KWin's blur
# loaded (the script says which) it also compares KWin's blur with the one
# Panorama draws; choose a wallpaper with fine detail behind the bar, or a
# missing blur cannot be told from a present one. A frame or two that KWin
# shows between two captures is not seen.
#
# Usage: tests/vm/test-panorama-glass.sh
#   PANORAMA_GLASS_LAYOUT  taskbar (default: floating, default size) or topbar
#   PANORAMA_GLASS_RECT    "X Y WIDTH HEIGHT", instead of the layout's area
#   PANORAMA_GLASS_SCREEN  the VM's resolution (default DEVVM_MODE or 1280x800)
#   PANORAMA_GLASS_LIMIT   share of the bar a frame may differ by (default 0.03)
# Recordings and pictures go to out/test/panorama-glass/.
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
WORK="${OUT_DIR}/test/panorama-glass"
EFFECT="${DISTRO_ID}_panorama"
SCREEN="${PANORAMA_GLASS_SCREEN:-${DEVVM_MODE:-1280x800}}"
WIDTH="${SCREEN%x*}"
HEIGHT="${SCREEN#*x}"
LAYOUT="${PANORAMA_GLASS_LAYOUT:-taskbar}"
case "${LAYOUT}" in
    # Inside the floating taskbar (Tokens: 54 high, 12 from the bottom, 8%
    # from each side), clear of its rounded ends and rim.
    taskbar) RECT="$((WIDTH * 8 / 100 + 24)) $((HEIGHT - 63)) $((WIDTH - 2 * (WIDTH * 8 / 100) - 48)) 48" ;;
    # The attached top bar, 32 high.
    topbar) RECT="0 3 ${WIDTH} 26" ;;
    *) die "PANORAMA_GLASS_LAYOUT is taskbar or topbar" ;;
esac
RECT="${PANORAMA_GLASS_RECT:-${RECT}}"
CAPTURE_PYTHON=/usr/bin/panorama-glass-python
CAPTURE_DESKTOP=/usr/share/applications/panorama-glass-capture.desktop

guest() {
    "${DEVVM}" ssh "$@"
}

session() {
    guest "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"
}

effects_property() {
    session "busctl --user get-property org.kde.KWin /Effects org.kde.kwin.Effects $1"
}

cleanup() {
    guest "sudo rm -f ${CAPTURE_PYTHON} ${CAPTURE_DESKTOP}; rm -f /tmp/panorama-glass*" >/dev/null 2>&1 || true
}
trap cleanup EXIT

rm -rf "${WORK}" && mkdir -p "${WORK}"

loaded="$(effects_property loadedEffects)"
grep -q "\"${EFFECT}\"" <<<"${loaded}" || die "${EFFECT} is not loaded in the VM"
if grep -q '"blur"' <<<"${loaded}"; then
    log "KWin's blur is loaded: the glass and its blur are compared"
else
    log "KWin's blur is NOT loaded: only fading, vanishing and colour changes of the bar can be seen"
fi
guest "python3 -c 'import dbus'" || die "the guest needs python3-dbus"

# KWin lets only the program named by such an entry call ScreenShot2: a copy
# of the interpreter, in the test VM only, removed at the end.
guest "sudo cp \"\$(readlink -f /usr/bin/python3)\" ${CAPTURE_PYTHON}
    printf '[Desktop Entry]\nType=Application\nName=Panorama glass test\nExec=${CAPTURE_PYTHON}\nNoDisplay=true\nX-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2\n' | sudo tee ${CAPTURE_DESKTOP} >/dev/null"
session "kbuildsycoca6 >/dev/null 2>&1"
guest "cat > /tmp/panorama-glass-capture.py" < "${REPO_ROOT}/tests/vm/glass-capture.py"

# The pointer rests in the middle, away from the bar and the hot corner.
"${DEVVM}" pointer $((WIDTH / 2)) $((HEIGHT / 2))
sleep 3

session "nohup ${CAPTURE_PYTHON} /tmp/panorama-glass-capture.py /tmp/panorama-glass 12 ${RECT} > /tmp/panorama-glass.log 2>&1 &"
waited=0
until guest "grep -q '^recording' /tmp/panorama-glass.log"; do
    sleep 1
    waited=$((waited + 1))
    if (( waited > 20 )); then
        guest "cat /tmp/panorama-glass.log" >&2 || true
        die "the recording did not start"
    fi
done
sleep 2
"${DEVVM}" key meta_l-w
sleep 2
active="$(effects_property activeEffects)"
"${DEVVM}" key esc
waited=0
until guest "grep -q '^frames' /tmp/panorama-glass.log"; do
    sleep 1
    waited=$((waited + 1))
    if (( waited > 30 )); then
        guest "cat /tmp/panorama-glass.log" >&2 || true
        die "the recording did not end"
    fi
done
# Without Panorama in the recording the comparison would prove nothing.
grep -q "\"${EFFECT}\"" <<<"${active}" || die "Meta+W did not open Panorama while recording"
! effects_property activeEffects | grep -q "\"${EFFECT}\"" || die "Escape did not close Panorama"

for part in raw json times; do
    guest "cat /tmp/panorama-glass.${part}" > "${WORK}/bar.${part}"
done
if python3 -I "${REPO_ROOT}/tests/vm/panorama-glass-compare.py" "${WORK}/bar" "${PANORAMA_GLASS_LIMIT:-0.03}"; then
    echo "PASS the bar is the same before, during and after Panorama"
else
    echo "FAIL the bar changes with Panorama: see ${WORK}/bar-before.png and bar-worst.png"
    exit 1
fi
