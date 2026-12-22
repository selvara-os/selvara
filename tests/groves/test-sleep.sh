#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The Groves sleep service (docs/features/groves.md, ADR-0479) on an
# installed system: a qcow2 overlay of an installed disk (UEFI with Secure
# Boot, 4 GB, a sound card with no host backend), so the disk itself is
# never written. One boot runs the cases given, in order.
#
#   explore   prints what the checks rely on (units, delegation, tools)
#   cpu       an app asleep uses no processor time; awake again it does
#   timers    a sleep loop and a periodic timerfd stop while asleep and go
#             on at one second after; the timerfd reports what it missed
#   tcp       a TCP connection to a host-side server survives 60 s asleep:
#             same connection, every line answered in order after waking
#   download  a download keeps its app awake; when it stops, the app sleeps
#   audio     an app playing audio stays awake; when the sound ends it sleeps
#   stream    a stream frozen while it plays (forced) plays on after waking,
#             and another app's sound is not interrupted meanwhile
#   capture   an app recording from the microphone stays awake (a call)
#   keep      an app the user marked "keep running" stays awake
#   refuse    the desktop's own units are never put to sleep
#   safety    stopping the service, or killing it, wakes every app
#   wayland   an asleep app with its window on another desktop survives a
#             minute of pointer motion; with its window under the pointer
#             it is disconnected by the compositor (the limit, measured)
#   memory    how much memory a set of asleep apps gives back under memory
#             pressure, against the same apps awake, and the time to wake
#   broken    every check above fails once on a case made to fail it
#
# Usage: flock out/.vm.lock tests/groves/test-sleep.sh CASE...
#   SLEEPTEST_DISK   the installed disk (its efivars.fd next to it)
#   SLEEPTEST_DEBS   the .deb files to install (default: out/packages/distro-groves)
# Logs go to out/test/groves-sleep/.
# shellcheck disable=SC2317
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DISK="${SLEEPTEST_DISK:?the installed disk}"
VARS_SOURCE="$(dirname "${DISK}")/efivars.fd"
STATE="${DEV_STATE_DIR}/iso-test"
SSH_KEY="${STATE}/id_ed25519"
USER_NAME="${ISOTEST_USER:-tester}"
PORT="${SLEEPTEST_SSH_PORT:-2234}"
TCP_PORT="${SLEEPTEST_TCP_PORT:-47811}"
CODE="${OUT_DIR}/cache/ovmf/OVMF_CODE_4M.secboot.fd"
WORK="${OUT_DIR}/test/groves-sleep"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SVC="org.${DISTRO_ID}.Groves.Sleep"
OBJ="/org/${DISTRO_ID}/Groves/Sleep"
PREFIX="app-org.${DISTRO_ID}.GrovesTest"
[[ -r "${DISK}" && -r "${VARS_SOURCE}" ]] || die "no disk or efivars.fd at ${DISK}"
[[ -r "${SSH_KEY}" ]] || die "no SSH key in ${STATE}"
if [[ ! -r "${CODE}" ]]; then
    CODE="${REPO_ROOT}/../../distro/out/cache/ovmf/OVMF_CODE_4M.secboot.fd"
    [[ -r "${CODE}" ]] || CODE="${MAIN_ROOT}/out/cache/ovmf/OVMF_CODE_4M.secboot.fd"
fi
[[ -r "${CODE}" ]] || die "no OVMF code"

if [[ -n "${SLEEPTEST_DEBS:-}" ]]; then
    read -r -a DEBS <<<"${SLEEPTEST_DEBS}"
else
    DEBS=("${OUT_DIR}/packages/distro-groves/${DISTRO_ID}-groves_"*_amd64.deb)
fi
for deb in "${DEBS[@]}"; do
    [[ -r "${deb}" ]] || die "no package ${deb}"
done

PIDFILE="${WORK}/qemu.pid"
SERVER_PID=""

vm() {
    timeout 600 ssh -i "${SSH_KEY}" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile="${WORK}/known_hosts" -o LogLevel=ERROR -o ConnectTimeout=5 \
        -p "${PORT}" "${USER_NAME}@127.0.0.1" "$@"
}

# A command in the user's graphical session environment.
session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"
}

running() {
    [[ -s "${PIDFILE}" ]] && kill -0 "$(cat "${PIDFILE}")" 2>/dev/null
}

boot() {
    local waited=0
    running && die "a VM of this test is already running"
    ss -ltn | grep -q "127.0.0.1:${PORT} " && die "port ${PORT} is in use"
    rm -f "${PIDFILE}"
    # shellcheck disable=SC2054
    qemu-system-x86_64 -name "${DISTRO_ID}-sleeptest" \
        -machine q35,accel=kvm,smm=on -cpu host -smp 2 -m 4096 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=${CODE}" \
        -drive "if=pflash,format=raw,unit=1,file=${WORK}/efivars.fd" \
        -drive "if=none,id=disk0,format=qcow2,discard=unmap,file=${WORK}/disk.qcow2" \
        -device virtio-blk-pci,drive=disk0,bootindex=1 \
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${PORT}-:22" \
        -device virtio-net-pci,netdev=net0 -device virtio-rng-pci \
        -audiodev none,id=snd0 -device ich9-intel-hda -device hda-duplex,audiodev=snd0 \
        -device VGA,edid=on,xres=1280,yres=800 -display none \
        -serial "file:${WORK}/serial-$(date +%H%M%S).log" \
        -daemonize -pidfile "${PIDFILE}"
    until vm true 2>/dev/null; do
        running || die "the VM stopped while starting"
        sleep 5
        waited=$((waited + 5))
        (( waited < 600 )) || die "no SSH after 600 s"
    done
    vm "timeout 300 systemctl is-system-running --wait" >/dev/null || true
}

