#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Tier 3 check of the memory pressure policy (Nightly 3 Block 2 items 3 to
# 5, ADR-0760), end to end in a session of an installed system:
#   1. Settings and the Store end their process once their window is closed.
#   2. The user answers: a growing application fills memory, the Force Quit
#      window opens by itself, the test chooses the heaviest row with the
#      keyboard (that is the user's answer: the shell closes nothing for a
#      minute), then Force Quit ends it. The shell itself closes nothing.
#   3. Nobody answers: the same application grows again, the window opens
#      by itself and is left alone; the shell closes the largest application
#      (only that one), says which and why in a notification, and the shell,
#      KWin and the session keep their processes.
# The memory filler is an Alacritty window running tests/perf/stress-4gb.d/
# hog.py in a unit named like an application's (app-Alacritty@hog.service),
# next to a smaller application that must survive (Settings).
#
# Usage (one VM slot; a 2 GB VM reaches pressure sooner, as on the smallest
# machines):
#   MP_DIR=/scratch MP_BASE=/base [MP_DEBS=/debs] DEVVM_GPU=software \
#     VM_SIZE=small build/scripts/vm-slot.sh tests/vm/test-memory-pressure.sh
# MP_BASE holds disk.qcow2 and efivars.fd (never written: a reflink copy is
# used). MP_DEBS: every .deb of that folder is installed first, then the VM
# restarts. Results: MP_DIR/log/result.txt (PASS/FAIL per check), the
# shell's journal, the notifications seen, screenshots (software GPU only).
# pass and fail always succeed, so A && pass || fail is an if-then-else here.
# shellcheck disable=SC2015,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${MP_DIR:?MP_DIR: the scratch folder}"
BASE_DIR="${MP_BASE:?MP_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${MP_DEBS:-}"
LOG="${DIR}/log"
HOGPY="${REPO_ROOT}/tests/perf/stress-4gb.d/hog.py"
WATCH="${REPO_ROOT}/tests/vm/notify-watch.py"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
HOGUNIT="app-Alacritty@hog.service"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*

RESULT="${LOG}/result.txt"
: >"${RESULT}"
fails=0
pass() { printf 'PASS %s\n' "$*" | tee -a "${RESULT}"; }
fail() { printf 'FAIL %s\n' "$*" | tee -a "${RESULT}"; fails=$((fails + 1)); }
note() { printf '     %s\n' "$*" | tee -a "${RESULT}"; }

vm() { timeout "${VM_TIMEOUT:-300}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
cleanup() {
    "${DEVVM}" stop >/dev/null 2>&1
    rm -f "${DIR}/vm/disk.qcow2"
}
trap cleanup EXIT

# The shell's journal lines of the policy since the test began.
guard_log() { session "journalctl --user -u ${OWN}-shell -o short-monotonic --no-pager --since=@${T0} | grep 'memory guard' || true"; }
# Waits up to $2 seconds for a line matching $1 in the shell's journal.
wait_guard() {
    local pattern="$1" limit="$2" t=0
    while ((t < limit)); do
        if guard_log 2>/dev/null | grep -q -- "${pattern}"; then
            return 0
        fi
        sleep 2
        t=$((t + 2))
    done
    return 1
}
pid_of() { session "pgrep -u ${ISOTEST_USER} -x $1 | head -n1" 2>/dev/null; }
kwin_close() { # resourceClass substring
    session "cat > /tmp/mpclose.js <<'JS'
workspace.windowList().forEach(function (w) { if (w.normalWindow && w.resourceClass.indexOf('$1') >= 0) { w.closeWindow(); } });
JS
id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/mpclose.js mpclose | awk '{print \$2}')
busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run >/dev/null
sleep 1
busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s mpclose >/dev/null"
}
start_hog() { # step MB, interval s
    session "systemctl --user reset-failed ${HOGUNIT} 2>/dev/null; systemd-run --user --collect --quiet --unit=${HOGUNIT} -E WAYLAND_DISPLAY=wayland-0 alacritty --class hogwin,hogwin -e python3 /tmp/hog.py $1 $2 12000 600 /tmp/hog.log"
}
hog_active() { [[ "$(session "systemctl --user is-active ${HOGUNIT}" 2>/dev/null)" == active ]]; }

# --- start ---------------------------------------------------------------------
for _ in $(seq 18); do
    timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1 || break
    sleep 10
