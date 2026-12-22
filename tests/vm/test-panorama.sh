#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Panorama (ADR-0417 item 1) arriving as an update, on a copy of an
# installed system: every case boots a qcow2 overlay of the preserved disk
# (UEFI with Secure Boot, 4 GB), so the disk itself is never written.
#
#   update  the nightly set installed with apt (the state of the ISO), then
#           the new selvara-base, selvara-settings and selvara-panorama
#           offered in a local repository and installed by PackageKit
#           (pkcon update), as Software Update does: selvara-panorama comes
#           in as a new dependency of selvara-base. After a restart: the
#           effect is loaded and KWin's overview is not, Meta+W opens and
#           closes Panorama, "+" in the desktop strip adds a desktop and the
#           remove button takes it away, nothing crashed and KWin reported
#           no error from Panorama
#   broken  the same system with Panorama turned off: the Meta+W check fails
#
# Usage: flock out/.vm.lock tests/vm/test-panorama.sh CASE...
#   PANORAMA_DISK      the preserved disk (its efivars.fd next to it)
#   PANORAMA_BASELINE  directory of the nightly set (out/packages of the
#                      checkout that built the ISO); only packages the
#                      system already has are installed from it
#   PANORAMA_DEBS      the update: the .deb files of selvara-base,
#                      selvara-settings and selvara-panorama
#   PANORAMA_KEEP=1    keeps the overlay of a passed case
# Logs and screenshots go to out/test/panorama/<case>/.
# shellcheck disable=SC2317
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DISK="${PANORAMA_DISK:?the preserved disk of an installed system}"
BASELINE="${PANORAMA_BASELINE:?the directory of the nightly set}"
read -r -a UPDATE <<<"${PANORAMA_DEBS:?the .deb files of the update}"
VARS_SOURCE="$(dirname "${DISK}")/efivars.fd"
STATE="${DEV_STATE_DIR}/iso-test"
SSH_KEY="${STATE}/id_ed25519"
USER_NAME="${ISOTEST_USER:-tester}"
PORT="${PANORAMA_SSH_PORT:-2235}"
CODE="${OUT_DIR}/cache/ovmf/OVMF_CODE_4M.secboot.fd"
ROOT_DIR="${OUT_DIR}/test/panorama"
EFFECT="${DISTRO_ID}_panorama"
WIDTH=1280
HEIGHT=800
[[ -r "${DISK}" && -r "${VARS_SOURCE}" ]] || die "no disk or efivars.fd at ${DISK}"
[[ -r "${SSH_KEY}" ]] || die "no SSH key in ${STATE}"
for deb in "${UPDATE[@]}"; do
    [[ -r "${deb}" ]] || die "no package ${deb}"
done
if [[ ! -r "${CODE}" ]]; then
    "${REPO_ROOT}/tests/vm/ovmf.sh"
fi

WORK=""
PIDFILE=""

vm() {
    timeout 600 ssh -i "${SSH_KEY}" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile="${WORK}/known_hosts" -o LogLevel=ERROR -o ConnectTimeout=5 \
        -p "${PORT}" "${USER_NAME}@127.0.0.1" "$@"
}

# A command in the user's graphical session (its bus and its display).
session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"
}

qmp() {
    python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${WORK}/qmp.sock" "$@"
}

running() {
    [[ -n "${PIDFILE}" && -s "${PIDFILE}" ]] && kill -0 "$(cat "${PIDFILE}")" 2>/dev/null
}

boot() {
    local waited=0
    running && die "a VM of this test is already running"
    ss -ltn | grep -q "127.0.0.1:${PORT} " && die "port ${PORT} is in use"
    rm -f "${PIDFILE}"
    # QEMU option values are comma-separated on purpose.
    # shellcheck disable=SC2054
    qemu-system-x86_64 -name "${DISTRO_ID}-panoramatest" \
        -machine q35,accel=kvm,smm=on -cpu host -smp 2 -m 4096 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=${CODE}" \
        -drive "if=pflash,format=raw,unit=1,file=${WORK}/efivars.fd" \
        -drive "if=none,id=disk0,format=qcow2,discard=unmap,file=${WORK}/disk.qcow2" \
        -device virtio-blk-pci,drive=disk0,bootindex=1 \
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${PORT}-:22" \
        -device virtio-net-pci,netdev=net0 -device virtio-rng-pci \
        -device qemu-xhci -device usb-tablet -device usb-mouse \
        -device "VGA,edid=on,xres=${WIDTH},yres=${HEIGHT}" -display none \
        -qmp "unix:${WORK}/qmp.sock,server=on,wait=off" \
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
}
trap cleanup EXIT INT TERM