shutdown_vm() {
    local waited=0
    running || return 0
    vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
    while running; do
        sleep 2
        waited=$((waited + 2))
        if (( waited > 120 )); then
            kill "$(cat "${PIDFILE}")" 2>/dev/null || true
            sleep 2
        fi
    done
}

cleanup() {
    if running; then
        kill "$(cat "${PIDFILE}")" 2>/dev/null || true
    fi
    if [[ -n "${SERVER_PID}" ]]; then
        kill "${SERVER_PID}" 2>/dev/null || true
    fi
}
trap cleanup EXIT INT TERM

wait_session() {
    local waited=0
    until session "systemctl --user is-active --quiet ${DISTRO_ID}-shell.service plasma-kwin_wayland.service" 2>/dev/null; do
        sleep 5
        waited=$((waited + 5))
        (( waited < 300 )) || { echo "the session did not start"; return 1; }
    done
    sleep 10
}

enable_autologin() {
    vm "printf '[Autologin]\nUser=${USER_NAME}\nSession=${DISTRO_ID}.desktop\n' | sudo tee /etc/sddm.conf.d/zz-sleeptest-autologin.conf >/dev/null"
}

install_debs() {
    local deb remote=()
    vm "rm -rf /tmp/sleeptest && mkdir -p /tmp/sleeptest/apps"
    for deb in "${DEBS[@]}"; do
        remote+=("/tmp/sleeptest/${deb##*/}")
        vm "cat > ${remote[-1]}" < "${deb}"
    done
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends ${remote[*]}" \
        > "${WORK}/apt.log" 2>&1 || { cat "${WORK}/apt.log"; return 1; }
}

# The test apps, after the restart (/tmp is emptied by it).
copy_apps() {
    local f
    vm "mkdir -p /tmp/sleeptest/apps"
    for f in "${HERE}"/apps/*.py; do
        vm "cat > /tmp/sleeptest/apps/${f##*/}" < "${f}"
    done
}

# --- helpers -----------------------------------------------------------

unit_of() { printf '%s%s@1.service' "${PREFIX}" "$1"; }

# Starts an app in its own transient service, the way KIO starts apps.
start_app() {
    local name="$1"
    shift
    session "systemd-run --user --quiet --collect --unit='$(unit_of "${name}")' -- $*"
}

stop_app() {
    session "systemctl --user thaw '$(unit_of "$1")' 2>/dev/null; systemctl --user stop '$(unit_of "$1")'" || true
}

# Sleep/Wake/Status through D-Bus; prints "unit result" lines.
call() {
    local method="$1"
    shift
    local n=$#
    session "busctl --user --json=short call ${SVC} ${OBJ} ${SVC} ${method} $([[ ${method} == Sleep || ${method} == Wake ]] && printf 'as %s' "${n}") $*" \
        | python3 -c 'import json,sys; d=json.load(sys.stdin)["data"][0]; [print(k, v) for k, v in sorted(d.items())]'
}

sleep_app() { call Sleep "$(unit_of "$1")"; }
wake_app() { call Wake "$(unit_of "$1")"; }

freezer_state() { session "systemctl --user show -P FreezerState '$(unit_of "$1")'"; }

cgroup_file() {
    session "cat /sys/fs/cgroup\$(systemctl --user show -P ControlGroup '$(unit_of "$1")')/$2"
}

cpu_usec() { cgroup_file "$1" cpu.stat | awk '$1 == "usage_usec" {print $2}'; }

expect() {
    # expect WHAT GOT WANT
    if [[ "$2" != "$3" ]]; then
        echo "FAIL: $1: got '$2', want '$3'"
        return 1
    fi
    echo "ok: $1 ($2)"
}

wait_for() {
    # wait_for SECONDS COMMAND...: until the command succeeds
    local limit="$1" waited=0
    shift
    until "$@"; do
        sleep 1
        waited=$((waited + 1))
        (( waited < limit )) || return 1
    done
}

is_asleep() { [[ "$(freezer_state "$1")" == frozen ]]; }

# --- checks (each one also run by the broken case) ---------------------

check_cpu_stopped() {
    local a b
    a="$(cpu_usec "$1")"
    sleep 5
    b="$(cpu_usec "$1")"
    echo "cpu while asleep: $((b - a)) us in 5 s"
    (( b - a == 0 ))
}

