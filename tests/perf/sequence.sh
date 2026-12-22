#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Session side of the frame-time harness (tests/perf/frames.sh, Nightly 3
# Block 2 item 8): runs the scripted animations inside a running SelvaraOS
# session and writes, for each one, the CLOCK_MONOTONIC time right before it
# is triggered and the time after it has settled, the clock of KWin's frame
# log (KWIN_LOG_PERFORMANCE_DATA). Runs as the session's user, in the VM
# over SSH or on real hardware from a terminal.
#
# Usage: sequence.sh MARKS STEP...
#        sequence.sh MARKS mark NAME begin|end
# Steps (each records one or two animations):
#   window       open a terminal window, minimize it, restore it, close it
#   panorama     Panorama in and out (the "Panorama" KWin shortcut)
#   spotlight    Spotlight open and close (its global shortcut)
#   island       the Island expanded and collapsed (its global shortcut)
#   desktop      switch to desktop 2 and back (a second desktop is created
#                for the test when there is only one, and removed after)
#   show-desktop Show Desktop on and off
#   lock         lock the session and unlock it through logind
#   dock         prompt to sweep the pointer along the dock (real hardware;
#                the VM driver moves the pointer itself and uses "mark")
#   control      Control Center open and close, through its accessible
#                button (needs guest.py next to this script)
#   theme        light and dark switched from the Control Center tile
#   taskbar      the taskbar layout's bar joining the bottom edge under a
#                maximized window and floating again (docs/design/
#                taskbar-layout); the layout is turned on for the step and
#                set back afterwards
#   tiling       three terminal windows, tiled windows turned on (they
#                glide into tiles), two windows swapped, a tile made
#                wider, tiled windows turned off (back to where they
#                were); needs the tiling package (ADR-0795). Not in the
#                default list of frames.sh: PERF_STEPS=tiling
# The AT-SPI steps (control, theme) turn the accessibility bus on for their
# duration and off again afterwards: run them last, an enabled bus adds work
# to every shell surface.
set -euo pipefail

MARKS="${1:?usage: sequence.sh MARKS STEP...}"
shift
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_APP="${PERF_SHELL_APP:-selvara-shell}"
SHELL_COMPONENT="${SHELL_APP//-/_}"
# Time an animation gets to finish and the screen to come to rest. The
# longest shell animation lasts about 0.6 s at the Full level; software
# rendering draws it slower, so the windows are generous.
SETTLE="${PERF_SETTLE_S:-2.5}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=${XDG_RUNTIME_DIR}/bus}"
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"

now() { python3 -Ic 'import time; print(f"{time.monotonic():.4f}")'; }
mark() { printf '%s %s %s\n' "$1" "$2" "$(now)" >>"${MARKS}"; }
note() { printf 'note %s\n' "$*" >>"${MARKS}"; }

kwin_shortcut() {
    busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s "$1" >/dev/null
}
shell_shortcut() {
    busctl --user call org.kde.kglobalaccel "/component/${SHELL_COMPONENT}" org.kde.kglobalaccel.Component invokeShortcut s "$1" >/dev/null
}

# One measured animation: begin mark, the trigger, the settle time, end mark.
measure() {
    local name="$1"
    shift
    mark "${name}" begin
    "$@" || note "${name}: the trigger failed"
    sleep "${SETTLE}"
    mark "${name}" end
}

# Runs a one-off KWin script (KWin's scripting D-Bus interface).
kwin_script() {
    local file id
    file="$(mktemp --suffix=.js)"
    printf '%s\n' "$1" >"${file}"
    id="$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss "${file}" perf-harness | awk '{print $2}')"
    busctl --user call org.kde.KWin "/Scripting/Script${id}" org.kde.kwin.Script run >/dev/null
    sleep 0.2
    busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s perf-harness >/dev/null || true
    rm -f "${file}"
}

open_window() { systemd-run --user --quiet --collect --unit=perf-harness-window alacritty; }
restore_window() {
    kwin_script 'for (const w of workspace.windowList()) { if (w.minimized && w.resourceClass == "Alacritty") { w.minimized = false; workspace.activeWindow = w; } }'
}
# The harness's own window only, whatever has the focus.
close_window() {
    kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "Alacritty") { w.closeWindow(); } }'
}

step_window() {
    # Alacritty needs OpenGL 3.3 or GLES 2.0; without it the step cannot open
    # a window (CLAUDE.md 3.3) and says so in the marks.
    command -v alacritty >/dev/null || { note "window: alacritty is not installed"; return 0; }
    measure window-open open_window
    measure window-minimize kwin_shortcut "Window Minimize"
    measure window-restore restore_window
    measure window-close close_window
    systemctl --user stop perf-harness-window.service 2>/dev/null || true
}

tiling_toggle() { shell_shortcut toggle_tiled_windows; }
step_tiling() {
    command -v alacritty >/dev/null || { note "tiling: alacritty is not installed"; return 0; }
    local i
    for i in 1 2 3; do
        systemd-run --user --quiet --collect --unit="perf-harness-tile-${i}" alacritty
        sleep 2
    done
    measure tiling-on tiling_toggle
    measure tiling-swap kwin_shortcut "${SHELL_APP%-shell}-tiling-move-left"
    measure tiling-resize kwin_shortcut "${SHELL_APP%-shell}-tiling-wider"
    measure tiling-off tiling_toggle
    for i in 1 2 3; do
        systemctl --user stop "perf-harness-tile-${i}.service" 2>/dev/null || true
    done
}

