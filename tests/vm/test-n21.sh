#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 2.1, the combined test. It starts from the base made by
# tests/vm/prepare-n21-base.sh (Nightly 2 installed, every Settings page and
# Welcome opened once, so Nightly 2's QML caches exist), updates to 2.1 from
# Settings > Software Update like a person (a local copy of the update site,
# as tests/vm/test-ui-update.sh), and then, after the restart and the login,
# checks each item. Every check ends PASS or FAIL with its evidence in the
# log folder, and the run goes on after a failure; only the update itself
# stops the run (nothing after it would mean anything).
#
#   caches      the QML caches Nightly 2 left are gone or newer than the
#               update after every page was opened again
#   pages       every Settings page and Welcome open and stay alive, no
#               new core dump
#   scroll-*    pixels per wheel notch in Settings, Store and Files (the
#               numbers are recorded; PASS when the page moves at least
#               N21_MIN_NOTCH pixels per notch)
#   fullscreen  F11 in a window: no top bar, dock or Island drawn, the window
#               is as tall as the screen
#   maximize    a maximized window: the top bar attached, full width
#   unmaximize  and floating again after
#   island-*    "Always show the Activity Island" on and off, through the
#               Top Bar page
#   meta-m      Meta+M minimizes the window
#   meta-v      Meta+V opens the clipboard panel
#   clear-all   a burst of notifications, then Clear All (frames kept): the
#               history is empty
#   unity       an app reporting a count on the dock shows no badge
#   migration   the Migration Assistant's sizes for the other system's home
#               do not add up to more than the disk holds (with fake systems)
#   notif-click a notification with a default action and the desktop entry of
#               Files: a real click on its card makes Files the active window
#   drag-drop   a file dragged from Files with the real pointer into the text
#               editor arrives there (the editor opens it)
#   screencast  the ScreenCast portal: picker shown, accepted with the
#               keyboard, a PipeWire node id comes back
#   coredumps   no selvara-* core dump in the whole run
#
# Usage (one VM slot):
#   N21_DIR=/path/scratch N21_SITE_STATE=/path/state N21_NEW=<version> \
#     build/scripts/vm-slot.sh tests/vm/test-n21.sh
#   N21_DIR         scratch folder (log/ and vm/ are made in it)
#   N21_SITE_STATE  the state folder of build/scripts/publish-updates.sh that
#                   holds release/site.tar.gz of the 2.1 site (built by the
#                   coordinator); or set UI_UPDATE_REPO_URL (an https address)
#   N21_NEW         the version of the 2.1 packages (checked after the update)
#   N21_BASE        the base folder (default out/n21/base)
#   N21_MIG_DIR     where fake_system.py puts the fake systems (default out/n21/migration;
#                   made when missing; without them the migration check fails)
#   N21_MIN_NOTCH   the lowest accepted pixels per notch (default 30)
# shellcheck disable=SC2317,SC2016,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

MAIN="${MAIN_ROOT}"
DIR="${N21_DIR:?N21_DIR: the scratch folder}"
NEW="${N21_NEW:?N21_NEW: the version the update brings}"
BASE_DIR="${N21_BASE:-${MAIN}/out/n21/base}"
STATE="${N21_SITE_STATE:-}"
REPO_URL="${UI_UPDATE_REPO_URL:-}"
MIN_NOTCH="${N21_MIN_NOTCH:-30}"
MIG_DIR="${N21_MIG_DIR:-${MAIN}/out/n21/migration}"
LOG="${DIR}/log"
HTTP_PORT=$((8650 + ${DEVVM_SLOT:-1}))
WIDTH="${DEVVM_RESOLUTION%x*}"
HEIGHT="${DEVVM_RESOLUTION#*x}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
UPD="${REPO_ROOT}/tests/vm/update"
MIGTEST="${REPO_ROOT}/tests/migration"
QMP="${DIR}/vm/qmp.sock"
BASE_PKG="${DISTRO_ID}-base"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}: run tests/vm/prepare-n21-base.sh"
if [[ -z "${REPO_URL}" ]]; then
    [[ -r "${STATE}/release/site.tar.gz" ]] || die "no site.tar.gz in N21_SITE_STATE (${STATE})"
