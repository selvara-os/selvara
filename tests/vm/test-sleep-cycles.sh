#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3, Block 1 item 5 (Tier 3): mixed sleep and wake-up cycles on a
# copy of an installed system, unattended (for the overnight queue).
#
#   systemd-run --user --unit=sleep-cycles --collect \
#       -E SLP_DEBS="$(ls out/packages/distro-base/selvara-{base,apt-source}_*.deb | tail -n2)" \
#       build/scripts/vm-slot.sh tests/vm/test-sleep-cycles.sh
#   (VM_SIZE=big in front of vm-slot.sh for the 4 GB run; default 2 GB)
#
# Two starts of the VM: the first with one display, the second with two
# (DEVVM_SECOND_DISPLAY=1). Each cycle mixes, by its number:
#   how it sleeps   the Sleep entry of the system menu (as a person does) or
#                   logind's Suspend made by the user inside the desktop
#                   session (the same call the menu makes; no lock first)
#   how it wakes    QMP system_wakeup after the sleep (the power button of
#                   the VM) or the clock alarm (rtcwake -m no)
#   how long        60 s, and one cycle of SLP_LONG_MINUTES (default 32)
#   lock            always on: the system locks on sleep (LockOnResume),
#                   and every third cycle is locked by hand before
#   media           every second cycle a player is on the session bus
#                   (tests/vm/lock/fake-mpris.py) and a quiet tone plays
# After every wake-up, all must hold for the cycle to pass:
#   the VM answers; KWin and the shell answer; the lock screen runs; the
#   screen (each display) is not black; the password typed at the lock
#   screen unlocks it; the top bar and the dock are there; the tone still
#   plays and PipeWire, WirePlumber and the player are there; the network
#   is back; no new core dump; the shell is the same run; the wake-up check
#   (ADR-0791) did not have to restart anything (when it did, the cycle
#   fails with "recovered").
#   The journal of the cycle, its kernel lines with timings and a screen
#   of each display are kept.
#
# Settings (environment):
#   SLP_BASE   folder with disk.qcow2 and efivars.fd of the installed system
#              (default: the 2.2.2 disk of n222; never modified, reflinked)
#   SLP_DEBS   .deb files to install first (the packages under test)
#   SLP_FILES  "SOURCE:GUEST_PATH ..." files copied over the installed
#              packages after SLP_DEBS (a script newer than its last build;
#              @DISTRO_ID@ and @DISTRO_NAME@ are filled in)
#   SLP_CYCLES total cycles (default 20, split over the two starts)
#   SLP_FIRST  number of the first cycle (default 1), for several VMs that
#              share one set of cycles; SLP_LONG_AT the cycle with the long
#              sleep (default the third from the end)
#   SLP_LONG_MINUTES  length of the long sleep (default 32; 0 for none)
#   SLP_GPU    software (default; screens can be taken) or virtio
#   SLP_BREAK  "kwin-stop": KWin is stopped (SIGSTOP) before cycle 2's
#              sleep, as a compositor that hangs: the wake-up check must
#              bring it back (the cycle then fails as "recovered", which is
#              what the case shows); "output-fail": KWin's "Applying output
#              config failed" line appears after cycle 1's wake-up, and the
#              wake-up check must switch the displays off and on;
#              "no-unlock": cycle 1 types a wrong password
#   SLP_OUT    results folder (default out/sleep-cycles/<date>)
# Results: $SLP_OUT/results.txt (one line per check, a summary at the end);
# exit status 0 only when every cycle passed.
set -uo pipefail

# Sourced (tests/vm/sleep-step.sh) it only defines the functions.
sourced=0
[[ "${BASH_SOURCE[0]}" != "$0" ]] && sourced=1
if (( ! sourced )) && [[ -z "${DEVVM_SLOT:-}" ]]; then
    exec "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/../../build/scripts/vm-slot.sh" "$(realpath "${BASH_SOURCE[0]}")" "$@"
fi

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

