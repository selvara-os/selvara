#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The shell's interaction latency on a copy of an installed system, in one VM
# run (ADR-0172): every panel of the top bar, the launcher and Search opened
# twice (the second time a few seconds after the first), Search's keys, the
# dock's hover and a click on a dock application, the Island; for each, the
# time from the input to the first frame of the surface it opens, and the
# longest main-thread stall after it. With PERF_DEBS the packages under test
# are measured right after the base ones, in the same boot, under the same
# host load: "before" with the base packages, "after" with both.
#
# Usage: build/scripts/vm-slot.sh tests/vm/test-shell-latency.sh
#   PERF_DIR        scratch folder; its vm/ holds disk.qcow2 and efivars.fd
#   PERF_BASE_DEBS  packages installed first (default: the main tree's out/packages)
#   PERF_DEBS       optional folder of .deb files under test
#   PERF_FLICKER    1: after each measured pass, also test-flicker.sh (Spotlight
#                   and the Island over three windows, recorded frame by frame)
# The numbers compare runs on the same host under the same load only.
# shellcheck disable=SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${PERF_DIR:?PERF_DIR: the scratch folder}"
OUT="${DIR}/latency"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
GUEST_DIR="/tmp/${DISTRO_ID}-smoke"
SHELL_APP="${DISTRO_ID}-shell"
[[ -r "${DIR}/vm/disk.qcow2" ]] || die "no disk in ${DIR}/vm"
rm -rf "${OUT}"
install -d "${OUT}"
REPORT="${OUT}/report.txt"
: >"${REPORT}"

