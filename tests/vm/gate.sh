#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The VM part of the Wayland stability gate (Nightly 2 plan, P0-12). On a
# reflink copy of the installed golden disk (never modified), optionally
# with a set of .deb files installed on it, it runs on Wayland:
#
#   soak     app switching, full screen in and out, minimize and restore,
#            the Island, dock clicks, Search, notifications, clipboard,
#            screenshots, for GATE_SOAK_MINUTES (default 30)
#   suspend  GATE_SUSPENDS (default 5) suspend and resume cycles
#   login    GATE_LOGINS (default 10) rounds of logout, login at the login
#            screen, lock, unlock
#   crashfix the Nightly 2 crash fixes: KWin killed GATE_KWIN_KILLS times
#            (default 3) with apps open, notifications withdrawn by their
#            app (directly and through the portal, as Discord does), the
#            shell crashing with SIGSEGV and coming back with the windows,
#            and the crash reporter showing a trace with function names
#            (not in the default GATE_STEPS)
#
# once for each graphics profile in GATE_GPUS (default "software virtio
# virgl"): software is the plain VGA card drawn with llvmpipe, virtio is
# virtio-gpu without 3D, virgl is virtio-gpu with 3D. A profile this host's
# QEMU cannot run is reported as skipped, with the reason, and never counts
# as a pass.
#
# Pass criteria, checked after every step:
#   crash    no selvara-shell crash (same service run, no coredump, no
#            "dumped core" in the journal)
#   hang     no "main thread was hanging" line from KWin in any journal
#   gl       no llvmpipe when the profile has a GPU (always checked as a
#            report on the software profile)
#   answers  the shell still answers: the accessibility tree shows the top
#            bar and the dock, and the shell service is active
# Input comes from build/devvm/devvm.sh (pointer, click, key) and elements
# are found by name or role through tests/smoke/guest.py, never by position.
#
# Each check is shown failing once on a case made to fail it (GATE_BREAK,
# a list; each case fails its own check and the run goes on):
#   kill-shell    the shell is killed with SIGSEGV in the first soak cycle
#   freeze-shell  the shell is stopped with SIGSTOP and never answers
#   hang-log      a KWin "main thread was hanging" line is written
#   expect-3d     the software profile is judged as if it had a GPU
#   no-suspend    suspend 1 is asked of a system with sleep masked
#   no-wake       suspend 2 is never woken up (the VM is woken late)
#   no-logout     round 1 asks for no logout
#   no-login      round 2 types no password at the login screen
#   no-lock       round 3 asks for no lock
#   no-unlock     round 4 asks for no unlock
#   kwin-segv     the first KWin kill is a SIGSEGV (a KWin core dump)
#   protocol-log  a shell "protocol error" line is written
#   no-restart    the shell's service does not restart it after its crash
#   kill-app      Files is closed while the shell is down
#   no-report     the crash reporter is not opted in
#
# Usage: tests/vm/gate.sh (it runs itself through build/scripts/vm-slot.sh,
#        which waits for a free VM slot and sets DEVVM_SLOT)
#   GATE_DISK           installed disk (default: the main checkout's golden
#                       disk; its efivars.fd must be next to it)
#   GATE_DEBS           .deb files to install on the copy (default none)
#   GATE_SOAK_MINUTES   soak length per profile (default 30)
#   GATE_STEPS          steps to run, in order (default "soak suspend login")
#   GATE_GPUS           profiles (default "software virtio virgl")
#   GATE_SUSPENDS, GATE_LOGINS, GATE_KWIN_KILLS   cycle counts (5, 10, 3)
#   GATE_FLATPAK        1 installs Chromium from Flathub in the VM for the
#                       soak (needs network in the VM; skipped on failure)
#   GATE_PROBE          1 runs tests/vm/kwin-stall-probe.py in the VM and keeps
#                       its samples and the whole journal (precise times)
#   GATE_STACKS         with GATE_PROBE=1, takes KWin's thread stacks with gdb
#                       when its main thread sticks: 1 during the login step,
#                       soak from the start of the soak
#   GATE_MEM            1 (with GATE_PROBE=1) samples KWin's memory by kind of
#                       mapping every minute (tests/vm/kwin-mem-sampler.py)
#   GATE_SESSION_SETUP  a command run in the session before the steps (for
#                       comparison runs, e.g. one KWin effect unloaded)
#   GATE_SKIP_ACTIONS   soak actions left out, by name, separated by commas
#   GATE_KEEP_VM        1 leaves the last VM running for a closer look
#   GATE_BREAK          cases from the list above, separated by spaces
#   GATE_OUT            results root (default out/gate of this checkout)
# Results: <GATE_OUT>/<date>/results.txt, with logs next to it. Exits
# non-zero when any check fails.
set -euo pipefail

# Two test VMs may run at once: take a slot (its own SSH port, VNC display
# and unit) unless the caller already holds one.
if [[ -z "${DEVVM_SLOT:-}" ]]; then
    exec "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/vm-slot.sh" "$(realpath "${BASH_SOURCE[0]}")" "$@"
fi

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

GOLDEN="${GATE_DISK:-${MAIN_ROOT}/out/iso-test/uefi/vm/disk.qcow2}"
DEBS="${GATE_DEBS:-}"
SOAK_MINUTES="${GATE_SOAK_MINUTES:-30}"
STEPS="${GATE_STEPS:-soak suspend login}"
GPUS="${GATE_GPUS:-software virtio virgl}"
SUSPENDS="${GATE_SUSPENDS:-5}"
LOGINS="${GATE_LOGINS:-10}"
KWIN_KILLS="${GATE_KWIN_KILLS:-3}"
FLATPAK="${GATE_FLATPAK:-0}"
PROBE="${GATE_PROBE:-0}"
STACKS="${GATE_STACKS:-0}"
MEM="${GATE_MEM:-0}"
SESSION_SETUP="${GATE_SESSION_SETUP:-}"
SKIP_ACTIONS="${GATE_SKIP_ACTIONS:-}"
BREAK="${GATE_BREAK:-}"
STAMP="$(date +%Y-%m-%d-%H%M%S)"
RESULTS_DIR="${GATE_OUT:-${OUT_DIR}/gate}/${STAMP}"
RESULTS="${RESULTS_DIR}/results.txt"

# The VM is the devvm "uefi" instance of this worktree (Secure Boot, SSH on
# 2223), so that devvm.sh drives it.
export DEVVM_INSTANCE=uefi
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
# Its own directory, never the golden disk's (a run from the main checkout
# once deleted the golden disk when both were the same folder), one per slot
# so that two gates never share a disk.
VM_DIR="${OUT_DIR}/gate/vm-s${DEVVM_SLOT}"
export DEVVM_VM_DIR="${VM_DIR}"
QMP_SOCK="${VM_DIR}/qmp.sock"
STATE="${DEV_STATE_DIR}/iso-test"
USER_NAME=tester
SHELL_APP="${DISTRO_ID}-shell"
GUEST_DIR="/tmp/${DISTRO_ID}-gate"

passed=0
failed=0
actions=0
action_failures=0
current_gpu=""

breaking() {
    [[ " ${BREAK} " == *" $1 "* ]]
}
current_step=""
cycle_start_shell=""
# Shell exits the gate causes on purpose (crashfix step) are not crashes.
dumps_offset=0
exits_offset=0
hangs_offset=0
hangs_total=0

# --- reporting ------------------------------------------------------------

say() {
    printf '%s\n' "$*" | tee -a "${RESULTS}"
}

record() {
    local status="$1" name="$2" detail="${3:-}"
    say "$(printf '%-5s [%s/%s] %s%s' "${status}" "${current_gpu}" "${current_step}" "${name}" "${detail:+: ${detail}}")"
    case "${status}" in
        ok) passed=$((passed + 1)) ;;
        FAIL) failed=$((failed + 1)) ;;
    esac
}

