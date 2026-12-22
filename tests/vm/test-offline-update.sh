#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# System updates at a restart, end to end (ADR-0380 to ADR-0382), on a
# system installed from the ISO (make test-install leaves it in
# out/iso-test/uefi/vm). The repositories of tests/vm/update/make-repos.sh
# are served on the host and the installed APT source is pointed at them,
# with the public layout and the release key's signature; then:
#   1. the packages built in out/packages/ are installed, and the probe
#      package, version 1;
#   2. a good update (probe 2, a newer base package) is downloaded and
#      set for the restart through PackageKit, the computer restarts, the
#      update installs on the splash's update screen and the computer
#      starts again: the probe is at 2, a snapshot exists, the result is
#      "installed" and the session tells so after login;
#   3. a failing update (probe 3 fails while it is configured, with a newer
#      shell package) is set the same way: after the restart the system is
#      exactly as before (probe 2, no file written by probe 3, the shell's
#      version unchanged), the result is "rolled-back", the replaced
#      system is gone after the start, and the session tells so.
# Screens are saved in out/test/offline-update/.
# Usage: flock out/.vm.lock tests/vm/test-offline-update.sh
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

export DEVVM_INSTANCE=uefi ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
PORT="${UPDATE_REPO_PORT:-8644}"
REPOS="${OUT_DIR}/test/update-repo"
SHOTS="${OUT_DIR}/test/offline-update"
PROBE="${DISTRO_ID}-update-probe"
[[ -d "${REPOS}/good" ]] || die "no test repositories: run tests/vm/update/make-repos.sh in the container"
install -d "${SHOTS}"

vm() {
    "${DEVVM}" ssh "$@"
}

python3 -I -m http.server "${PORT}" --bind 127.0.0.1 --directory "${REPOS}" > "${SHOTS}/http.log" 2>&1 &
server=$!
trap 'kill "${server}" 2>/dev/null || true' EXIT
sleep 1

# "status" succeeds for a stopped machine too: start it unless it runs.
"${DEVVM}" status 2>/dev/null | grep -qi "^state: *running" || "${DEVVM}" start
for _ in $(seq 60); do vm true 2>/dev/null && break; sleep 5; done
# The test repositories are signed with the test key (ADR-0723).
# shellcheck source=update/test-key.sh
. "${REPO_ROOT}/tests/vm/update/test-key.sh"
trust_test_key vm > "${SHOTS}/test-key.txt" 2>&1 || die "the guest could not be made to trust the test key"

use_repo() {
    vm "sudo sed -i 's#^URIs: .*#URIs: http://10.0.2.2:${PORT}/$1/#' /etc/apt/sources.list.d/${DISTRO_ID}.sources"
}

wait_down() {
    for _ in $(seq 60); do vm true 2>/dev/null || return 0; sleep 2; done
    die "the VM did not restart"
}

# Screens every few seconds while the update installs, until SSH answers.
watch_restart() {
    local tag="$1" n=0
    wait_down
    for _ in $(seq 120); do
        n=$((n + 1))
        "${DEVVM}" screenshot "${SHOTS}/${tag}-$(printf '%03d' "${n}").png" >/dev/null 2>&1 || true
        vm true 2>/dev/null && return 0
        sleep 3
    done
    die "the VM did not come back after the ${tag} update"
}


# The update is started the way a user does, from Settings > Software
# Update, through the accessibility tree (update/press.py).
session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0; $*"
}
press() {
    session "python3 -I /tmp/${DISTRO_ID}-update-test/press.py '*' '$1' 60"
}

# UPDATE_FROM=bad starts at step 3, on a machine where steps 1 and 2 have
# run (after a failure in a later check).
if [[ "${UPDATE_FROM:-}" == bad ]]; then
    shell_before="$(vm "dpkg-query -W -f='\${Version}' ${DISTRO_ID}-shell")"
else
    log "1. our packages and the probe, version 1"
    debs=()
    for deb in "${OUT_DIR}"/packages/distro-{base,artwork,settings,shell,store}/*.deb; do
        [[ "${deb}" == *-dbgsym_* ]] || debs+=("${deb}")
    done
    "${DEVVM}" install "${debs[@]}"
    use_repo base
    vm "sudo apt-get update -q >/dev/null && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q ${PROBE} >/dev/null && cat /usr/share/${PROBE}/version"
    vm "sudo systemctl reboot" || true
    wait_down
    for _ in $(seq 60); do vm true 2>/dev/null && break; sleep 5; done
    shell_before="$(vm "dpkg-query -W -f='\${Version}' ${DISTRO_ID}-shell")"

    log "2. a good update, from Settings > Software Update"
    # /tmp was emptied by the restart of step 1.
    vm "mkdir -p /tmp/${DISTRO_ID}-update-test && cat > /tmp/${DISTRO_ID}-update-test/press.py" < "${REPO_ROOT}/tests/vm/update/press.py"
    # The lists the daily check or Check Now would download.
    use_repo good
    vm "sudo apt-get update -q >/dev/null"
    # Apps read the accessibility switch when they start.
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
    session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
    sleep 15
    "${DEVVM}" screenshot "${SHOTS}/settings-available.png"
    press "Restart and Update"
    sleep 3
    "${DEVVM}" screenshot "${SHOTS}/settings-confirm.png"
    press "Restart and Update"
    sleep 2
    "${DEVVM}" screenshot "${SHOTS}/settings-downloading.png"
    watch_restart good
    sleep 40
    "${DEVVM}" screenshot "${SHOTS}/good-session.png"
    vm "set -e
        test \"\$(cat /usr/share/${PROBE}/version)\" = 2
        grep -qx 'Result=installed' /var/lib/${DISTRO_ID}/update-result
        sudo btrfs subvolume list -o /.snapshots | grep -q '/update-'
        ! test -e /system-update
        dpkg-query -W -f='\${Version}\n' ${DISTRO_ID}-base | grep -q '+update1'"
    log "good update installed; snapshot: $(vm "sudo btrfs subvolume list -o /.snapshots | grep -o 'update-[0-9-]*' | tr '\n' ' '")"

fi

log "3. a failing update at a restart, from Settings > Software Update"
use_repo bad
vm "sudo apt-get update -q >/dev/null"
vm "mkdir -p /tmp/${DISTRO_ID}-update-test && cat > /tmp/${DISTRO_ID}-update-test/press.py" < "${REPO_ROOT}/tests/vm/update/press.py"
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
sleep 15
"${DEVVM}" screenshot "${SHOTS}/bad-available.png"
press "Restart and Update"
sleep 3
press "Restart and Update"
watch_restart bad
sleep 40
"${DEVVM}" screenshot "${SHOTS}/bad-session.png"
vm "set -e
    test \"\$(cat /usr/share/${PROBE}/version)\" = 2
    ! test -e /etc/${PROBE}-3
    test \"\$(dpkg-query -W -f='\${Version}' ${DISTRO_ID}-shell)\" = '${shell_before}'
    grep -qx 'Result=rolled-back' /var/lib/${DISTRO_ID}/update-result
    ! test -e /system-update
    ! test -e /var/lib/${DISTRO_ID}/rollback-cleanup
    ! sudo btrfs subvolume list / | grep -q -- '-replaced-'
    dpkg --audit | (! grep -q .)"
vm "sudo journalctl -b -1 -o cat -u packagekit-offline-update.service | tail -n 20" > "${SHOTS}/bad-journal.txt" || true
log "failing update rolled back: the system is as before"