enable_autologin() {
    local desktop
    desktop="$(vm "ls /usr/share/wayland-sessions/ | grep -x '${DISTRO_ID}.desktop' || ls /usr/share/wayland-sessions/ | head -n 1")"
    vm "printf '[Autologin]\nUser=${USER_NAME}\nSession=${desktop}\n' | sudo tee /etc/sddm.conf.d/zz-panoramatest-autologin.conf >/dev/null"
}

# The nightly set, for the packages the system has: the state of the ISO.
install_baseline() {
    local deb name remote=()
    vm "rm -rf /tmp/panorama-baseline && mkdir /tmp/panorama-baseline"
    for deb in "${BASELINE}"/*/*.deb; do
        [[ "${deb}" == *-dbgsym_* ]] && continue
        name="${deb##*/}"
        name="${name%%_*}"
        vm "dpkg-query -W -f='\${db:Status-Status}' ${name} 2>/dev/null | grep -qx installed" || continue
        remote+=("/tmp/panorama-baseline/${deb##*/}")
        vm "cat > ${remote[-1]}" < "${deb}"
    done
    (( ${#remote[@]} > 0 )) || { echo "no package of the nightly set is installed"; return 1; }
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends --allow-downgrades ${remote[*]}" \
        > "${WORK}/baseline-apt.log" 2>&1 || { tail -30 "${WORK}/baseline-apt.log"; return 1; }
    vm "dpkg-query -W '${DISTRO_ID}-*'" > "${WORK}/versions-baseline.txt"
    ! vm "dpkg-query -W -f='\${db:Status-Status}' ${DISTRO_ID}-panorama 2>/dev/null | grep -qx installed" \
        || { echo "Panorama is already installed before the update"; return 1; }
}

# The update in a local repository, installed by PackageKit. Only that
# repository is offered while PackageKit runs, so the update is exactly
# these packages; Panorama's own dependencies are already on the system.
update_with_packagekit() {
    local deb
    rm -rf "${WORK}/repo" && mkdir -p "${WORK}/repo"
    for deb in "${UPDATE[@]}"; do
        cp "${deb}" "${WORK}/repo/"
    done
    podman run --rm -v "${WORK}/repo:/repo:Z" -w /repo "${DISTRO_ID}-build:trixie" \
        sh -c 'apt-ftparchive packages . > Packages && apt-ftparchive release . > Release' >/dev/null
    vm "rm -rf /tmp/panorama-repo && mkdir /tmp/panorama-repo"
    for deb in "${WORK}"/repo/*; do
        vm "cat > /tmp/panorama-repo/${deb##*/}" < "${deb}"
    done
    vm "set -e
        sudo rm -rf /srv/panorama-repo && sudo mv /tmp/panorama-repo /srv/panorama-repo
        for dep in dbus-bin kwin-wayland qml6-module-qtquick-effects qml6-module-org-kde-kirigami; do
            dpkg-query -W -f='\${db:Status-Status}' \$dep | grep -qx installed || { echo \"missing \$dep\"; exit 1; }
        done
        sudo mkdir -p /etc/apt/panoramatest-held
        sudo find /etc/apt/sources.list.d -maxdepth 1 -type f -exec mv -t /etc/apt/panoramatest-held {} +
        if [ -f /etc/apt/sources.list ]; then sudo mv /etc/apt/sources.list /etc/apt/panoramatest-held/; fi
        printf 'Types: deb\nURIs: file:/srv/panorama-repo\nSuites: ./\nTrusted: yes\n' | sudo tee /etc/apt/sources.list.d/panorama-test.sources >/dev/null
        sudo pkcon -p refresh force
        pkcon -p get-updates
        sudo pkcon -p -y update
        sudo rm /etc/apt/sources.list.d/panorama-test.sources
        sudo find /etc/apt/panoramatest-held -maxdepth 1 -type f -name '*.sources' -exec mv -t /etc/apt/sources.list.d {} +
        sudo find /etc/apt/panoramatest-held -maxdepth 1 -type f -name '*.list' ! -name sources.list -exec mv -t /etc/apt/sources.list.d {} +
        if [ -f /etc/apt/panoramatest-held/sources.list ]; then sudo mv /etc/apt/panoramatest-held/sources.list /etc/apt/; fi" \
        > "${WORK}/pkcon.log" 2>&1 || { tail -40 "${WORK}/pkcon.log"; return 1; }
    vm "dpkg-query -W '${DISTRO_ID}-*'" > "${WORK}/versions-updated.txt"
    check_updated
}

# Every package of the update that the system had is installed at its
# new version, and Panorama came in with it.
check_updated() {
    local deb name version
    for deb in "${UPDATE[@]}"; do
        name="${deb##*/}"
        version="${name#*_}"
        version="${version%_*}"
        name="${name%%_*}"
        if [[ "${name}" != "${DISTRO_ID}-panorama" ]] && ! grep -q "^${name}	" "${WORK}/versions-baseline.txt"; then
            continue
        fi
        grep -qxF "${name}	${version}" "${WORK}/versions-updated.txt" \
            || { echo "${name} ${version} is not installed after the update"; return 1; }
    done
}

wait_session() {
    local waited=0
    until session "systemctl --user is-active --quiet plasma-kwin_wayland.service ${DISTRO_ID}-shell.service" 2>/dev/null; do
        sleep 5
        waited=$((waited + 5))
        (( waited < 240 )) || { echo "the session did not start"; return 1; }
    done
    sleep 15
}

effects_property() {
    session "busctl --user get-property org.kde.KWin /Effects org.kde.kwin.Effects $1"
}

desktop_count() {
    session "busctl --user get-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager count" | awk '{print $2}'
}

shot() {
    qmp screendump "{\"filename\": \"${WORK}/$1.png\", \"format\": \"png\"}" >/dev/null
}

key() {
    local part keys=() parts=()
    IFS=- read -r -a parts <<<"$1"
    for part in "${parts[@]}"; do
        keys+=("{\"type\": \"qcode\", \"data\": \"${part}\"}")
    done
    qmp send-key "{\"keys\": [$(IFS=,; printf '%s' "${keys[*]}")]}" >/dev/null
}

pointer() {
    qmp input-send-event "{\"events\": [{\"type\": \"abs\", \"data\": {\"axis\": \"x\", \"value\": $(($1 * 32767 / WIDTH))}}, {\"type\": \"abs\", \"data\": {\"axis\": \"y\", \"value\": $(($2 * 32767 / HEIGHT))}}]}" >/dev/null
}

click() {
    pointer "$1" "$2"
    sleep 0.3
    qmp input-send-event '{"events": [{"type": "btn", "data": {"down": true, "button": "left"}}]}' >/dev/null
    sleep 0.1
    qmp input-send-event '{"events": [{"type": "btn", "data": {"down": false, "button": "left"}}]}' >/dev/null
}

# The effect is loaded and KWin's overview, which it replaces, is not.
check_loaded() {
    effects_property loadedEffects | tee "${WORK}/loaded-effects.txt" | grep -q "\"${EFFECT}\"" \
        || { echo "${EFFECT} is not loaded"; return 1; }
    ! grep -q '"overview"' "${WORK}/loaded-effects.txt" || { echo "KWin's overview is still loaded"; return 1; }
}

# Meta+W opens Panorama (the effect is active and the screen changed) and
# closes it again.
check_meta_w() {
    pointer 640 400
    sleep 1
    shot desktop
    key meta_l-w
    sleep 2
    shot open
    effects_property activeEffects | tee "${WORK}/active-open.txt" | grep -q "\"${EFFECT}\"" \
        || { echo "Meta+W did not open Panorama"; return 1; }
    cmp -s "${WORK}/desktop.png" "${WORK}/open.png" && { echo "the screen did not change"; return 1; }
    key meta_l-w
    sleep 2
    shot closed
    ! effects_property activeEffects | grep -q "\"${EFFECT}\"" || { echo "Meta+W did not close Panorama"; return 1; }
}

# The strip's places (DesktopStrip.qml): pictures 72 px high in the
# screen's proportions, 16 px apart, the "+" 54 px wide after them, the row
# centred, its top 48 px from the top of the screen: under the top bar, which
# stays on screen (PanoramaScreen.qml, stripTop, with the bar attached or no
# bar at the top). STRIP_Y is the middle of a picture, STRIP_REMOVE_Y the
# remove button on its corner.
STRIP_Y=84
STRIP_REMOVE_Y=52
strip_left() {
    local count="$1"
    echo $(( (WIDTH - (count * (115 + 16) + 54)) / 2 ))
}

check_strip() {
    local before after left
    before="$(desktop_count)"
    key meta_l-w
    sleep 2
    left="$(strip_left "${before}")"
    click $(( left + before * 131 + 27 )) "${STRIP_Y}"
    sleep 2
    after="$(desktop_count)"
    shot added
    [[ "${after}" == $((before + 1)) ]] || { echo "\"+\" did not add a desktop (${before} -> ${after})"; key esc; return 1; }
    # Hover the new desktop, then press the remove button on its corner.
    left="$(strip_left "${after}")"
    pointer $(( left + before * 131 + 57 )) "${STRIP_Y}"
    sleep 1
    shot hover
    click $(( left + before * 131 + 2 )) "${STRIP_REMOVE_Y}"
    sleep 2
    shot removed
    after="$(desktop_count)"
    key esc
    sleep 1
    [[ "${after}" == "${before}" ]] || { echo "the remove button did not remove the desktop (${after} desktops)"; return 1; }
}

# Nothing crashed, and KWin reported no error from Panorama's QML.
check_journal() {
    session "journalctl --user -b --no-pager -o cat" > "${WORK}/journal-user.txt"
    vm "sudo coredumpctl --no-pager list 2>&1 || true" > "${WORK}/coredumps.txt"
    if grep -E "kwin_wayland|plasmashell|${DISTRO_ID}-shell" "${WORK}/coredumps.txt" | grep -v '^No coredumps'; then
        echo "a crash is recorded"
        return 1
    fi
    if grep -E "kwin/effects/${EFFECT}/|org/${DISTRO_ID}/panorama" "${WORK}/journal-user.txt"; then
        echo "KWin reported errors from Panorama"
        return 1
    fi
}

prepare() {
    WORK="${ROOT_DIR}/$1"
    PIDFILE="${WORK}/qemu.pid"
    rm -rf "${WORK}" && mkdir -p "${WORK}"
    qemu-img create -q -f qcow2 -F qcow2 -b "${DISK}" "${WORK}/disk.qcow2"
    cp "${VARS_SOURCE}" "${WORK}/efivars.fd"
}

finish() {
    shutdown_vm
    if [[ "${PANORAMA_KEEP:-0}" != 1 ]]; then
        rm -f "${WORK}/disk.qcow2"
    fi
}

updated_system() {
    boot
    enable_autologin
    install_baseline
    update_with_packagekit
    shutdown_vm
    boot
    wait_session
}

case_update() {
    prepare update || return 1
    updated_system || return 1
    check_loaded || return 1
    check_meta_w || return 1
    check_strip || return 1
    check_journal || return 1
    finish
}

# A check is trusted only once it has failed: with Panorama turned off,
# Meta+W must not report it open.
case_broken() {
    prepare broken
    updated_system
    session "kwriteconfig6 --file kwinrc --group Plugins --key ${EFFECT}Enabled false"
    session "busctl --user call org.kde.KWin /Effects org.kde.kwin.Effects unloadEffect s ${EFFECT}"
    sleep 2
    if check_meta_w; then
        echo "check_meta_w passed with Panorama turned off"
        finish
        return 1
    fi
    echo "check_meta_w failed as it must with Panorama turned off"
    finish
}

# --- the full set: every package of the nightly installed with apt ----------

# PANORAMA_FULL_DEBS: all .deb files of the nightly, Panorama's included.
install_full() {
    local deb remote=()
    [[ -n "${PANORAMA_FULL_DEBS:-}" ]] || { echo "PANORAMA_FULL_DEBS is empty"; return 1; }
    vm "rm -rf /tmp/panorama-full && mkdir /tmp/panorama-full"
    for deb in ${PANORAMA_FULL_DEBS}; do
        remote+=("/tmp/panorama-full/${deb##*/}")
        vm "cat > ${remote[-1]}" < "${deb}"
    done
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --allow-downgrades ${remote[*]}" \
        > "${WORK}/full-apt.log" 2>&1 || { tail -30 "${WORK}/full-apt.log"; return 1; }
    vm "dpkg-query -W '${DISTRO_ID}-*'" > "${WORK}/versions-full.txt"
    grep -q "^${DISTRO_ID}-panorama	" "${WORK}/versions-full.txt" || { echo "Panorama is not installed"; return 1; }
}

full_system() {
    boot
    enable_autologin
    install_full
    shutdown_vm
    boot
    wait_session
}

# KWin's script engine prints one line per window: caption and the
# numbers of its desktops, under a marker, into the journal.
windows_report() {
    local mark="PANW${RANDOM}${RANDOM}"
    vm "cat > /tmp/panw.js" <<SCRIPT
workspace.windowList().forEach(w => { if (w.normalWindow) print("${mark}|" + w.caption + "|" + w.desktops.map(d => d.x11DesktopNumber).join(",")); });
SCRIPT
    session "id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/panw.js ${mark} | awk '{print \$2}')
        busctl --user call org.kde.KWin /Scripting/Script\${id} org.kde.kwin.Script run >/dev/null
        sleep 1
        journalctl --user -b --no-pager -o cat | grep -F '${mark}' | sed 's/^js: //' || true
        busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s ${mark} >/dev/null || true" \
        | sed "s/^${mark}|//"
}

# The desktops, in order, by id.
desktop_ids() {
    session "busctl --user get-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager desktops"
}

ensure_desktops() {
    local want="$1"
    while (( $(desktop_count) < want )); do
        session "busctl --user call org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager createDesktop us $(desktop_count) Test" >/dev/null
        sleep 1
    done
}

# One window of ours, alone, on the first desktop.
one_window() {
    local first
    first="$(desktop_ids | awk '{print $4}' | tr -d '"')"
    session "busctl --user set-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager current s ${first}"
    sleep 1
    session "pkill -x ${DISTRO_ID}-welcome || true; nohup alacritty --title panwtest >/dev/null 2>&1 &"
    sleep 6
    windows_report > "${WORK}/windows-start.txt"
    grep -q "^panwtest|1$" "${WORK}/windows-start.txt" || { echo "the test window is not on desktop 1"; cat "${WORK}/windows-start.txt"; return 1; }
    [[ "$(grep -c . "${WORK}/windows-start.txt")" == 1 ]] || { echo "other windows are open"; cat "${WORK}/windows-start.txt"; return 1; }
}

drag() {
    local steps=12 i
    pointer "$1" "$2"
    sleep 0.3
    qmp input-send-event '{"events": [{"type": "btn", "data": {"down": true, "button": "left"}}]}' >/dev/null
    for ((i = 1; i <= steps; i++)); do
        pointer $(($1 + ($3 - $1) * i / steps)) $(($2 + ($4 - $2) * i / steps))
        sleep 0.1
    done
    sleep 0.5
    qmp input-send-event '{"events": [{"type": "btn", "data": {"down": false, "button": "left"}}]}' >/dev/null
    sleep 2
}

# The launcher entry runs what its Exec line says; it opens and closes.
check_launcher() {
    local exec
    exec="$(vm "sed -n 's/^Exec=//p' /usr/share/applications/${DISTRO_ID}-panorama.desktop")"
    [[ -n "${exec}" ]] || { echo "no launcher entry"; return 1; }
    session "${exec}"
    sleep 2
    shot launcher-open
    effects_property activeEffects | grep -q "\"${EFFECT}\"" || { echo "the launcher entry did not open Panorama"; return 1; }
    session "${exec}"
    sleep 2
    shot launcher-closed
    ! effects_property activeEffects | grep -q "\"${EFFECT}\"" || { echo "the launcher entry did not close Panorama"; return 1; }
}

# Dragging a desktop's picture one place right reorders the desktops.
check_reorder() {
    local count left before after
    ensure_desktops 3
    count="$(desktop_count)"
    before="$(desktop_ids)"
    key meta_l-w
    sleep 2
    left="$(strip_left "${count}")"
    drag $((left + 57)) "${STRIP_Y}" $((left + 131 + 57)) "${STRIP_Y}"
    shot reordered
    key esc
    sleep 1
    after="$(desktop_ids)"
    [[ "${before}" != "${after}" ]] || { echo "dragging a desktop picture did not reorder the desktops"; return 1; }
}

# A window dropped on the second desktop's picture moves there.
check_drop() {
    local count left
    ensure_desktops 2
    count="$(desktop_count)"
    one_window || return 1
    key meta_l-w
    sleep 2
    shot drop-before
    left="$(strip_left "${count}")"
    drag 640 450 $((left + 131 + 57)) "${STRIP_Y}"
    shot drop-after
    windows_report > "${WORK}/windows-drop.txt"
    key esc
    sleep 1
    grep -q "^panwtest|2$" "${WORK}/windows-drop.txt" || { echo "the window did not move to desktop 2"; cat "${WORK}/windows-drop.txt"; return 1; }
}

# With animations off the overview is complete at once: of the pictures
# taken one after the other from the key to the end, none shows it half
# open (neither the desktop nor the finished overview). The VM takes some
# time from the key to the first frame, so the check is on what is shown,
# not on a time. With animations on, the check must fail.
check_minimal() {
    local level="$1" i partial
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key AnimationLevel ${level}"
    sleep 2
    pointer 640 400
    sleep 1
    shot frame-base
    key meta_l-w
    for i in $(seq 1 16); do
        shot "frame-${i}"
    done
    sleep 2
    shot frame-final
    effects_property activeEffects | grep -q "\"${EFFECT}\"" || { echo "Panorama did not open (${level})"; key meta_l-w; return 1; }
    key meta_l-w
    sleep 2
    partial="$(python3 -I - "${WORK}" <<'PY'
import sys
from PIL import Image, ImageChops
w = sys.argv[1]
def load(n):
    return Image.open(f"{w}/{n}.png").convert("RGB")
def apart(a, b):
    d = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 20 else 0)
    return d.histogram()[255]
base, final = load("frame-base"), load("frame-final")
count = 0
for i in range(1, 17):
    f = load(f"frame-{i}")
    if apart(f, final) > 8000 and apart(f, base) > 8000:
        count += 1
print(count)
PY
)"
    echo "frames between the desktop and the overview (${level}): ${partial}" | tee -a "${WORK}/minimal.txt"
    [[ "${partial}" == 0 ]] || { echo "the overview was still moving (${level})"; return 1; }
}

