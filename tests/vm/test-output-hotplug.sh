#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Outputs going and coming (Nightly 4, item 3): with two displays, the
# outputs are switched off and on again in turn, CYCLES times. After
# every step exactly one screen must show the bar (the top band of the
# screen has the bar's icons and clock in it), and the shell must not
# restart. KWin closes the layer surfaces of an output that goes
# (zwlr_layer_surface_v1.closed); the shell has to open its windows again.
# The last output going (a monitor in standby) cannot be made in a VM that
# keeps one display: that case is checked on the real computer.
#
# Usage: T_DEBS=DIR T_OUT=DIR [T_BASE=DIR] [T_CYCLES=10] \
#          build/scripts/vm-slot.sh tests/vm/test-output-hotplug.sh
# T_DEBS is optional: without it the base's own shell is tested (the
# reproduction of the bug). T_BASE is copied by reflink, never written.
# Evidence: T_OUT/result.txt, T_OUT/shots, T_OUT/journal-shell.txt.
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

OUT="${T_OUT:?T_OUT: folder for the evidence}"
CYCLES="${T_CYCLES:-10}"
DEBS="${T_DEBS:-}"
BASE="${T_BASE:?T_BASE: folder with disk.qcow2 and efivars.fd}"
DIR="${OUT}/run"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" DEVVM_GPU="${DEVVM_GPU:-software}" DEVVM_SECOND_DISPLAY=1
install -d "${OUT}/shots"
: > "${OUT}/result.txt"

vm() { timeout "${VM_TIMEOUT:-300}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
result() { printf '%s\n' "$*" | tee -a "${OUT}/result.txt"; }
stop() {
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 30); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1
    rm -f "${DIR}/vm/disk.qcow2"
}
trap stop EXIT
wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_shell() { for _ in $(seq 60); do session "systemctl --user is-active -q ${OWN}-shell.service" 2>/dev/null && return 0; sleep 3; done; return 1; }
shell_pid() { session "systemctl --user show -p MainPID --value ${OWN}-shell.service" 2>/dev/null | tr -d '\r'; }