vm() { timeout 180 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 SMOKE_SHELL_APP='${SHELL_APP}'; $*"; }
guest() {
    local args=() arg
    for arg in "$@"; do args+=("'${arg}'"); done
    session "python3 -I ${GUEST_DIR}/guest.py ${args[*]}"
}
key() { "${DEVVM}" key "$1"; sleep 0.3; }
shot() { "${DEVVM}" screenshot "${OUT}/$1.png" >/dev/null 2>&1 || true; }
check() {
    local name="$1"
    shift
    if "$@" >>"${OUT}/details.log" 2>&1; then
        printf 'ok   %s\n' "${name}" | tee -a "${REPORT}"
    else
        printf 'FAIL %s\n' "${name}" | tee -a "${REPORT}"
    fi
}
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

# shellcheck source=../smoke/perf.sh
. "${REPO_ROOT}/tests/smoke/perf.sh"

wait_ssh() {
    for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done
    return 1
}
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${SHELL_APP}" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}

install_debs() {
    local deb
    vm "rm -rf /tmp/debs; mkdir /tmp/debs"
    for deb in "$@"; do
        [[ "${deb}" == *dbgsym* ]] && continue
        vm "cat > /tmp/debs/$(basename "${deb}" | sed 's/%3a/:/')" <"${deb}"
    done
    vm "sudo dpkg -i --force-confnew /tmp/debs/*.deb" >>"${OUT}/dpkg.txt" 2>&1 || true
    vm "sudo apt-get -y -f install" >>"${OUT}/dpkg.txt" 2>&1 || true
}

marks=()
mark() { marks+=("$1=$(guest_uptime)"); }

# Moves the pointer onto a control, lets its hover settle, marks and clicks.
click_mark() {
    local name="$1" control="$2" x y
    read -r x y <<<"$(control_center "${control}")" || return 1
    [[ -n "${y}" ]] || return 1
    "${DEVVM}" pointer "${x}" "${y}"
    sleep 1.2
    mark "${name}"
    "${DEVVM}" click
}

shell_rss() {
    vm "ps -o rss= -C ${SHELL_APP} | head -n1"
}

# One measured pass over every surface.
measure() {
    local label="$1" item first last t0 shown
    marks=()
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u); systemctl --user set-environment QT_LOGGING_RULES='qt.scenegraph.time.renderloop=true;shell.perf.debug=true' ${DISTRO_ID}_PERF_WATCHDOG_MS=60" || return 1
    t0="$(guest_uptime)"
    session "systemctl --user restart ${SHELL_APP}.service"
    shown="$(wait_desktop_shown "${t0}")"
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u); systemctl --user unset-environment QT_LOGGING_RULES ${DISTRO_ID}_PERF_WATCHDOG_MS"
    [[ -n "${shown}" ]] || { echo "the shell did not start"; return 1; }
    sleep 15
    guest enable >/dev/null 2>&1
    "${DEVVM}" pointer "$(( ${DEVVM_RESOLUTION%x*} / 2 ))" "$(( ${DEVVM_RESOLUTION#*x} / 2 ))"
    sleep 2
    local start
    start="$(guest_uptime)"
    printf 'shell RSS at rest: %s kB\n' "$(shell_rss)" >"${OUT}/${label}-memory.txt"

    for item in "control-center:Top Bar/Control Center" "clipboard:Top Bar/Clipboard" \
        "network:Top Bar/Network" "notifications:Top Bar/Top bar/#-1" "launcher:Dock/Applications"; do
        click_mark "${item%%:*}-1" "${item#*:}" || echo "no control ${item#*:}"
        sleep 2.5
        key esc
        sleep 2.5
        click_mark "${item%%:*}-2" "${item#*:}" || echo "no control ${item#*:}"
        sleep 2.5
        key esc
        sleep 2.5
    done
    printf 'shell RSS right after the panels: %s kB\n' "$(shell_rss)" >>"${OUT}/${label}-memory.txt"

    # Search: opened twice, then three keys a little apart.
    mark spotlight-1
    key alt-spc
    sleep 2.5
    key esc
    sleep 2.5
    mark spotlight-2
    key alt-spc
    sleep 2.5
    mark key-s
    key s
    sleep 1
    mark key-e
    key e
    sleep 1
    mark key-t
    key t
    sleep 2
    key esc
    sleep 2.5

    # The dock under the pointer: onto its first item, then along it.
    first="$(control_center "Dock/Applications")" && last="$(control_center "Dock/Trash")" || return 1
    mark dock-hover
    # shellcheck disable=SC2086
    "${DEVVM}" pointer ${first}
    sleep 1
    # shellcheck disable=SC2086
    "${DEVVM}" pointer-sweep ${first} ${last} 1.5
    "${DEVVM}" pointer "$(( ${DEVVM_RESOLUTION%x*} / 2 ))" "$(( ${DEVVM_RESOLUTION#*x} / 2 ))"
    sleep 2

    # A click on a dock application: its launch feedback.
    click_mark dock-launch "Dock/Settings" || echo "no Settings in the dock"
    sleep 6
    session "systemctl --user stop 'app-${DISTRO_ID}-settings@*.service'; pkill -x ${DISTRO_ID}-settings; true" >/dev/null 2>&1
    sleep 3

    mark island
    session "busctl --user call org.kde.plasmashell /org/kde/osdService org.kde.osdService volumeChanged i 40" >/dev/null
    sleep 4
    mark end

    sleep 35
    printf 'shell RSS 35 s later (popups released): %s kB\n' "$(shell_rss)" >>"${OUT}/${label}-memory.txt"

    vm "journalctl --user -b -u ${SHELL_APP} -o short-monotonic --no-pager --since=-6min" >"${OUT}/${label}-journal.txt" 2>&1
    printf '%s\n' "${marks[@]}" >"${OUT}/${label}-marks.txt"
    python3 "${REPO_ROOT}/tests/vm/shell-latency.py" "${OUT}/${label}-journal.txt" "${start}" "${marks[@]}" >"${OUT}/${label}.txt"
    cat "${OUT}/${label}.txt" "${OUT}/${label}-memory.txt"
}

# Spotlight and the Island over application windows (test-flicker.sh), then
# the windows closed again so the next pass starts from the same desktop.
flicker() {
    local label="$1" status=0
    DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DEVVM_VM_DIR}" "${REPO_ROOT}/tests/vm/test-flicker.sh" "${OUT}/flicker-${label}" || status=$?
    session "pkill -x dolphin; pkill -x ${DISTRO_ID}-text-editor; pkill -x alacritty; true" >/dev/null 2>&1
    sleep 3
    return "${status}"
}

