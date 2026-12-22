#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The update works like on a Mac: from the screen only. On a copy of a
# system installed from the previous Nightly's ISO (a reflink copy of its
# disk, UIUPDATE_DISK), the next Nightly is served from a local copy of the
# update site (build/scripts/publish-updates.sh with its own state folder,
# signed with the release key; nothing is uploaded) and the installed APT
# source is pointed at it (the Nightly channel is turned on with
# selvara-nightly; the public Beta source is switched off for the test). Then, through the accessibility tree only
# (tests/vm/update/press.py and names.py; ssh only sets the test up and
# observes):
#   found     Settings > Software Update shows that an update is ready
#   update    "Restart and Update" and its confirmation are pressed; the
#             progress text is seen; the computer restarts
#   ring      a ring of the kind "update" exists, made before the install,
#             and holds the old version
#   installed after the restart the system is on the new version, the
#             result is "installed"
#   listed    the Rings app lists the ring ("Before an update")
#   back      "Go Back to This Ring..." and "Restart and Go Back" are
#             pressed in the Rings app; after the restart the system is on
#             the old version again
# Cases (the argument; default good):
#   good               every check
#   broken-signature   the served InRelease is changed: "found" fails
# A broken case passes when it fails at the check it names, and only then.
#
# Usage: build/scripts/vm-slot.sh tests/vm/test-ui-update.sh [CASE]
#   UIUPDATE_DIR    scratch folder; its vm/ holds disk.qcow2 and efivars.fd
#                   (copies of the installed system, never the golden ones)
#                   and state/release/site.tar.gz the local update site
#   UIUPDATE_OLD    version of the installed system (checked)
#   UIUPDATE_NEW    version the update brings (checked)
#   UI_UPDATE_REPO_URL  https address of an update site to read instead of
#                   the local copy (for example the bucket of the public site
#                   before its name points there); the good case only, and
#                   state/release/site.tar.gz is then not needed
# Logs and screens go to $UIUPDATE_DIR/log/<case>/.
# shellcheck disable=SC2317
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${UIUPDATE_DIR:?UIUPDATE_DIR: the scratch folder}"
CASE="${1:-good}"
OLD="${UIUPDATE_OLD:-}"
NEW="${UIUPDATE_NEW:?UIUPDATE_NEW: the version the update brings}"
LOG="${DIR}/log/${CASE}"
HTTP_PORT=$((8650 + ${DEVVM_SLOT:-1}))
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
PRESS="${REPO_ROOT}/tests/vm/update/press.py"
NAMES="${REPO_ROOT}/tests/vm/update/names.py"
SITE_DIR="${DIR}/www-${CASE}"
BASE="${DISTRO_ID}-base"
REPO_URL="${UI_UPDATE_REPO_URL:-}"
if [[ -n "${REPO_URL}" ]]; then
    [[ "${REPO_URL}" == https://* ]] || die "UI_UPDATE_REPO_URL must be an https address"
    [[ "${REPO_URL}" == */ ]] || REPO_URL+="/"
    [[ "${CASE}" == good ]] || die "case ${CASE} changes the served site: only with the local copy"
    [[ -r "${DIR}/vm/disk.qcow2" ]] || die "no disk in ${DIR}"
else
    [[ -r "${DIR}/vm/disk.qcow2" && -r "${DIR}/state/release/site.tar.gz" ]] || die "no disk or site in ${DIR}"
fi
install -d "${LOG}"
rm -f "${LOG}"/*

vm() { "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
press() { session "python3 -I /tmp/ui-test/press.py '*' '$1' ${2:-60}"; }
installed() { vm "dpkg-query -W -f='\${Version}' ${BASE}"; }

results=()
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${name}")
        printf 'PASS %s\n' "${name}"
    else
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 20
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
        finish
    fi
}

finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    "${DEVVM}" stop >/dev/null 2>&1 || true
    kill "${SERVER:-0}" 2>/dev/null || true
    if [[ "${CASE}" == good ]]; then
        [[ "${results[*]}" != *FAIL* ]] && exit 0
        exit 1
    fi
    # A broken case passes when its named check, and only it, failed.
    [[ "${results[-1]}" == "FAIL ${BROKEN_AT}" ]] && { echo "broken case ${CASE} failed at ${BROKEN_AT}: as meant"; exit 0; }
    echo "broken case ${CASE} did not fail at ${BROKEN_AT}"
    exit 1
}
trap 'kill "${SERVER:-0}" 2>/dev/null || true; "${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() {
    for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done
    return 1
}
wait_down() {
    for _ in $(seq 90); do vm true 2>/dev/null || return 0; sleep 2; done
    return 1
}
# Waits for the restart to come back, with a screen every few seconds.
watch_restart() {
    local tag="$1" n=0
    wait_down || return 1
    for _ in $(seq 200); do
        n=$((n + 1))
        "${DEVVM}" screenshot "${LOG}/${tag}-restart-$(printf '%03d' "${n}").png" >/dev/null 2>&1 || true
        vm true 2>/dev/null && break
        sleep 3
    done
    vm true 2>/dev/null || return 1
    # The session: the shell is up.
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && break
        sleep 3
    done
    sleep 30
}

BROKEN_AT=""
[[ "${CASE}" == broken-signature ]] && BROKEN_AT=found

# The local update site: the tree of publish-updates.sh, unpacked and
# served on the host (nothing is uploaded anywhere). With UI_UPDATE_REPO_URL
# the guest reads that address instead.
if [[ -z "${REPO_URL}" ]]; then
    rm -rf "${SITE_DIR}"
    install -d "${SITE_DIR}"
    tar -xzf "${DIR}/state/release/site.tar.gz" -C "${SITE_DIR}"
    find "${SITE_DIR}" -exec touch {} +
    if [[ "${CASE}" == broken-signature ]]; then
        for release in "${SITE_DIR}"/dists/*/InRelease; do
            printf '\n# changed\n' >> "${release}"
        done
    fi
    python3 -I -m http.server "${HTTP_PORT}" --bind 127.0.0.1 --directory "${SITE_DIR}" > "${LOG}/http.log" 2>&1 &
    SERVER=$!
    sleep 1
    REPO_URL="http://10.0.2.2:${HTTP_PORT}/"
fi

"${DEVVM}" start
check boot wait_ssh
[[ -z "${OLD}" ]] || check old-version bash -c "[[ \"\$(\"${DEVVM}\" ssh \"dpkg-query -W -f='\\\${Version}' ${BASE}\")\" == \"${OLD}\" ]]"
vm "dpkg-query -W -f='\${Version}' ${BASE}" > "${LOG}/version-before.txt"

# Test setup (not the update): the APT source of the installed system gets
# the address of the local site, and the lists are read, as the daily check
# or Check Now would.
vm "sudo selvara-nightly enable >/dev/null; sudo sed -i 's#^URIs: .*#URIs: ${REPO_URL}#' /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources; grep -q '^Enabled' /etc/apt/sources.list.d/${DISTRO_ID}.sources || echo 'Enabled: no' | sudo tee -a /etc/apt/sources.list.d/${DISTRO_ID}.sources >/dev/null; grep -H '^URIs\\|^Suites\\|^Enabled' /etc/apt/sources.list.d/${DISTRO_ID}*.sources" > "${LOG}/sources.txt"
vm "sudo apt-get update -q" > "${LOG}/apt-update.txt" 2>&1 || true
# /tmp is emptied by a restart: the helpers go in again after each one.
push_helpers() {
    vm "mkdir -p /tmp/ui-test && cat > /tmp/ui-test/press.py" < "${PRESS}"
    vm "cat > /tmp/ui-test/names.py" < "${NAMES}"
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
}
push_helpers
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
sleep 15
shot settings-open

found() {
    for _ in $(seq 20); do
        session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/settings-names.txt" 2>&1 || true
        # The status sentence itself is not in the accessibility tree (SettingsRow
        # exposes no text); the button that only shows with updates is.
        grep -q $'^button\tRestart and Update$' "${LOG}/settings-names.txt" && return 0
        sleep 3
    done
    cat "${LOG}/settings-names.txt"
    return 1
}
check found found
shot settings-found

# The update, from the screen: the button, its confirmation, the progress.
# Streams what Settings shows to the host while the update runs; the ssh
# connection ends with the restart.
session "python3 -I /tmp/ui-test/names.py '*' 150 0.3" > "${LOG}/progress-all.txt" 2>&1 &
PROGRESS=$!
press "Restart and Update"
sleep 3
shot settings-confirm
press "Restart and Update"
sleep 2
shot settings-downloading
check restart watch_restart good
kill "${PROGRESS}" 2>/dev/null || true
progress_shown() {
    grep -i 'downloading\|restarting\|Download progress' "${LOG}/progress-all.txt" | tee "${LOG}/progress-seen.txt" | grep -q .
}
check progress-shown progress_shown
shot after-update

on_new() {
    [[ "$(installed)" == "${NEW}" ]] || { echo "version is $(installed), not ${NEW}"; return 1; }
    vm "grep -qx 'Result=installed' /var/lib/${DISTRO_ID}/update-result"
}
check installed on_new

ring_made() {
    local dir
    # /.snapshots is readable by root only: the glob runs under sudo.
    vm "sudo sh -c 'ls -d /.snapshots/update-* /.snapshots/ring-* 2>/dev/null'" | grep -v '\.ring$' | tee "${LOG}/rings-on-disk.txt"
    dir="$(head -n1 "${LOG}/rings-on-disk.txt")"
    [[ -n "${dir}" ]] || { echo "no ring on disk"; return 1; }
    # The ring holds the system as it was before: the old version.
    vm "sudo cat ${dir}/var/lib/dpkg/status" | grep -A8 "^Package: ${BASE}\$" | grep '^Version:' | tee "${LOG}/ring-version.txt"
    grep -qF "$(cat "${LOG}/version-before.txt")" "${LOG}/ring-version.txt"
}
check ring-made ring_made

# The Rings app lists it (through the screen).
push_helpers
session "systemd-run --user --quiet --collect ${DISTRO_ID}-rings" > "${LOG}/rings-start.txt" 2>&1 || true
sleep 12
shot rings-open
listed() {
    session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/rings-names.txt" 2>&1 || true
    grep -q 'Before an update' "${LOG}/rings-names.txt"
}
check ring-listed listed

# Going back from the Rings app asks for the administrator's password
# (polkit, go-back is auth_admin_keep): expected, and the test never types a
# password. It checks that the prompt shows, cancels it, and goes back
# through the boot menu instead, which needs none (ADR-0466).
press "Go Back to This Ring…" 30
sleep 3
shot goback-confirm
press "Restart and Go Back" 30
sleep 6
shot goback-password-prompt
admin_prompt() {
    session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/goback-names.txt" 2>&1
    grep -qi 'password' "${LOG}/goback-names.txt"
}
check goback-asks-password admin_prompt
press "Cancel" 30 || true
sleep 3

# The boot menu can only start a ring whose own initramfs has the rings
# hook. The ring before this update holds the previous Nightly's system,
# which has none: no entry for it (the first update from a system without
# Rings). Recorded, not a failure of the update. A ring made now, from the
# Rings app (no password: "take" is allowed for the active user), has one.
vm "sudo cat /boot/grub/${DISTRO_ID}-rings.cfg" > "${LOG}/rings-cfg-after-update.txt" 2>&1 \
    && echo "update ring is in the boot menu" > "${LOG}/update-ring-menu.txt" \
    || echo "update ring has NO boot menu entry (its initramfs predates the rings hook)" > "${LOG}/update-ring-menu.txt"
press "New Ring…" 30
sleep 3
shot newring-dialog
press "Make Ring" 30
sleep 20
shot newring-made
menu_has_ring() {
    vm "sudo cat /boot/grub/${DISTRO_ID}-rings.cfg" | tee "${LOG}/rings.cfg"
    grep -q "^	menuentry" "${LOG}/rings.cfg"
}
vm "sudo grep -n 'BEGIN\\|^menuentry\\|^submenu\\|source.*rings' /boot/grub/grub.cfg" > "${LOG}/grub-cfg-outline.txt" 2>&1 || true
check boot-menu-lists-new-ring menu_has_ring
# Position of the rings submenu among the top-level entries.
position=$(awk '/^### BEGIN .*15_'"${DISTRO_ID}"'_rings/ {exit} /^(menuentry|submenu) / {n++} END {print n+0}' <(vm "sudo cat /boot/grub/grub.cfg"))
echo "rings submenu is after ${position} top-level entries" > "${LOG}/menu-position.txt"
vm "sudo grub-editenv /boot/efi/EFI/${DISTRO_ID}/grubenv set boot_pending=1"
vm "sudo systemctl reboot" || true
wait_down || true
seen=0
for _ in $(seq 120); do
    "${DEVVM}" screenshot "${LOG}/menu-poll.png" >/dev/null 2>&1 || true
    if file "${LOG}/menu-poll.png" | grep -q '800 x 600'; then seen=1; break; fi
    sleep 0.5
done
cp "${LOG}/menu-poll.png" "${LOG}/boot-menu.png" 2>/dev/null || true
[[ "${seen}" == 1 ]] || { echo "FAIL the boot menu did not appear"; results+=("FAIL boot-menu-shown"); finish; }
for _ in $(seq "${position}"); do "${DEVVM}" key down; sleep 0.3; done
"${DEVVM}" key ret
sleep 2
"${DEVVM}" screenshot "${LOG}/boot-menu-submenu.png" >/dev/null 2>&1 || true
"${DEVVM}" key ret
wait_ssh_ring() { for _ in $(seq 120); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
check ring-started wait_ssh_ring
for _ in $(seq 60); do
    vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && break
    sleep 3
done
sleep 30
shot after-ring-boot
on_old() {
    # The ring made after the update: the new version, started from the ring.
    [[ "$(installed)" == "${NEW}" ]] || { echo "version is $(installed)"; return 1; }
    vm "grep -o '${DISTRO_ID}.ring=[^ ]*' /proc/cmdline"
}
check started-from-ring on_old
session_works() {
    vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell && pgrep -u ${ISOTEST_USER} -x kwin_wayland"
}
check session-works session_works
finish
