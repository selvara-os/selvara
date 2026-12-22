#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 2.2, the ONE combined VM test. The base is a real installed
# Nightly 2.1 system (a reflink copy; the original is never written). The run
# updates it to 2.2 from Settings > Software Update like a person (a local
# copy of the update site, as tests/vm/test-n21.sh), and after the restart
# and the login it checks the 17 items, one area file each in tests/vm/n22/:
#
#   motion     3 GTK link contrast, 4 minimize animation (button, Meta+M,
#              dock), 5 Panorama open and close timing, 6 the font of the
#              dock label, the Settings sidebar and the Island titles
#   menus, corners, personal, files, lock, quicklook, widgets
#              the other items (each file lists its item numbers)
#
# Each area file defines <area>_checks (run once, dark; PASS/FAIL per check,
# the run goes on after a failure) and <area>_grid (run under dark and under
# light: screenshots of every changed component into log/grid). The run also
# opens every Settings page and Welcome and fails on any selvara-* core
# dump. Every check keeps its evidence in log/check-NAME.log.
#
# Usage (one VM slot):
#   N22_DIR=/path/scratch N22_SITE_STATE=/path/state N22_NEW=<version> \
#     build/scripts/vm-slot.sh tests/vm/test-n22.sh
#   N22_DIR         scratch folder (log/ and vm/ are made in it)
#   N22_SITE_STATE  the state folder of build/scripts/publish-updates.sh with
#                   release/site.tar.gz of the 2.2 site; or set
#                   UI_UPDATE_REPO_URL (an https address)
#   N22_NEW         the version of the 2.2 packages (checked after the update)
#   N22_BASE        folder with the Nightly 2.1 disk.qcow2 and efivars.fd
#                   (default out/n21/run/vm)
#   N22_AREAS       the areas to run, in order (default: all of them)
#   N22_MIG_DIR     where the fake systems of the Migration Assistant check are
#                   made (default out/n22/migration, built when missing)
#   N22_SKIP_UPDATE=1  start from a base that is already on 2.2 (debugging)
# Result: log/result.txt, log/grid/{dark,light}-sheet.png, exit 1 on a FAIL.
# shellcheck disable=SC2317,SC2016,SC2094,SC1090,SC2154
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

MAIN="${MAIN_ROOT}"
DIR="${N22_DIR:?N22_DIR: the scratch folder}"
NEW="${N22_NEW:?N22_NEW: the version the update brings}"
BASE_DIR="${N22_BASE:-${MAIN}/out/n21/run/vm}"
STATE="${N22_SITE_STATE:-}"
REPO_URL="${UI_UPDATE_REPO_URL:-}"
AREAS="${N22_AREAS:-motion files quicklook lock menus personal corners widgets}"
LOG="${DIR}/log"
GRID="${LOG}/grid"
HTTP_PORT=$((8660 + ${DEVVM_SLOT:-1}))
WIDTH="${DEVVM_RESOLUTION%x*}"
HEIGHT="${DEVVM_RESOLUTION#*x}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
UPD="${REPO_ROOT}/tests/vm/update"
MIGTEST="${REPO_ROOT}/tests/migration"
N22="${REPO_ROOT}/tests/vm/n22"
QMP="${DIR}/vm/qmp.sock"
BASE_PKG="${DISTRO_ID}-base"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
if [[ -z "${REPO_URL}" ]]; then
    [[ -r "${STATE}/release/site.tar.gz" ]] || die "no site.tar.gz in N22_SITE_STATE (${STATE})"