check_cpu_runs() {
    local a b
    a="$(cpu_usec "$1")"
    sleep 3
    b="$(cpu_usec "$1")"
    echo "cpu while awake: $((b - a)) us in 3 s"
    (( b - a > 1000000 ))
}

# The timer log: nothing between FROM and TO; after TO the timerfd's first
# read carries the missed expirations and both timers tick at 1 s again.
check_timers() {
    local log="$1" from="$2" to="$3"
    vm "cat ${log}" | python3 -c '
import sys
frm, to = float(sys.argv[1]), float(sys.argv[2])
lines = [l.split() for l in sys.stdin if l.strip()]
during = [l for l in lines if frm + 0.3 < float(l[1]) < to - 0.05]
after = [l for l in lines if float(l[1]) >= to - 0.05]
sleeps = [float(l[1]) for l in after if l[0] == "sleep"]
fds = [l for l in after if l[0] == "timerfd"]
gaps = [b - a for a, b in zip(sleeps[1:], sleeps[2:])][:5]
missed = int(fds[0][2]) if fds else 0
print(f"timer lines while asleep: {len(during)}; first timerfd read after waking: {missed} expirations; next sleep intervals: {[round(g, 3) for g in gaps]}")
ok = (not during and missed >= (to - frm) - 2 and len(gaps) >= 4 and all(0.95 < g < 1.25 for g in gaps)
      and all(int(l[2]) == 1 for l in fds[1:6]))
sys.exit(0 if ok else 1)
' "${from}" "${to}"
}

# The chat log of the server: one connection, no drop, every line answered
# in order (the lines sent while the app slept are answered after it wakes).
check_tcp() {
    local slog="$1" clog="$2"
    local connects
    connects="$(vm "grep -c '^connected' ${clog}")"
    [[ "${connects}" == 1 ]] || { echo "the client connected ${connects} times"; return 1; }
    python3 - "${slog}" <<'EOF'
import sys
lines = [l.split() for l in open(sys.argv[1]) if l.strip()]
bad = [l for l in lines if l[0] in ("dropped", "send-failed")]
echoes = [int(l[1]) for l in lines if l[0] == "echo"]
times = [float(l[2]) for l in lines if l[0] == "echo"]
gaps = [b - a for a, b in zip(times, times[1:])]
in_order = echoes == list(range(1, len(echoes) + 1))
print(f"echoes: {len(echoes)}, in order: {in_order}, longest wait for an echo: {max(gaps):.1f} s, drops: {len(bad)}")
sys.exit(0 if (not bad and in_order and len(echoes) > 300) else 1)
EOF
}

# The app's unit is active and its first process still the same one (a
# Wayland disconnect ends a Qt app).
check_alive() {
    expect "app after sleeping" "$(session "systemctl --user is-active '$(unit_of "$1")'" || true)" active || return 1
    session "kill -0 $2" || { echo "the app's process ended"; return 1; }
}

# --- cases --------------------------------------------------------------

case_explore() {
    session "set -x
        systemctl --version | head -1; uname -r; python3 --version
        command -v pw-play pw-record pw-dump busctl alacritty konsole kwrite || true
        cat /sys/kernel/cgroup/delegate
        cat /sys/fs/cgroup/user.slice/user-\$(id -u).slice/user@\$(id -u).service/cgroup.controllers
        cat /sys/fs/cgroup/user.slice/user-\$(id -u).slice/user@\$(id -u).service/app.slice/cgroup.subtree_control
        systemctl --user list-units --no-legend 'app-*' | head -20
        cat /proc/swaps; zramctl || true
        systemctl --user show -p Delegate user@\$(id -u).service 2>/dev/null || true
        ls /usr/share/dbus-1/services/ | grep -i groves; systemctl --user cat ${DISTRO_ID}-groves-sleep.service | head -30
        pactl info 2>/dev/null | head -5; wpctl status 2>/dev/null | head -40"
    start_app Probe sleep 600
    session "set -x
        d=/sys/fs/cgroup\$(systemctl --user show -P ControlGroup '$(unit_of Probe)')
        ls -l \$d/cgroup.freeze \$d/memory.reclaim \$d/cgroup.procs \$d/memory.current 2>&1
        systemctl --user show -p CanFreeze -p FreezerState -p ManagedOOMPreference '$(unit_of Probe)'
        ss -tin --cgroup state established | head -6"
    stop_app Probe
}