# The top left corner opens Panorama (the default hot corner, F4) and
# Meta+W closes it. The pointer moves with a mouse (relative events, as a
# hand does): KWin's screen edges answer a push into the corner, which a
# tablet's jump to (0, 0) is not. One push, then a second event after the
# edge's delay.
mouse() {
    qmp input-send-event "{\"events\": [{\"type\": \"rel\", \"data\": {\"axis\": \"x\", \"value\": $1}}, {\"type\": \"rel\", \"data\": {\"axis\": \"y\", \"value\": $1}}]}" >/dev/null
}

check_corner() {
    pointer 100 100
    sleep 1
    mouse -300
    sleep 0.2
    mouse -5
    sleep 2
    shot corner-open
    effects_property activeEffects | grep -q "\"${EFFECT}\"" || { echo "the top left corner did not open Panorama"; return 1; }
    key meta_l-w
    sleep 2
    ! effects_property activeEffects | grep -q "\"${EFFECT}\"" || { echo "Meta+W did not close Panorama after the corner"; return 1; }
    # Another corner chosen in Settings (here with KWin's value 3, bottom
    # right, and the effect loaded again as Settings does) moves it there.
    session "kwriteconfig6 --file kwinrc --group Effect-${DISTRO_ID}_panorama --key BorderActivate 3
        busctl --user call org.kde.KWin /Effects org.kde.kwin.Effects unloadEffect s ${EFFECT} >/dev/null
        busctl --user call org.kde.KWin /Effects org.kde.kwin.Effects loadEffect s ${EFFECT} >/dev/null"
    sleep 3
    pointer 100 100
    sleep 1
    mouse -300
    sleep 0.2
    mouse -5
    sleep 2
    ! effects_property activeEffects | grep -q "\"${EFFECT}\"" || { echo "the top left corner opened Panorama after another corner was chosen"; return 1; }
    pointer 1000 700
    sleep 1
    mouse 400
    sleep 0.2
    mouse 5
    sleep 2
    shot corner-bottom-right
    effects_property activeEffects | grep -q "\"${EFFECT}\"" || { echo "the bottom right corner did not open Panorama"; return 1; }
    key meta_l-w
    sleep 2
    session "kwriteconfig6 --file kwinrc --group Effect-${DISTRO_ID}_panorama --key BorderActivate --delete
        busctl --user call org.kde.KWin /Effects org.kde.kwin.Effects unloadEffect s ${EFFECT} >/dev/null
        busctl --user call org.kde.KWin /Effects org.kde.kwin.Effects loadEffect s ${EFFECT} >/dev/null"
    sleep 3
    pointer 640 400
    sleep 1
}