# --- the VM ---------------------------------------------------------------

vm() {
    timeout 180 "${DEVVM}" ssh "$@"
}

session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus SMOKE_SHELL_APP='${SHELL_APP}'; $*"
}

guest() {
    local args=() arg
    for arg in "$@"; do
        args+=("'${arg}'")
    done
    session "python3 -I ${GUEST_DIR}/guest.py ${args[*]}"
}

key() {
    "${DEVVM}" key "$1"
    sleep 0.4
}

qmp() {
    python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${QMP_SOCK}" "$@"
}

wait_ssh() {
    local limit="$1" waited=0
    until timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; do
        sleep 5
        waited=$((waited + 5))
        (( waited < limit )) || return 1
    done
}

# The shell service run and the session are up (the golden disk logs in by
# itself on a fresh boot).
wait_session() {
    local limit="$1" waited=0
    until session "systemctl --user is-active --quiet ${SHELL_APP}.service" >/dev/null 2>&1 &&
        guest enable >/dev/null 2>&1; do
        sleep 5
        waited=$((waited + 5))
        (( waited < limit )) || return 1
    done
}

shell_run() {
    session "systemctl --user show -P InvocationID ${SHELL_APP}.service" 2>/dev/null || echo unknown
}
# The run of the session's shell once it has one: after a login the new
# session's shell can start some seconds later on a loaded host, and a
# baseline of "unknown" would count that first start as a restart.
shell_run_started() {
    local run="" i
    for i in $(seq 1 30); do
        run="$(shell_run)"
        [[ -n "${run}" && "${run}" != unknown ]] && break
        sleep 2
    done
    echo "${run:-unknown}"
}

# What the host's QEMU can do for each profile: nothing is assumed.
gpu_support() {
    case "$1" in
        software) return 0 ;;
        virtio)
            qemu-system-x86_64 -device help 2>&1 | grep -q 'name "virtio-vga"' || {
                echo "this QEMU has no virtio-vga device (host package qemu-hw-display-virtio-vga)"
                return 1
            }
            ;;
        virgl)
            qemu-system-x86_64 -device help 2>&1 | grep -q 'name "virtio-vga-gl"' || {
                echo "this QEMU has no virtio-vga-gl device (host packages qemu-hw-display-virtio-vga-gl, qemu-hw-display-virtio-gpu-gl)"
                return 1
            }
            qemu-system-x86_64 -display help 2>&1 | grep -qx 'egl-headless' || {
                echo "this QEMU has no egl-headless display backend (host packages qemu-ui-egl-headless, qemu-ui-opengl)"
                return 1
            }
            [[ -e "${DEVVM_RENDER_NODE:-/dev/dri/renderD128}" ]] || {
                echo "no render node ${DEVVM_RENDER_NODE:-/dev/dri/renderD128}"
                return 1
            }
            ;;
        *) echo "unknown profile"; return 1 ;;
    esac
}

fresh_disk() {
    "${DEVVM}" stop >/dev/null 2>&1 || true
    install -d "${VM_DIR}"
    [[ "$(realpath -m "${GOLDEN}")" != "$(realpath -m "${VM_DIR}/disk.qcow2")" ]] \
        || { say "FAIL  the run disk would be the golden disk itself: refusing"; exit 1; }
    rm -f "${VM_DIR}/disk.qcow2" "${VM_DIR}/efivars.fd" "${VM_DIR}/known_hosts" "${VM_DIR}/serial.log"
    cp --reflink=always "${GOLDEN}" "${VM_DIR}/disk.qcow2"
    cp --reflink=auto "$(dirname "${GOLDEN}")/efivars.fd" "${VM_DIR}/efivars.fd"
    # The golden disk is kept read-only (0444) and a copy keeps its mode:
    # QEMU could not open it ("Permission denied") and never booted.
    chmod 0644 "${VM_DIR}/disk.qcow2" "${VM_DIR}/efivars.fd"
}

boot_vm() {
    local gpu="$1"
    fresh_disk
    # The Secure Boot firmware of the main checkout (tests/vm/ovmf.sh).
    if [[ ! -e "${OUT_DIR}/cache/ovmf" ]]; then
        install -d "${OUT_DIR}/cache"
        ln -sfn "${MAIN_ROOT}/out/cache/ovmf" "${OUT_DIR}/cache/ovmf"
    fi
    if ! DEVVM_GPU="${gpu}" "${DEVVM}" start >"${RESULTS_DIR}/${gpu}-start.log" 2>&1; then
        say "FAIL  the VM did not start: $(tail -n1 "${RESULTS_DIR}/${gpu}-start.log")"
        return 1
    fi
    wait_ssh 600 || { say "FAIL  the VM did not answer on SSH"; return 1; }
    vm "timeout 300 systemctl is-system-running --wait" >/dev/null 2>&1 || true
    vm "rm -rf ${GUEST_DIR} && mkdir -p ${GUEST_DIR}"
    vm "cat > ${GUEST_DIR}/guest.py" <"${REPO_ROOT}/tests/smoke/guest.py"
    if [[ -n "${DEBS}" ]]; then
        # shellcheck disable=SC2086
        "${DEVVM}" install ${DEBS} >"${RESULTS_DIR}/${gpu}-install.log" 2>&1 || { say "FAIL  installing ${DEBS}"; return 1; }
        # Restart as after an update, so that every check counts from a
        # start on the installed packages (the install itself loads the
        # VM and its session, and its log lines are not the gate's).
        (timeout 30 "${DEVVM}" ssh "sudo systemctl reboot" >/dev/null 2>&1 &)
        sleep 20
        wait_ssh 600 || { say "FAIL  the VM did not answer on SSH after the restart"; return 1; }
        vm "timeout 300 systemctl is-system-running --wait" >/dev/null 2>&1 || true
        vm "rm -rf ${GUEST_DIR} && mkdir -p ${GUEST_DIR}"
        vm "cat > ${GUEST_DIR}/guest.py" <"${REPO_ROOT}/tests/smoke/guest.py"
    fi
    if [[ "${PROBE}" == 1 ]]; then
        # KWin stall probe (tests/vm/kwin-stall-probe.py): a system unit, so
        # that it keeps sampling through logouts.
        vm "cat > ${GUEST_DIR}/kwin-stall-probe.py" <"${REPO_ROOT}/tests/vm/kwin-stall-probe.py"
        vm "sudo systemd-run --quiet --unit=${DISTRO_ID}-gate-probe --collect python3 -I ${GUEST_DIR}/kwin-stall-probe.py /var/tmp/${DISTRO_ID}-probe \$(id -u)" >/dev/null 2>&1 \
            || say "info  [${gpu}/setup] the KWin stall probe did not start"
    fi
    if [[ "${PROBE}" == 1 && "${MEM}" == 1 ]]; then
        vm "cat > ${GUEST_DIR}/kwin-mem-sampler.py" <"${REPO_ROOT}/tests/vm/kwin-mem-sampler.py"
        vm "sudo systemd-run --quiet --unit=${DISTRO_ID}-gate-mem --collect python3 -I ${GUEST_DIR}/kwin-mem-sampler.py /var/tmp/${DISTRO_ID}-probe 60" >/dev/null 2>&1 \
            || say "info  [${gpu}/setup] the KWin memory sampler did not start"
    fi
    wait_session 300 || { say "FAIL  no desktop session in 300 s"; return 1; }
    if [[ -n "${SESSION_SETUP}" ]]; then
        say "info  [${gpu}/setup] session setup: ${SESSION_SETUP}"
        session "${SESSION_SETUP}" >"${RESULTS_DIR}/${gpu}-session-setup.log" 2>&1 \
            || say "info  [${gpu}/setup] the session setup failed (see ${gpu}-session-setup.log)"
    fi
    # Welcome belongs to the first login; the checks need the desktop.
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Welcome --key Finished true; pkill -x ${DISTRO_ID}-welcome || true" >/dev/null 2>&1 || true
    session "kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false" >/dev/null 2>&1 || true
    sleep 3
}