else
    [[ "${REPO_URL}" == https://* ]] || die "UI_UPDATE_REPO_URL must be an https address"
    [[ "${REPO_URL}" == */ ]] || REPO_URL+="/"
fi
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
OLD="$(cat "${BASE_DIR}/version.txt")"
START="$(date +%s)"

vm() { timeout 180 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
press() { session "python3 -I /tmp/ui-test/press.py '*' '$1' ${2:-60}"; }
installed() { vm "dpkg-query -W -f='\${Version}' ${BASE_PKG}"; }
qmp() { python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${QMP}" "$@"; }
names() { session "python3 -I /tmp/ui-test/names.py '*'" 2>/dev/null; }
pixels() { python3 -I "${UPD}/pixels.py" "$@"; }

results=()
# check NAME COMMAND...: PASS or FAIL, evidence in check-NAME.log; goes on.
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${name}")
        printf 'PASS %s\n' "${name}"
    else
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 12
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
    fi
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    "${DEVVM}" stop >/dev/null 2>&1 || true
    kill "${SERVER:-0}" 2>/dev/null || true
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap 'kill "${SERVER:-0}" 2>/dev/null || true; "${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_down() { for _ in $(seq 90); do vm true 2>/dev/null || return 0; sleep 2; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
watch_restart() {
    local n=0
    wait_down || return 1
    for _ in $(seq 200); do
        n=$((n + 1))
        "${DEVVM}" screenshot "${LOG}/restart-$(printf '%03d' "${n}").png" >/dev/null 2>&1 || true
        vm true 2>/dev/null && break
        sleep 3
    done
    vm true 2>/dev/null || return 1
    wait_session || return 1
    sleep 30
}
push_helpers() {
    vm "mkdir -p /tmp/ui-test"
    local f
    for f in press.py names.py extents.py screencast.py; do vm "cat > /tmp/ui-test/${f}" < "${UPD}/${f}"; done
    vm "cat > /tmp/ui-test/guest.py" < "${MIGTEST}/guest.py"
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
}
# A KWin script: prints its print() lines (as tests/vm/test-fullscreen.sh).
kwin() {
    local tag="n21${RANDOM}"
    printf '%s\n' "$1" | vm "cat > /tmp/${tag}.js"
    session "since=\$(date '+%Y-%m-%d %H:%M:%S')
        id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/${tag}.js ${tag} | awk '{print \$2}')
        busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run >/dev/null
        sleep 1
        busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s ${tag} >/dev/null
        rm -f /tmp/${tag}.js
        journalctl --user --since \"\${since}\" -o cat --no-pager | sed -n 's/^js: //p'"
}
wheel() { # wheel NOTCHES: real wheel events, a notch each
    local i
    for ((i = 0; i < $1; i++)); do
        qmp input-send-event '{"events": [{"type": "btn", "data": {"down": true, "button": "wheel-down"}}]}' > /dev/null
        qmp input-send-event '{"events": [{"type": "btn", "data": {"down": false, "button": "wheel-down"}}]}' > /dev/null
        sleep 0.25
    done
}
unit_stop() { session "systemctl --user stop $1.service" >/dev/null 2>&1 || true; }
unit_start() { local unit="$1"; shift; session "systemd-run --user --quiet --collect --unit=${unit} $*" >/dev/null 2>&1; }

# ---- the site and the system ---------------------------------------------
SITE_DIR="${DIR}/www"
if [[ -z "${REPO_URL}" ]]; then
    install -d "${SITE_DIR}"
    tar -xzf "${STATE}/release/site.tar.gz" -C "${SITE_DIR}"
    find "${SITE_DIR}" -exec touch {} +
    python3 -I -m http.server "${HTTP_PORT}" --bind 127.0.0.1 --directory "${SITE_DIR}" > "${LOG}/http.log" 2>&1 &
    SERVER=$!
    sleep 1
    REPO_URL="http://10.0.2.2:${HTTP_PORT}/"
fi

# The fake systems of the Migration Assistant check, as extra disks.
if [[ ! -s "${MIG_DIR}/ubuntu.img" ]]; then
    install -d "${MIG_DIR}"
    python3 -I "${MIGTEST}/fake_system.py" "${MIG_DIR}" > "${LOG}/fake-system.log" 2>&1 || echo "fake systems not built" >> "${LOG}/fake-system.log"
fi
if [[ -s "${MIG_DIR}/ubuntu.img" ]]; then
    export DEVVM_EXTRA_DISKS="${MIG_DIR}/ubuntu.img ${MIG_DIR}/fedora.img"
    # Disks the VM may write to: this run's own copies.
    cp --reflink=auto "${MIG_DIR}/ubuntu.img" "${MIG_DIR}/fedora.img" "${DIR}/" 2>/dev/null && export DEVVM_EXTRA_DISKS="${DIR}/ubuntu.img ${DIR}/fedora.img"
fi

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 20
T0="$(vm "date '+%Y-%m-%d %H:%M:%S'")"
check old-version bash -c "[[ \"\$(\"${DEVVM}\" ssh \"dpkg-query -W -f='\\\${Version}' ${BASE_PKG}\")\" == \"${OLD}\" ]]"
push_helpers
# The precondition: Nightly 2's QML caches exist now.
vm 'find ~/.cache -path "*qmlcache*" -type f -printf "%T@ %p\n" | sort -k2' > "${LOG}/caches-before.txt"
caches_exist() { [[ "$(wc -l < "${LOG}/caches-before.txt")" -gt 20 ]] && wc -l "${LOG}/caches-before.txt"; }
check caches-before-update caches_exist
vm "sudo coredumpctl list --no-legend 2>/dev/null" > "${LOG}/coredumps-before.txt" 2>&1 || true

vm "sudo selvara-nightly enable >/dev/null; sudo sed -i 's#^URIs: .*#URIs: ${REPO_URL}#' /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources; grep -q '^Enabled' /etc/apt/sources.list.d/${DISTRO_ID}.sources || echo 'Enabled: no' | sudo tee -a /etc/apt/sources.list.d/${DISTRO_ID}.sources >/dev/null" > "${LOG}/sources.txt" 2>&1
vm "sudo apt-get update -q" > "${LOG}/apt-update.txt" 2>&1 || true

# ---- the update, from the screen -----------------------------------------
unit_start n21-updates "${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
sleep 12
shot settings-open
found() {
    for _ in $(seq 20); do
        names > "${LOG}/settings-names.txt" || true
        grep -q $'^button\tRestart and Update$' "${LOG}/settings-names.txt" && return 0
        sleep 3
    done
    return 1
}
check found found
if [[ "${results[-1]}" == "FAIL found" ]]; then finish; fi
UPDATE_EPOCH="$(vm 'date +%s')"
session "python3 -I /tmp/ui-test/names.py '*' 150 0.3" > "${LOG}/progress-all.txt" 2>&1 &
PROGRESS=$!
press "Restart and Update"
sleep 3
shot settings-confirm
press "Restart and Update"
sleep 2
check restart watch_restart
kill "${PROGRESS}" 2>/dev/null || true
on_new() {
    [[ "$(installed)" == "${NEW}" ]] || { echo "version is $(installed), not ${NEW}"; return 1; }
    vm "grep -qx 'Result=installed' /var/lib/${DISTRO_ID}/update-result"
}
check installed on_new
if [[ "${results[*]}" == *"FAIL restart"* || "${results[*]}" == *"FAIL installed"* ]]; then finish; fi
shot after-update
push_helpers
session "systemctl --user show -P ActiveState ${DISTRO_ID}-shell.service" > "${LOG}/shell-state.txt" 2>&1 || true

# ---- every page and Welcome, caches --------------------------------------
mapfile -t PAGES < <(grep -o '"kcm_[A-Za-z_@]*"' "${REPO_ROOT}/packages/distro-settings/app/settingsbackend.cpp" | tr -d '"' | sed "s/@DISTRO_ID@/${DISTRO_ID}/" | awk '!seen[$0]++')
pages() {
    local n=0 bad=0 page unit
    for page in "${PAGES[@]}"; do
        n=$((n + 1))
        unit="n21-page-${n}"
        unit_start "${unit}" "${DISTRO_ID}-settings ${page}"
        sleep 4
        if session "systemctl --user is-active --quiet ${unit}.service"; then
            echo "open ${page}"
        else
            echo "NOT-RUNNING ${page}"
            bad=$((bad + 1))
        fi
        ((n % 10 != 0)) || shot "page-${n}"
        unit_stop "${unit}"
    done
    unit_start n21-welcome "${DISTRO_ID}-welcome"
    sleep 8
    shot welcome
    if session "systemctl --user is-active --quiet n21-welcome.service"; then echo "open welcome"; else echo "NOT-RUNNING welcome"; bad=$((bad + 1)); fi
    unit_stop n21-welcome
    local dumps
    dumps="$(vm "sudo coredumpctl list --no-legend --since '${T0}' 2>/dev/null | grep -c ${DISTRO_ID}- || true" | tail -n1)"
    echo "core dumps of ${DISTRO_ID}-* since the start: ${dumps}"
    [[ "${bad}" == 0 && "${dumps:-0}" == 0 ]]
}
check pages pages
vm 'find ~/.cache -path "*qmlcache*" -type f -printf "%T@ %p\n" | sort -k2' > "${LOG}/caches-after.txt"
caches_fresh() {
    # An old cache file is stale when it is still there with its old time
    # and older than the update.
    python3 -I - "${LOG}/caches-before.txt" "${LOG}/caches-after.txt" "${UPDATE_EPOCH}" <<'PY'
import sys
def load(p):
    out = {}
    for line in open(p):
        t, _, path = line.rstrip("\n").partition(" ")
        out[path] = float(t)
    return out
before, after, update = load(sys.argv[1]), load(sys.argv[2]), float(sys.argv[3])
stale = [p for p, t in after.items() if p in before and t == before[p] and t < update]
print("cache files before: %d, after: %d, unchanged and older than the update: %d" % (len(before), len(after), len(stale)))
for p in stale[:20]:
    print("  stale", p)
sys.exit(1 if stale else 0)
PY
}
check caches caches_fresh

# ---- the wheel ------------------------------------------------------------
NOTCHES=6
scroll_app() { # scroll_app NAME APP-FILTER
    local name="$1" filter="$2"
    "${DEVVM}" pointer $((WIDTH * 6 / 10)) $((HEIGHT * 55 / 100))
    sleep 1
    session "python3 -I /tmp/ui-test/extents.py '${filter}'" > "${LOG}/scroll-${name}-before.txt" 2>&1
    wheel "${NOTCHES}"
    sleep 1.5
    session "python3 -I /tmp/ui-test/extents.py '${filter}'" > "${LOG}/scroll-${name}-after.txt" 2>&1
    shot "scroll-${name}"
    local out
    out="$(python3 -I "${UPD}/scrolldist.py" "${LOG}/scroll-${name}-before.txt" "${LOG}/scroll-${name}-after.txt" "${NOTCHES}")" || { echo "${out}"; return 1; }
    echo "${out}"
    echo "${name}: ${out}" >> "${LOG}/scroll-numbers.txt"
    python3 -I -c "import sys; sys.exit(0 if float('${out%% *}'.split('=')[1]) >= ${MIN_NOTCH} else 1)"
}
unit_start n21-scroll-settings "${DISTRO_ID}-settings kcm_${DISTRO_ID}_shortcuts"
sleep 8
check scroll-settings scroll_app settings "${DISTRO_ID}-settings"
unit_stop n21-scroll-settings
unit_start n21-scroll-store "${DISTRO_ID}-store"
sleep 15
check scroll-store scroll_app store "${DISTRO_ID}-store"
unit_stop n21-scroll-store
vm "mkdir -p ~/n21-scroll && cd ~/n21-scroll && for i in \$(seq 400); do : > file-\$i.txt; done"
unit_start n21-scroll-files "dolphin /home/${ISOTEST_USER}/n21-scroll"
sleep 10
check scroll-files scroll_app files "*"
unit_stop n21-scroll-files

# ---- full screen, maximize ------------------------------------------------
unit_start n21-term "alacritty -e sh -c 'clear; sleep 1800'"
sleep 6
focus() { kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'Alacritty') { c.minimized = false; workspace.activeWindow = c; }" > /dev/null; sleep 1; }
geometry() { kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'Alacritty') print(c.x + ' ' + c.y + ' ' + c.width + ' ' + c.height + ' fs=' + c.fullScreen + ' min=' + c.minimized);"; }
focus
shot term-normal
fullscreen() {
    "${DEVVM}" key f11
    sleep 3
    shot fullscreen
    geometry | tee "${LOG}/fullscreen-geometry.txt"
    grep -q "fs=true" "${LOG}/fullscreen-geometry.txt" || { echo "not full screen"; return 1; }
    [[ "$(cut -d' ' -f4 "${LOG}/fullscreen-geometry.txt")" == "${HEIGHT}" ]] || { echo "window height is not ${HEIGHT}"; return 1; }
    pixels bare "${LOG}/fullscreen.png"
}
check fullscreen fullscreen
"${DEVVM}" key f11
sleep 3
focus
maximize() {
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'Alacritty') c.setMaximize(true, true);" > /dev/null
    sleep 3
    shot maximized
    geometry
    pixels attached "${LOG}/maximized.png" | tee "${LOG}/maximized-pixels.txt"
    grep -q '^attached' "${LOG}/maximized-pixels.txt"
}
check maximize maximize
unmaximize() {
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'Alacritty') c.setMaximize(false, false);" > /dev/null
    sleep 3
    shot unmaximized
    geometry
    pixels attached "${LOG}/unmaximized.png" | tee "${LOG}/unmaximized-pixels.txt"
    grep -q '^floating' "${LOG}/unmaximized-pixels.txt"
}
check unmaximize unmaximize

# ---- the Island -----------------------------------------------------------
island_region() { pixels diff "$1" "$2" $((WIDTH / 2 - 150)) 0 $((WIDTH / 2 + 150)) 60; }
island_toggle() { # island_toggle ON-OR-OFF
    unit_start n21-topbar "${DISTRO_ID}-settings kcm_${DISTRO_ID}_taskbar"
    sleep 10
    session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' 'Always show the Activity Island' 30" || { echo "switch not found"; shot island-switch-missing; unit_stop n21-topbar; return 1; }
    sleep 1
    unit_stop n21-topbar
    sleep 3
}
kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'Alacritty') c.minimized = true;" > /dev/null
sleep 2
shot island-baseline
island_on() {
    island_toggle on || return 1
    shot island-on
    local n
    n="$(island_region "${LOG}/island-baseline.png" "${LOG}/island-on.png")"
    echo "pixels that changed in the Island's place: ${n}"
    ((n > 200))
}
check island-on island_on
island_off() {
    island_toggle off || return 1
    shot island-off
    local n
    n="$(island_region "${LOG}/island-baseline.png" "${LOG}/island-off.png")"
    echo "pixels that differ from the baseline: ${n}"
    ((n < 60))
}
check island-off island_off