check_hang() {
    session "journalctl --user -b --no-pager -o cat" > "${WORK}/journal-user.txt"
    vm "sudo journalctl -b --no-pager -o cat" > "${WORK}/journal-system.txt"
    if grep -hi "main thread was hanging" "${WORK}/journal-user.txt" "${WORK}/journal-system.txt"; then
        echo "KWin reported a hanging main thread"
        return 1
    fi
}

case_full() {
    prepare full || return 1
    full_system || return 1
    check_loaded || return 1
    check_meta_w || return 1
    check_launcher || return 1
    check_strip || return 1
    check_reorder || return 1
    check_drop || return 1
    check_corner || return 1
    check_minimal Minimal || return 1
    check_hang || return 1
    check_journal || return 1
    finish
}

# A check is trusted only once it has failed: with animations on, the
# Minimal check must fail.
case_hold() {
    prepare hold
    full_system || return 1
    # Scripts dropped in PANORAMA_CMDS run in this shell, so the checks
    # above can be run again, or redefined, without booting again.
    local cmd
    until [[ -e "${PANORAMA_RELEASE:?}" ]]; do
        for cmd in "${PANORAMA_CMDS:-/nonexistent}"/*.sh; do
            [[ -e "${cmd}" ]] || continue
            mv "${cmd}" "${cmd}.run"
            # shellcheck disable=SC1090
            ( . "${cmd}.run" ) > "${cmd}.out" 2>&1 || echo "exit status $?" >> "${cmd}.out"
            touch "${cmd}.done"
        done
        sleep 3
    done
    finish
}

case_fullbroken() {
    prepare fullbroken
    full_system || return 1
    if check_minimal Full; then
        echo "check_minimal passed with animations on"
        finish
        return 1
    fi
    echo "check_minimal failed as it must with animations on"
    finish
}

result=0
for name in "$@"; do
    declare -F "case_${name}" >/dev/null || die "no case ${name}"
    echo "== ${name}"
    if "case_${name}"; then
        echo "PASS ${name}"
    else
        echo "FAIL ${name}"
        result=1
        shutdown_vm
    fi
done
exit "${result}"