# --- checks ---------------------------------------------------------------

journal_text() {
    vm "sudo journalctl -b --no-pager -o short-iso 2>/dev/null"
}

# Counts since the VM booted; the VM is fresh for every profile, so these
# are totals for the profile. Dumps: coredumps and "code=dumped" exits of
# the shell. Exits: any other failed end of its service.
count_dumps() {
    local dumps lines
    dumps="$(vm "sudo coredumpctl list --no-legend --since \"\$(uptime -s)\" 2>/dev/null | grep -c '${SHELL_APP}' || true" | tail -n1)"
    lines="$(vm "sudo journalctl -b --no-pager -u user@\$(id -u).service 2>/dev/null | grep -c '${SHELL_APP}.service: Main process exited, code=dumped' || true" | tail -n1)"
    echo $(( ${dumps:-0} + ${lines:-0} ))
}

# The shell's core dumps of this boot, with their stacks, for the record.
dump_info() {
    vm "sudo coredumpctl info --no-pager --since \"\$(uptime -s)\" ${SHELL_APP} 2>/dev/null | head -n 400" >"${RESULTS_DIR}/${current_gpu}-${current_step}-$1.txt" 2>/dev/null || true
    echo "${current_gpu}-${current_step}-$1.txt"
}

count_exits() {
    local n
    n="$(vm "sudo journalctl -b --no-pager -u user@\$(id -u).service 2>/dev/null | grep '${SHELL_APP}.service: Failed with result' | grep -vc \"'core-dump'\" || true" | tail -n1)"
    echo "${n:-0}"
}

count_crashes() {
    echo $(( $(count_dumps) - dumps_offset + $(count_exits) - exits_offset ))
}

count_hangs() {
    local n
    n="$(vm "sudo journalctl -b --no-pager 2>/dev/null | grep -c 'main thread was hanging' || true" | tail -n1)"
    echo $(( ${n:-0} - hangs_offset ))
}

excerpt() {
    local what="$1" pattern="$2" file
    file="${RESULTS_DIR}/${current_gpu}-${current_step}-${what}.log"
    vm "sudo journalctl -b --no-pager -o short-iso 2>/dev/null | grep -i -B2 -A2 '${pattern}' | head -n 60" >"${file}" 2>/dev/null || true
    echo "excerpt: ${file##*/}"
}

# Run once per profile: the renderer KWin draws with.
check_renderer() {
    local gpu="$1" renderer
    renderer="$(session "busctl --user call org.kde.KWin /KWin org.kde.KWin supportInformation" 2>/dev/null | grep -o 'OpenGL renderer string: [^\\]*' | head -n1 || true)"
    [[ -n "${renderer}" ]] || renderer="$(vm "sudo journalctl -b --no-pager 2>/dev/null | grep -i -o 'llvmpipe[^ ]*' | head -n1" || true)"
    printf '%s\n' "${renderer:-unknown}" >"${RESULTS_DIR}/${gpu}-renderer.txt"
    local llvmpipe=0
    [[ "${renderer}" == *llvmpipe* ]] && llvmpipe=1
    # Only virgl gives the guest a GPU; software (VGA) and virtio (virtio-gpu
    # without 3D) draw with llvmpipe by design.
    if [[ "${gpu}" != virgl ]] && ! breaking expect-3d; then
        record info "renderer" "${renderer:-unknown} (${gpu} profile has no 3D: llvmpipe is expected)"
    elif (( llvmpipe )); then
        record FAIL "gl: no llvmpipe with a GPU" "${renderer}"
    else
        record ok "gl: no llvmpipe with a GPU" "${renderer:-unknown}"
    fi
}

# The four criteria, after a step or a cycle.
verify() {
    local label="$1" crashes hangs now detail=""
    now="$(shell_run)"
    crashes="$(count_crashes)"
    if [[ -n "${cycle_start_shell}" && "${now}" != "${cycle_start_shell}" ]]; then
        crashes=$((crashes + 1))
        detail="shell run changed (${cycle_start_shell:0:8} to ${now:0:8})"
    fi
    if (( crashes == 0 )); then
        record ok "crash: no shell crash after ${label}"
    else
        record FAIL "crash: shell crashed after ${label}" "${crashes} event(s) ${detail} $(excerpt crash "${SHELL_APP}.service: \(Main process exited\|Failed with\)") $(dump_info shell-cores)"
    fi
    # New lines since the last check: one hang fails one check, not every
    # later one too; the total is in the last line of the results.
    hangs="$(count_hangs)"
    if (( ${hangs:-0} == 0 )); then
        record ok "hang: no KWin main thread hang after ${label}"
    else
        record FAIL "hang: KWin main thread hang after ${label}" "${hangs} new line(s) $(excerpt hang 'main thread was hanging')"
        hangs_total=$(( hangs_total + hangs ))
        hangs_offset=$(( hangs_offset + hangs ))
    fi
    if session "systemctl --user is-active --quiet ${SHELL_APP}.service" >/dev/null 2>&1 &&
        guest showing "Top Bar" "Dock" >/dev/null 2>&1; then
        record ok "answers: the shell answers after ${label}"
    else
        "${DEVVM}" screenshot "${RESULTS_DIR}/${current_gpu}-${current_step}-no-answer.png" >/dev/null 2>&1 || true
        record FAIL "answers: the shell does not answer after ${label}" "screenshot ${current_gpu}-${current_step}-no-answer.png"
    fi
    cycle_start_shell="${now}"
}

# --- break cases ------------------------------------------------------------

apply_break() {
    local name
    for name in ${BREAK}; do
        case "${name}" in
            kill-shell|freeze-shell|hang-log|expect-3d|no-suspend|no-wake|no-logout|no-login|no-lock|no-unlock|kwin-segv|protocol-log|no-restart|kill-app|no-report) ;;
            *) die "unknown GATE_BREAK case ${name}" ;;
        esac
    done
    [[ "$1" == first ]] || return 0
    if breaking kill-shell; then
        say "break: killing the shell with SIGSEGV"
        session "kill -SEGV \$(systemctl --user show -P MainPID ${SHELL_APP}.service)" >/dev/null 2>&1 || true
        sleep 15
    fi
    if breaking freeze-shell; then
        say "break: stopping the shell with SIGSTOP"
        session "kill -STOP \$(systemctl --user show -P MainPID ${SHELL_APP}.service)" >/dev/null 2>&1 || true
    fi
    if breaking hang-log; then
        say "break: writing a KWin hang line to the journal"
        vm "echo 'The main thread was hanging temporarily for 1500 ms' | systemd-cat -t kwin_wayland -p warning" >/dev/null 2>&1 || true
    fi
}

# --- soak -------------------------------------------------------------------

# One user action: counts it, and counts it as failed if its command fails.
act() {
    local name="$1"
    shift
    # Comparison runs leave some actions out (GATE_SKIP_ACTIONS, the names
    # separated by commas, e.g. "screenshot (shortcut),launcher").
    if [[ ",${SKIP_ACTIONS}," == *",${name},"* ]]; then
        printf 'skip %s\n' "${name}" >>"${RESULTS_DIR}/${current_gpu}-soak-actions.log"
        return 0
    fi
    actions=$((actions + 1))
    if "$@" >>"${RESULTS_DIR}/${current_gpu}-soak-actions.log" 2>&1; then
        printf 'ok   %s\n' "${name}" >>"${RESULTS_DIR}/${current_gpu}-soak-actions.log"
    else
        action_failures=$((action_failures + 1))
        printf 'FAIL %s\n' "${name}" >>"${RESULTS_DIR}/${current_gpu}-soak-actions.log"
    fi
}