# ---- Meta+M, Meta+V --------------------------------------------------------
focus
meta_m() {
    "${DEVVM}" key meta_l-m
    sleep 2
    geometry
    geometry | grep -q 'min=true'
}
check meta-m meta_m
meta_v() {
    "${DEVVM}" key meta_l-v
    sleep 2
    shot meta-v
    names > "${LOG}/meta-v-names.txt"
    local ok=0
    grep -q $'^button\tClear All$' "${LOG}/meta-v-names.txt" && ok=1
    "${DEVVM}" key esc
    ((ok == 1))
}
check meta-v meta_v
kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'Alacritty') c.closeWindow();" > /dev/null
unit_stop n21-term

# ---- notifications and Clear All -------------------------------------------
clear_all() {
    local i
    for i in $(seq 12); do
        session "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify n21 0 dialog-information 'N21 burst ${i}' 'Body ${i}' '[]' '{}' 30000" > /dev/null
    done
    sleep 3
    "${DEVVM}" pointer $((WIDTH - 70)) 14
    "${DEVVM}" click
    sleep 2
    shot history-open
    names > "${LOG}/history-names.txt"
    grep -q 'N21 burst' "${LOG}/history-names.txt" || { echo "the history does not list the burst"; return 1; }
    "${DEVVM}" frames "${LOG}/clear-frames" 10 0.15 > /dev/null 2>&1 &
    local frames=$!
    press "Clear All" 20 || { echo "no Clear All button"; wait "${frames}"; return 1; }
    wait "${frames}"
    sleep 2
    shot history-cleared
    names > "${LOG}/history-names-after.txt"
    if grep -q 'N21 burst' "${LOG}/history-names-after.txt"; then
        echo "burst still listed after Clear All"
        grep 'N21 burst' "${LOG}/history-names-after.txt"
        return 1
    fi
    "${DEVVM}" key esc
}
check clear-all clear_all