case_cpu() {
    start_app Cpu python3 /tmp/sleeptest/apps/busy.py
    sleep 2
    check_cpu_runs "$(unit_of Cpu)" >/dev/null 2>&1 || true
    expect "busy app before sleeping" "$(sleep_app Cpu)" "$(unit_of Cpu) asleep"
    expect "freezer state" "$(freezer_state Cpu)" frozen
    session "getfattr -n user.oomd_avoid --only-values /sys/fs/cgroup\$(systemctl --user show -P ControlGroup '$(unit_of Cpu)') 2>&1; echo; systemctl --user show -P ManagedOOMPreference '$(unit_of Cpu)'"
    check_cpu_stopped Cpu
    local t0 t1
    t0="$(date +%s%N)"
    expect "wake" "$(wake_app Cpu)" "$(unit_of Cpu) awake"
    t1="$(date +%s%N)"
    echo "wake call, from the host through SSH and D-Bus: $(( (t1 - t0) / 1000000 )) ms"
    session "for i in 1 2 3 4 5; do a=\$(date +%s%N); busctl --user call ${SVC} ${OBJ} ${SVC} Sleep as 1 '$(unit_of Cpu)' >/dev/null; b=\$(date +%s%N); busctl --user call ${SVC} ${OBJ} ${SVC} Wake as 1 '$(unit_of Cpu)' >/dev/null; c=\$(date +%s%N); echo \"sleep \$(( (b - a) / 1000000 )) ms (with the 500 ms disk window), wake \$(( (c - b) / 1000000 )) ms\"; done"
    expect "freezer state after waking" "$(freezer_state Cpu)" running
    check_cpu_runs Cpu
    stop_app Cpu
}

case_timers() {
    local from to
    start_app Timers python3 /tmp/sleeptest/apps/timers.py /tmp/sleeptest/timers.log
    sleep 4
    expect "timers app" "$(sleep_app Timers)" "$(unit_of Timers) asleep"
    from="$(vm "python3 -c 'import time; print(time.monotonic())'")"
    sleep 20
    to="$(vm "python3 -c 'import time; print(time.monotonic())'")"
    wake_app Timers >/dev/null
    sleep 8
    check_timers /tmp/sleeptest/timers.log "${from}" "${to}"
    stop_app Timers
}

start_server() {
    rm -f "${WORK}/server.log" "${WORK}/stop-download"
    python3 "${HERE}/tcpserver.py" "${TCP_PORT}" "${WORK}/server.log" "${WORK}/stop-download" &
    SERVER_PID=$!
    sleep 1
}

stop_server() {
    [[ -n "${SERVER_PID}" ]] && kill "${SERVER_PID}" 2>/dev/null || true
    SERVER_PID=""
}

case_tcp() {
    start_server
    start_app Tcp python3 /tmp/sleeptest/apps/tcpclient.py 10.0.2.2 "${TCP_PORT}" chat /tmp/sleeptest/tcp.log
    sleep 5
    # While lines arrive every 200 ms the app counts as using the network
    # (a chat in an inactive Grove stays awake); the server goes quiet for
    # the test by being frozen itself.
    kill -STOP "${SERVER_PID}"
    sleep 3
    expect "chat app with a quiet connection" "$(sleep_app Tcp)" "$(unit_of Tcp) asleep"
    kill -CONT "${SERVER_PID}"
    sleep 60
    wake_app Tcp >/dev/null
    sleep 10
    check_tcp "${WORK}/server.log" /tmp/sleeptest/tcp.log
    stop_app Tcp
    stop_server
}

case_download() {
    local waited=0
    start_server
    start_app Download python3 /tmp/sleeptest/apps/tcpclient.py 10.0.2.2 "${TCP_PORT}" download /tmp/sleeptest/download.log
    sleep 5
    expect "downloading app" "$(sleep_app Download)" "$(unit_of Download) awake:network"
    sleep 6
    expect "still downloading" "$(call Status | grep Download)" "$(unit_of Download) awake:network"
    touch "${WORK}/stop-download"
    until is_asleep Download; do
        sleep 1
        waited=$((waited + 1))
        (( waited < 20 )) || { echo "not asleep 20 s after the download stopped"; return 1; }
    done
    echo "asleep ${waited} s after the download stopped"
    wake_app Download >/dev/null
    stop_app Download
    stop_server
}