kwin_shortcut() {
    session "busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s '$1'"
}

start_detached() {
    session "setsid -f $* >/dev/null 2>&1 </dev/null"
}

wait_app() {
    guest app "$1" 30
}

stop_unit() {
    session "systemctl --user stop 'app-$1@*.service' 'app-flatpak-$1-*.scope' 2>/dev/null; systemctl --user reset-failed 'app-$1@*.service' 'app-flatpak-$1-*.scope' 2>/dev/null; true"
}

notify_and_close() {
    local reply id
    reply="$(session "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify gate 0 dialog-information 'Gate ${RANDOM}' 'Soak notification' '[]' '{}' 20000")" || return 1
    id="$(sed -n 's/.*uint32 \([0-9]*\).*/\1/p' <<<"${reply}")"
    [[ -n "${id}" ]] || return 1
    sleep 2
    session "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.CloseNotification ${id}"
}

search_roundtrip() {
    key meta_l-spc
    guest showing "Search" || { key esc; return 1; }
    key f
    key i
    key l
    key e
    sleep 1
    key esc
    guest hidden "Search"
}

dock_press() {
    guest showing "$1" || { echo "$1 not in the dock"; return 1; }
    guest press "$1"
}

popup_roundtrip() {
    guest press "$1" || { echo "could not press $1"; return 1; }
    guest showing "$2" || { echo "$2 did not show"; return 1; }
    # Escape once it has the keyboard, as a person presses it once the
    # popup is there (on a slow machine KWin gives it the keyboard a moment
    # after it shows).
    guest active "$2" 5 || { echo "$2 did not take the keyboard"; key esc; return 1; }
    key esc
    guest hidden "$2" || { echo "$2 did not close on Escape"; return 1; }
}

flatpak_ready() {
    [[ "${FLATPAK}" == 1 ]] || return 1
    vm "flatpak info org.chromium.Chromium >/dev/null 2>&1"
}

install_chromium() {
    [[ "${FLATPAK}" == 1 ]] || return 0
    if vm "timeout 900 sh -c 'flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo && flatpak install --user -y --noninteractive flathub org.chromium.Chromium'" >"${RESULTS_DIR}/${current_gpu}-flatpak.log" 2>&1; then
        say "info  Chromium installed from Flathub in the VM"
    else
        say "info  Chromium could not be installed in the VM (see ${current_gpu}-flatpak.log): the soak runs without it"
        FLATPAK=0
    fi
}

soak_cycle() {
    local n="$1"
    # The dock may still be laying out after the last cycle closed its
    # apps: wait for the icon (10 s at most) as a person would look for it.
    act "dock: Files" dock_press "Dock/Files"
    act "wait Files" wait_app dolphin
    act "dock: Settings" guest press "Dock/Settings"
    act "wait Settings" wait_app "${DISTRO_ID}-settings"
    act "start Text Editor" start_detached "${DISTRO_ID}-text-editor"
    act "wait Text Editor" wait_app "${DISTRO_ID}-text-editor"
    act "dock: Terminal" guest press "Dock/Terminal"
    if flatpak_ready; then
        act "start Chromium" start_detached "flatpak run org.chromium.Chromium --ozone-platform=wayland about:blank"
        sleep 8
    fi
    # App switching, as the keyboard does it (Command+Tab is the physical
    # Alt+Tab in the default scheme).
    local i
    for i in 1 2 3 4 5 6; do
        act "switch apps (${i})" key alt-tab
        sleep 0.6
    done
    # Full screen in and out on the active window, twice.
    act "fullscreen in" kwin_shortcut "Window Fullscreen"
    sleep 1.5
    act "fullscreen out" kwin_shortcut "Window Fullscreen"
    sleep 1.5
    act "fullscreen in (2)" kwin_shortcut "Window Fullscreen"
    sleep 1.5
    act "fullscreen out (2)" kwin_shortcut "Window Fullscreen"
    sleep 1.5
    # Minimize, then restore from the dock.
    act "minimize" kwin_shortcut "Window Minimize"
    sleep 1.5
    act "restore from the dock" guest press "Dock/Files"
    sleep 1.5
    act "minimize (2)" kwin_shortcut "Window Minimize"
    sleep 1.5
    act "restore from the dock (2)" guest press "Dock/Settings"
    sleep 1.5
    act "Island" session "busctl --user call org.kde.plasmashell /org/kde/osdService org.kde.osdService volumeChanged i $((20 + n * 7 % 70))"
    sleep 2
    act "Search" search_roundtrip
    act "notification: show and close" notify_and_close
    # wl-copy stays in the background holding the text: started by the user
    # manager, so that it neither holds SSH open nor keeps an SSH login
    # session alive (dozens piled up in logind over a soak).
    act "clipboard copy" session "systemd-run --user --quiet --collect wl-copy 'gate clipboard ${n} ${RANDOM}'"
    act "clipboard panel" popup_roundtrip "Top Bar/Clipboard" "Clipboard"
    act "control center" popup_roundtrip "Top Bar/Control Center" "Control Center"
    act "launcher" popup_roundtrip "Dock/Applications" "Applications"
    act "screenshot (shortcut)" key alt-shift-3
    sleep 3
    act "dock: Trash" guest press "Dock/Trash"
    sleep 1
    key esc
    # Back to a quiet desktop for the next cycle.
    stop_unit org.kde.dolphin
    stop_unit "${DISTRO_ID}-settings"
    stop_unit "${DISTRO_ID}-text-editor"
    # The Text Editor was started with setsid (start_detached), so it has no
    # app unit for stop_unit: without this every cycle left one more editor
    # window open, and KWin kept its buffers (three of 2.5 MB each), which
    # read as KWin's memory growing 12-14 MB a minute. Its process name is
    # cut to 15 characters.
    # pkill -f matches its own shell, whose command line holds the pattern,
    # and ended the line there: the bracket keeps the pattern from matching
    # itself, and the -f one comes last.
    session "pkill -x alacritty; pkill -x dolphin; pkill -x ${DISTRO_ID}-text-ed; pkill -f '[o]rg.chromium.Chromium'; true" >/dev/null 2>&1 || true
    sleep 2
}

# --- shm: which action leaves buffers in KWin ---------------------------------
# Each soak action alone, SHM_REPEATS times (default 8), with the number and
# size of KWin's wayland-shm mappings before and after: an action whose
# surfaces KWin keeps after the client let them go adds mappings every time.

shm_count() {
    vm "sudo sh -c 'p=\$(pgrep -u ${USER_NAME} -x kwin_wayland); awk \"/wayland-shm/ {n++} END {print n+0}\" /proc/\$p/maps; grep -A1 wayland-shm /proc/\$p/smaps | awk \"/^Size:/ {t+=\\\$2} END {print int(t/1024)}\"'" | tr '\n' ' '
}

shm_try() {
    local name="$1" i before after
    shift
    sleep 3
    before="$(shm_count)"
    for ((i = 0; i < ${SHM_REPEATS:-8}; i++)); do
        "$@" >>"${RESULTS_DIR}/${current_gpu}-shm-actions.log" 2>&1 || true
    done
    sleep 6
    after="$(shm_count)"
    record ok "shm: ${name} x${SHM_REPEATS:-8}: KWin wayland-shm maps and MB ${before}-> ${after}"
}