step_panorama() {
    measure panorama-in kwin_shortcut Panorama
    measure panorama-out kwin_shortcut Panorama
}

step_spotlight() {
    measure spotlight-open shell_shortcut spotlight
    measure spotlight-close shell_shortcut spotlight
}

step_island() {
    measure island-expand shell_shortcut toggle_activity_island
    measure island-collapse shell_shortcut toggle_activity_island
}

desktop_count() {
    busctl --user get-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager count | awk '{print $2}'
}

step_desktop() {
    local created=0 id
    if (( $(desktop_count) < 2 )); then
        busctl --user call org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager createDesktop us 1 Perf >/dev/null
        created=1
        sleep 1
    fi
    measure desktop-next kwin_shortcut "Switch to Desktop 2"
    measure desktop-back kwin_shortcut "Switch to Desktop 1"
    if (( created )); then
        id="$(busctl --user get-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager desktops | grep -o '"[0-9a-f-]\{36\}"' | tail -n1 | tr -d '"')"
        [[ -n "${id}" ]] && busctl --user call org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager removeDesktop s "${id}" >/dev/null
    fi
}

step_show_desktop() {
    measure show-desktop-on kwin_shortcut "Show Desktop"
    measure show-desktop-off kwin_shortcut "Show Desktop"
}

graphical_session() {
    loginctl list-sessions --no-legend | awk -v user="$(id -un)" '$3 == user && $4 == "seat0" {print $1; exit}'
}

step_lock() {
    local session
    session="$(graphical_session)"
    [[ -n "${session}" ]] || { note "lock: no graphical session on seat0"; return 0; }
    measure lock loginctl lock-session "${session}"
    measure unlock loginctl unlock-session "${session}"
}

step_dock() {
    local seconds="${PERF_DOCK_S:-6}"
    printf 'Move the pointer slowly along the dock, from the first icon to the Trash and back, for %s seconds. Starting in 3 seconds.\n' "${seconds}" >&2
    sleep 3
    printf 'Now.\n' >&2
    mark dock-magnify begin
    sleep "${seconds}"
    mark dock-magnify end
    printf 'Done, move the pointer away from the dock.\n' >&2
    sleep 2
}

guest() {
    SMOKE_SHELL_APP="${SHELL_APP}" python3 -W ignore -I "${HERE}/guest.py" "$@"
}
a11y() {
    busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b "$1"
}

step_control() {
    [[ -r "${HERE}/guest.py" ]] || { note "control: guest.py missing"; return 0; }
    guest enable >/dev/null
    sleep 3
    measure control-open guest press "Top Bar/Control Center"
    measure control-close guest press "Top Bar/Control Center"
    a11y false
}

step_theme() {
    [[ -r "${HERE}/guest.py" ]] || { note "theme: guest.py missing"; return 0; }
    guest enable >/dev/null
    sleep 3
    guest press "Top Bar/Control Center" >/dev/null
    sleep "${SETTLE}"
    # The whole desktop recolours: a longer window, so a slow switch is
    # measured instead of spilling into the next one.
    SETTLE="${PERF_THEME_SETTLE_S:-5}" measure theme-switch guest press "Control Center/Dark Mode"
    SETTLE="${PERF_THEME_SETTLE_S:-5}" measure theme-switch-back guest press "Control Center/Dark Mode"
    guest press "Top Bar/Control Center" >/dev/null || true
    sleep 1
    a11y false
}

# The taskbar layout's attach and detach: a terminal window maximized and
# restored through KWin's scripting, with the layout on. The windows of the
# step are the harness's own (Alacritty, as in the window step).
step_taskbar() {
    command -v alacritty >/dev/null || { note "taskbar: alacritty is not installed"; return 0; }
    local rc="${SHELL_APP%-shell}rc" before
    before="$(kreadconfig6 --file "${rc}" --group Dock --key TaskbarLayout)"
    kwriteconfig6 --file "${rc}" --group Dock --key TaskbarLayout --type bool --notify true
    sleep "${SETTLE}"
    open_window
    sleep 3
    measure taskbar-attach kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "Alacritty") { w.setMaximize(true, true); } }'
    measure taskbar-detach kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "Alacritty") { w.setMaximize(false, false); } }'
    measure taskbar-attach-again kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "Alacritty") { w.setMaximize(true, true); } }'
    measure taskbar-detach-again kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "Alacritty") { w.setMaximize(false, false); } }'
    close_window
    systemctl --user stop perf-harness-window.service 2>/dev/null || true
    if [[ "${before}" == true ]]; then
        kwriteconfig6 --file "${rc}" --group Dock --key TaskbarLayout --type bool --notify true
    else
        kwriteconfig6 --file "${rc}" --group Dock --key TaskbarLayout --type bool --notify false
    fi
    sleep "${SETTLE}"
}

if [[ "${1:-}" == mark ]]; then
    mark "$2" "$3"
    exit 0
fi
for step in "$@"; do
    case "${step}" in
        window | panorama | spotlight | island | desktop | lock | dock | control | theme | taskbar | tiling) "step_${step}" ;;
        show-desktop) step_show_desktop ;;
        *) printf 'unknown step: %s\n' "${step}" >&2; exit 2 ;;
    esac
    sleep 1
done