# The session still works with the packages under test and the animation
# level is Full.
check_session_works() {
    guest enable >/dev/null 2>&1
    key esc
    guest showing "Top Bar" "Dock" &&
        guest showing "Top Bar/Clipboard" "Top Bar/Network" "Top Bar/Control Center" &&
        guest showing "Dock/Applications" "Dock/Trash" || { echo "top bar or dock missing"; return 1; }
    shot works-desktop
    guest press "Top Bar/Control Center" && guest showing "Control Center" && shot works-control-center &&
        key esc && guest hidden "Control Center" || { echo "control center"; return 1; }
    guest press "Top Bar/Clipboard" && guest showing "Clipboard" && shot works-clipboard &&
        key esc && guest hidden "Clipboard" || { echo "clipboard"; return 1; }
    guest press "Dock/Applications" && guest showing "Applications" && sleep 1 && shot works-launcher &&
        key esc && guest hidden "Applications" || { echo "launcher"; return 1; }
    key alt-spc && guest showing "Search" && key f && key i && key l && key e &&
        guest count "Search/Matching Applications" 1 && shot works-spotlight &&
        key esc && guest hidden "Search" || { echo "spotlight"; return 1; }
    # Opened again after its graphics were released: it must still draw.
    sleep 35
    guest press "Top Bar/Control Center" && guest showing "Control Center" && sleep 1 && shot works-control-center-again &&
        key esc && guest hidden "Control Center" || { echo "control center after release"; return 1; }
    session "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify perf 0 dialog-information 'Still here' 'The notification popup works.' '[]' '{}' 30000" >/dev/null &&
        sleep 2 && shot works-notification &&
        guest press "Top Bar/Top bar/#-1" && guest showing "Notification History" &&
        guest contains "Notification History" "Still here" 25 && key esc || { echo "notifications"; return 1; }
    local level
    level="$(session "kreadconfig6 --file ${DISTRO_ID}rc --group Appearance --key AnimationLevel")"
    printf 'animation level: %s\n' "${level:-default (Full)}"
    [[ -z "${level}" || "${level,,}" == full ]]
}

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 10
install_debs "${PERF_BASE_DEBS:-${MAIN_ROOT}/out/packages}"/*/*.deb
vm "sudo systemctl reboot" >/dev/null 2>&1 || true
sleep 15
check "boot after install" wait_ssh
check "session after install" wait_session
sleep 30
vm "rm -rf ${GUEST_DIR} && mkdir -p ${GUEST_DIR}"
vm "cat > ${GUEST_DIR}/guest.py" <"${REPO_ROOT}/tests/smoke/guest.py"
session "kwriteconfig6 --file ${DISTRO_ID}rc --group Welcome --key Finished true; pkill -x ${DISTRO_ID}-welcome || true" >/dev/null 2>&1
vm "dpkg-query -W -f '\${Package} \${Version}\n' '${DISTRO_ID}-shell'" >"${OUT}/before-versions.txt" 2>&1
check "measure: before" measure before
[[ "${PERF_FLICKER:-}" == 1 ]] && check "flicker: before" flicker before
if [[ -n "${PERF_DEBS:-}" ]]; then
    install_debs "${PERF_DEBS}"/*/*.deb
    vm "dpkg-query -W -f '\${Package} \${Version}\n' '${DISTRO_ID}-shell'" >"${OUT}/after-versions.txt" 2>&1
    check "measure: after" measure after
    [[ "${PERF_FLICKER:-}" == 1 ]] && check "flicker: after" flicker after
fi
check "session works: top bar, dock, panels, launcher, Search, notifications, animations Full" check_session_works
vm "systemctl --user --failed --no-pager" >"${OUT}/failed-units.txt" 2>&1
vm "coredumpctl list --no-pager 2>/dev/null | tail -n 20" >"${OUT}/coredumps.txt" 2>&1
"${DEVVM}" stop >/dev/null 2>&1 || true
trap - EXIT
echo "results in ${OUT}"