editor_open_close() {
    start_detached "${DISTRO_ID}-text-editor"
    wait_app "${DISTRO_ID}-text-editor" || true
    sleep 1
    stop_unit "${DISTRO_ID}-text-editor"
    session "pkill -x ${DISTRO_ID}-text-ed; true" >/dev/null 2>&1
    sleep 1
}

notify_island() {
    session "busctl --user call org.kde.plasmashell /org/kde/osdService org.kde.osdService volumeChanged i $((RANDOM % 90))"
    sleep 2
}

screenshot_shortcut() {
    key alt-shift-3
    sleep 4
}

step_shm() {
    session "${DISTRO_ID}-settings >/dev/null 2>&1 & dolphin >/dev/null 2>&1 & true" >/dev/null 2>&1 || true
    sleep 10
    shm_try baseline sleep 1
    shm_try "clipboard panel" popup_roundtrip "Top Bar/Clipboard" "Clipboard"
    shm_try "control center" popup_roundtrip "Top Bar/Control Center" "Control Center"
    shm_try launcher popup_roundtrip "Dock/Applications" "Applications"
    shm_try Search search_roundtrip
    shm_try notification notify_and_close
    shm_try Island notify_island
    shm_try "screenshot (shortcut)" screenshot_shortcut
    shm_try "Text Editor open and close" editor_open_close
    shm_try "switch apps" key alt-tab
    shm_try fullscreen kwin_shortcut "Window Fullscreen"
}

step_soak() {
    local end cycle=0
    end=$(( $(date +%s) + SOAK_MINUTES * 60 ))
    install_chromium
    [[ "${STACKS}" != soak ]] || start_stacks 4
    cycle_start_shell="$(shell_run_started)"
    while :; do
        cycle=$((cycle + 1))
        say "soak cycle ${cycle}"
        (( cycle == 1 )) && apply_break first
        soak_cycle "${cycle}"
        verify "soak cycle ${cycle}"
        if (( cycle == 1 )) && breaking kill-shell; then
            # Shown failing once: later checks count from here.
            dumps_offset="$(count_dumps)"
            exits_offset="$(count_exits)"
        fi
        if (( cycle == 1 )) && breaking hang-log; then
            hangs_offset=$(( hangs_offset + $(count_hangs) ))
        fi
        if (( cycle == 1 )) && breaking freeze-shell; then
            # Shown failing once: let the other steps run on a live shell.
            session "kill -CONT \$(systemctl --user show -P MainPID ${SHELL_APP}.service)" >/dev/null 2>&1 || true
            sleep 5
            cycle_start_shell="$(shell_run_started)"
        fi
        (( $(date +%s) < end )) || break
    done
    say "soak: ${cycle} cycles, ${actions} actions, ${action_failures} failed actions"
    "${DEVVM}" screenshot "${RESULTS_DIR}/${current_gpu}-soak-end.png" >/dev/null 2>&1 || true
}

# --- suspend ----------------------------------------------------------------

vm_status() {
    qmp query-status 2>/dev/null | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["status"])'
}

step_suspend() {
    local i waited status
    cycle_start_shell="$(shell_run_started)"
    for ((i = 1; i <= SUSPENDS; i++)); do
        say "suspend ${i} of ${SUSPENDS}"
        if (( i == 1 )) && breaking no-suspend; then
            say "break: sleep masked for suspend 1"
            vm "sudo systemctl mask --runtime suspend.target" >/dev/null 2>&1 || true
        fi
        # The SSH connection dies with the guest: leave it in the background.
        (timeout 30 "${DEVVM}" ssh "sudo systemctl suspend" >/dev/null 2>&1 &)
        waited=0
        status=""
        until [[ "${status}" == suspended ]]; do
            sleep 2
            waited=$((waited + 2))
            status="$(vm_status || true)"
            (( waited < 60 )) || break
        done
        if [[ "${status}" != suspended ]]; then
            record FAIL "suspend ${i}: the VM did not suspend" "QEMU state '${status}' after 60 s"
            wait_ssh 60 || true
            vm "sudo systemctl unmask --runtime suspend.target" >/dev/null 2>&1 || true
            continue
        fi
        sleep 5
        if (( i == 2 )) && breaking no-wake; then
            say "break: suspend 2 is not woken up"
        else
            qmp system_wakeup >/dev/null
        fi
        if wait_ssh 120; then
            record ok "suspend ${i}: the VM resumed"
        else
            record FAIL "suspend ${i}: the VM did not answer after resume" "QEMU state '$(vm_status || true)'"
            # Wake it (again) so that the next rounds still run.
            qmp system_wakeup >/dev/null 2>&1 || true
            wait_ssh 120 || return 0
        fi
        sleep 10
        # Unlock if the screen locked on resume.
        vm "loginctl unlock-sessions" >/dev/null 2>&1 || true
        sleep 3
        verify "resume ${i}"
    done
}

# --- login, logout, lock, unlock ----------------------------------------------