BASE="${SLP_BASE:-${MAIN_ROOT}/../selvara-worktrees/n222/out/n222/vm}"
DEBS="${SLP_DEBS:-}"
FILES="${SLP_FILES:-}"
CYCLES="${SLP_CYCLES:-20}"
# Several VMs share one set of cycles: this one numbers its cycles from
# SLP_FIRST (the number picks the mix of each cycle).
FIRST="${SLP_FIRST:-1}"
LONG_AT="${SLP_LONG_AT:-$(( FIRST + CYCLES - 3 ))}"
LONG_MINUTES="${SLP_LONG_MINUTES:-32}"
GPU="${SLP_GPU:-software}"
BREAK="${SLP_BREAK:-}"
OUT="${SLP_OUT:-${OUT_DIR}/sleep-cycles/$(date +%Y-%m-%d-%H%M%S)}"
RESULTS="${OUT}/results.txt"

# Sourced, the caller's running VM (DEVVM_VM_DIR) is used.
(( sourced )) || export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${OUT}/vm" ISOTEST_USER=tester
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
QMP_SOCK="${DEVVM_VM_DIR:-${OUT}/vm}/qmp.sock"
PASSWORD_FILE="${DEV_STATE_DIR}/iso-test/user-password"
GUEST_DIR="/tmp/${DISTRO_ID}-sleep"
SHELL_APP="${DISTRO_ID}-shell"

[[ -r "${PASSWORD_FILE}" ]] || die "no ${PASSWORD_FILE}"
if (( ! sourced )); then
    [[ -r "${BASE}/disk.qcow2" && -r "${BASE}/efivars.fd" ]] || die "no disk.qcow2 and efivars.fd in ${BASE}"
    [[ "${CYCLES}" =~ ^[1-9][0-9]*$ ]] || die "SLP_CYCLES must be a number"
    install -d "${OUT}/vm" "${OUT}/cycles"
fi
if [[ ! -e "${OUT_DIR}/cache/ovmf" ]]; then
    install -d "${OUT_DIR}/cache"
    ln -sfn ${MAIN_ROOT}/out/cache/ovmf "${OUT_DIR}/cache/ovmf"
fi

passed=0
failed=0
recovered=0

say() {
    printf '%s %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "${RESULTS}"
}

breaking() {
    [[ " ${BREAK} " == *" $1 "* ]]
}

vm() {
    timeout 120 "${DEVVM}" ssh "$@"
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

qmp() {
    python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${QMP_SOCK}" "$@"
}

vm_status() {
    qmp query-status 2>/dev/null | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["status"])'
}

wait_ssh() {
    local limit="$1" waited=0
    until timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; do
        sleep 3
        waited=$((waited + 3))
        (( waited < limit )) || return 1
    done
}

# Seconds until a command passes, or a failure after LIMIT seconds.
seconds_until() {
    local limit="$1" start now
    shift
    start="$(date +%s%N)"
    while :; do
        if "$@" >/dev/null 2>&1; then
            now="$(date +%s%N)"
            awk -v a="${start}" -v b="${now}" 'BEGIN { printf "%.1f", (b - a) / 1e9 }'
            return 0
        fi
        now="$(date +%s%N)"
        (( (now - start) / 1000000000 < limit )) || return 1
        sleep 0.5
    done
}

kwin_answers() {
    session "timeout 3 busctl --user --timeout=2 call org.kde.KWin /KWin org.kde.KWin activeOutputName"
}

shell_answers() {
    session "systemctl --user is-active --quiet ${SHELL_APP}.service && timeout 3 busctl --user --timeout=2 call org.kde.plasmashell /org/kde/osdService org.freedesktop.DBus.Introspectable Introspect >/dev/null"
}

greeter_runs() {
    vm "pgrep -u tester -f 'kscreenlocker_greet( |\$)'"
}