# ---- Unity count badge ------------------------------------------------------
unity() {
    shot unity-before
    local before after
    before="$(pixels red "${LOG}/unity-before.png" $((HEIGHT - 160)))"
    session "gdbus emit --session --object-path /com/n21/test --signal com.canonical.Unity.LauncherEntry.Update 'application://${DISTRO_ID}-settings.desktop' \"{'count': <int64 7>, 'count-visible': <true>}\"" > /dev/null
    sleep 3
    shot unity-after
    after="$(pixels red "${LOG}/unity-after.png" $((HEIGHT - 160)))"
    echo "strongly red pixels in the dock's rows: before ${before}, after ${after}"
    ((after - before < 30))
}
check unity unity

# ---- Migration Assistant -----------------------------------------------------
migration() {
    [[ -n "${DEVVM_EXTRA_DISKS:-}" ]] || { echo "no fake systems (see ${LOG}/fake-system.log)"; return 1; }
    vm 'sudo tee /etc/polkit-1/rules.d/49-test-migration.rules >/dev/null' <<'RULES'
polkit.addRule(function(action, subject) {
    if (subject.user == "tester" && action.id.indexOf("org.freedesktop.udisks2.filesystem-mount") == 0) {
        return polkit.Result.YES;
    }
});
RULES
    vm 'sudo systemctl restart polkit'
    unit_start n21-migration "${DISTRO_ID}-migration"
    sleep 6
    local g="session python3 /tmp/ui-test/guest.py"
    ${g} enable || return 1
    ${g} press "'Look for Other Systems'" || return 1
    ${g} wait "'Choose a system'" 90 || { echo "no system found"; shot migration-none; return 1; }
    ${g} press "'Choose Ubuntu 24.04.1 LTS'" || return 1
    ${g} wait "'What do you want'" 90 || return 1
    sleep 2
    shot migration-options
    ${g} texts > "${LOG}/migration-texts.txt"
    local used
    used="$(vm 'for d in /media/tester/*; do findmnt -n -o TARGET "$d" >/dev/null 2>&1 && df -B1 --output=used "$d" | tail -n1; done' | sort -n | tail -n1 | tr -d ' ')"
    unit_stop n21-migration
    python3 -I - "${LOG}/migration-texts.txt" "${used:-0}" <<'PY'
import re, sys
units = {"B": 1, "kB": 1e3, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12, "KiB": 1024, "MiB": 1024**2, "GiB": 1024**3}
text = open(sys.argv[1], encoding="utf-8").read()
sizes = [(m.group(0), float(m.group(1).replace(",", ".")) * units[m.group(2)]) for m in re.finditer(r"(\d+(?:[.,]\d+)?)\s*(B|kB|KB|MB|GB|TB|KiB|MiB|GiB)\b", text)]
used = float(sys.argv[2])
total = sum(v for _, v in sizes)
print("sizes shown: %s" % [s for s, _ in sizes])
print("total shown %.0f bytes; used on the other system's disk %.0f bytes" % (total, used))
if not sizes:
    print("no size is shown on the page")
    sys.exit(1)
if used <= 0:
    print("could not read the used space of the mounted disk")
    sys.exit(1)
sys.exit(0 if total <= used else 1)
PY
}
check migration migration

