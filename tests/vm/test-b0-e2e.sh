#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3 Block 0, the real end-to-end update (Davide: the new updater
# ships only with "a real end-to-end install and publish test").
#
# A reflink copy of a released system (the base is never written) is pointed
# at a local copy of the update site as publish-updates.sh build packs it
# (signed with the release key, release.json included, the publish-time check
# passed), copied into the VM and read there as a local source (nothing is
# published). Only the URIs of the channel's source change: the keyring is
# the one the system ships, so apt and Software Update verify the site as
# they do on the real one. The update is installed the way a tester does it,
# through Settings > Software Update and its restart.
#
# Checks (E2E_MODE=full, from Nightly 2.2.2):
#   sim-before     apt-get -s full-upgrade removes nothing
#   settings-old   the installed Software Update lists the update
#   update         Restart and Update installs it: os-release names the new
#                  release, update-result says installed, exactly one Ring
#   session        decoration, rounded corners, window animations, Island,
#                  dock and top bar after the update (screenshot)
#   sim-after      apt-get -s full-upgrade still removes nothing
#   ring-boot      the Ring's boot menu entry starts the system of before
#   go-back        going back to that Ring restores the release of before
#   forward        the installed Software Update installs the release again,
#                  exactly one Ring
#   settings-new   with B0_SITE2 (a later build, E2E_RELEASE2) the new
#                  Software Update names that release and shows its notes
#   update-new     Restart and install <release 2> installs it, exactly one
#                  Ring, and the session works
#   security-now   a Security Update (a second, throwaway-key test suite)
#                  installs right away from the page, exactly one Ring, no
#                  restart asked
# E2E_MODE=update (from Nightly 2.2: its updater is the old one): sim-before,
# settings-old, update, session, sim-after.
#
# Usage (the 4 GB slot):
#   B0_DIR=/scratch B0_BASE=/base B0_SITE=/site E2E_RELEASE="Canopy Beta 1 Nightly 3" \
#       VM_SIZE=big build/scripts/vm-slot.sh tests/vm/test-b0-e2e.sh
# B0_BASE holds disk.qcow2 and efivars.fd; B0_SITE the extracted site.tar.gz
# (dists/, pool/). Result: log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2317,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${B0_DIR:?B0_DIR: the scratch folder}"
BASE_DIR="${B0_BASE:?B0_BASE: folder with disk.qcow2 and efivars.fd}"
SITE="$(realpath "${B0_SITE:?B0_SITE: the extracted update site}")"
RELEASE="${E2E_RELEASE:?E2E_RELEASE: os-release VERSION of the release on the site}"
SITE2="${B0_SITE2:-}"
RELEASE2="${E2E_RELEASE2:-}"
MODE="${E2E_MODE:-full}"
LOG="${DIR}/log"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
URI="file:/srv/e2e-site/"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
[[ -d "${SITE}/dists" && -d "${SITE}/pool" ]] || die "B0_SITE: no dists/ and pool/ in ${SITE}"
[[ "${MODE}" == full || "${MODE}" == update ]] || die "E2E_MODE must be full or update"
if [[ "${MODE}" == full ]]; then
    [[ -d "${SITE2}/dists" && -n "${RELEASE2}" ]] || die "E2E_MODE=full needs B0_SITE2 and E2E_RELEASE2"
    SITE2="$(realpath "${SITE2}")"
fi
rm -rf "${DIR}/vm" "${LOG}" "${DIR}/kinds"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
START="$(date +%s)"