done
if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
wait_ssh || die "no SSH"
wait_session || die "the session did not start"
sleep 15
if [[ -n "${DEBS}" ]]; then
    vm "rm -rf /tmp/mpdebs && mkdir -p /tmp/mpdebs"
    for deb in "${DEBS}"/*.deb; do
        "${DEVVM}" ssh "cat > /tmp/mpdebs/$(basename "${deb}")" <"${deb}"
    done
    vm "sudo DEBIAN_FRONTEND=noninteractive dpkg -i /tmp/mpdebs/*.deb" >"${LOG}/install.txt" 2>&1 || note "dpkg -i reported errors (see install.txt); continuing with what configured"
    vm "dpkg-query -W -f '\${Package} \${Version} \${db:Status-Abbrev}\n' '${OWN}-*'" >"${LOG}/versions.txt" 2>&1 || true
    vm "sudo systemctl reboot" >/dev/null 2>&1
    sleep 30
    wait_ssh && wait_session || die "the VM did not come back after the install"
fi
sleep 40
"${DEVVM}" ssh "cat > /tmp/hog.py" <"${HOGPY}"
"${DEVVM}" ssh "cat > /tmp/notify-watch.py" <"${WATCH}"
T0="$(vm "date +%s")"
session "systemd-run --user --collect --quiet --unit=mp-notify python3 /tmp/notify-watch.py /tmp/notify.log"
vm "free -m; cat /proc/swaps; cat /sys/kernel/mm/lru_gen/enabled; systemctl show user@1000.service -p MemoryLow -p ManagedOOMMemoryPressureLimit" >"${LOG}/memory-start.txt" 2>&1
KWIN0="$(pid_of kwin_wayland)"
SHELL0="$(pid_of "${OWN}-shell")"
SMS0="$(pid_of ksmserver)"
note "start: kwin ${KWIN0}, shell ${SHELL0}, ksmserver ${SMS0}"
session "grep -E '^(Rss|Pss):' /proc/${SHELL0}/smaps_rollup" >"${LOG}/shell-idle-rollup.txt" 2>&1 || true
note "shell at idle: $(tr '\n' ' ' <"${LOG}/shell-idle-rollup.txt")"
session "journalctl --user -b -u ${OWN}-shell -o cat --no-pager | grep 'memory guard' | head -n 3" >"${LOG}/guard-start.txt" 2>&1
grep -q "PSI trigger on" "${LOG}/guard-start.txt" && pass "memory guard: kernel pressure trigger on" || fail "memory guard: no trigger line (guard-start.txt)"

# --- 1. Settings and the Store end with their window --------------------------
for app in settings store; do
    session "systemd-run --user --collect --quiet --unit=mp-${app} -E WAYLAND_DISPLAY=wayland-0 ${OWN}-${app}"
    sleep 12
    p="$(pid_of "${OWN}-${app}")"
    if [[ -z "${p}" ]]; then
        fail "${app}: did not start"
        continue
    fi
    rss="$(session "awk '/^Pss:/ {print \$2}' /proc/${p}/smaps_rollup" 2>/dev/null)"
    note "${app} open: pid ${p}, PSS ${rss} kB"
    kwin_close "${OWN}-${app}"
    gone=no
    for _ in $(seq 10); do
        sleep 1
        session "kill -0 ${p}" >/dev/null 2>&1 || { gone=yes; break; }
    done
    if [[ "${gone}" == yes ]]; then
        pass "${app}: the process ended after its window closed"
    else
        fail "${app}: still running 10 s after its window closed (pid ${p})"
        session "ps -o pid,rss,stat,cmd -p ${p}" >>"${RESULT}" 2>&1 || true
        session "kill ${p}" >/dev/null 2>&1 || true
    fi
done

# The survivor: a smaller application that must not be closed.
session "systemd-run --user --collect --quiet --unit=app-${OWN}-settings@mp.service -E WAYLAND_DISPLAY=wayland-0 ${OWN}-settings"
sleep 10
SETTINGS0="$(pid_of "${OWN}-settings")"

# --- 2. The user answers -------------------------------------------------------
note "scenario 2 (the user answers): hog +48 MB every 0.5 s"
start_hog 48 0.5
if wait_guard "opening the Force Quit window" 240; then
    pass "warning: the Force Quit window opened by itself"
    session "systemctl --user kill --signal=SIGSTOP ${HOGUNIT}"
    sleep 2
    shot auto-window
    # The user's answer: the first row (the heaviest) is chosen.
    "${DEVVM}" key down
    sleep 1
    shot answered
    mark="$(vm "date +%s")"
    sleep 25
    if guard_log | grep -q "memory guard: closed"; then
        fail "the shell closed an application while the user was choosing"
    else
        pass "no automatic close while the user is choosing (25 s)"
    fi
    "${DEVVM}" key ret
    sleep 4
    if hog_active; then
        fail "Force Quit with the keyboard did not end the chosen application"
        session "systemctl --user kill --signal=SIGKILL ${HOGUNIT}" >/dev/null 2>&1 || true
    else
        pass "Force Quit (keyboard) ended the chosen application"
    fi
    note "answer given at $((mark - T0)) s after the start"
else
    fail "no low-memory warning within 240 s"
    guard_log | tail -n 20 >>"${RESULT}"
fi
session "systemctl --user stop ${HOGUNIT}" >/dev/null 2>&1 || true
session "systemctl --user reset-failed ${HOGUNIT}" >/dev/null 2>&1 || true
note "waiting for calm (60 s)"
sleep 60

# --- 3. Nobody answers ---------------------------------------------------------
note "scenario 3 (nobody answers): hog +32 MB every 0.5 s"
T3="$(vm "date +%s")"
start_hog 32 0.5
if wait_guard "closed ${HOGUNIT}" 420; then
    pass "the shell closed the largest application after nobody answered"
    guard_log >"${LOG}/guard.txt"
    awk '/opening the Force Quit window/ {w=$0} /closed app-/ {c=$0} END {print "warn: " w; print "close: " c}' "${LOG}/guard.txt" | tee -a "${RESULT}"
    sleep 3
    shot after-close
    if session "grep -q 'was closed' /tmp/notify.log" >/dev/null 2>&1; then
        pass "a notification says which application was closed and why"
        session "grep 'was closed' /tmp/notify.log" >>"${LOG}/notifications.txt" 2>&1 || true
    else
        fail "no notification about the closed application"
    fi
else
    fail "the shell did not close the largest application within 420 s"
fi
session "systemctl --user stop ${HOGUNIT}" >/dev/null 2>&1 || true
sleep 20

# --- what survived -------------------------------------------------------------
KWIN1="$(pid_of kwin_wayland)"
SHELL1="$(pid_of "${OWN}-shell")"
SMS1="$(pid_of ksmserver)"
SETTINGS1="$(pid_of "${OWN}-settings")"
[[ -n "${KWIN1}" && "${KWIN1}" == "${KWIN0}" ]] && pass "KWin kept its process (${KWIN1})" || fail "KWin process changed: ${KWIN0} -> ${KWIN1}"
[[ -n "${SHELL1}" && "${SHELL1}" == "${SHELL0}" ]] && pass "the shell kept its process (${SHELL1})" || fail "shell process changed: ${SHELL0} -> ${SHELL1}"
[[ -n "${SMS1}" && "${SMS1}" == "${SMS0}" ]] && pass "the session manager kept its process (${SMS1})" || fail "ksmserver process changed: ${SMS0} -> ${SMS1}"
[[ -n "${SETTINGS1}" && "${SETTINGS1}" == "${SETTINGS0}" ]] && pass "the smaller application (Settings) was not closed" || fail "Settings was closed too: ${SETTINGS0} -> ${SETTINGS1}"
closes="$(guard_log | grep -c 'memory guard: closed' || true)"
[[ "${closes}" == 1 ]] && pass "exactly one application closed by the shell" || fail "${closes} applications closed by the shell (expected 1)"
{
    echo "== guard"
    guard_log
    echo "== oomd"
    vm "sudo journalctl -b -u systemd-oomd -o short-monotonic --no-pager --since=@${T0} | tail -n 20"
    echo "== kernel oom"
    vm "sudo journalctl -k -b -o short-monotonic --no-pager --since=@${T0} | grep -iE 'out of memory|oom-kill|Killed process' || true"
    echo "== coredumps"
    vm "coredumpctl list --no-pager --since=@${T0} 2>&1 | tail -n 10"
    echo "== notifications"
    session "cat /tmp/notify.log"
    echo "== hog"
    vm "cat /tmp/hog.log | tail -n 5"
    echo "== memory at the end"
    vm "free -m; cat /proc/pressure/memory"
} >"${LOG}/evidence.txt" 2>&1
if grep -qE "oom-kill|Killed process" <(sed -n '/== kernel oom/,/== coredumps/p' "${LOG}/evidence.txt"); then
    note "the kernel OOM killer acted (see evidence.txt)"
fi
note "scenario 3 started at $((T3 - T0)) s"
vm "sudo systemctl poweroff" >/dev/null 2>&1
for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
echo "result: ${fails} failed; ${RESULT}"
((fails == 0))