# ---- a notification card opens its app --------------------------------------
active_class() { kwin "print(workspace.activeWindow ? workspace.activeWindow.resourceClass : 'none');" | tail -n1; }
notif_click() {
    vm "pkill -u ${ISOTEST_USER} -x dolphin; true" > /dev/null 2>&1
    sleep 2
    session "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify n21 0 dialog-information 'N21 click' 'Click to open Files' \"['default', 'Open']\" \"{'desktop-entry': <'org.kde.dolphin'>}\" 60000" > /dev/null
    sleep 3
    shot notif-card
    "${DEVVM}" pointer $((WIDTH - 200)) 110
    sleep 1
    "${DEVVM}" click
    local class="none" _
    for _ in $(seq 12); do
        sleep 1
        class="$(active_class)"
        [[ "${class}" == dolphin ]] && break
    done
    shot notif-clicked
    echo "active window class after the click: ${class}"
    [[ "${class}" == dolphin ]]
}
check notif-click notif_click
kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'dolphin') c.closeWindow();" > /dev/null
sleep 2

# ---- dragging a file out of Files into another window ------------------------
drag_drop() {
    unit_start n21-editor "${DISTRO_ID}-text-editor"
    unit_start n21-files-drag "dolphin /home/${ISOTEST_USER}/n21-scroll"
    sleep 12
    kwin "for (const c of workspace.stackingOrder) {
        if (c.resourceClass === 'dolphin') c.frameGeometry = {x: 900, y: 80, width: 900, height: 700};
        else if (c.resourceClass.indexOf('text') >= 0 || c.resourceClass.indexOf('editor') >= 0) c.frameGeometry = {x: 60, y: 80, width: 760, height: 560};
    }" > /dev/null
    sleep 2
    shot drag-before
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'dolphin') print(c.clientGeometry.x + ' ' + c.clientGeometry.y);" | tail -n1 > "${LOG}/drag-window-origin.txt"
    local gx gy item
    read -r gx gy < "${LOG}/drag-window-origin.txt"
    session "python3 -I /tmp/ui-test/extents.py '*'" > "${LOG}/drag-extents.txt" 2>&1
    item="$(awk -F'\t' '$2 == "file-1.txt" {print $3, $4, $5, $6; exit}' "${LOG}/drag-extents.txt")"
    [[ -n "${item}" ]] || { echo "file-1.txt not listed by Files"; return 1; }
    local ix iy iw ih
    read -r ix iy iw ih <<< "${item}"
    # Wayland clients may report their extents from the window's corner.
    if ((ix < gx)); then ix=$((ix + gx)); iy=$((iy + gy)); fi
    local sx=$((ix + iw / 2)) sy=$((iy + ih / 2))
    echo "file-1.txt at ${sx},${sy}; dropping in the editor at 440,360"
    "${DEVVM}" drag "${sx}" "${sy}" 440 360
    sleep 4
    shot drag-after
    # The editor opens what it receives: its own window must now name the file.
    session "python3 -I /tmp/ui-test/extents.py '*'" > "${LOG}/drag-names.txt" 2>&1
    # Files lists it once; a second place that names it is the editor.
    grep -c 'file-1.txt' "${LOG}/drag-names.txt" | awk '{exit !($1 >= 2)}'
}
check drag-drop drag_drop
kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === 'dolphin') c.closeWindow();" > /dev/null
unit_stop n21-editor
unit_stop n21-files-drag
sleep 2