# The shell's top bars as KWin sees them: the layer surfaces of scope "dock"
# at the top edge of their output. One line per bar: the output's name.
bars_now() {
    local tag="BAR${RANDOM}${RANDOM}"
    session "cat > /tmp/docks.js <<'JS'
for (const w of workspace.windowList()) {
    if (w.dock && w.output && Math.abs(w.frameGeometry.y - w.output.geometry.y) < 2 && w.frameGeometry.height < 80) {
        print('TAGBAR ' + w.output.name);
    }
}
print('TAGEND');
JS
sed -i s/TAG/${tag}/g /tmp/docks.js
id=\$(gdbus call --session --dest org.kde.KWin --object-path /Scripting --method org.kde.kwin.Scripting.loadScript /tmp/docks.js docks-probe | tr -dc 0-9)
gdbus call --session --dest org.kde.KWin --object-path /Scripting/Script\${id} --method org.kde.kwin.Script.run >/dev/null
sleep 0.7
gdbus call --session --dest org.kde.KWin --object-path /Scripting --method org.kde.kwin.Scripting.unloadScript docks-probe >/dev/null
journalctl --user -b --since=-12s -o cat | grep -o \"${tag}BAR [^ ]*\" | awk '{print \$2}'" 2>/dev/null | tr -d '\r'
}
# Every dock-type window with its output and geometry (for a failed check).
docks_all() {
    local tag="DK${RANDOM}${RANDOM}"
    session "cat > /tmp/dall.js <<'JS'
for (const o of workspace.screens) {
    print('TAGDK OUTPUT ' + o.name + ' ' + Math.round(o.geometry.x) + ',' + Math.round(o.geometry.y) + ' ' + Math.round(o.geometry.width) + 'x' + Math.round(o.geometry.height));
}
for (const w of workspace.windowList()) {
    if (w.dock) {
        print('TAGDK ' + (w.output ? w.output.name : 'none') + ' ' + w.caption + ' ' + Math.round(w.frameGeometry.x) + ',' + Math.round(w.frameGeometry.y) + ' ' + Math.round(w.frameGeometry.width) + 'x' + Math.round(w.frameGeometry.height));
    }
}
JS
sed -i s/TAG/${tag}/g /tmp/dall.js
id=\$(gdbus call --session --dest org.kde.KWin --object-path /Scripting --method org.kde.kwin.Scripting.loadScript /tmp/dall.js dall-probe | tr -dc 0-9)
gdbus call --session --dest org.kde.KWin --object-path /Scripting/Script\${id} --method org.kde.kwin.Script.run >/dev/null
sleep 0.7
gdbus call --session --dest org.kde.KWin --object-path /Scripting --method org.kde.kwin.Scripting.unloadScript dall-probe >/dev/null
journalctl --user -b --since=-12s -o cat | grep \"${tag}DK\" | sed \"s/^${tag}DK //\"" 2>/dev/null | tr -d '\r'
}
# Checks that every output in "$@" has exactly one bar and no other has one;
# prints what it saw.
check_bars() {
    local want="$*" seen
    sleep 3
    seen="$(bars_now | sort | tr '\n' ' ')"
    seen="${seen% }"
    local expect
    expect="$(printf '%s\n' ${want} | sort | tr '\n' ' ')"
    expect="${expect% }"
    BARS_SEEN="${seen:-none}"
    [[ "${seen}" == "${expect}" ]]
}
shot() { "${DEVVM}" screenshot "${OUT}/shots/$1.png" >/dev/null 2>&1 || true; }
outputs() { session "kscreen-doctor -j" 2>/dev/null | python3 -I -c 'import sys, json
d = json.load(sys.stdin)
print(" ".join(o["name"] for o in d["outputs"] if o.get("connected")))'; }

port=$((2223 + 10 * (${DEVVM_SLOT:-1} - 1)))
if ss -ltn | grep -q "127.0.0.1:${port} "; then
    trap - EXIT
    echo "slot ${DEVVM_SLOT:-1} busy (port ${port})" >&2
    exit 75
fi
rm -rf "${DIR}/vm"
install -d "${DIR}/vm"
cp --reflink=always "${BASE}/disk.qcow2" "${BASE}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
"${DEVVM}" start || die "the VM did not start"
wait_ssh || die "no SSH"
if [[ -n "${DEBS}" ]]; then
    vm "mkdir -p /tmp/tdebs"
    for deb in "${DEBS}"/*.deb; do [[ "${deb}" == *dbgsym* ]] && continue; vm "cat > /tmp/tdebs/$(basename "${deb}")" < "${deb}"; done
    vm "sudo dpkg -i --force-depends /tmp/tdebs/*.deb" > "${OUT}/install.txt" 2>&1
    vm "sudo systemctl reboot" >/dev/null 2>&1
    sleep 25
    wait_ssh || die "no SSH after the reboot"
fi
if [[ -n "${T_TRACE:-}" ]]; then
    session "mkdir -p ~/.config/systemd/user/${OWN}-shell.service.d; printf '[Service]\\nEnvironment=${OWN}_SURFACE_TRACE=1\\n' > ~/.config/systemd/user/${OWN}-shell.service.d/trace.conf; systemctl --user daemon-reload; systemctl --user restart ${OWN}-shell.service" >/dev/null 2>&1
fi
# The taskbar layout snapped to the screen edges (T_SNAP=1): the bar is
# attached for good and has to survive the outputs going and coming too.
if [[ -n "${T_SNAP:-}" ]]; then
    session "kwriteconfig6 --file ${OWN}rc --group Taskbar --key SnapToEdges true; kwriteconfig6 --file ${OWN}rc --group Dock --key TaskbarLayout true; systemctl --user restart ${OWN}-shell.service" >/dev/null 2>&1
    sleep 15
fi
# The Wayland protocol of the shell, to a file (slows the shell down).
if [[ -n "${T_WLDEBUG:-}" ]]; then
    session "mkdir -p ~/.config/systemd/user/${OWN}-shell.service.d; printf '[Service]\\nEnvironment=WAYLAND_DEBUG=client\\nStandardOutput=append:/tmp/wl.log\\nStandardError=append:/tmp/wl.log\\n' > ~/.config/systemd/user/${OWN}-shell.service.d/wldebug.conf; systemctl --user daemon-reload; systemctl --user restart ${OWN}-shell.service" >/dev/null 2>&1
fi
wait_shell || result "FAIL shell: not active after login"
sleep 25
session "kwriteconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle false; kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false" >/dev/null 2>&1
vm "dpkg-query -W ${OWN}-shell" | tee "${OUT}/installed.txt"

read -r first second _ <<< "$(outputs)"
result "INFO outputs: ${first} ${second}"
[[ -n "${second}" ]] || die "the guest has one output only"
WIDTH_FIRST="$(session "kscreen-doctor -j" 2>/dev/null | python3 -I -c 'import sys, json
d = json.load(sys.stdin)
print(next(int(o["size"]["width"]) for o in d["outputs"] if o["name"] == sys.argv[1]))' "${first}" 2>/dev/null)"
WIDTH_FIRST="${WIDTH_FIRST:-1920}"
result "INFO first output ${first} is ${WIDTH_FIRST} px wide; the second goes at x=${WIDTH_FIRST}"
shell0="$(shell_pid)"
if check_bars "${first}" "${second}"; then
    result "INFO baseline: a bar on each output: ${BARS_SEEN}"
else
    result "FAIL baseline: bars on: ${BARS_SEEN}, wanted ${first} ${second}"
fi
failures=0
for cycle in $(seq 1 "${CYCLES}"); do
    # The outputs go in turn, so each one is the bar's at some point.
    gone="${first}"; stay="${second}"
    if (( cycle % 2 == 0 )); then gone="${second}"; stay="${first}"; fi
    session "kscreen-doctor output.${gone}.disable" >/dev/null 2>&1
    shot "c${cycle}-off"
    if check_bars "${stay}"; then
        result "PASS cycle ${cycle}: after ${gone} went, the bar is on ${BARS_SEEN}"
    else
        result "FAIL cycle ${cycle}: after ${gone} went, bars on: ${BARS_SEEN}, wanted ${stay}"
        failures=$((failures + 1))
    fi
    # Switched on again, an output comes back at 0,0 on top of the other one,
    # and KWin then names the same output for the windows of both: put them
    # side by side as they were.
    session "kscreen-doctor output.${gone}.enable output.${first}.position.0,0 output.${second}.position.${WIDTH_FIRST},0" >/dev/null 2>&1
    shot "c${cycle}-on"
    if check_bars "${first}" "${second}"; then
        result "PASS cycle ${cycle}: after ${gone} came back, a bar on each output: ${BARS_SEEN}"
    else
        result "FAIL cycle ${cycle}: after ${gone} came back, bars on: ${BARS_SEEN}, wanted ${first} ${second}"
        docks_all | while read -r line; do result "    dock window: ${line}"; done
        failures=$((failures + 1))
    fi
done
shell1="$(shell_pid)"
if [[ "${shell0}" == "${shell1}" ]]; then
    result "PASS the shell never restarted (pid ${shell1})"
else
    result "FAIL the shell restarted: ${shell0} -> ${shell1}"
    failures=$((failures + 1))
fi
session "journalctl --user -b -u ${OWN}-shell.service --no-pager" > "${OUT}/journal-shell.txt" 2>&1
if [[ -n "${T_WLDEBUG:-}" ]]; then vm "cat /tmp/wl.log" > "${OUT}/wl.log" 2>/dev/null; fi
placeholder="$(grep -c 'placeholder screen' "${OUT}/journal-shell.txt")"
result "INFO layer surfaces created on a placeholder screen: ${placeholder}"
result "DONE ${failures} failures in ${CYCLES} cycles"
exit $(( failures > 0 ))
