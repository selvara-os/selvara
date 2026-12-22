#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Prepares the base every check of one package folder starts from: a reflink
# copy of a clean captured base (out/bases-n3c/<release>, read-only, made by
# capture-base.sh) gets the complete package set of the folder, and the
# install is proven (each package at the folder's version in dpkg and in the
# install log, dpkg --audit empty, apt-get check clean). Then the test
# environment, the same for every check:
#   - the first-run Welcome finished and closed, What's new marked seen for
#     the installed version, no saved session (KWin and ksmserver would bring
#     back Welcome, Settings or Files), apps restored at login closed;
#   - accessibility always on for Qt (environment.d) and GTK;
#   - the guest helpers in /var/lib/<id>-test/ui, which survives a reboot,
#     and /tmp/ui-test linked to it at every boot (tmpfiles.d);
#   - a reboot, the session back, the Welcome not shown again.
# The result is read-only; each check runs on an overlay of it (lib.sh h_up).
#
# Usage (one VM slot):
#   build/scripts/vm-slot.sh tests/vm/harness/prep-base.sh CLEAN_BASE DEBS DEST
set -euo pipefail
shopt -s nullglob
# shellcheck source=../../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config
SRC="$(realpath "${1:?CLEAN_BASE}")"
DEBS="$(realpath "${2:?DEBS}")"
DEST="$(realpath -m "${3:?DEST}")"
[[ ! -e "${DEST}" ]] || die "${DEST} exists"
[[ -r "${SRC}/manifest.txt" ]] || die "${SRC} is not a captured base"
WORK="${DEST}.work"
LOGD="${WORK}/log"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
HERE="${REPO_ROOT}/tests/vm"
OWN="${DISTRO_ID}"
UI=/var/lib/${OWN}-test/ui
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${WORK}/vm" ISOTEST_USER=tester DEVVM_GPU="${DEVVM_GPU:-software}"
vm() { timeout "${T:-900}" "${DEVVM}" ssh "$@"; }
S='export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus;'
say() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "${LOGD}/prep.log"; }
fail() { say "FAILED: $*"; "${DEVVM}" stop >/dev/null 2>&1 || true; exit 1; }
wait_ssh() { local _; for _ in $(seq 120); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_shell() { local _; for _ in $(seq 100); do vm "pgrep -u tester -f '^/usr/bin/${OWN}-shell( |\$)'" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }
# shellcheck source=capture-base.sh disable=SC1091
eval "$(sed -n '/^deb_id()/,/^}/p' "${HERE}/harness/capture-base.sh")"

rm -rf "${WORK}"; install -d "${WORK}/vm" "${LOGD}"
cp --reflink=always "${SRC}/disk.qcow2" "${SRC}/efivars.fd" "${WORK}/vm/"
[[ ! -r "${SRC}/known_hosts" ]] || cp "${SRC}/known_hosts" "${WORK}/vm/"
chmod 644 "${WORK}"/vm/*
: > "${LOGD}/manifest.txt"
for deb in "${DEBS}"/*.deb; do
    [[ "${deb}" == *-dbgsym_* ]] && continue
    deb_id "${deb}" >> "${LOGD}/manifest.txt"
done
say "base ${SRC}, folder ${DEBS} ($(wc -l < "${LOGD}/manifest.txt") packages), slot ${DEVVM_SLOT:-none}"
"${DEVVM}" start >> "${LOGD}/prep.log" 2>&1 || fail "VM did not start"
wait_ssh || fail "no SSH"
wait_shell || fail "no session on the clean base"
# An empty folder: the base as it is, only the test environment (for an
# update test that installs the set itself).
if [[ -s "${LOGD}/manifest.txt" ]]; then
vm "rm -rf /var/tmp/prep && mkdir -p /var/tmp/prep"
for deb in "${DEBS}"/*.deb; do
    [[ "${deb}" == *-dbgsym_* ]] && continue
    vm "cat > /var/tmp/prep/$(basename "${deb}")" < "${deb}"
done
T=1800 vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --allow-downgrades -o Dpkg::Options::=--force-confnew /var/tmp/prep/*.deb" > "${LOGD}/install.log" 2>&1 \
    || fail "the folder did not install (install.log)"
vm "rm -rf /var/tmp/prep"
vm "dpkg-query -W -f='\${Package}\t\${Version}\t\${Status}\n'" > "${LOGD}/all.txt"
bad=0
while IFS=$'\t' read -r pkg ver; do
    got="$(awk -F'\t' -v p="${pkg}" '$1==p && $3=="install ok installed" {print $2}' "${LOGD}/all.txt")"
    [[ "${got}" == "${ver}" ]] || { bad=1; say "${pkg}: wanted ${ver}, installed '${got}'"; }
    # Already at that version on the base: apt says so instead of unpacking.
    grep -qF -e "Setting up ${pkg} (${ver})" -e "Setting up ${pkg}:amd64 (${ver})" -e "Setting up ${pkg}:all (${ver})" "${LOGD}/install.log" || grep -qF "${pkg} is already the newest version (${ver})" "${LOGD}/install.log" \
        || { bad=1; say "${pkg} ${ver}: not in the install log"; }
done < "${LOGD}/manifest.txt"
vm "sudo dpkg --audit" > "${LOGD}/audit.txt" 2>&1 || true
[[ ! -s "${LOGD}/audit.txt" ]] || { bad=1; say "dpkg --audit not empty"; }
vm "sudo apt-get check" > "${LOGD}/apt-check.txt" 2>&1 || { bad=1; say "apt-get check failed"; }
(( ! bad )) || fail "the install is not the folder's"
say "installed: $(grep -P "^${OWN}-(base|shell)\t" "${LOGD}/manifest.txt" | tr '\n\t' '  ')"
else
    say "no packages in ${DEBS}: the base's own versions"
    : > "${LOGD}/install.log"
fi

# The test environment.
vm "sudo install -d -m 0755 -o tester ${UI}"
for f in "${HERE}/harness/ui.py" "${HERE}"/update/{press,names,extents}.py "${HERE}/walk/states.py" "${REPO_ROOT}/tests/migration/guest.py"; do
    [[ -r "${f}" ]] || continue
    vm "cat > ${UI}/$(basename "${f}")" < "${f}"
done
vm "printf 'L+ /tmp/ui-test - - - - ${UI}\n' | sudo tee /etc/tmpfiles.d/${OWN}-test.conf >/dev/null; sudo systemd-tmpfiles --create /etc/tmpfiles.d/${OWN}-test.conf"
vm "mkdir -p ~/.config/environment.d; printf 'QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1\n' > ~/.config/environment.d/90-${OWN}-test-a11y.conf"
vm "${S} gsettings set org.gnome.desktop.interface toolkit-accessibility true 2>/dev/null; busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true; true"
vid="$(vm "sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d '\"'")"
vm "${S} kwriteconfig6 --file ${OWN}rc --group Welcome --key Finished true; kwriteconfig6 --file ${OWN}rc --group WhatsNew --key LastSeenVersion '${vid}'; kwriteconfig6 --file ksmserverrc --group General --key loginMode emptySession; rm -rf ~/.config/session ~/.local/share/kwin/session* 2>/dev/null; rm -rf ~/.cache/*/qmlcache; true"
vm "${S} pkill -u tester -f '^(/usr/bin/)?(${OWN}-welcome|${OWN}-settings|dolphin|${OWN}-files)( |\$)'; true"
vm "sudo find /var/lib/sddm/.cache -maxdepth 2 -name qmlcache -exec rm -r {} + 2>/dev/null; sync; true"
vm "sudo systemctl reboot" >/dev/null 2>&1 || true
sleep 25
wait_ssh || fail "no SSH after the reboot"
wait_shell || { "${DEVVM}" screenshot "${LOGD}/no-session.png" >/dev/null 2>&1 || true; fail "no session after the reboot"; }
sleep 40
vm "test -L /tmp/ui-test && test -r /tmp/ui-test/ui.py" || fail "/tmp/ui-test not back after the reboot"
vm "${S} python3 -I ${UI}/ui.py windows" > "${LOGD}/windows.json" 2>&1 || true
"${DEVVM}" screenshot "${LOGD}/after-reboot.png" >/dev/null 2>&1 || true
if vm "pgrep -u tester -f '^(/usr/bin/)?${OWN}-welcome( |\$)'" > "${LOGD}/welcome-left.txt" 2>&1; then
    vm "${S} journalctl --user -b --no-pager -o short-precise | grep -i -E 'welcome|whatsnew' | tail -20" >> "${LOGD}/welcome-left.txt" 2>&1 || true
    fail "the Welcome is open again after the reboot (welcome-left.txt)"
fi
vm "${S} python3 -I ${UI}/ui.py screens; python3 -I ${UI}/ui.py cursor; python3 -I ${UI}/ui.py find Desktop --wait 20" > "${LOGD}/ui-selftest.txt" 2>&1 || fail "ui.py does not answer (ui-selftest.txt)"
vm "dpkg-query -W -f='\${Package}\t\${Version}\n'" > "${LOGD}/versions-all.txt"
vm "ls /etc/sddm.conf.d/ 2>&1; grep -rH -i -E '^(User|Session|Relogin)=' /etc/sddm.conf /etc/sddm.conf.d/ 2>/dev/null" > "${LOGD}/autologin.txt" 2>&1 || true
vm "sync; sudo systemctl poweroff" >/dev/null 2>&1 || true
for _ in $(seq 60); do "${DEVVM}" status 2>/dev/null | grep -qi 'active (running)' || break; sleep 3; done
"${DEVVM}" stop >/dev/null 2>&1 || true
say "moving to ${DEST}"
install -d "${DEST}"
mv "${WORK}/vm/disk.qcow2" "${WORK}/vm/efivars.fd" "${DEST}/"
[[ ! -r "${WORK}/vm/known_hosts" ]] || cp "${WORK}/vm/known_hosts" "${DEST}/"
cp "${LOGD}/manifest.txt" "${LOGD}/versions-all.txt" "${DEST}/"
cp -r "${LOGD}" "${DEST}/prep-log"
printf '%s\n' "${DEBS}" > "${DEST}/debs-folder.txt"
printf '%s\n' "${SRC}" > "${DEST}/clean-base.txt"
chmod 444 "${DEST}"/disk.qcow2 "${DEST}"/efivars.fd "${DEST}"/manifest.txt
rm -rf "${WORK}"
printf '[%s] prepared %s\n' "$(date +%H:%M:%S)" "${DEST}" | tee -a "${DEST}/prep-log/prep.log"
