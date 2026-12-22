#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Near-full memory check (Nightly 3 Block 2, Davide's decision 3: on 2 GB
# SelvaraOS boots and never freezes). A desktop with ordinary applications
# open (browser with three pages, Settings, the Store, a terminal) is kept
# with its memory nearly full for FULL_S seconds (default 900) by
# tests/perf/stress-4gb.d/fill.py, which holds MemAvailable at FULL_AVAIL_PCT
# (default 8) of the memory. Meanwhile, every 15 s, Spotlight is opened,
# typed into and closed with the keyboard, and the time an SSH command takes
# is measured. Afterwards the filler ends and the desktop must recover.
#
# Measured: the shell's main thread blocks and key-to-frame times (its perf
# probe), memory and pressure once a second (sampler.py), SSH round trips,
# what was closed (by the shell, systemd-oomd or the kernel) and the process
# ids of KWin, the shell and the session manager.
# Pass: KWin, the shell and the session manager keep their processes; the
# shell's main thread is never blocked for 2 s or more (a freeze); no SSH
# command takes 10 s or more; memory is back above 300 MB available and
# Spotlight answers within 120 s after the filler ends. Blocks over 100 ms
# and closed applications are counted and reported (full smoothness on
# 2 GB is a Beta 1 goal, not a pass rule of this check).
#
# Usage (one VM slot):
#   MF_DIR=/scratch MF_BASE=/base [MF_DEBS=/debs] DEVVM_GPU=software \
#     VM_SIZE=small build/scripts/vm-slot.sh tests/vm/test-memory-full.sh
# MF_BASE holds disk.qcow2 and efivars.fd (a reflink copy is used). Results
# in MF_DIR/log: result.txt, evidence.txt, sampler.log, fill.log, rtt.log,
# shell-journal.txt.
# pass and fail always succeed, so A && pass || fail is an if-then-else here.
# shellcheck disable=SC2015,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${MF_DIR:?MF_DIR: the scratch folder}"
BASE_DIR="${MF_BASE:?MF_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${MF_DEBS:-}"
FULL_S="${FULL_S:-900}"
FULL_AVAIL_PCT="${FULL_AVAIL_PCT:-8}"
LOG="${DIR}/log"
PAGES="${REPO_ROOT}/tests/perf/stress-4gb.d"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
LIBREWOLF="io.gitlab.librewolf-community"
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
pid_of() { session "pgrep -u ${ISOTEST_USER} -x $1 | head -n1" 2>/dev/null; }
start_app() { # UNIT COMMAND...
    local unit="$1"
    shift
    session "systemd-run --user --collect --quiet --unit=${unit} -E WAYLAND_DISPLAY=wayland-0 $*"
}
key_cycle() {
    "${DEVVM}" key alt-spc
    sleep 1.5
    local k
    for k in a b c; do
        "${DEVVM}" key "${k}"
        sleep 0.3
    done
    sleep 0.6
    "${DEVVM}" key esc
    sleep 1
}
rtt() { # prints the seconds one SSH command took
    local a b
    a="$(date +%s.%N)"
    timeout 60 "${DEVVM}" ssh true >/dev/null 2>&1 || true
    b="$(date +%s.%N)"
    awk -v a="${a}" -v b="${b}" 'BEGIN { printf "%.2f", b - a }'
}
cleanup() {
    "${DEVVM}" stop >/dev/null 2>&1
    rm -f "${DIR}/vm/disk.qcow2"
}
trap cleanup EXIT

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
    vm "rm -rf /tmp/mfdebs && mkdir -p /tmp/mfdebs"
    for deb in "${DEBS}"/*.deb; do
        "${DEVVM}" ssh "cat > /tmp/mfdebs/$(basename "${deb}")" <"${deb}"
    done
    vm "sudo DEBIAN_FRONTEND=noninteractive dpkg -i /tmp/mfdebs/*.deb" >"${LOG}/install.txt" 2>&1 ||
        vm "sudo DEBIAN_FRONTEND=noninteractive apt-get -y -f install" >>"${LOG}/install.txt" 2>&1 || note "the packages did not all configure (install.txt)"
    vm "sudo systemctl reboot" >/dev/null 2>&1
    sleep 30
    wait_ssh && wait_session || die "the VM did not come back after the install"
fi
vm "dpkg-query -W -f '\${Package} \${Version}\n' '${OWN}-shell' '${OWN}-base' '${OWN}-desktop'" >"${LOG}/versions.txt" 2>&1 || true
sleep 30
session "kwriteconfig6 --file ${OWN}rc --group Welcome --key Finished true; pkill -x ${OWN}-welcome || true" >/dev/null 2>&1
# The shell's probe: main thread blocks over 100 ms and key-to-frame times.
session "systemctl --user set-environment QT_LOGGING_RULES='shell.perf.debug=true' ${OWN}_PERF_WATCHDOG_MS=100; systemctl --user restart ${OWN}-shell.service; systemctl --user unset-environment QT_LOGGING_RULES ${OWN}_PERF_WATCHDOG_MS"
sleep 30
vm "free -m; cat /proc/swaps; cat /proc/sys/vm/swappiness" >"${LOG}/memory-start.txt" 2>&1
tar -C "${PAGES}" -cf - . | vm "rm -rf ~/stress-pages && mkdir -p ~/stress-pages && tar -C ~/stress-pages -xf -"
T0="$(vm "date +%s")"
KWIN0="$(pid_of kwin_wayland)"
SHELL0="$(pid_of "${OWN}-shell")"
SMS0="$(pid_of ksmserver)"
note "start: kwin ${KWIN0}, shell ${SHELL0}, ksmserver ${SMS0}, memory $(vm "free -m | awk '/^Mem/ {print \$2}'") MB"

start_app mf-http "--working-directory=\$HOME/stress-pages python3 -m http.server 18080 --bind 127.0.0.1"
start_app mf-sampler "python3 \$HOME/stress-pages/sampler.py /tmp/mf-sampler.log"
sleep 2
start_app mf-browser "flatpak run ${LIBREWOLF} --new-window 'http://127.0.0.1:18080/tab.html?id=1&mb=40' 'http://127.0.0.1:18080/tab.html?id=2&mb=40' http://127.0.0.1:18080/chat.html"
sleep 40
start_app mf-settings "${OWN}-settings"
start_app mf-store "${OWN}-store"
start_app mf-terminal "alacritty --class mf-terminal,mf-terminal -e sh -c 'while :; do date; free -m | sed -n 2p; sleep 1; done'"
sleep 60
session "free -m; ps -eo rss,comm --sort=-rss | head -12" >"${LOG}/state-load.txt"

note "filling memory to ${FULL_AVAIL_PCT}% available for ${FULL_S} s"
start_app app-memfill@1 "python3 \$HOME/stress-pages/fill.py ${FULL_AVAIL_PCT} ${FULL_S} /tmp/mf-fill.log"
: >"${LOG}/rtt.log"
t_start="${SECONDS}"
fills=1
while ((SECONDS - t_start < FULL_S + 30)); do
    r="$(rtt)"
    printf '%s %d rtt_s=%s\n' "$(date +%T)" "$((SECONDS - t_start))" "${r}" >>"${LOG}/rtt.log"
    key_cycle
    # Closed by the shell's policy or by systemd-oomd: open it again, as a
    # person would, so the memory stays full for the whole period.
    if ((SECONDS - t_start < FULL_S - 60)) && [[ "$(session "systemctl --user is-active app-memfill@${fills}.service" 2>/dev/null)" != active ]]; then
        echo "$(date +%T) filler ${fills} gone: $(session "systemctl --user show app-memfill@${fills}.service -p Result" 2>/dev/null)" >>"${LOG}/rtt.log"
        fills=$((fills + 1))
        start_app "app-memfill@${fills}" "python3 \$HOME/stress-pages/fill.py ${FULL_AVAIL_PCT} $((FULL_S - (SECONDS - t_start))) /tmp/mf-fill.log"
    fi
    sleep 9
done
session "systemctl --user stop 'app-memfill@*'" >/dev/null 2>&1 || true

note "recovery"
r0="${SECONDS}"
recovered=no
while ((SECONDS - r0 < 120)); do
    avail="$(vm "awk '/^MemAvailable/ {print int(\$2/1024)}' /proc/meminfo" 2>/dev/null || echo 0)"
    if ((avail > 300)); then
        recovered=yes
        break
    fi
    sleep 5
done
key_cycle
spot="$(session "journalctl --user -u ${OWN}-shell -o cat --no-pager --since=-20s | grep -c 'input latency key' || true")"
if [[ "${recovered}" == yes && "${spot:-0}" -gt 0 ]]; then
    pass "recovered: ${avail} MB available and Spotlight answered $((SECONDS - r0)) s after the filler ended"
else
    fail "no recovery within 120 s (available ${avail:-?} MB, Spotlight key events ${spot:-0})"
fi

# --- evidence ------------------------------------------------------------------
session "journalctl --user -u ${OWN}-shell -o short-monotonic --no-pager --since=@${T0}" >"${LOG}/shell-journal.txt" 2>&1 || true
vm "cat /tmp/mf-sampler.log" >"${LOG}/sampler.log" 2>&1 || true
vm "cat /tmp/mf-fill.log" >"${LOG}/fill.log" 2>&1 || true
{
    echo "== kernel oom"
    vm "sudo journalctl -k -b -o short-monotonic --no-pager --since=@${T0} | grep -iE 'out of memory|oom-kill|Killed process' || true"
    echo "== systemd-oomd"
    vm "sudo journalctl -b -u systemd-oomd -o short-monotonic --no-pager --since=@${T0} | tail -n 30"
    echo "== coredumps"
    vm "coredumpctl list --no-pager --since=@${T0} 2>&1 | tail -n 10"
    echo "== workload units"
    session "for u in mf-browser mf-settings mf-store mf-terminal; do systemctl --user show \$u -p Id -p ActiveState -p Result | paste -sd' '; done"
    echo "== memory at the end"
    vm "free -m; cat /proc/pressure/memory"
} >"${LOG}/evidence.txt" 2>&1

KWIN1="$(pid_of kwin_wayland)"
SHELL1="$(pid_of "${OWN}-shell")"
SMS1="$(pid_of ksmserver)"
[[ -n "${KWIN1}" && "${KWIN1}" == "${KWIN0}" ]] && pass "KWin kept its process" || fail "KWin process changed: ${KWIN0} -> ${KWIN1}"
[[ -n "${SHELL1}" && "${SHELL1}" == "${SHELL0}" ]] && pass "the shell kept its process" || fail "shell process changed: ${SHELL0} -> ${SHELL1}"
[[ -n "${SMS1}" && "${SMS1}" == "${SMS0}" ]] && pass "the session manager kept its process" || fail "ksmserver process changed: ${SMS0} -> ${SMS1}"

blocks="$(grep -o 'main thread blocked [0-9]* ms' "${LOG}/shell-journal.txt" | awk '{print $4}')"
n100="$(printf '%s\n' "${blocks}" | awk '$1 > 100' | grep -c . || true)"
maxb="$(printf '%s\n' "${blocks}" | sort -n | tail -n1)"
keys="$(grep -o 'input latency key [0-9.]* ms' "${LOG}/shell-journal.txt" | awk '{print $4}' | sort -n)"
nkeys="$(printf '%s\n' "${keys}" | grep -c . || true)"
p50k="$(printf '%s\n' "${keys}" | awk '{a[NR]=$1} END {if (NR) print a[int((NR+1)/2)]}')"
maxk="$(printf '%s\n' "${keys}" | tail -n1)"
note "shell main thread: ${n100} blocks over 100 ms, longest ${maxb:-0} ms"
note "key to frame: ${nkeys} keys, p50 ${p50k:-?} ms, max ${maxk:-?} ms"
((${maxb:-0} < 2000)) && pass "the shell never froze (longest block ${maxb:-0} ms, under 2 s)" || fail "the shell froze for ${maxb} ms"
maxr="$(awk -F'rtt_s=' 'NF > 1 {print $2}' "${LOG}/rtt.log" | sort -n | tail -n1)"
awk -v m="${maxr:-0}" 'BEGIN { exit !(m < 10) }' && pass "the system answered every command within 10 s (longest ${maxr} s)" || fail "a command took ${maxr} s"
note "fillers started: ${fills} (each restart means one was closed under pressure)"
closed="$(grep -c 'memory guard: closed' "${LOG}/shell-journal.txt" || true)"
note "closed by the shell: ${closed}; by oomd/kernel: see evidence.txt"
awk 'NF == 6 && $1 ~ /^[0-9.]+$/ {n++; if ($2 < mina || n == 1) mina = $2; s += $5; if ($5 > maxf) maxf = $5} END {if (n) printf "     memory: lowest available %d MB, full avg10 mean %.1f%% max %.1f%%, %d samples\n", mina, s / n, maxf, n}' "${LOG}/sampler.log" | tee -a "${RESULT}"
vm "sudo systemctl poweroff" >/dev/null 2>&1
for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
echo "result: ${fails} failed; ${RESULT}"
((fails == 0))