else
    [[ "${REPO_URL}" == https://* ]] || die "UI_UPDATE_REPO_URL must be an https address"
    [[ "${REPO_URL}" == */ ]] || REPO_URL+="/"
fi
for area in ${AREAS}; do bash -n "${N22}/${area}.sh" || die "${N22}/${area}.sh: syntax"; done
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}" "${GRID}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
START="$(date +%s)"
SCHEME=Dark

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
    python3 -I "${N22}/sheet.py" "${GRID}" > "${LOG}/grid-sheets.txt" 2>&1 || true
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

# The fake systems of the Migration Assistant check, as extra disks (this
# run's own copies; the VM writes to them).
MIG_DIR="${N22_MIG_DIR:-${MAIN}/out/n22/migration}"
if [[ " ${AREAS} " == *" files "* ]]; then
    if [[ ! -s "${MIG_DIR}/ubuntu.img" ]]; then
        install -d "${MIG_DIR}"
        python3 -I "${REPO_ROOT}/tests/migration/fake_system.py" "${MIG_DIR}" > "${LOG}/fake-system.log" 2>&1 || echo "fake systems not built" >> "${LOG}/fake-system.log"
    fi
    if [[ -s "${MIG_DIR}/ubuntu.img" ]]; then
        cp --reflink=auto "${MIG_DIR}/ubuntu.img" "${MIG_DIR}/fedora.img" "${DIR}/" && export DEVVM_EXTRA_DISKS="${DIR}/ubuntu.img ${DIR}/fedora.img"
    fi
fi

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 20
T0="$(vm "date '+%Y-%m-%d %H:%M:%S'")"
OLD="$(installed)"
echo "base version: ${OLD}" | tee "${LOG}/base-version.txt"
push_helpers
vm 'find ~/.cache -path "*qmlcache*" -type f -printf "%T@ %p\n" | sort -k2' > "${LOG}/caches-before.txt"
UPDATE_EPOCH="$(vm 'date +%s')"

if [[ "${N22_SKIP_UPDATE:-0}" != 1 ]]; then
    [[ "${OLD}" != "${NEW}" ]] || die "the base is already on ${NEW}"
    vm "sudo selvara-nightly enable >/dev/null; sudo sed -i 's#^URIs: .*#URIs: ${REPO_URL}#' /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources; grep -q '^Enabled' /etc/apt/sources.list.d/${DISTRO_ID}.sources || echo 'Enabled: no' | sudo tee -a /etc/apt/sources.list.d/${DISTRO_ID}.sources >/dev/null" > "${LOG}/sources.txt" 2>&1
    vm "sudo apt-get update -q" > "${LOG}/apt-update.txt" 2>&1 || true

    # ---- the update, from the screen ---------------------------------------
    unit_start n22-updates "${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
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
fi
vm "sudo coredumpctl list --no-legend 2>/dev/null" > "${LOG}/coredumps-before.txt" 2>&1 || true

# ---- every page and Welcome, caches --------------------------------------
mapfile -t PAGES < <(grep -o '"kcm_[A-Za-z_@]*"' "${REPO_ROOT}/packages/distro-settings/app/settingsbackend.cpp" | tr -d '"' | sed "s/@DISTRO_ID@/${DISTRO_ID}/" | awk '!seen[$0]++')
pages() {
    local n=0 bad=0 page unit
    echo "pages: ${#PAGES[@]}"
    for page in "${PAGES[@]}"; do
        n=$((n + 1))
        unit="n22-page-${n}"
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
    unit_start n22-welcome "${DISTRO_ID}-welcome"
    sleep 8
    shot welcome
    if session "systemctl --user is-active --quiet n22-welcome.service"; then echo "open welcome"; else echo "NOT-RUNNING welcome"; bad=$((bad + 1)); fi
    unit_stop n22-welcome
    local dumps
    dumps="$(vm "sudo coredumpctl list --no-legend --since '${T0}' 2>/dev/null | grep -c ${DISTRO_ID}- || true" | tail -n1)"
    echo "core dumps of ${DISTRO_ID}-* since the start: ${dumps}"
    [[ "${bad}" == 0 && "${dumps:-0}" == 0 ]]
}
check pages pages
vm 'find ~/.cache -path "*qmlcache*" -type f -printf "%T@ %p\n" | sort -k2' > "${LOG}/caches-after.txt"
caches_fresh() {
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

# ---- the areas -------------------------------------------------------------
# Shared by the area files.
# record NAME SECONDS: in the background, 60 frames a second
record_start() { "${DEVVM}" record "${LOG}/rec-$1" "$2" > "${LOG}/rec-$1.log" 2>&1 & RECORD_PID=$!; sleep 1.2; }
record_stop() { wait "${RECORD_PID}" 2>/dev/null || true; }
set_scheme() { # set_scheme Dark|Light
    SCHEME="$1"
    session "plasma-apply-colorscheme ${DISTRO_NAME}$1 >/dev/null 2>&1" || true
    sleep 4
}
# grid_shot AREA NAME: the screen as grid/<scheme>-AREA-NAME.png
grid_shot() { "${DEVVM}" screenshot "${GRID}/${SCHEME,,}-$1-$2.png" >/dev/null 2>&1 || true; }
# grid_crop AREA NAME X Y W H: the same, cut to a region
grid_crop() {
    grid_shot "$1" "$2"
    python3 -I - "${GRID}/${SCHEME,,}-$1-$2.png" "$3" "$4" "$5" "$6" <<'PY'
import sys
from PIL import Image
f, x, y, w, h = sys.argv[1], *map(int, sys.argv[2:6])
Image.open(f).crop((x, y, x + w, y + h)).save(f)
PY
}
. "${N22}/suite.sh"
for area in ${AREAS}; do . "${N22}/${area}.sh"; done

set_scheme Dark
for area in ${AREAS}; do
    echo "== ${area}: checks"
    "${area}_checks"
done
for scheme in Dark Light; do
    set_scheme "${scheme}"
    for area in ${AREAS}; do
        echo "== ${area}: grid ${scheme}"
        "${area}_grid"
    done
done
set_scheme Dark
# What ends the session (the login screen) comes last.
for area in ${AREAS}; do
    if declare -F "${area}_final" > /dev/null; then
        echo "== ${area}: final"
        "${area}_final"
    fi
done

# ---- the whole run -------------------------------------------------------------
all_dumps() {
    vm "sudo coredumpctl list --no-legend --since '${T0}' 2>/dev/null" | tee "${LOG}/coredumps-all.txt"
    ! grep -q "${DISTRO_ID}-" "${LOG}/coredumps-all.txt"
}
check coredumps all_dumps
vm "sudo journalctl -b --no-pager -o short-iso 2>/dev/null | grep -i 'qml\\|binding loop\\|TypeError' | tail -n 200" > "${LOG}/journal-qml.txt" 2>&1 || true
finish