make_sound() {
    vm "python3 -c '
import math, struct, wave
w = wave.open(\"/tmp/sleeptest/tone.wav\", \"wb\")
w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000)
w.writeframes(b\"\".join(struct.pack(\"<hh\", v, v) for v in (int(8000 * math.sin(2 * math.pi * 440 * i / 48000)) for i in range(48000 * 15))))
'"
}

case_audio() {
    local waited=0
    make_sound
    start_app Audio sh -c "'pw-play /tmp/sleeptest/tone.wav; exec sleep 600'"
    sleep 3
    session "pw-dump | python3 -c 'import json,sys; [print(o[\"id\"], o[\"info\"][\"props\"].get(\"media.class\"), o[\"info\"][\"state\"], o[\"info\"][\"props\"].get(\"application.process.id\"), o[\"info\"][\"props\"].get(\"client.id\")) for o in json.load(sys.stdin) if o[\"type\"].endswith(\"Node\") and str(o[\"info\"][\"props\"].get(\"media.class\",\"\")).startswith(\"Stream\")]'"
    expect "app playing audio" "$(sleep_app Audio)" "$(unit_of Audio) awake:audio"
    expect "freezer state" "$(freezer_state Audio)" running
    # The tone ends 15 s after it started; the app lives on, silent.
    until is_asleep Audio; do
        sleep 1
        waited=$((waited + 1))
        (( waited < 30 )) || { echo "not asleep after the sound ended"; return 1; }
    done
    echo "asleep ${waited} s after the check (the tone had about 12 s left)"
    stop_app Audio
}

case_stream() {
    make_sound
    start_app Stream sh -c "'while :; do pw-play /tmp/sleeptest/tone.wav; done'"
    start_app Other sh -c "'while :; do pw-play /tmp/sleeptest/tone.wav; done'"
    sleep 3
    # Forced, as an app would be that starts playing just as it goes to sleep.
    session "systemctl --user freeze '$(unit_of Stream)'"
    sleep 10
    # The graph while one client is frozen: pw-top's ERR column counts each
    # node's xruns and errors.
    session "pw-top --batch-mode --iterations=3 2>&1 | tail -n 12" | tee "${WORK}/stream-frozen.txt"
    session "systemctl --user thaw '$(unit_of Stream)'"
    sleep 3
    session "pw-top --batch-mode --iterations=3 2>&1 | tail -n 12" | tee "${WORK}/stream-thawed.txt"
    session "pw-dump | python3 -c 'import json,sys; s=[o[\"info\"][\"state\"] for o in json.load(sys.stdin) if o[\"type\"].endswith(\"Node\") and o[\"info\"][\"props\"].get(\"media.class\") == \"Stream/Output/Audio\"]; print(s); sys.exit(0 if s.count(\"running\") >= 2 else 1)'"
    echo "both streams running after the thaw"
    stop_app Stream
    stop_app Other
}

case_capture() {
    start_app Capture pw-record /tmp/sleeptest/rec.wav
    sleep 3
    expect "app recording the microphone" "$(sleep_app Capture)" "$(unit_of Capture) awake:call"
    wake_app Capture >/dev/null
    stop_app Capture
}

case_keep() {
    vm "mkdir -p ~/.config && printf '[Sleep]\nKeepRunning=org.${DISTRO_ID}.GrovesTestKeep,org.example.Other\n' > ~/.config/${DISTRO_ID}-grovesrc"
    start_app Keep sleep 600
    expect "app marked keep running" "$(sleep_app Keep)" "$(unit_of Keep) awake:keep-running"
    wake_app Keep >/dev/null
    vm "rm ~/.config/${DISTRO_ID}-grovesrc"
    expect "the same app once unmarked" "$(sleep_app Keep)" "$(unit_of Keep) asleep"
    wake_app Keep >/dev/null
    stop_app Keep
}

case_refuse() {
    expect "the shell" "$(call Sleep "${DISTRO_ID}-shell.service")" "${DISTRO_ID}-shell.service refused:not-an-app"
    expect "the compositor" "$(call Sleep plasma-kwin_wayland.service)" "plasma-kwin_wayland.service refused:not-an-app"
    expect "the sound server" "$(call Sleep pipewire.service)" "pipewire.service refused:not-an-app"
    expect "a unit that does not exist" "$(call Sleep app-org.example.Nothing@1.service)" "app-org.example.Nothing@1.service refused:unknown"
}

case_safety() {
    start_app Safe sleep 600
    expect "app" "$(sleep_app Safe)" "$(unit_of Safe) asleep"
    session "systemctl --user stop ${DISTRO_ID}-groves-sleep.service"
    expect "after the service stopped" "$(freezer_state Safe)" running
    expect "app again" "$(sleep_app Safe)" "$(unit_of Safe) asleep"
    session "systemctl --user kill -s KILL ${DISTRO_ID}-groves-sleep.service"
    wait_for 15 bash -c "[[ \"\$(timeout 20 ssh -i '${SSH_KEY}' -o IdentitiesOnly=yes -o UserKnownHostsFile='${WORK}/known_hosts' -o LogLevel=ERROR -p ${PORT} ${USER_NAME}@127.0.0.1 \"XDG_RUNTIME_DIR=/run/user/\\\$(id -u) systemctl --user show -P FreezerState '$(unit_of Safe)'\")\" == running ]]" \
        || { echo "still asleep after the service was killed"; return 1; }
    echo "ok: woken by ExecStopPost after the service was killed"
    session "journalctl --user -u ${DISTRO_ID}-groves-sleep.service -b --no-pager -o cat | tail -n 8"
    # What systemd does with a frozen unit it is asked to stop (systemd 257
    # refuses: the reason the service must wake everything first).
    session "systemctl --user freeze '$(unit_of Safe)'; systemctl --user stop '$(unit_of Safe)' 2>&1; systemctl --user thaw '$(unit_of Safe)'" || true
    stop_app Safe
}

kwin_script() {
    # kwin_script FILE: loads and runs a KWin script; its print() goes to the journal.
    local id
    id="$(session "busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss '$1' groves-test-\$RANDOM" | awk '{print $2}')"
    session "busctl --user call org.kde.KWin /Scripting/Script${id} org.kde.kwin.Script run"
    sleep 1
}

gui_app() {
    if session "command -v kwrite" >/dev/null 2>&1; then echo kwrite
    elif session "command -v konsole" >/dev/null 2>&1; then echo konsole
    else echo alacritty
    fi
}

case_wayland() {
    local app pid events
    app="$(gui_app)"
    echo "the app: ${app}"
    vm "sudo modprobe uinput"
    start_app Gui "${app}"
    sleep 6
    pid="$(session "systemctl --user show -P MainPID '$(unit_of Gui)'")"
    # A second desktop, the app's window on it, the first desktop shown.
    vm "cat > /tmp/sleeptest/hide.js" <<EOF
if (workspace.desktops.length < 2) workspace.createDesktop(1, "Two");
for (const w of workspace.windowList()) {
    if (w.pid == ${pid}) { w.desktops = [workspace.desktops[1]]; w.setMaximize(true, true); print("groves-test moved " + w.caption); }
}
workspace.currentDesktop = workspace.desktops[0];
EOF
    kwin_script /tmp/sleeptest/hide.js
    expect "app with its window on another desktop" "$(sleep_app Gui)" "$(unit_of Gui) asleep"
    events="$(vm "sudo python3 /tmp/sleeptest/apps/pointer.py 500 60")"
    echo "pointer events while asleep, window hidden: ${events}"
    wake_app Gui >/dev/null
    sleep 3
    check_alive Gui "${pid}"
    # The limit: the window visible under the pointer, the app frozen
    # (forced; the Groves never do this).
    vm "cat > /tmp/sleeptest/show.js" <<EOF
for (const w of workspace.windowList()) {
    if (w.pid == ${pid}) { w.desktops = [workspace.desktops[0]]; w.setMaximize(true, true); workspace.activeWindow = w; }
}
workspace.currentDesktop = workspace.desktops[0];
EOF
    kwin_script /tmp/sleeptest/show.js
    session "systemctl --user freeze '$(unit_of Gui)'"
    vm "cat > /tmp/sleeptest/where.js" <<'EOF2'
const c = workspace.cursorPos;
const under = workspace.windowAt(c, 1);
print("groves-test cursor " + c.x + "," + c.y + " over " + (under.length ? under[0].caption + " pid " + under[0].pid : "nothing"));
EOF2
    local total=0
    for _ in 1 2 3 4 5 6; do
        events="$(vm "sudo python3 /tmp/sleeptest/apps/pointer.py 1000 20")"
        total=$((total + events))
        kwin_script /tmp/sleeptest/where.js
        # Bytes waiting in the app's end of its Wayland connection (the
        # kernel's share; libwayland keeps up to 1 MiB more in KWin).
        echo "pointer events so far over the frozen window: ${total}; $(session "journalctl --user -b --no-pager -o cat --since=-5s | grep 'groves-test cursor' | tail -n 1"); unread on the app's sockets: $(session "ss -xp | awk '/pid=${pid},/ {print \$3}' | sort -n | tail -n 1"); freezer: $(freezer_state Gui), $(cgroup_file Gui cgroup.events | grep frozen)"
    done
    session "systemctl --user thaw '$(unit_of Gui)'" || true
    sleep 2
    if session "systemctl --user is-active --quiet '$(unit_of Gui)'"; then
        echo "window under the pointer: the app survived ${total} pointer events while frozen"
    else
        echo "window under the pointer: the compositor disconnected the app after at most ${total} pointer events while frozen"
        session "journalctl --user -b --no-pager -o cat -u '$(unit_of Gui)' | tail -n 5"
    fi
    stop_app Gui
}

mem_snapshot() {
    # label: per hog memory.current and memory.swap.current (MiB), MemAvailable, zram
    local label="$1"
    session "printf '%s' '${label}'; for n in Hog1 Hog2 Hog3; do d=/sys/fs/cgroup\$(systemctl --user show -P ControlGroup ${PREFIX}\${n}@1.service); printf ' %s=%s/%s' \$n \$(( \$(cat \$d/memory.current) / 1048576 )) \$(( \$(cat \$d/memory.swap.current) / 1048576 )); done; printf ' available=%s' \$(( \$(awk '/MemAvailable/ {print \$2}' /proc/meminfo) / 1024 )); printf ' zram=%s\n' \"\$(awk '{printf \"%d/%d\", \$1/1048576, \$2/1048576}' /sys/block/zram0/mm_stat)\""
}

fill() {
    # starts the filler (the app in the active Grove) and waits until it holds its memory
    start_app Fill python3 /tmp/sleeptest/apps/memhog.py "$1" /tmp/sleeptest/fill.ready
    wait_for 240 vm "test -s /tmp/sleeptest/fill.ready" || { echo "the filler did not get its memory"; return 1; }
    sleep 30
}

case_memory() {
    local n
    session "journalctl --user -b -o cat --no-pager | grep -c 'systemd-oomd' || true" > "${WORK}/oomd-before.txt"
    for n in 1 2 3; do
        start_app "Hog${n}" python3 /tmp/sleeptest/apps/memhog.py 500 "/tmp/sleeptest/hog${n}.ready" "/tmp/sleeptest/hog${n}.log"
    done
    for n in 1 2 3; do
        wait_for 120 vm "test -s /tmp/sleeptest/hog${n}.ready"
    done
    sleep 10
    mem_snapshot "awake, no pressure:"
    # The same apps awake under pressure.
    vm "rm -f /tmp/sleeptest/fill.ready"
    fill 2000
    mem_snapshot "awake, filler of 2000 MiB:"
    stop_app Fill
    sleep 20
    mem_snapshot "awake, filler gone:"
    # Asleep, the same pressure.
    call Sleep "${PREFIX}Hog1@1.service" "${PREFIX}Hog2@1.service" "${PREFIX}Hog3@1.service"
    mem_snapshot "asleep, no pressure:"
    vm "rm -f /tmp/sleeptest/fill.ready"
    fill 2000
    mem_snapshot "asleep, filler of 2000 MiB:"
    stop_app Fill
    sleep 5
    # Waking: the time each app takes to bring its pages back.
    local t
    t="$(vm "python3 -c 'import time; print(time.monotonic())'")"
    call Wake "${PREFIX}Hog1@1.service" "${PREFIX}Hog2@1.service" "${PREFIX}Hog3@1.service"
    sleep 15
    mem_snapshot "woken, 15 s later:"
    for n in 1 2 3; do
        vm "LC_ALL=C awk -v t=${t} '\$2 > t' /tmp/sleeptest/hog${n}.log | head -n 10 | LC_ALL=C awk '{s += \$3; if (\$3 > m) m = \$3} END {printf \"Hog${n}: first 10 rounds after waking (all its memory touched once): %.2f s in all, longest round %.2f s\n\", s, m}'"
    done
    # Asleep with the memory given back at once (memory.reclaim, cgroup v2).
    call Sleep "${PREFIX}Hog1@1.service" "${PREFIX}Hog2@1.service" "${PREFIX}Hog3@1.service" >/dev/null
    session "for n in Hog1 Hog2 Hog3; do d=/sys/fs/cgroup\$(systemctl --user show -P ControlGroup ${PREFIX}\${n}@1.service); a=\$(date +%s%N); echo 600M > \$d/memory.reclaim 2>&1 || echo \"reclaim of \$n: \$?\"; b=\$(date +%s%N); echo \"\$n reclaim: \$(( (b - a) / 1000000 )) ms\"; done"
    mem_snapshot "asleep, after memory.reclaim:"
    t="$(vm "python3 -c 'import time; print(time.monotonic())'")"
    call Wake "${PREFIX}Hog1@1.service" "${PREFIX}Hog2@1.service" "${PREFIX}Hog3@1.service" >/dev/null
    sleep 15
    for n in 1 2 3; do
        vm "LC_ALL=C awk -v t=${t} '\$2 > t' /tmp/sleeptest/hog${n}.log | head -n 10 | LC_ALL=C awk '{s += \$3; if (\$3 > m) m = \$3} END {printf \"Hog${n} after reclaim: first 10 rounds %.2f s in all, longest %.2f s\n\", s, m}'"
    done
    for n in 1 2 3; do
        expect "Hog${n} still running" "$(session "systemctl --user is-active ${PREFIX}Hog${n}@1.service")" active
    done
    session "journalctl -b -o short-monotonic --no-pager -u systemd-oomd 2>/dev/null | tail -n 5; journalctl -k -b --no-pager | grep -i 'out of memory' | tail -n 3" || true
    for n in 1 2 3; do stop_app "Hog${n}"; done
}

# Each check fails once on a case made to fail it.
case_broken() {
    start_app BrokenCpu python3 /tmp/sleeptest/apps/busy.py
    sleep 2
    # A sleep service that does not freeze: the CPU check must fail.
    if check_cpu_stopped BrokenCpu; then echo "check_cpu_stopped passed on an awake app"; return 1; fi
    echo "ok: check_cpu_stopped fails on an app that was not frozen"
    session "systemctl --user freeze '$(unit_of BrokenCpu)'"
    if check_cpu_runs BrokenCpu; then echo "check_cpu_runs passed on a frozen app"; return 1; fi
    echo "ok: check_cpu_runs fails on an app that was not woken"
    stop_app BrokenCpu

    # Timers never woken: the timer check must fail.
    local from to
    start_app BrokenTimers python3 /tmp/sleeptest/apps/timers.py /tmp/sleeptest/btimers.log
    sleep 4
    from="$(vm "python3 -c 'import time; print(time.monotonic())'")"
    session "systemctl --user freeze '$(unit_of BrokenTimers)'"
    sleep 10
    to="$(vm "python3 -c 'import time; print(time.monotonic())'")"
    sleep 6
    if check_timers /tmp/sleeptest/btimers.log "${from}" "${to}"; then echo "check_timers passed without a thaw"; return 1; fi
    echo "ok: check_timers fails when the app is never woken"
    stop_app BrokenTimers
    # Timers never frozen: the check must fail too.
    start_app BrokenTimers2 python3 /tmp/sleeptest/apps/timers.py /tmp/sleeptest/btimers2.log
    sleep 4
    from="$(vm "python3 -c 'import time; print(time.monotonic())'")"
    sleep 10
    to="$(vm "python3 -c 'import time; print(time.monotonic())'")"
    sleep 8
    if check_timers /tmp/sleeptest/btimers2.log "${from}" "${to}"; then echo "check_timers passed on an app that never slept"; return 1; fi
    echo "ok: check_timers fails when the app never slept"
    stop_app BrokenTimers2

    # A connection that was cut: the TCP check must fail.
    start_server
    start_app BrokenTcp python3 /tmp/sleeptest/apps/tcpclient.py 10.0.2.2 "${TCP_PORT}" chat /tmp/sleeptest/btcp.log
    sleep 70
    session "systemctl --user kill -s KILL '$(unit_of BrokenTcp)'" || true
    sleep 3
    if check_tcp "${WORK}/server.log" /tmp/sleeptest/btcp.log; then echo "check_tcp passed on a cut connection"; return 1; fi
    echo "ok: check_tcp fails on a connection that dropped"
    stop_server

    # A sleep service without the audio rule (a plain freeze): the audio
    # app is frozen and the "stays awake" expectation fails.
    make_sound
    start_app BrokenAudio sh -c "'pw-play /tmp/sleeptest/tone.wav; exec sleep 600'"
    sleep 3
    session "systemctl --user freeze '$(unit_of BrokenAudio)'"
    if expect "audio app" "$(freezer_state BrokenAudio)" running; then echo "the audio expectation passed on a frozen player"; return 1; fi
    echo "ok: the audio expectation fails when the rule is missing"
    stop_app BrokenAudio

    # The same for the download and the keep-running rules: a plain freeze.
    start_server
    start_app BrokenDl python3 /tmp/sleeptest/apps/tcpclient.py 10.0.2.2 "${TCP_PORT}" download /tmp/sleeptest/bdl.log
    sleep 4
    session "systemctl --user freeze '$(unit_of BrokenDl)'"
    if expect "downloading app" "$(call Status | grep BrokenDl || freezer_state BrokenDl)" "$(unit_of BrokenDl) awake:network"; then echo "the download expectation passed"; return 1; fi
    echo "ok: the download expectation fails when the rule is missing"
    stop_app BrokenDl
    stop_server

    # A service that does not wake on stop: the safety expectation fails.
    start_app BrokenSafe sleep 600
    session "systemctl --user freeze '$(unit_of BrokenSafe)'"
    session "systemctl --user stop ${DISTRO_ID}-groves-sleep.service" || true
    if expect "after the service stopped" "$(freezer_state BrokenSafe)" running; then echo "the safety expectation passed on a unit nobody woke"; return 1; fi
    echo "ok: the safety expectation fails when nothing wakes the app"
    stop_app BrokenSafe

    # An app that lost its connection and ended: the alive check fails.
    start_app BrokenGui "$(gui_app)"
    sleep 6
    local gpid
    gpid="$(session "systemctl --user show -P MainPID '$(unit_of BrokenGui)'")"
    session "kill -KILL ${gpid}"
    sleep 2
    if check_alive BrokenGui "${gpid}"; then echo "check_alive passed on an app that ended"; return 1; fi
    echo "ok: check_alive fails on an app that ended"

    # The refusal expectation against a plain freeze of the shell's
    # neighbour: a service that froze desktop units would answer "asleep".
    if expect "the shell" "asleep" "${DISTRO_ID}-shell.service refused:not-an-app" 2>/dev/null; then echo "the refusal expectation passed"; return 1; fi
    echo "ok: the refusal expectation fails on any other answer"
}

run_case() {
    local name="$1" status=0
    log "${name}: starting"
    # errexit applies inside the subshell only because nothing up the
    # call chain tests the result (the loop below runs with errexit off).
    (set -e; "case_${name}") > "${WORK}/${name}.log" 2>&1
    status=$?
    cat "${WORK}/${name}.log"
    if (( status == 0 )); then
        printf 'ok   %s\n' "${name}" | tee -a "${WORK}/report.txt"
    else
        printf 'FAIL %s (see %s/%s.log)\n' "${name}" "${WORK}" "${name}" | tee -a "${WORK}/report.txt"
    fi
    return "${status}"
}

(( $# > 0 )) || die "usage: $0 explore|cpu|timers|tcp|download|audio|stream|capture|keep|refuse|safety|wayland|memory|broken..."
for name in "$@"; do
    declare -F "case_${name}" >/dev/null || die "no case ${name}"
done
rm -rf "${WORK}"
install -d "${WORK}"
qemu-img create -q -f qcow2 -b "${DISK}" -F qcow2 "${WORK}/disk.qcow2"
cp "${VARS_SOURCE}" "${WORK}/efivars.fd"
boot
enable_autologin
install_debs
shutdown_vm
boot
wait_session
copy_apps
result=0
status=0
set +e
for name in "$@"; do
    run_case "${name}"
    status=$?
    (( status == 0 )) || result=1
done
set -e
session "journalctl --user -b --no-pager -o short-monotonic -u ${DISTRO_ID}-groves-sleep.service" > "${WORK}/service-journal.txt" 2>&1 || true
shutdown_vm
rm -f "${WORK}/disk.qcow2"
exit "${result}"