# The user's graphical session at the login screen's seat, not ending.
# Not the user's Display property: logind falls back to any other session
# for it, and the gate's own SSH logins are sessions of the same user, so
# it never went empty after a logout.
session_id() {
    vm "for s in \$(loginctl list-sessions --no-legend | awk '\$3 == \"${USER_NAME}\" { print \$1 }'); do
            [ \"\$(loginctl show-session \$s -p Remote --value)\" = no ] || continue
            case \"\$(loginctl show-session \$s -p Type --value)/\$(loginctl show-session \$s -p State --value)\" in
                wayland/closing|x11/closing) ;;
                wayland/*|x11/*) echo \$s ;;
            esac
        done" 2>/dev/null | tail -n1
}

type_password() {
    local password char i
    password="$(cat "${STATE}/user-password")"
    for ((i = 0; i < ${#password}; i++)); do
        char="${password:i:1}"
        "${DEVVM}" key "${char}"
        sleep 0.15
    done
    sleep 0.3
    "${DEVVM}" key ret
}

# Logs out as a person does: the system menu behind the logo, Log Out,
# then the confirmation (ksmserver's logout, which saves the session).
logout_from_menu() {
    guest press "Top Bar/${DISTRO_NAME} menu" &&
        guest showing "System Menu/Log Out…" &&
        guest press "System Menu/Log Out…" &&
        guest showing "Log out now?" &&
        guest press "Log out now?/Log Out"
}

# Waits until session $1 is gone (or closing); 0 when it went.
wait_session_gone() {
    local sid="$1" waited=0 state
    while :; do
        state="$(vm "loginctl show-session ${sid} -p State --value 2>/dev/null" | tail -n1)"
        [[ -z "${state}" || "${state}" == closing ]] && [[ -z "$(session_id)" ]] && return 0
        sleep 2
        waited=$((waited + 2))
        (( waited < 60 )) || return 1
    done
}

locked_hint() {
    vm "loginctl show-session $1 -p LockedHint --value" 2>/dev/null | tail -n1
}

wait_locked_hint() {
    local sid="$1" want="$2" i
    for ((i = 0; i < 15; i++)); do
        [[ "$(locked_hint "${sid}")" == "${want}" ]] && return 0
        sleep 1
    done
    return 1
}

# KWin's thread stacks when its main thread sticks (tests/vm/kwin-stall-
# stacks.py; gdb stops KWin while it reads them), at most $1 captures.
start_stacks() {
    vm "cat > ${GUEST_DIR}/kwin-stall-stacks.py" <"${REPO_ROOT}/tests/vm/kwin-stall-stacks.py"
    vm "sudo systemd-run --quiet --unit=${DISTRO_ID}-gate-stacks --collect python3 -I ${GUEST_DIR}/kwin-stall-stacks.py /var/tmp/${DISTRO_ID}-probe/stacks $1" >/dev/null 2>&1 \
        || say "info  [${current_gpu}/${current_step}] the KWin stack catcher did not start"
}

step_login() {
    local i sid
    [[ "${STACKS}" != 1 ]] || start_stacks 2
    for ((i = 1; i <= LOGINS; i++)); do
        say "round ${i} of ${LOGINS}"
        sid="$(session_id)"
        if [[ -z "${sid}" ]]; then
            record FAIL "round ${i}: no session to log out of"
            return 0
        fi
        if (( i == 1 )) && breaking no-logout; then
            say "break: no logout asked in round 1"
        else
            logout_from_menu >>"${RESULTS_DIR}/${current_gpu}-login-actions.log" 2>&1 ||
                say "info  round ${i}: the menu path to Log Out did not answer (see ${current_gpu}-login-actions.log)"
        fi
        if wait_session_gone "${sid}"; then
            record ok "round ${i}: logout" "session ${sid} ended"
        else
            "${DEVVM}" screenshot "${RESULTS_DIR}/${current_gpu}-login-${i}-no-logout.png" >/dev/null 2>&1 || true
            vm "loginctl list-sessions --no-legend; loginctl session-status ${sid} --no-pager" >"${RESULTS_DIR}/${current_gpu}-login-${i}-no-logout.txt" 2>&1 || true
            record FAIL "round ${i}: logout did not end the session" "session ${sid}, see ${current_gpu}-login-${i}-no-logout.txt"
            # End it so that the next rounds still run. Ending it from
            # outside also ends SDDM's helper in the session, which SDDM
            # takes for a failed password and shows no login screen: start
            # SDDM again.
            vm "loginctl terminate-session ${sid}" >/dev/null 2>&1 || true
            wait_session_gone "${sid}" || return 0
            vm "sudo systemctl restart sddm" >/dev/null 2>&1 || true
        fi
        # The login screen: given time to show, then the password is typed
        # as a person would. Automatic login again (if the disk sets it) is
        # accepted as a login.
        sleep 12
        "${DEVVM}" screenshot "${RESULTS_DIR}/${current_gpu}-login-${i}-greeter.png" >/dev/null 2>&1 || true
        if (( i == 2 )) && breaking no-login; then
            say "break: no password typed in round 2"
        elif [[ -z "$(session_id)" ]]; then
            type_password
        fi
        if login_reached 120; then
            record ok "round ${i}: login" "session $(session_id)"
        else
            record FAIL "round ${i}: login did not reach a desktop" "see ${current_gpu}-login-${i}-greeter.png"
            "${DEVVM}" key esc
            sleep 2
            type_password
            login_reached 120 || return 0
        fi
        sleep 5
        cycle_start_shell="$(shell_run_started)"
        sid="$(session_id)"
        # Lock as a person does: Meta+L.
        if (( i == 3 )) && breaking no-lock; then
            say "break: no lock asked in round 3"
        else
            key meta_l-l
        fi
        if wait_locked_hint "${sid}" yes; then
            record ok "round ${i}: lock"
        else
            record FAIL "round ${i}: lock did not lock the session"
            vm "loginctl lock-session ${sid}" >/dev/null 2>&1 || true
            wait_locked_hint "${sid}" yes || true
        fi
        sleep 3
        "${DEVVM}" screenshot "${RESULTS_DIR}/${current_gpu}-login-${i}-locked.png" >/dev/null 2>&1 || true
        # Unlock with the password at the lock screen.
        if (( i == 4 )) && breaking no-unlock; then
            say "break: no password typed at the lock screen in round 4"
        else
            "${DEVVM}" key shift
            sleep 1.5
            type_password
        fi
        if wait_locked_hint "${sid}" no; then
            record ok "round ${i}: unlock"
        else
            "${DEVVM}" screenshot "${RESULTS_DIR}/${current_gpu}-login-${i}-still-locked.png" >/dev/null 2>&1 || true
            record FAIL "round ${i}: unlock did not unlock the session" "see ${current_gpu}-login-${i}-still-locked.png"
            vm "loginctl unlock-session ${sid}" >/dev/null 2>&1 || true
            wait_locked_hint "${sid}" no || true
        fi
        sleep 3
        verify "round ${i}"
    done
}

# A graphical session with the shell drawing the desktop.
login_reached() {
    local limit="$1" waited=0
    until [[ -n "$(session_id)" ]] && wait_session 5; do
        sleep 3
        waited=$((waited + 3))
        (( waited < limit )) || return 1
    done
}

# --- crash fixes of Nightly 2 ------------------------------------------------

shell_pid() {
    session "systemctl --user show -P MainPID ${SHELL_APP}.service" 2>/dev/null | tail -n1
}

# The apps whose windows must outlive a shell or KWin restart.
KEEP_APPS="dolphin ${DISTRO_ID}-settings ${DISTRO_ID}-text-editor"

app_pids() {
    local app out=""
    for app in ${KEEP_APPS}; do
        out+="${app}=$(vm "pgrep -u ${USER_NAME} -x '${app:0:15}' | head -n1" | tail -n1) "
    done
    printf '%s\n' "${out% }"
}

open_keep_apps() {
    guest press "Dock/Files" >/dev/null 2>&1 || true
    guest press "Dock/Settings" >/dev/null 2>&1 || true
    # Through the user manager, as the launcher starts apps (its
    # environment, QT_WAYLAND_RECONNECT included).
    session "systemd-run --user --quiet --collect ${DISTRO_ID}-text-editor" >/dev/null 2>&1 || true
    wait_app dolphin >/dev/null 2>&1 || true
    wait_app "${DISTRO_ID}-settings" >/dev/null 2>&1 || true
    wait_app "${DISTRO_ID}-text-editor" >/dev/null 2>&1 || true
    sleep 3
}

# The shell is back: a new process, active, drawing the top bar and the dock.
wait_shell_back() {
    local old="$1" limit="$2" waited=0 now
    while :; do
        now="$(shell_pid)"
        if [[ -n "${now}" && "${now}" != 0 && "${now}" != "${old}" ]] &&
            session "systemctl --user is-active --quiet ${SHELL_APP}.service" >/dev/null 2>&1 &&
            guest enable >/dev/null 2>&1 && guest showing "Top Bar" "Dock" >/dev/null 2>&1; then
            return 0
        fi
        sleep 2
        waited=$((waited + 2))
        (( waited < limit )) || return 1
    done
}

# Every app still runs with the same process and is in the dock as running.
check_windows_kept() {
    local label="$1" before="$2" after missing=""
    after="$(app_pids)"
    local app was is
    for app in ${KEEP_APPS}; do
        was="$(tr ' ' '\n' <<<"${before}" | sed -n "s/^${app}=//p")"
        is="$(tr ' ' '\n' <<<"${after}" | sed -n "s/^${app}=//p")"
        [[ -n "${was}" && "${was}" == "${is}" ]] || missing+="${app} "
    done
    local running=""
    for app in Files Settings; do
        guest describe "Dock/${app}" 2>/dev/null | grep -q Running || running+="${app} "
    done
    printf '%s: before %s, after %s, dock not running: %s\n' "${label}" "${before}" "${after}" "${running:-none}" >>"${RESULTS_DIR}/${current_gpu}-crashfix-windows.log"
    if [[ -z "${missing}" && -z "${running}" ]]; then
        record ok "windows kept after ${label}" "${after}"
    else
        record FAIL "windows lost after ${label}" "${missing:+gone: ${missing}}${running:+not running in the dock: ${running}}"
    fi
}

kwin_dumps() {
    vm "sudo coredumpctl list --no-legend --since \"\$(uptime -s)\" 2>/dev/null | grep -c kwin_wayland || true" | tail -n1
}

crashfix_kwin() {
    local i old_kwin new_kwin old_shell dumps_before exits_before before waited
    before="$(app_pids)"
    for ((i = 1; i <= KWIN_KILLS; i++)); do
        old_kwin="$(vm "pgrep -u ${USER_NAME} -x kwin_wayland" | tail -n1)"
        old_shell="$(shell_pid)"
        dumps_before="$(count_dumps)"
        exits_before="$(count_exits)"
        # SIGKILL: KWin ends at once, as in a crash, without a core of its
        # own; its wrapper starts it again on the same Wayland socket.
        if (( i == 1 )) && breaking kwin-segv; then
            say "break: KWin killed with SIGSEGV"
            vm "kill -SEGV ${old_kwin}" >/dev/null 2>&1 || true
        else
            vm "kill -KILL ${old_kwin}" >/dev/null 2>&1 || true
        fi
        waited=0
        new_kwin=""
        until [[ -n "${new_kwin}" && "${new_kwin}" != "${old_kwin}" ]]; do
            sleep 2
            waited=$((waited + 2))
            new_kwin="$(vm "pgrep -u ${USER_NAME} -x kwin_wayland" | tail -n1)"
            (( waited < 60 )) || break
        done
        if [[ -z "${new_kwin}" || "${new_kwin}" == "${old_kwin}" ]]; then
            record FAIL "KWin restart ${i}: KWin did not start again"
            return 0
        fi
        if wait_shell_back "${old_shell}" 90; then
            record ok "KWin restart ${i}: the shell came back" "KWin ${old_kwin} to ${new_kwin}, shell ${old_shell} to $(shell_pid)"
        else
            "${DEVVM}" screenshot "${RESULTS_DIR}/${current_gpu}-crashfix-kwin-${i}.png" >/dev/null 2>&1 || true
            record FAIL "KWin restart ${i}: the shell did not come back" "screenshot ${current_gpu}-crashfix-kwin-${i}.png"
        fi
        # The shell leaves with the old KWin on purpose (an exit, not a
        # crash): a core of it here is the render-thread crash.
        if (( $(count_dumps) == dumps_before )); then
            record ok "KWin restart ${i}: no shell core dump"
        else
            record FAIL "KWin restart ${i}: the shell dumped core" "$(dump_info "kwin-${i}-shell-core")"
            dumps_offset=$(( dumps_offset + $(count_dumps) - dumps_before ))
        fi
        exits_offset=$(( exits_offset + $(count_exits) - exits_before ))
        sleep 5
    done
    cycle_start_shell="$(shell_run_started)"
    # Qt apps try to reconnect to the new KWin (QT_WAYLAND_RECONNECT, Qt's
    # own and still experimental): reported, not a criterion of the gate.
    local after app was is lost=""
    after="$(app_pids)"
    for app in ${KEEP_APPS}; do
        was="$(tr ' ' '\n' <<<"${before}" | sed -n "s/^${app}=//p")"
        is="$(tr ' ' '\n' <<<"${after}" | sed -n "s/^${app}=//p")"
        [[ -n "${was}" && "${was}" == "${is}" ]] || lost+="${app} "
    done
    say "info  apps after ${KWIN_KILLS} KWin restarts: ${after}${lost:+ (closed: ${lost% })}"
}

# Notify, then CloseNotification at once, soon and late (the app withdraws
# it, as Discord does when the message is read elsewhere); then the same
# through the notification portal that Flatpak apps use.
crashfix_notifications() {
    local pid_before failures
    pid_before="$(shell_pid)"
    # The loops run in the guest shell, so they must not expand here.
    # shellcheck disable=SC2016
    failures="$(session 'f=0; n=0; for delay in 0 0 0.05 0.1 0.2 0.3 0.5 0.8 1 1.5 2 0 0.1 0.4 1 0 0.2 0.6 1.2 3; do
        n=$((n+1)); sleep 0.5
        r=$(gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify "gate$n" 0 dialog-information "Withdrawn $n after $delay s" "Message $n $RANDOM" "[]" "{}" 10000) || { f=$((f+1)); continue; }
        id=$(echo "$r" | sed -n "s/.*uint32 \([0-9]*\).*/\1/p")
        sleep "$delay"
        gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || f=$((f+1))
    done; echo $f' 2>"${RESULTS_DIR}/${current_gpu}-crashfix-notify.log" | tail -n1)"
    # shellcheck disable=SC2016
    session 'for n in 1 2 3 4 5 6 7 8; do
        gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop --method org.freedesktop.portal.Notification.AddNotification "gate$n" "{\"title\": <\"Portal $n\">, \"body\": <\"Gate body\">}" >/dev/null
        sleep 0.$n
        gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop --method org.freedesktop.portal.Notification.RemoveNotification "gate$n" >/dev/null
    done' >>"${RESULTS_DIR}/${current_gpu}-crashfix-notify.log" 2>&1 || say "info  the notification portal refused a call (see ${current_gpu}-crashfix-notify.log)"
    if breaking protocol-log; then
        say "break: writing a shell protocol error line to the journal"
        vm "echo 'wl_display#1: error 1: invalid object 42 (gate break case, a protocol error)' | systemd-cat -t ${SHELL_APP} -p err" >/dev/null 2>&1 || true
    fi
    sleep 5
    if [[ "$(shell_pid)" == "${pid_before}" ]] && guest showing "Top Bar" "Dock" >/dev/null 2>&1 && [[ "${failures:-1}" == 0 ]]; then
        record ok "withdrawn notifications: the shell kept running" "20 direct, 8 through the portal, shell ${pid_before}"
    else
        record FAIL "withdrawn notifications" "shell ${pid_before} to $(shell_pid), ${failures:-?} failed calls"
    fi
    if vm "sudo journalctl -b --no-pager -t ${SHELL_APP} 2>/dev/null | grep -qi 'protocol error'"; then
        record FAIL "withdrawn notifications: Wayland protocol error" "$(excerpt protocol 'protocol error')"
    else
        record ok "withdrawn notifications: no Wayland protocol error"
    fi
}