# ---- the ScreenCast portal ----------------------------------------------------
screencast() {
    session "systemd-run --user --quiet --collect --unit=n21-screencast sh -c 'python3 -I /tmp/ui-test/screencast.py 80 > /tmp/n21-screencast.out 2>&1'" > /dev/null
    local _
    for _ in $(seq 30); do
        vm 'grep -q starting /tmp/n21-screencast.out 2>/dev/null' && break
        sleep 1
    done
    sleep 4
    shot screencast-picker
    "${DEVVM}" key ret
    for _ in $(seq 20); do
        vm 'grep -q "node=\|failed\|answered\|no stream" /tmp/n21-screencast.out' && break
        sleep 1
    done
    vm 'cat /tmp/n21-screencast.out' | tee "${LOG}/screencast.out"
    if ! grep -q '^node=' "${LOG}/screencast.out"; then
        # Enter may not have reached the picker: press its share button.
        press "Share" 10 > /dev/null 2>&1 || true
        sleep 4
        vm 'cat /tmp/n21-screencast.out' | tee "${LOG}/screencast.out"
    fi
    shot screencast-after
    unit_stop n21-screencast
    grep -q '^node=[0-9]' "${LOG}/screencast.out"
}
check screencast screencast

# ---- the whole run -------------------------------------------------------------
all_dumps() {
    vm "sudo coredumpctl list --no-legend --since '${T0}' 2>/dev/null" | tee "${LOG}/coredumps-all.txt"
    ! grep -q "${DISTRO_ID}-" "${LOG}/coredumps-all.txt"
}
check coredumps all_dumps
vm "sudo journalctl -b --no-pager -o short-iso 2>/dev/null | grep -i 'qml\\|binding loop\\|TypeError' | tail -n 200" > "${LOG}/journal-qml.txt" 2>&1 || true
finish
