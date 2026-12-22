#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Prepares the starting point of the Nightly 2.1 test (test-n21.sh): a copy
# of the golden disk (Nightly 1) gets the packages of Nightly 2, restarts,
# logs in, and every Settings page and the Welcome app are opened once so
# that Nightly 2's QML caches exist under ~/.cache/<id>-*/qmlcache (the
# precondition of the stale-cache check after the 2.1 update). Then the
# system is shut down cleanly and the disk is kept for reuse.
#
# Usage: build/scripts/vm-slot.sh tests/vm/prepare-n21-base.sh
#   N21_BASE_DEBS  folder with */*.deb of Nightly 2 (default: the main
#                  checkout's out/packages); dbgsym packages are skipped
#   N21_GOLDEN     folder with the golden disk.qcow2 and efivars.fd
#   N21_BASE       result folder (default out/n21/base)
# Result: $N21_BASE/disk.qcow2, efivars.fd, caches.txt, pages.txt, version.txt,
# log/. Exit status 0 when the base is ready (a page that does not open is
# recorded in pages.txt, not fatal).
# shellcheck disable=SC2317
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

MAIN="${MAIN_ROOT}"
DEBS="${N21_BASE_DEBS:-${MAIN}/out/packages}"
GOLDEN="${N21_GOLDEN:-${MAIN}/out/iso-test/uefi/vm}"
BASE_OUT="${N21_BASE:-${MAIN}/out/n21/base}"
WORK="${BASE_OUT}.work"
LOG="${WORK}/log"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${WORK}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
[[ -r "${GOLDEN}/disk.qcow2" && -r "${GOLDEN}/efivars.fd" ]] || die "no golden disk in ${GOLDEN}"
rm -rf "${WORK}"
install -d "${WORK}/vm" "${LOG}"
cp --reflink=auto "${GOLDEN}/disk.qcow2" "${GOLDEN}/efivars.fd" "${WORK}/vm/"
chmod 644 "${WORK}"/vm/*

vm() { "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() {
    for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done
    return 1
}
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
wait_down() {
    for _ in $(seq 90); do vm true 2>/dev/null || return 0; sleep 2; done
    return 1
}

"${DEVVM}" start
wait_ssh || die "the golden system did not boot"
wait_session || die "no session on the golden system"
vm "dpkg-query -W -f='\${Version}' ${DISTRO_ID}-base" > "${WORK}/version-golden.txt"

# Nightly 2 goes in, as the other tests install a night's packages.
vm "rm -rf /tmp/debs; mkdir /tmp/debs"
for deb in "${DEBS}"/*/*.deb; do
    [[ "${deb}" == *dbgsym* ]] && continue
    vm "cat > /tmp/debs/$(basename "${deb}" | sed 's/%3a/:/')" < "${deb}"
done
vm "sudo dpkg -i --force-confnew /tmp/debs/*.deb" > "${LOG}/dpkg.txt" 2>&1 || true
vm "sudo apt-get -y -f install" >> "${LOG}/dpkg.txt" 2>&1 || true
vm "dpkg-query -W -f='\${Version}' ${DISTRO_ID}-base" > "${WORK}/version.txt"
vm "rm -rf ~/.cache/*/qmlcache"
vm "sudo systemctl reboot" || true
wait_down || true
wait_ssh || die "no boot after the install"
wait_session || die "no session after the install"
sleep 40
shot after-install

# Settings pages: the ids come from the page list of the app itself.
mapfile -t PAGES < <(grep -o '"kcm_[A-Za-z_@]*"' "${REPO_ROOT}/packages/distro-settings/app/settingsbackend.cpp" | tr -d '"' | sed "s/@DISTRO_ID@/${DISTRO_ID}/" | awk '!seen[$0]++')
((${#PAGES[@]} > 10)) || die "could not read the page list"
vm "systemctl --user stop 'n21-*' 2>/dev/null; true" >/dev/null 2>&1 || true
: > "${WORK}/pages.txt"
n=0
for page in "${PAGES[@]}"; do
    n=$((n + 1))
    unit="n21-page-${n}"
    session "systemd-run --user --quiet --collect --unit=${unit} ${DISTRO_ID}-settings ${page}" > /dev/null 2>&1 || true
    sleep 4
    if session "systemctl --user is-active --quiet ${unit}.service"; then
        echo "open ${page}" >> "${WORK}/pages.txt"
    else
        echo "NOT-RUNNING ${page}" >> "${WORK}/pages.txt"
    fi
    ((n % 8 != 0)) || shot "settings-${n}"
    session "systemctl --user stop ${unit}.service" > /dev/null 2>&1 || true
done
session "systemd-run --user --quiet --collect --unit=n21-welcome ${DISTRO_ID}-welcome" > /dev/null 2>&1 || true
sleep 8
shot welcome
if session "systemctl --user is-active --quiet n21-welcome.service"; then echo "open welcome" >> "${WORK}/pages.txt"; else echo "NOT-RUNNING welcome" >> "${WORK}/pages.txt"; fi
session "systemctl --user stop n21-welcome.service" > /dev/null 2>&1 || true
sleep 2

# The caches Nightly 2's QML left (precondition of the check after 2.1).
vm 'find ~/.cache -type d -name qmlcache | while read -r d; do printf "%s %s files\n" "$d" "$(find "$d" -type f | wc -l)"; done' > "${WORK}/caches.txt"
vm 'find ~/.cache -path "*qmlcache*" -type f -printf "%T@ %p\n" | sort -n | tail -n 400' > "${WORK}/cache-files.txt"
[[ -s "${WORK}/caches.txt" ]] || die "no QML cache exists after opening every page"
vm "sudo coredumpctl list --no-legend 2>/dev/null; true" > "${WORK}/coredumps.txt" 2>&1 || true

"${DEVVM}" stop
trap - EXIT
rm -rf "${BASE_OUT}"
mkdir -p "$(dirname "${BASE_OUT}")"
mv "${WORK}" "${BASE_OUT}"
mv "${BASE_OUT}/vm/disk.qcow2" "${BASE_OUT}/vm/efivars.fd" "${BASE_OUT}/"
rmdir "${BASE_OUT}/vm" 2>/dev/null || true
echo "base ready: $(cat "${BASE_OUT}/version.txt") in ${BASE_OUT}"
grep -c '^open' "${BASE_OUT}/pages.txt" | sed 's/$/ pages and apps opened/'
grep NOT-RUNNING "${BASE_OUT}/pages.txt" || true
