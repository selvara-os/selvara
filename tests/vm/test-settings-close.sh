#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3: the session must stay alive while Selvara Settings is opened
# and closed again and again. Each cycle opens Settings on Storage, hands
# Displays, Users and Software Update to the running window (the
# single-instance path), closes it with the window's close button or Ctrl+Q,
# then checks that Settings has exited, that the shell and KWin are the same
# processes as before, that nothing dumped core, that the screen is not
# black and that the shell is still on the accessibility bus.
#
# Usage:
#   T_DEBS=<folder of .deb> T_OUT=<evidence folder> [T_CYCLES=20] \
#     VM_SIZE=small build/scripts/vm-slot.sh tests/vm/test-settings-close.sh
# T_BASE (default: the 2.2.1 base) is copied by reflink, never written.
# Evidence: T_OUT/result.txt (one line per check, PASS or FAIL), T_OUT/shots,
# T_OUT/journal-*.txt.
set -uo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEBS="${T_DEBS:?T_DEBS: folder with the packages to install}"
OUT="${T_OUT:?T_OUT: folder for the evidence}"
CYCLES="${T_CYCLES:-20}"
BASE="${T_BASE:-${MAIN_ROOT}/../selvara-worktrees/n221/out/n221/s-ui/vm}"
DIR="${OUT}/run"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" DEVVM_GPU="${DEVVM_GPU:-software}"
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
shot() { "${DEVVM}" screenshot "${OUT}/shots/$1.png" >/dev/null 2>&1 || true; }
# Share of the screen that is not black: a session without the shell is a
# black frame with only the pointer on it.
lit() { python3 -I -c 'import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("L").resize((192, 108))
print(round(sum(1 for p in im.getdata() if p > 8) / (192 * 108), 3))' "$1" 2>/dev/null || echo 0; }
shell_pid() { session "systemctl --user show -p MainPID --value ${OWN}-shell.service" 2>/dev/null | tr -d '\r'; }
kwin_pid() { vm "pgrep -u ${ISOTEST_USER:-tester} -x kwin_wayland | head -n 1" 2>/dev/null | tr -d '\r'; }
# By the program's path: the kernel's process name is cut to 15
# characters ("selvara-setting"), so pgrep -x never matches it.
settings_running() { vm "pgrep -u ${ISOTEST_USER:-tester} -f '^(/usr/bin/)?${OWN}-settings( |\$)'" >/dev/null 2>&1; }
# The frame of Settings' window, through a KWin script: x y class. The
# script also makes it the active window: a page handed over from an SSH
# shell carries no activation token, and KWin may then leave the keyboard
# where it was (seen once in twenty cycles).
active_frame() {
    session "cat > /tmp/frame.js <<'JS'
const w = workspace.windowList().find(c => c.resourceClass === '${OWN}-settings' && c.normalWindow) || null;
if (w) workspace.activeWindow = w;
print('FRAME ' + (w ? Math.round(w.frameGeometry.x) + ' ' + Math.round(w.frameGeometry.y) + ' ' + w.resourceClass : 'none'));
JS
id=\$(gdbus call --session --dest org.kde.KWin --object-path /Scripting --method org.kde.kwin.Scripting.loadScript /tmp/frame.js frame-probe | tr -dc 0-9)
gdbus call --session --dest org.kde.KWin --object-path /Scripting/Script\${id} --method org.kde.kwin.Script.run >/dev/null
sleep 0.5
gdbus call --session --dest org.kde.KWin --object-path /Scripting --method org.kde.kwin.Scripting.unloadScript frame-probe >/dev/null
journalctl --user -b --since=-10s -o cat | grep -o 'FRAME .*' | tail -n 1"
}

# A VM left running outside the slot locks can hold this slot's port, and
# the host's VM memory stays at 10 GB at most: exit 75 to be run again later.
port=$((2223 + 10 * (${DEVVM_SLOT:-1} - 1)))
# shellcheck disable=SC2009 # the -m of every VM, from its command line
used="$(ps -eo args | grep '[q]emu-system' | grep -o ' -m [0-9]*' | awk '{s += $2} END {print s + 0}')"
if ss -ltn | grep -q "127.0.0.1:${port} " || (( used + ${DEVVM_SLOT_MEMORY_MB:-2048} > 10240 )); then
    trap - EXIT
    echo "slot ${DEVVM_SLOT:-1} busy (port ${port}, ${used} MB of VMs)" >&2
    exit 75
fi
rm -rf "${DIR}/vm"
install -d "${DIR}/vm"
cp --reflink=always "${BASE}/disk.qcow2" "${BASE}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
"${DEVVM}" start || die "the VM did not start"
wait_ssh || die "no SSH"
vm "mkdir -p /tmp/tdebs"
for deb in "${DEBS}"/*.deb; do
    name="$(basename "${deb}")"
    vm "cat > /tmp/tdebs/${name}" < "${deb}"
done
wait_shell || true
if [[ -n "${T_SKEW:-}" ]]; then
    # The shell alone over the base's older design module: APT must refuse
    # it, and forced in anyway the shell must still run (no crash loop).
    vm "dpkg-query -W ${OWN}-design" > "${OUT}/skew-design.txt" 2>&1
    if vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/tdebs/${OWN}-shell_*.deb" > "${OUT}/skew-apt.txt" 2>&1; then
        result "FAIL skew: APT installed the shell beside $(cat "${OUT}/skew-design.txt")"
    else
        result "PASS skew: APT refuses the shell beside $(tr '\t' ' ' < "${OUT}/skew-design.txt"): $(grep -m 1 -o "${OWN}-design-tokens[^)]*)" "${OUT}/skew-apt.txt")"
    fi
    vm "sudo dpkg -i --force-depends /tmp/tdebs/${OWN}-shell_*.deb" > "${OUT}/skew-dpkg.txt" 2>&1
    session "systemctl --user reset-failed ${OWN}-shell.service; systemctl --user restart ${OWN}-shell.service" >/dev/null 2>&1
    sleep 30
    skew_restarts="$(session "systemctl --user show -p NRestarts --value ${OWN}-shell.service" | tr -d '\r')"
    shot skew-desktop
    if session "systemctl --user is-active -q ${OWN}-shell.service" && [[ "${skew_restarts}" == 0 ]]; then
        result "PASS skew: the shell runs over the older design module, 0 restarts in 30 s, lit $(lit "${OUT}/shots/skew-desktop.png")"
    else
        result "FAIL skew: the shell over the older design module restarted ${skew_restarts} times"
    fi
    session "journalctl --user -b -u ${OWN}-shell.service --no-pager" > "${OUT}/skew-journal-shell.txt" 2>&1
fi
vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/tdebs/*.deb" > "${OUT}/install.txt" 2>&1
vm "dpkg-query -W ${OWN}-shell ${OWN}-settings ${OWN}-design" | tee "${OUT}/installed.txt"
vm "sudo systemctl reboot" >/dev/null 2>&1
sleep 25
wait_ssh || die "no SSH after the reboot"
wait_shell || result "FAIL shell: not active after login"
sleep 20
# No screen blanking or locking while the test runs.
session "kwriteconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle false; kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false" >/dev/null 2>&1
vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
"${DEVVM}" ssh "cat > /tmp/atspi-apps.py" < "${HERE}/atspi-apps.py"
start_time="$(vm "date +%s" | tr -d '\r')"
shell0="$(shell_pid)"
kwin0="$(kwin_pid)"
shot 00-desktop
result "INFO start: shell ${shell0}, kwin ${kwin0}, lit $(lit "${OUT}/shots/00-desktop.png")"

xkb="$(session "kreadconfig6 --file kxkbrc --group Layout --key Options" 2>/dev/null | tr -d '\r')"
result "INFO keyboard options: '${xkb}'"
failures=0
for cycle in $(seq 1 "${CYCLES}"); do
    tag="$(printf '%02d' "${cycle}")"
    session "nohup ${OWN}-settings kcm_${OWN}_storage >/dev/null 2>&1 &" >/dev/null 2>&1
    sleep 8
    for page in displays users updates; do
        session "timeout 20 ${OWN}-settings kcm_${OWN}_${page}" >/dev/null 2>&1
        sleep 4
    done
    settings_running || { result "FAIL ${tag} open: Settings is not running"; failures=$((failures + 1)); }
    [[ "${cycle}" -le 2 ]] && shot "${tag}-open"
    if (( cycle % 2 )); then
        how=button
        read -r _ fx fy class <<<"$(active_frame)"
        if [[ "${class:-}" == "${OWN}-settings" ]]; then
            # The close button is the first of the title bar's buttons, on
            # the left in the default layout.
            "${DEVVM}" pointer $((fx + 17)) $((fy + 13)) >/dev/null 2>&1
            sleep 0.5
            "${DEVVM}" click left >/dev/null 2>&1
        else
            result "FAIL ${tag} close: KWin has no Settings window (got '${class:-none}')"
            failures=$((failures + 1))
        fi
    else
        read -r _ _ _ class <<<"$(active_frame)"
        sleep 0.5
        # The physical keys of Ctrl+Q (Cmd+Q): the macOS scheme swaps Left
        # Alt and Left Ctrl in XKB (ADR-0610), so there Left Alt sends Ctrl.
        if [[ "${xkb}" == *ctrl:swap_lalt_lctl* ]]; then
            how="Cmd+Q (alt-q)"
            "${DEVVM}" key alt-q >/dev/null 2>&1
        else
            how="Ctrl+Q (ctrl-q)"
            "${DEVVM}" key ctrl-q >/dev/null 2>&1
        fi
    fi
    gone=no
    for _ in $(seq 10); do settings_running || { gone=yes; break; }; sleep 1; done
    sleep 3
    shot "${tag}-closed"
    shell="$(shell_pid)"
    kwin="$(kwin_pid)"
    cores="$(vm "coredumpctl list --no-legend --since=@${start_time} 2>/dev/null | wc -l" | tr -d '\r')"
    apps="$(session "timeout 20 python3 -I /tmp/atspi-apps.py" 2>/dev/null | tr '\n' ',' )"
    light="$(lit "${OUT}/shots/${tag}-closed.png")"
    ok=PASS
    [[ "${gone}" == yes ]] || ok=FAIL
    [[ "${shell}" == "${shell0}" && "${kwin}" == "${kwin0}" ]] || ok=FAIL
    [[ "${cores}" == 0 ]] || ok=FAIL
    [[ ",${apps}" == *",${OWN}-shell,"* ]] || ok=FAIL
    python3 -c "import sys; sys.exit(0 if float('${light}') > 0.3 else 1)" || ok=FAIL
    [[ "${ok}" == PASS ]] || failures=$((failures + 1))
    result "${ok} ${tag} close by ${how}: Settings exited ${gone}, shell ${shell}, kwin ${kwin}, core dumps ${cores}, lit ${light}, accessible apps ${apps}"
    [[ "${cycle}" -gt 2 ]] && rm -f "${OUT}/shots/${tag}-closed.png"
done

session "journalctl --user -b -u ${OWN}-shell.service --no-pager" > "${OUT}/journal-shell.txt" 2>&1
session "journalctl --user -b --no-pager | grep -E 'kwin_wayland|${OWN}-settings' | tail -n 300" > "${OUT}/journal-kwin-settings.txt" 2>&1
vm "coredumpctl list --no-pager --since=@${start_time}" > "${OUT}/coredumps.txt" 2>&1
if (( failures == 0 )); then
    result "PASS all ${CYCLES} cycles"
else
    result "FAIL ${failures} checks in ${CYCLES} cycles"
fi