# A shell crash (SIGSEGV): systemd starts it again, the windows stay, and
# the crash reporter (opted in) shows the trace read from the core.
crashfix_shell_crash() {
    local before old dumps_before exits_before report frames named
    if breaking no-report; then
        say "break: crash reports not opted in"
    else
        session "kwriteconfig6 --file ${DISTRO_ID}rc --group CrashReports --key Offer true" >/dev/null 2>&1 || true
    fi
    if breaking no-restart; then
        say "break: the shell's service does not restart it"
        session "mkdir -p ~/.config/systemd/user/${SHELL_APP}.service.d && printf '[Service]\nRestart=no\n' >~/.config/systemd/user/${SHELL_APP}.service.d/gate-break.conf && systemctl --user daemon-reload" >/dev/null 2>&1 || true
    fi
    session "pgrep -f '^/usr/bin/${DISTRO_ID}-crashreport' >/dev/null || systemd-run --user --quiet --collect /usr/bin/${DISTRO_ID}-crashreport" >/dev/null 2>&1 || true
    open_keep_apps
    before="$(app_pids)"
    old="$(shell_pid)"
    dumps_before="$(count_dumps)"
    exits_before="$(count_exits)"
    session "kill -SEGV ${old}" >/dev/null 2>&1 || true
    if breaking kill-app; then
        say "break: Files closed while the shell is down"
        vm "pkill -u ${USER_NAME} -x dolphin" >/dev/null 2>&1 || true
    fi
    if wait_shell_back "${old}" 60; then
        record ok "shell crash: systemd started the shell again" "${old} to $(shell_pid)"
    else
        record FAIL "shell crash: the shell did not come back"
        session "rm -f ~/.config/systemd/user/${SHELL_APP}.service.d/gate-break.conf; systemctl --user daemon-reload; systemctl --user reset-failed ${SHELL_APP}.service; systemctl --user start ${SHELL_APP}.service" >/dev/null 2>&1 || true
        wait_shell_back "${old}" 60 || true
    fi
    sleep 5
    if (( $(count_dumps) > dumps_before )); then
        record ok "shell crash: the crash check sees the core dump"
    else
        record FAIL "shell crash: no core dump seen for the deliberate crash"
    fi
    dumps_offset=$(( dumps_offset + $(count_dumps) - dumps_before ))
    exits_offset=$(( exits_offset + $(count_exits) - exits_before ))
    cycle_start_shell="$(shell_run_started)"
    check_windows_kept "the shell crash" "${before}"
    # The reporter offers the report in a notification; the user opens it.
    local offer="Notifications/${SHELL_APP} quit unexpectedly/Review Report…"
    if guest showing "${offer}" >/dev/null 2>&1 || { sleep 20; guest showing "${offer}" >/dev/null 2>&1; }; then
        record ok "crash reporter: the report is offered in a notification"
        guest press "${offer}" >/dev/null 2>&1 || true
    else
        record FAIL "crash reporter: no notification offers the report"
    fi
    # The report window; its text is final when the trace has been read.
    report="$(guest text "${DISTRO_ID}-crashreport" "Report text" 60 2>/dev/null || true)"
    local waited=0
    while [[ "${report}" != *"Stack trace"*'#'* ]] && (( waited < 150 )); do
        sleep 10
        waited=$((waited + 10))
        report="$(guest text "${DISTRO_ID}-crashreport" "Report text" 20 2>/dev/null || true)"
    done
    printf '%s\n' "${report}" >"${RESULTS_DIR}/${current_gpu}-crashfix-report.txt"
    "${DEVVM}" screenshot "${RESULTS_DIR}/${current_gpu}-crashfix-report.png" >/dev/null 2>&1 || true
    # Frames: "#N  0xADDRESS in NAME (...)" or "#N  NAME (...) at FILE".
    frames="$( (grep -oE '#[0-9]+ +(0x[0-9a-f]+ in )?[^ ]+' <<<"${report}" || true) | wc -l)"
    named="$( (grep -oE '#[0-9]+ +(0x[0-9a-f]+ in )?[^ ]+' <<<"${report}" || true) | grep -vc ' ??$' || true)"
    if (( ${frames:-0} >= 3 && ${named:-0} >= 3 )) && grep -q "${SHELL_APP}" <<<"${report}"; then
        record ok "crash reporter: a trace with function names" "${named} of ${frames} frames named, ${current_gpu}-crashfix-report.txt"
    else
        record FAIL "crash reporter: no usable trace" "${frames:-0} frames, ${named:-0} named, ${current_gpu}-crashfix-report.txt"
    fi
    session "pkill -f '^/usr/bin/${DISTRO_ID}-crashreport'; kwriteconfig6 --file ${DISTRO_ID}rc --group CrashReports --key Offer false" >/dev/null 2>&1 || true
}