displays_report_on() {
    local state
    state="$(session "QT_QPA_PLATFORM=wayland kscreen-doctor --dpms show 2>&1")" || return 1
    grep -q 'dpms mode for screen' <<< "${state}" && ! grep -q -E 'dpms mode for screen .*: off' <<< "${state}"
}

seat_session() {
    vm "loginctl list-sessions --no-legend | awk '\$4 == \"seat0\" && \$3 == \"tester\" { print \$1 }' | head -n1"
}

locked() {
    [[ "$(vm "loginctl show-session $(seat_session) -p LockedHint --value")" == yes ]]
}

unlocked() {
    ! locked
}

type_text() {
    local text="$1" i char
    for ((i = 0; i < ${#text}; i++)); do
        char="${text:i:1}"
        "${DEVVM}" key "${char}" >/dev/null
        sleep 0.15
    done
}

# Mean and spread of the grey levels of a screen: black when both are tiny.
not_black() {
    python3 -I - "$1" <<'PY'
import sys
from PIL import Image, ImageStat
image = Image.open(sys.argv[1]).convert("L")
stat = ImageStat.Stat(image)
mean, spread = stat.mean[0], stat.stddev[0]
print(f"mean {mean:.1f} spread {spread:.1f}")
sys.exit(0 if mean > 6 or spread > 4 else 1)
PY
}

screen() {
    local file="$1" device="${2:-}"
    if [[ -n "${device}" ]]; then
        qmp screendump "{\"filename\": \"${file}\", \"format\": \"png\", \"device\": \"${device}\"}" >/dev/null 2>&1
    else
        qmp screendump "{\"filename\": \"${file}\", \"format\": \"png\"}" >/dev/null 2>&1
    fi
}

journal_count() {
    vm "sudo journalctl -b --no-pager -o cat $2 2>/dev/null | grep -c -- '$1' || true" | tail -n1
}

# The helpers the cycles use inside the VM, and the session settings: the
# screen locks on every sleep (the system default; earlier tests on these
# disks turned it off), never by itself while a test waits, no Welcome.
prepare_guest() {
    vm "rm -rf ${GUEST_DIR} && mkdir -p ${GUEST_DIR}"
    vm "cat > ${GUEST_DIR}/guest.py" <"${REPO_ROOT}/tests/smoke/guest.py"
    vm "cat > ${GUEST_DIR}/fake-mpris.py" <"${REPO_ROOT}/tests/vm/lock/fake-mpris.py"
    # A quiet tone of ten minutes for the media cycles.
    vm "python3 -I - ${GUEST_DIR}/tone.wav" <<'PY'
import math, struct, sys, wave
rate = 22050
frame = b"".join(struct.pack("<h", int(1600 * math.sin(2 * math.pi * 440 * i / rate))) for i in range(rate))
with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
    for _ in range(600):
        w.writeframes(frame)
PY
    # Welcome belongs to the first login; the screen locks on every sleep
    # (the system default; earlier tests on this disk turned it off) and
    # never by itself while the test waits.
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Welcome --key Finished true; pkill -x ${DISTRO_ID}-welcome; \
        kwriteconfig6 --file kscreenlockerrc --group Daemon --key LockOnResume true; \
        kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false; \
        busctl --user call org.freedesktop.ScreenSaver /ScreenSaver org.kde.screensaver configure; true" >/dev/null 2>&1
}

# Number of displays of the running VM.
guest_displays() {
    local count
    count="$(session "QT_QPA_PLATFORM=wayland kscreen-doctor -o 2>/dev/null | grep -c '^Output'" 2>/dev/null | tail -n1)"
    echo "${count:-1}"
}

boot() {
    local displays="$1"
    "${DEVVM}" stop >/dev/null 2>&1 || true
    rm -f "${OUT}/vm/disk.qcow2" "${OUT}/vm/efivars.fd" "${OUT}/vm/known_hosts"
    cp --reflink=always "${BASE}/disk.qcow2" "${OUT}/vm/disk.qcow2"
    cp --reflink=auto "${BASE}/efivars.fd" "${OUT}/vm/efivars.fd"
    chmod 0644 "${OUT}/vm/disk.qcow2" "${OUT}/vm/efivars.fd"
    local second=0
    [[ "${displays}" == 2 ]] && second=1
    # VMs of other checkouts sometimes still hold this slot's ports for a
    # while: QEMU then exits at once; try again a few times.
    local try started=0
    for try in 1 2 3 4 5; do
        if DEVVM_GPU="${GPU}" DEVVM_SECOND_DISPLAY="${second}" "${DEVVM}" start >"${OUT}/start-${displays}.log" 2>&1; then
            started=1
            break
        fi
        say "info the VM did not start (try ${try}): $(tail -n1 "${OUT}/start-${displays}.log" | cut -c1-160)"
        "${DEVVM}" stop >/dev/null 2>&1 || true
        sleep 60
    done
    (( started )) || { say "FAIL the VM did not start in 5 tries"; return 1; }
    wait_ssh 600 || { say "FAIL the VM did not answer"; return 1; }
    if [[ -n "${DEBS}" ]]; then
        # shellcheck disable=SC2086
        "${DEVVM}" install ${DEBS} >"${OUT}/install-${displays}.log" 2>&1 || { say "FAIL installing the packages under test"; return 1; }
        local pair
        for pair in ${FILES}; do
            # @DISTRO_ID@ and the like, as the package build fills them in.
            sed "s/@DISTRO_ID@/${DISTRO_ID}/g; s/@DISTRO_NAME@/${DISTRO_NAME}/g; s/@DISTRO_MAINTAINER@/${DISTRO_NAME}/g" "${pair%%:*}" \
                | vm "sudo tee ${pair#*:} >/dev/null && sudo chmod 0755 ${pair#*:}" || { say "FAIL copying ${pair}"; return 1; }
        done
        (timeout 30 "${DEVVM}" ssh "sudo systemctl reboot" >/dev/null 2>&1 &)
        sleep 20
        wait_ssh 600 || { say "FAIL the VM did not answer after the restart"; return 1; }
    fi
    vm "timeout 300 systemctl is-system-running --wait" >/dev/null 2>&1 || true
    seconds_until 300 shell_answers >/dev/null || { say "FAIL no desktop session in 300 s"; return 1; }
    prepare_guest
    session "kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -E '^Output|Geometry'" >"${OUT}/outputs-${displays}.txt" 2>&1 || true
    sleep 5
    say "started with ${displays} display(s), $(vm "dpkg-query -W -f '\${Version}' ${DISTRO_ID}-base")"
}

# logind's Suspend made by the user from inside the desktop session, as
# the shell's Sleep entry makes it. Over SSH the call would come from a
# remote session and polkit would ask for a password ("challenge"), so the
# caller first moves itself into the seat session's scope.
user_suspend() {
    local sid
    sid="$(seat_session)"
    vm "sudo bash -c 'echo \$\$ > /sys/fs/cgroup/user.slice/user-\$(id -u tester).slice/session-${sid}.scope/cgroup.procs && exec runuser -u tester -- busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager Suspend b true'"
}

record() {
    local cycle="$1" status="$2" name="$3" detail="${4:-}"
    printf '%s %-5s cycle %2s %s%s\n' "$(date +%H:%M:%S)" "${status}" "${cycle}" "${name}" "${detail:+: ${detail}}" | tee -a "${RESULTS}"
    [[ "${status}" == FAIL ]] && cycle_ok=0
    return 0
}

run_cycle() {
    local n="$1" displays="$2" sleep_s=60 way wake media=0 hand_lock=0 dir t shell_run status waited
    cycle_ok=1
    dir="${OUT}/cycles/${n}"
    install -d "${dir}"
    (( LONG_MINUTES > 0 && n == LONG_AT )) && sleep_s=$(( LONG_MINUTES * 60 ))
    [[ -n "${SLEEP_OVERRIDE:-}" ]] && sleep_s="${SLEEP_OVERRIDE}"
    if (( n % 2 == 1 )); then way=menu; else way=logind; fi
    if (( n % 4 == 1 )); then wake=alarm; else wake=qmp; fi
    (( n % 2 == 0 )) && media=1
    (( n % 3 == 0 )) && hand_lock=1
    say "cycle ${n}: ${displays} display(s), sleep ${sleep_s} s through the ${way}, woken by the ${wake}, media ${media}, locked by hand ${hand_lock}"
    shell_run="$(session "systemctl --user show -P InvocationID ${SHELL_APP}.service")"
    local dumps_before fix_before since
    dumps_before="$(vm "sudo coredumpctl list --no-legend 2>/dev/null | wc -l" | tail -n1)"
    fix_before="$(journal_count 'restarting' "-t ${DISTRO_ID}-wake-check")"
    since="$(vm "date '+%Y-%m-%d %H:%M:%S'")"

    if (( media )); then
        session "setsid -f python3 -I ${GUEST_DIR}/fake-mpris.py ${GUEST_DIR}/mpris-calls >/dev/null 2>&1 </dev/null; setsid -f pw-play ${GUEST_DIR}/tone.wav >/dev/null 2>&1 </dev/null" >/dev/null 2>&1
        sleep 3
    fi
    if (( hand_lock )); then
        vm "loginctl lock-session $(seat_session)" >/dev/null 2>&1
        sleep 4
    fi
    if breaking output-fail && (( n == 1 )); then
        # Writes KWin's line as the user right after the wake-up (the loop is
        # frozen with the session and notices the jump in time).
        say "break: a display set-up failure is written after the wake-up"
        session "setsid -f bash -c 'p=\$(date +%s); while sleep 1; do c=\$(date +%s); if (( c - p > 10 )); then echo \"kwin_core: Applying output config failed!\" | systemd-cat -t kwin_wayland_wrapper; exit; fi; p=\$c; done' >/dev/null 2>&1 </dev/null" >/dev/null 2>&1
    fi
    if breaking kwin-stop && (( n == 2 )); then
        say "break: KWin is stopped before the sleep"
        vm "pkill -STOP -x kwin_wayland" >/dev/null 2>&1 || true
    fi
    [[ "${wake}" == alarm ]] && vm "sudo rtcwake -m no -s ${sleep_s}" >/dev/null 2>&1

    if [[ "${way}" == menu ]]; then
        if ! { guest press "Top Bar/${DISTRO_NAME} menu" && guest press "System Menu/Sleep"; } >"${dir}/menu.log" 2>&1; then
            record "${n}" info "the menu path to Sleep did not answer (the screen may be locked); logind instead"
            (user_suspend >/dev/null 2>&1 &)
        fi
    else
        (user_suspend >/dev/null 2>&1 &)
    fi
    waited=0
    status=""
    until [[ "${status}" == suspended ]]; do
        sleep 1
        waited=$((waited + 1))
        status="$(vm_status || true)"
        (( waited < 60 )) || break
    done
    if [[ "${status}" != suspended ]]; then
        record "${n}" FAIL "the VM did not go to sleep" "QEMU state '${status}' after 60 s"
        return 1
    fi
    if [[ "${wake}" == qmp ]]; then
        sleep "${sleep_s}"
        qmp system_wakeup >/dev/null
    else
        waited=0
        while [[ "$(vm_status || true)" == suspended ]]; do
            sleep 2
            waited=$((waited + 2))
            if (( waited > sleep_s + 60 )); then
                record "${n}" FAIL "the clock alarm did not wake the VM" "woken by QMP after $((sleep_s + 60)) s"
                qmp system_wakeup >/dev/null
                break
            fi
        done
    fi
    if ! wait_ssh 120; then
        record "${n}" FAIL "the VM does not answer after the wake-up"
        screen "${dir}/no-answer.png"
        qmp system_wakeup >/dev/null 2>&1 || true
        wait_ssh 120 || return 1
    fi

    if t="$(seconds_until 30 kwin_answers)"; then record "${n}" ok "KWin answers" "${t} s"; else record "${n}" FAIL "KWin does not answer within 30 s"; fi
    if t="$(seconds_until 30 shell_answers)"; then record "${n}" ok "the shell answers" "${t} s"; else record "${n}" FAIL "the shell does not answer within 30 s"; fi
    if t="$(seconds_until 15 greeter_runs)"; then record "${n}" ok "the lock screen runs" "${t} s"; else record "${n}" FAIL "no lock screen within 15 s"; fi
    # No input before the screens are judged: the wake-up alone must turn
    # them on (a key or a mouse move would turn them on by itself).
    if t="$(seconds_until 20 displays_report_on)"; then record "${n}" ok "every display reports power on" "${t} s"; else record "${n}" FAIL "a display still reports power off 20 s after the wake-up" "$(session "QT_QPA_PLATFORM=wayland kscreen-doctor --dpms show 2>&1 | tr '\n' ' '")"; fi
    sleep 2
    screen "${dir}/display1-locked.png"
    if t="$(not_black "${dir}/display1-locked.png")"; then record "${n}" ok "display 1 shows the lock screen, not black" "${t}"; else record "${n}" FAIL "display 1 is black after the wake-up" "${t}, cycles/${n}/display1-locked.png"; fi
    # Still there a little later, with no input (the screens must not go
    # black again by themselves).
    sleep 15
    screen "${dir}/display1-locked-later.png"
    if t="$(not_black "${dir}/display1-locked-later.png")"; then record "${n}" ok "display 1 still shows the lock screen 15 s later" "${t}"; else record "${n}" FAIL "display 1 went black again after the wake-up" "${t}, cycles/${n}/display1-locked-later.png"; fi
    if [[ "${displays}" == 2 ]]; then
        screen "${dir}/display2-locked.png" display2
        if t="$(not_black "${dir}/display2-locked.png")"; then record "${n}" ok "display 2 not black" "${t}"; else record "${n}" FAIL "display 2 is black after the wake-up" "${t}, cycles/${n}/display2-locked.png"; fi
    fi

    # Unlock as a person: the password at the lock screen. The first key
    # only brings the password field forward, so a modifier goes first;
    # while a display is still turning on, KWin keeps every key for itself,
    # so the typing waits for all of them.
    local attempt unlocked_ok=0
    for attempt in 1 2; do
        "${DEVVM}" key ctrl >/dev/null 2>&1 || true
        seconds_until 15 displays_report_on >/dev/null || true
        sleep 2
        if breaking no-unlock && (( n == 1 )); then
            type_text "wrong-password"
        else
            type_text "$(cat "${PASSWORD_FILE}")"
        fi
        "${DEVVM}" key ret >/dev/null
        if t="$(seconds_until 20 unlocked)"; then
            unlocked_ok=1
            break
        fi
        screen "${dir}/unlock-attempt-${attempt}.png"
    done
    if (( unlocked_ok )); then
        record "${n}" ok "the password unlocks" "${t} s (attempt ${attempt})"
    else
        record "${n}" FAIL "the session is still locked 20 s after the password"
        screen "${dir}/still-locked.png"
        vm "loginctl unlock-session $(seat_session)" >/dev/null 2>&1 || true
        sleep 3
    fi
    sleep 2
    screen "${dir}/display1-desktop.png"
    if guest showing "Top Bar" "Dock" >/dev/null 2>&1; then record "${n}" ok "the top bar and the dock are there"; else record "${n}" FAIL "no top bar or dock after unlocking" "cycles/${n}/display1-desktop.png"; fi

    if (( media )); then
        if session "pgrep -x pw-play" >/dev/null 2>&1; then record "${n}" ok "the tone still plays"; else record "${n}" FAIL "the tone stopped during the sleep"; fi
        if session "busctl --user list | grep -q org.mpris.MediaPlayer2" >/dev/null 2>&1; then record "${n}" ok "the player is still there"; else record "${n}" FAIL "the player is gone"; fi
        session "pkill -x pw-play; pkill -f fake-mpris.py; true" >/dev/null 2>&1
    fi
    if session "systemctl --user is-active --quiet pipewire.service wireplumber.service" >/dev/null 2>&1; then record "${n}" ok "PipeWire and WirePlumber run"; else record "${n}" FAIL "PipeWire or WirePlumber is not running"; fi
    if t="$(seconds_until 45 vm "nmcli -t -f CONNECTIVITY general | grep -qx full")"; then record "${n}" ok "the network is back" "${t} s"; else record "${n}" FAIL "no network 45 s after the wake-up"; fi
    if [[ "$(vm "sudo coredumpctl list --no-legend 2>/dev/null | wc -l" | tail -n1)" == "${dumps_before}" ]]; then record "${n}" ok "no new core dump"; else record "${n}" FAIL "new core dump" "$(vm "sudo coredumpctl list --no-legend | tail -n1")"; fi
    if [[ "$(session "systemctl --user show -P InvocationID ${SHELL_APP}.service")" == "${shell_run}" ]]; then record "${n}" ok "the shell is the same run"; else record "${n}" FAIL "the shell was restarted"; fi
    if [[ "$(journal_count 'restarting' "-t ${DISTRO_ID}-wake-check")" == "${fix_before}" ]]; then
        record "${n}" ok "the wake-up check had nothing to restart"
    else
        recovered=$((recovered + 1))
        record "${n}" FAIL "recovered: the wake-up check restarted something" "$(vm "sudo journalctl -b --no-pager -o cat -t ${DISTRO_ID}-wake-check | tail -n3 | tr '\n' ' '")"
    fi
    if breaking kwin-stop && (( n == 2 )); then
        vm "pkill -CONT -x kwin_wayland" >/dev/null 2>&1 || true
    fi

    vm "sudo journalctl --no-pager -o short-precise --since '${since}'" >"${dir}/journal.txt" 2>&1 || true
    vm "sudo journalctl -k --no-pager -o short-precise --since '${since}' | grep -E 'PM: |ACPI: PM|Restarting tasks|suspend|resume'" >"${dir}/kernel-timing.txt" 2>&1 || true
    if (( cycle_ok )); then
        passed=$((passed + 1))
        say "cycle ${n}: PASS"
    else
        failed=$((failed + 1))
        say "cycle ${n}: FAIL"
    fi
}

# Sourced (tests/vm/sleep-step.sh): only the functions above.
if (( sourced )); then
    return 0
fi
: >"${RESULTS}"
say "sleep cycles: ${CYCLES}, long sleep ${LONG_MINUTES} min, profile ${GPU}, memory ${DEVVM_SLOT_MEMORY_MB:-default} MB, packages: ${DEBS:-none}, break: ${BREAK:-none}"
first=$(( FIRST - 1 + CYCLES / 2 ))
for displays in 1 2; do
    if ! boot "${displays}"; then
        failed=$((failed + (displays == 1 ? CYCLES / 2 : CYCLES - CYCLES / 2)))
        continue
    fi
    if (( displays == 1 )); then from="${FIRST}"; to="${first}"; else from=$((first + 1)); to=$(( FIRST + CYCLES - 1 )); fi
    for ((n = from; n <= to; n++)); do
        run_cycle "${n}" "${displays}" || { failed=$((failed + 1)); say "cycle ${n}: FAIL"; }
        sleep 5
    done
    vm "sudo journalctl -b --no-pager -o short-precise" >"${OUT}/journal-start-${displays}.txt" 2>&1 || true
done
"${DEVVM}" stop >/dev/null 2>&1 || true
rm -f "${OUT}/vm/disk.qcow2"
say "summary: ${passed} passed, ${failed} failed (${recovered} recovered by the wake-up check) of ${CYCLES}"
(( failed == 0 ))
