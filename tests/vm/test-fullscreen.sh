#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Full-screen windows and the shell (Nightly 2, P0-6, ADR-0560), on an
# installed system in the dev VM. A terminal is made full screen by a KWin
# script, as Chromium and Electron apps do it through xdg-shell, and the
# test checks:
#   1. the window is on KWin's active full-screen layer and the top bar on
#      the overlay layer above it (the bar stays visible, attached);
#   2. a click in the top middle of the screen, where the Activity Island's
#      surface is, reaches the window and not the shell;
#   3. a click on the top bar leaves the window full screen, and the
#      window takes the keyboard back with a click;
#   4. after leaving full screen, a click in the same place still reaches
#      the window (the bug: no input until the app was reopened);
#   5. with FULLSCREEN_APPS (Flatpak ids, e.g. "org.chromium.Chromium
#      com.brave.Browser"), the same for each app, made full screen with F11.
# Usage: DEVVM_INSTANCE=uefi [DEVVM_VM_DIR=...] tests/vm/test-fullscreen.sh
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
WIDTH="${DEVVM_RESOLUTION%x*}"
# Expanded in the guest.
# shellcheck disable=SC2016
SESSION='export XDG_RUNTIME_DIR=/run/user/$(id -u) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus;'
failures=0

# kwin JS: runs a KWin script in the session and prints its print() lines.
kwin() {
    local tag="fullscreen$RANDOM"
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

# The window of CLASS: "layer active fullscreen", and the layer of the top
# bar (the shell's surface along the top edge, as wide as the screen).
state() {
    kwin "let w = null, bar = -1;
for (const c of workspace.stackingOrder) {
    if (c.resourceClass === '$1') w = c;
    if (c.resourceClass === '${DISTRO_ID}-shell' && c.y === 0 && c.width === ${WIDTH} && c.height < 80) bar = c.layer;
}
print(w ? w.layer + ' ' + w.active + ' ' + w.fullScreen + ' bar=' + bar : 'none bar=' + bar);"
}

active_class() {
    kwin "print(workspace.activeWindow ? workspace.activeWindow.resourceClass : 'none');"
}

expect() {
    local what="$1" got="$2" want="$3"
    if [[ "${got}" == "${want}" ]]; then
        log "ok: ${what}: ${got}"
    else
        log "FAIL: ${what}: got '${got}', expected '${want}'"
        failures=$((failures + 1))
    fi
}

click() {
    "${DEVVM}" pointer "$1" "$2"
    "${DEVVM}" click
    sleep 1
}

# Checks one window, already open, of resource class CLASS; ENTER and LEAVE
# make it full screen and back ("script" or "f11").
check_window() {
    local class="$1" how="$2"
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${class}') { c.minimized = false; workspace.activeWindow = c; }" >/dev/null
    sleep 1
    if [[ "${how}" == script ]]; then
        kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${class}') c.fullScreen = true;" >/dev/null
    else
        "${DEVVM}" key f11
    fi
    sleep 2
    # 5 is KWin's ActiveLayer, 9 its OverlayLayer (src/effect/globals.h, KWin 6.3.6).
    expect "${class} full screen, top bar above it" "$(state "${class}")" "5 true true bar=9"
    click $((WIDTH / 2)) 150
    expect "a click in the top middle reaches ${class}" "$(active_class)" "${class}"
    click $((WIDTH * 3 / 4)) 10
    expect "after a click on the top bar ${class} stays full screen" "$(state "${class}" | cut -d' ' -f3)" "true"
    click $((WIDTH / 2)) 400
    expect "${class} takes the keyboard back" "$(state "${class}")" "5 true true bar=9"
    if [[ "${how}" == script ]]; then
        kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${class}') c.fullScreen = false;" >/dev/null
    else
        "${DEVVM}" key f11
    fi
    sleep 2
    # The window under the Island's place, then a click there.
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${class}') c.frameGeometry = {x: 300, y: 60, width: $((WIDTH - 600)), height: 600};" >/dev/null
    sleep 1
    expect "${class} out of full screen, top bar back on the top layer" "$(state "${class}" | cut -d' ' -f3-)" "false bar=3"
    click $((WIDTH / 2)) 150
    expect "after full screen a click in the top middle reaches ${class}" "$(active_class)" "${class}"
}

"${DEVVM}" ssh "${SESSION} systemd-run --user --quiet --unit=fullscreen-test-terminal alacritty"
sleep 4
check_window Alacritty script
kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'Alacritty') c.closeWindow();" >/dev/null

for app in ${FULLSCREEN_APPS:-}; do
    unit="fullscreen-test-${app//./-}"
    "${DEVVM}" ssh "${SESSION} systemd-run --user --quiet --unit=${unit} flatpak run ${app} --no-first-run --password-store=basic about:blank"
    sleep 15
    class="$(kwin "for (const c of workspace.stackingOrder) if (c.pid > 0 && c.normalWindow && workspace.activeWindow === c) print(c.resourceClass);")"
    log "${app}: window class '${class}'"
    if [[ -n "${class}" ]]; then
        check_window "${class}" f11
    else
        log "FAIL: ${app} opened no active window"
        failures=$((failures + 1))
    fi
    # Closed the way a user closes it, so it does not ask to restore pages
    # or report a crash the next time.
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${class}') c.closeWindow();" >/dev/null
    sleep 3
done

(( failures == 0 )) || die "${failures} full-screen check(s) failed"
log "full-screen windows and the shell: all checks passed"