step_crashfix() {
    cycle_start_shell="$(shell_run_started)"
    open_keep_apps
    crashfix_kwin
    verify "the KWin restarts"
    crashfix_notifications
    verify "the withdrawn notifications"
    crashfix_shell_crash
    verify "the shell crash"
    local kd
    kd="$(kwin_dumps)"
    if (( ${kd:-0} == 0 )); then
        record ok "no kwin_wayland core dump"
    else
        record FAIL "kwin_wayland dumped core" "${kd} time(s), see ${current_gpu}-coredumps.txt"
    fi
}

# --- main -------------------------------------------------------------------

cleanup() {
    if [[ "${GATE_KEEP_VM:-0}" == 1 ]]; then
        # Keep the VM slot while the VM runs, so that no other test starts
        # on the same port and unit: `devvm.sh stop` (with the same
        # DEVVM_SLOT and DEVVM_VM_DIR) ends the wait.
        say "VM kept: DEVVM_INSTANCE=uefi DEVVM_SLOT=${DEVVM_SLOT} DEVVM_VM_DIR=${VM_DIR}"
        while [[ "$("${DEVVM}" status 2>/dev/null)" == "state:  running"* ]]; do
            sleep 10
        done
        return 0
    fi
    "${DEVVM}" stop >/dev/null 2>&1 || true
    # Only the logs and screenshots stay: the disk copy is gigabytes.
    rm -f "${VM_DIR}/disk.qcow2"
}

main() {
    install -d "${RESULTS_DIR}"
    : >"${RESULTS}"
    [[ -r "${GOLDEN}" ]] || die "no golden disk at ${GOLDEN}"
    say "SelvaraOS Wayland gate, ${STAMP}"
    apply_break check
    say "disk ${GOLDEN} (reflink copy), packages: ${DEBS:-none}, soak ${SOAK_MINUTES} min, profiles: ${GPUS}${BREAK:+, break case ${BREAK}}"
    say "host QEMU: $(qemu-system-x86_64 --version | head -n1)"
    say "VirtualBox (VMSVGA): $(command -v VBoxManage >/dev/null && echo available || echo 'not installed on this host: not run here; it stays on the hand checklist')"
    trap cleanup EXIT

    local gpu step reason
    for gpu in ${GPUS}; do
        current_gpu="${gpu}"
        current_step="setup"
        if ! reason="$(gpu_support "${gpu}")"; then
            say "SKIP  [${gpu}] ${reason}: this profile is not covered by this run"
            continue
        fi
        say "profile ${gpu}"
        boot_vm "${gpu}" || { failed=$((failed + 1)); continue; }
        check_renderer "${gpu}"
        for step in ${STEPS}; do
            current_step="${step}"
            say "step ${step}"
            "step_${step}"
        done
        current_step="end"
        collect_logs "${gpu}"
        [[ "${GATE_KEEP_VM:-0}" == 1 ]] || "${DEVVM}" stop >/dev/null 2>&1 || true
    done
    say "result: ${passed} checks passed, ${failed} failed (soak actions: ${actions}, failed ${action_failures}; KWin hang lines: ${hangs_total})"
    (( failed == 0 ))
}

collect_logs() {
    local gpu="$1"
    vm "sudo coredumpctl list --no-legend 2>/dev/null; true" >"${RESULTS_DIR}/${gpu}-coredumps.txt" 2>/dev/null || true
    vm "sudo journalctl -b --no-pager -o short-iso -u 'user@*.service' 2>/dev/null | grep -i '${SHELL_APP}' | tail -n 200" >"${RESULTS_DIR}/${gpu}-shell-journal.txt" 2>/dev/null || true
    vm "sudo journalctl -b --no-pager -o short-iso 2>/dev/null | grep -i 'kwin_wayland' | tail -n 200" >"${RESULTS_DIR}/${gpu}-kwin-journal.txt" 2>/dev/null || true
    if [[ "${PROBE}" == 1 ]]; then
        vm "sudo journalctl -b --no-pager -o short-iso-precise 2>/dev/null | gzip -c" >"${RESULTS_DIR}/${gpu}-journal.txt.gz" 2>/dev/null || true
        vm "sudo tar -C /var/tmp -czf - ${DISTRO_ID}-probe" >"${RESULTS_DIR}/${gpu}-probe.tar.gz" 2>/dev/null || true
        vm "sudo dpkg-query -W ${DISTRO_ID}-base ${DISTRO_ID}-shell kwin-wayland" >"${RESULTS_DIR}/${gpu}-versions.txt" 2>/dev/null || true
    fi
}

main "$@"