vm() { timeout "${VM_TIMEOUT:-900}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }

results=()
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
stop_all() {
    "${DEVVM}" stop >/dev/null 2>&1
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    stop_all
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap stop_all EXIT

wait_ssh() { for _ in $(seq "${1:-90}"); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 80); do
        vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
# After a restart that installs: the offline update can take many minutes.
back_up() {
    sleep 60
    if ! wait_ssh "${1:-480}" || ! wait_session; then echo "the VM did not come back"; return 1; fi
    sleep 30
    tools
}
tools() {
    vm "mkdir -p /tmp/ui-test"
    for f in press.py names.py; do "${DEVVM}" ssh "cat > /tmp/ui-test/${f}" < "${HERE}/update/${f}"; done
    vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
}
names() { session "python3 -I /tmp/ui-test/names.py '*'" 2>/dev/null; }
press() { session "python3 -I /tmp/ui-test/press.py '*' '$1' ${2:-30}"; }
rings() { vm "sudo ls /.snapshots | grep -c '^ring-[0-9-]*\$' || true" | tail -n 1; }
version() { vm "sed -n 's/^VERSION=//p' /etc/os-release | tr -d '\"'" | tail -n 1; }
state() { # state TAG: what the system is, for the log
    vm "grep ^VERSION= /etc/os-release; cat /var/lib/${OWN}/update-result 2>/dev/null; dpkg-query -W ${OWN}-base ${OWN}-settings ${OWN}-shell ${OWN}-appchooser 2>&1; sudo ls /.snapshots | grep '^ring-' | tail -n 4; grep -o '${OWN}.ring=[^ ]*' /proc/cmdline" > "${LOG}/state-$1.txt" 2>&1
    cat "${LOG}/state-$1.txt"
}
open_page() {
    vm "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-settings( |\$)'" >/dev/null 2>&1
    sleep 2
    session "systemd-run --user --quiet --collect ${OWN}-settings kcm_${OWN}_updates" >/dev/null 2>&1
    sleep 15
}
# simulate TAG: apt-get -s full-upgrade against the site, with nothing removed.
simulate() {
    vm "sudo apt-get update -q" > "${LOG}/apt-update-$1.txt" 2>&1 || { tail -n 15 "${LOG}/apt-update-$1.txt"; return 1; }
    vm "sudo apt-get -s full-upgrade" > "${LOG}/sim-$1.txt" 2>&1 || { tail -n 15 "${LOG}/sim-$1.txt"; return 1; }
    grep -E '^[0-9]+ upgraded' "${LOG}/sim-$1.txt"
    if grep -q '^Remv ' "${LOG}/sim-$1.txt"; then grep '^Remv ' "${LOG}/sim-$1.txt"; echo "apt would remove packages"; return 1; fi
    grep -Eq ' 0 to remove' "${LOG}/sim-$1.txt"
}

# The site in the VM, and the channel's source pointed at it.
setup() {
    tar -C "${SITE}" -cf - . | vm "sudo rm -rf /srv/e2e-site && sudo mkdir -p /srv/e2e-site && sudo tar -C /srv/e2e-site -xf - && sudo chmod -R a+rX /srv/e2e-site" || { echo "the site could not be copied"; return 1; }
    vm "ls -l /etc/apt/sources.list.d; head -n 20 /etc/apt/sources.list.d/${OWN}*.sources" > "${LOG}/sources-before.txt" 2>&1
    # The source of the current channel: the nightly one when there is one
    # (made by "${OWN} channel"), else the one the package ships.
    vm "cd /etc/apt/sources.list.d && f=${OWN}-nightly.sources && { grep -q '^Suites:.*-nightly' \$f 2>/dev/null || f=${OWN}.sources; } && sudo sed -i 's|^URIs:.*|URIs: ${URI}|' \$f && echo \$f && cat \$f" | tee "${LOG}/sources-site.txt" || return 1
    vm "test -r /srv/e2e-site/dists/canopy-nightly/InRelease" || { echo "no site in the VM"; return 1; }
    tools
    state before
}

settings_old() {
    open_page
    press "Check Now" >/dev/null 2>&1 || true
    local _
    for _ in $(seq 40); do
        names > "${LOG}/names-old.txt" || true
        grep -q $'^button\tRestart and \(Update\|install\)' "${LOG}/names-old.txt" && break
        sleep 5
    done
    shot "settings-old"
    grep -E 'Nightly|Update|update' "${LOG}/names-old.txt" | head -n 20
    grep -q $'^button\tRestart and \(Update\|install\)' "${LOG}/names-old.txt" || { echo "no restart button for the update"; return 1; }
}

# install_restart TAG BUTTON [RELEASE]: press BUTTON, confirm, wait for the
# system, which then runs RELEASE (default the first one).
install_restart() {
    local tag="$1" button="$2" want="${3:-${RELEASE}}" before
    before="$(rings)"
    echo "rings before: ${before}"
    press "${button}" 60 || return 1
    sleep 3
    shot "${tag}-confirm"
    press "Restart and Update" 30 || return 1
    echo "restart asked at $(date +%T)"
    back_up 720 || return 1
    state "${tag}"
    vm "sudo journalctl -b -1 -o cat --no-pager | grep -E 'offline-update|rings'" > "${LOG}/journal-${tag}.txt" 2>&1
    [[ "$(version)" == "${want}" ]] || { echo "os-release says $(version), not ${want}"; return 1; }
    grep -q '^Result=installed$' "${LOG}/state-${tag}.txt" || { echo "update-result does not say installed"; return 1; }
    [[ "$(rings)" -eq $((before + 1)) ]] || { echo "not exactly one Ring for this update (${before} -> $(rings))"; return 1; }
}

update() {
    install_restart update "$(grep -o $'^button\tRestart and \(Update\|install .*\)$' "${LOG}/names-old.txt" | head -n 1 | cut -f2)"
}

session_check() {
    local tag="${1:-after}"
    session "qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadedEffects" > "${LOG}/effects-${tag}.txt" 2>&1
    session "qdbus6 org.kde.KWin /KWin org.kde.KWin.supportInformation" > "${LOG}/kwin-support-${tag}.txt" 2>&1
    session "systemd-run --user --quiet --collect --unit=e2e-about-${tag} ${OWN}-settings kcm_${OWN}_about" >/dev/null 2>&1
    sleep 12
    names > "${LOG}/names-session-${tag}.txt"
    shot "session-${tag}"
    session "systemctl --user stop e2e-about-${tag}.service" >/dev/null 2>&1
    vm "journalctl -b --no-pager -o cat | grep -iE 'segfault|core dumped|${OWN}-shell.*(abort|crash)' | tail -n 10" > "${LOG}/crashes-${tag}.txt" 2>&1
    local missing=""
    grep -q 'shapecorners\|roundedcorners' "${LOG}/effects-${tag}.txt" || missing+=" rounded-corners"
    grep -q "${OWN}_window_motion" "${LOG}/effects-${tag}.txt" || missing+=" window-motion"
    grep -qi "${OWN}" <(grep -i -A3 'decoration' "${LOG}/kwin-support-${tag}.txt") || missing+=" decoration"
    for frame in Dock "Activity Island" "Top Bar"; do
        grep -q $'^frame\t'"${frame}"'$' "${LOG}/names-session-${tag}.txt" || missing+=" ${frame// /-}"
    done
    grep -i -A3 'decoration' "${LOG}/kwin-support-${tag}.txt" | head -n 8
    tr '\n' ' ' < "${LOG}/effects-${tag}.txt"; echo
    [[ -z "${missing}" ]] || { echo "missing:${missing}"; return 1; }
}

ring_boot() {
    local ring
    ring="$(vm "sudo ls /.snapshots | grep '^ring-[0-9-]*\$' | tail -n 1" | tail -n 1)"
    echo "${ring}" > "${LOG}/ring.txt"
    echo "ring: ${ring}"
    vm "sudo grep -c '${OWN}-ring-${ring}' /boot/grub/${OWN}-rings.cfg" || { echo "no boot menu entry for ${ring}"; return 1; }
    vm "sudo grub-editenv /boot/grub/grubenv set next_entry='${OWN}-rings>${OWN}-ring-${ring}'; sudo systemctl reboot" >/dev/null 2>&1
    back_up 120 || return 1
    state ring-boot
    grep -q "${OWN}.ring=${ring}" "${LOG}/state-ring-boot.txt" || { echo "not started from the Ring"; return 1; }
    [[ "$(version)" != "${RELEASE}" ]] || { echo "the Ring runs ${RELEASE}"; return 1; }
    shot "ring-boot"
}

go_back() {
    local ring before_version
    ring="$(cat "${LOG}/ring.txt")"
    before_version="$(sed -n 's/^VERSION=//p' "${LOG}/state-before.txt" | tr -d '"')"
    vm "sudo /usr/libexec/${OWN}/rings schedule ${ring} cli && sudo systemctl reboot" > "${LOG}/go-back.txt" 2>&1
    back_up 240 || return 1
    state go-back
    [[ "$(version)" == "${before_version}" ]] || { echo "os-release says $(version), not ${before_version}"; return 1; }
    session_check go-back
}

forward() {
    settings_old || return 1
    install_restart forward "$(grep -o $'^button\tRestart and \\(Update\\|install .*\\)$' "${LOG}/names-old.txt" | head -n 1 | cut -f2)" || return 1
    session_check forward
}

# The later build of the site: the new updater names it, with its notes.
settings_new() {
    tar -C "${SITE2}" -cf - . | vm "sudo rm -rf /srv/e2e-site && sudo mkdir -p /srv/e2e-site && sudo tar -C /srv/e2e-site -xf - && sudo chmod -R a+rX /srv/e2e-site" || return 1
    vm "sudo apt-get update -q" > "${LOG}/apt-update-new.txt" 2>&1
    vm "cat /var/lib/${OWN}/pending-release" | tee "${LOG}/pending-release.txt"
    open_page
    names > "${LOG}/names-new.txt"
    shot "settings-new"
    grep -F "${RELEASE2}" "${LOG}/names-new.txt"
    grep -q "Restart and install ${DISTRO_NAME} ${RELEASE2}" "${LOG}/names-new.txt" || { echo "the page does not name ${DISTRO_NAME} ${RELEASE2}"; return 1; }
    local notes
    notes="$(sed -n 's/^Notes=//p' "${LOG}/pending-release.txt")"
    [[ -n "${notes}" ]] || { echo "the release has no notes"; return 1; }
    grep -qF "${notes:0:40}" "${LOG}/names-new.txt" || { echo "the notes are not on the page"; return 1; }
}

update_new() {
    install_restart update-new "Restart and install ${DISTRO_NAME} ${RELEASE2}" "${RELEASE2}" || return 1
    session_check update-new
}

security_now() {
    local before
    # A Security Update from a second test suite (throwaway key, made in the
    # build container before the VM started), the package at version 1 first.
    [[ -r "${DIR}/kinds/key.pgp" ]] || { echo "the security suite could not be made"; return 1; }
    # apt refuses a signature newer than the clock: say how far apart they are.
    echo "host $(date -u +%s), guest $(vm "date -u +%s" | tail -n 1)"
    tar -C "${DIR}/kinds" -cf - security key.pgp debs/b0-sec_1_all.deb | vm "sudo rm -rf /srv/b0-sec && sudo mkdir -p /srv/b0-sec && sudo tar -C /srv/b0-sec -xf - && sudo chmod -R a+rX /srv/b0-sec" || return 1
    vm "sudo dpkg -i /srv/b0-sec/debs/b0-sec_1_all.deb" >/dev/null || return 1
    vm "printf 'Types: deb\nURIs: file:/srv/b0-sec/security\nSuites: trixie-security\nComponents: main\nSigned-By: /srv/b0-sec/key.pgp\n' | sudo tee /etc/apt/sources.list.d/b0-security.sources >/dev/null"
    vm "sudo apt-get update -q" > "${LOG}/apt-update-security.txt" 2>&1
    # The test stands in for the person typing the password (a rule made
    # here in the VM only, never shipped: Davide's decision 8).
    vm "printf 'polkit.addRule(function(action, subject) {\n    if (action.id == \"org.freedesktop.packagekit.system-update\" && subject.user == \"${ISOTEST_USER}\") {\n        return polkit.Result.YES;\n    }\n});\n' | sudo tee /etc/polkit-1/rules.d/49-b0-test.rules >/dev/null"
    sleep 3
    before="$(rings)"
    open_page
    names > "${LOG}/names-security.txt"
    local name
    name="$(grep -o $'^button\tInstall Security Update .* now$' "${LOG}/names-security.txt" | head -n 1 | cut -f2)"
    [[ -n "${name}" ]] || { echo "no Install Now for the Security Update"; return 1; }
    shot "security-card"
    press "${name}" || return 1
    local _
    for _ in $(seq 120); do
        [[ "$(vm "dpkg-query -W -f='\${Version}' b0-sec" | tail -n 1)" == 2 ]] && break
        sleep 5
    done
    sleep 8
    names > "${LOG}/names-security-done.txt"
    shot "security-done"
    vm "sudo rm -f /etc/polkit-1/rules.d/49-b0-test.rules"
    [[ "$(vm "dpkg-query -W -f='\${Version}' b0-sec" | tail -n 1)" == 2 ]] || { echo "b0-sec was not updated"; return 1; }
    [[ "$(rings)" -eq $((before + 1)) ]] || { echo "not exactly one Ring for this install (${before} -> $(rings))"; return 1; }
    # Only Settings' own state line: the names of every app are dumped, and
    # the Welcome app's notes may say "is installed" too.
    if grep -q $'^label\t.* is installed$' "${LOG}/names-security-done.txt"; then echo "a restart is asked for"; return 1; fi
    grep -q $'^label\tEverything is up to date.$' "${LOG}/names-security-done.txt" || { echo "the page does not say everything is up to date"; return 1; }
}

if [[ "${MODE}" == full ]]; then
    "${REPO_ROOT}/build/scripts/container.sh" run tests/vm/b0-kinds-site.sh "$(realpath --relative-to="${REPO_ROOT}" "${DIR}")/kinds" "${OWN}" "${DISTRO_NAME}" \
        > "${LOG}/kinds-site.log" 2>&1 || echo "the security suite could not be made (log/kinds-site.log)"
fi
if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
check boot wait_ssh
check session-start wait_session
[[ "${results[*]}" != *FAIL* ]] || finish
sleep 20

check setup setup
[[ "${results[*]}" != *FAIL* ]] || finish
check sim-before simulate before
check settings-old settings_old
check update update
[[ "${results[*]}" != *"FAIL update"* ]] || finish
check session session_check after
check sim-after simulate after
if [[ "${MODE}" == full ]]; then
    check ring-boot ring_boot
    check go-back go_back
    check forward forward
    check settings-new settings_new
    check update-new update_new
    check security-now security_now
    check sim-final simulate final
fi
finish
