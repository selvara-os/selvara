#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3 Block 0 item 9, notifications for updates, and the Reason= of a
# failed install (never run in a VM before this test).
#
# A reflink copy of a Nightly 2.2.1 system (the base is never written) gets
# the built packages of this branch (base, settings, shell), is pointed at a
# local test site (tests/vm/b0-kinds-site.sh: a signed release.json for
# "Nightly 3", a Security Update that contains one package that cannot be
# configured), and a notification watcher (tests/vm/notify-watch.py, a user
# service made here) records every notification the shell's server shows,
# from login on. dbus-monitor cannot be used: the shell is the server, and
# Qt hands a call to a service of the same connection over without the bus.
#
# Checks:
#   available      one notification when the update appears, naming its kind,
#                  with no package count; a second check says nothing more
#   click          the Show action opens Settings > Software Update
#   tonight        none while the update is scheduled ("Update Tonight")
#   dismissed      none while the update is dismissed
#   failure        the real failed scheduled install (the Security Update,
#                  whose package cannot be configured, chosen for tonight,
#                  then Restart Now) rolls back, writes Reason= to
#                  update-result, and the next login says once that the
#                  update could not be installed, with the reason; the
#                  Island's status is "failed"
#   no-ring        the same scheduled install when no Ring can be made (a
#                  btrfs that refuses snapshots): nothing is installed,
#                  Result=no-ring, one notification, and Settings says why
# Screenshots (software GPU) and the notification log are in log/.
#
# Usage (one VM slot):
#   B0_DIR=/scratch B0_BASE=/base B0_DEBS=/debs build/scripts/vm-slot.sh tests/vm/test-b0-notify.sh
# B0_BASE holds disk.qcow2 and efivars.fd; B0_DEBS a folder with the
# <id>-apt-source, -base, -desktop, -settings and -shell .deb files of this branch (all are installed).
# Result: log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2317,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${B0_DIR:?B0_DIR: the scratch folder}"
BASE_DIR="${B0_BASE:?B0_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${B0_DEBS:?B0_DEBS: a folder with the built packages}"
LOG="${DIR}/log"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
for part in base settings shell; do
    compgen -G "${DEBS}/${OWN}-${part}_*.deb" >/dev/null || die "B0_DEBS: no ${OWN}-${part}_*.deb in ${DEBS}"
done
rm -rf "${DIR}/vm" "${LOG}" "${DIR}/site"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
START="$(date +%s)"
# The release the site names: not the installed one (the built packages are
# Nightly 3 when NIGHTLY_NUMBER=3 was set for them).
NUMBER="${B0_RELEASE_NUMBER:-4}"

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
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap '"${DEVVM}" stop >/dev/null 2>&1' EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
wait_for() { # wait_for SECONDS COMMAND...: the command (run in the guest) succeeds
    local seconds="$1" _
    shift
    for _ in $(seq $((seconds / 5))); do
        vm "$*" >/dev/null 2>&1 && return 0
        sleep 5
    done
    return 1
}

# The site, made in the build container with a throwaway key: a release.json
# for "Nightly 3", and a package in the Security Update that fails to install.
"${REPO_ROOT}/build/scripts/container.sh" run env B0_RELEASE_NUMBER="${NUMBER}" tests/vm/b0-kinds-site.sh "$(realpath --relative-to="${REPO_ROOT}" "${DIR}")/site" "${OWN}" "${DISTRO_NAME}" "" boom \
    > "${LOG}/site.log" 2>&1 || die "the test site could not be made (log/site.log)"

if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
check boot wait_ssh
check session-start wait_session
[[ "${results[*]}" != *FAIL* ]] || finish
sleep 15

# In the home folder: it survives the restarts and the rollback.
NOTIFY_LOG="/home/${ISOTEST_USER}/.cache/b0-notify.jsonl"
# Notifications shown so far.
notifications() { vm "grep -c '\"event\": \"notify\"' ${NOTIFY_LOG} 2>/dev/null || echo 0" | tail -n 1; }
config() { session "kwriteconfig6 --file ${OWN}-shellrc --group Updates --key $1 '$2'"; }
touch_stamp() { session "touch ~/.cache/${OWN}/updates-stamp"; }

setup() {
    local deb
    tar -C "${DIR}" -cf - site | vm "sudo rm -rf /srv/b0-notify && sudo mkdir -p /srv/b0-notify && sudo tar -C /srv/b0-notify --strip-components=1 -xf - && sudo chmod -R a+rX /srv/b0-notify" || return 1
    vm "mkdir -p /tmp/b0debs"
    for deb in "${DEBS}"/*.deb; do
        "${DEVVM}" ssh "cat > /tmp/b0debs/$(basename "${deb}")" < "${deb}"
    done
    vm "sudo apt-get update -q >/dev/null 2>&1; sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/b0debs/*.deb /srv/b0-notify/debs/*.deb" > "${LOG}/install-built.txt" 2>&1 || { tail -n 15 "${LOG}/install-built.txt"; return 1; }
    vm "cd /etc/apt/sources.list.d && for f in ${OWN}.sources ${OWN}-nightly.sources ${OWN}-stable.sources; do [ -f \$f ] || continue; sudo sed -i -e 's|^URIs:.*|URIs: file:/srv/b0-notify/selvara|' -e 's|^Signed-By:.*|Signed-By: /srv/b0-notify/key.pgp|' \$f; done"
    vm "printf 'Types: deb\nURIs: file:/srv/b0-notify/security\nSuites: trixie-security\nComponents: main\nSigned-By: /srv/b0-notify/key.pgp\n' | sudo tee /etc/apt/sources.list.d/b0-security.sources >/dev/null"
    "${DEVVM}" ssh "cat > /tmp/atspi-press.py" < "${HERE}/atspi-press.py"
    vm "mkdir -p ~/.local/lib/b0 ~/.cache"
    "${DEVVM}" ssh "cat > ~/.local/lib/b0/notify-watch.py" < "${HERE}/notify-watch.py"
    # A watcher that starts with every login and records the notifications.
    vm "mkdir -p ~/.config/systemd/user/default.target.wants && cat > ~/.config/systemd/user/b0-notify-watch.service <<'UNIT'
[Unit]
Description=Records the notifications of this session (test)
[Service]
ExecStart=/usr/bin/python3 -I %h/.local/lib/b0/notify-watch.py ${NOTIFY_LOG}
Restart=on-failure
[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload && systemctl --user enable b0-notify-watch.service" || return 1
    # The daily check on: that is the switch that asks to be told.
    vm "mkdir -p ~/.config && kwriteconfig6 --file ${OWN}rc --group Updates --key CheckDaily true" || return 1
    vm "sudo rm -f ${NOTIFY_LOG}"
    vm "sudo systemctl reboot" >/dev/null 2>&1
    sleep 30
    wait_ssh && wait_session || return 1
    sleep 25
    "${DEVVM}" ssh "cat > /tmp/atspi-press.py" < "${HERE}/atspi-press.py"
    vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    vm "systemctl --user is-active b0-notify-watch.service" || return 1
    wait_for 60 "grep -q '\"event\": \"registered\"' ${NOTIFY_LOG}" || { echo "the watcher did not register"; vm "cat ${NOTIFY_LOG}"; return 1; }
    vm "cat ${NOTIFY_LOG}"
    echo "notifications at login: $(notifications)"
}

tools() {
    "${DEVVM}" ssh "cat > /tmp/atspi-press.py" < "${HERE}/atspi-press.py"
    vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
}
press() { session "python3 -I /tmp/atspi-press.py ${OWN}-settings '$1'"; }
dump() { session "python3 -I /tmp/atspi-press.py ${OWN}-settings --dump" > "$1" 2>&1; }
open_page() {
    vm "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-settings( |\$)'" >/dev/null 2>&1
    sleep 2
    session "systemd-run --user --quiet --collect ${OWN}-settings kcm_${OWN}_updates" >/dev/null 2>&1
    sleep 15
}

available() {
    local before
    before="$(notifications)"
    vm "sudo apt-get update -q" > "${LOG}/apt-update.txt" 2>&1 || { tail -n 15 "${LOG}/apt-update.txt"; return 1; }
    vm "/usr/libexec/${OWN}/updates-count status" | tee "${LOG}/updates-count.txt"
    sleep 25
    vm "cat ${NOTIFY_LOG}" > "${LOG}/notify-available.txt"
    [[ "$(notifications)" -eq $((before + 1)) ]] || { echo "expected exactly one new notification (${before} before, $(notifications) now)"; return 1; }
    grep -q "Nightly ${NUMBER}" "${LOG}/notify-available.txt" || { echo "the notification does not name the update"; return 1; }
    grep -qi 'available' "${LOG}/notify-available.txt" || { echo "the notification does not say it is available"; return 1; }
    if grep -Eiq '[0-9]+ (updates|packages|aggiornamenti|pacchetti)' "${LOG}/notify-available.txt"; then echo "a package count is shown"; return 1; fi
    # A second check of the same update tells nothing more.
    vm "sudo apt-get update -q >/dev/null 2>&1; sudo touch /var/lib/apt/lists" ; touch_stamp
    sleep 20
    [[ "$(notifications)" -eq $((before + 1)) ]] || { echo "a second notification for the same update ($(notifications))"; return 1; }
}

click() {
    local id
    # The identifier the notification server gave (the method_return after
    # the Notify call), as the shell's own click handler sends it back.
    local path
    id="$(vm "grep '\"event\": \"notify\"' ${NOTIFY_LOG} | grep 'Nightly ${NUMBER}' | tail -n 1 | sed -n 's/.*\"id\": \([0-9]*\).*/\1/p'" | tail -n 1)"
    path="$(vm "cat ${NOTIFY_LOG}.path 2>/dev/null || echo /org/freedesktop/Notifications" | tail -n 1)"
    echo "notification id: ${id} (manager at ${path})"
    [[ "${id}" =~ ^[0-9]+$ && "${path}" == /* ]] || return 1
    vm "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-settings( |\$)'" >/dev/null 2>&1
    sleep 2
    # The click on the banner: the server is told which action, and sends
    # ActionInvoked itself.
    session "gdbus call --session --dest org.freedesktop.Notifications --object-path ${path} --method org.kde.NotificationManager.InvokeAction ${id} default"
    wait_for 40 "pgrep -u ${ISOTEST_USER} -af '${OWN}-settings.*kcm_${OWN}_updates'" || { echo "Settings did not open"; return 1; }
    sleep 10
    shot "notify-click-opened"
    dump "${LOG}/names-click.txt"
    grep -q "Nightly ${NUMBER}" "${LOG}/names-click.txt"
}

tonight() {
    local before name
    config LastNotified ""
    open_page
    dump "${LOG}/names-tonight-before.txt"
    name="$(grep -o "Install [^\"]*Nightly ${NUMBER}[^\"]* tonight" "${LOG}/names-tonight-before.txt" | head -n 1)"
    [[ -n "${name}" ]] || { echo "no Update Tonight button for Nightly ${NUMBER}"; return 1; }
    press "${name}" || return 1
    wait_for 240 "test -L /system-update" || { echo "the update was not set up"; return 1; }
    sleep 10
    before="$(notifications)"
    config LastNotified ""
    touch_stamp
    vm "sudo touch /var/lib/apt/lists/lock"
    sleep 25
    [[ "$(notifications)" -eq "${before}" ]] || { echo "a notification while the update is scheduled"; vm "tail -n 30 ${NOTIFY_LOG}"; return 1; }
    shot "notify-scheduled"
}

dismissed() {
    local before sig
    # Cancel Update puts it back; dismissing hides it (the Island's X).
    open_page
    press "Cancel Update" >/dev/null 2>&1
    wait_for 60 "test ! -L /system-update" || { echo "the update was not cancelled"; return 1; }
    sleep 8
    sig="$(vm "/usr/libexec/${OWN}/updates-count status | sed -n 's/^signature=//p'" | tail -n 1)"
    echo "signature: ${sig}"
    [[ -n "${sig}" ]] || return 1
    config Dismissed "${sig}"
    config LastNotified ""
    before="$(notifications)"
    touch_stamp
    vm "sudo touch /var/lib/apt/lists/lock"
    sleep 25
    [[ "$(notifications)" -eq "${before}" ]] || { echo "a notification for a dismissed update"; vm "tail -n 30 ${NOTIFY_LOG}"; return 1; }
    config Dismissed ""
}

# schedule_and_restart: the Security Update chosen for tonight, then Restart
# Now on the page (the user's restart; "tonight" also installs at the next
# restart), and the VM back with its session.
schedule_and_restart() {
    local tag="$1" name
    open_page
    dump "${LOG}/names-${tag}-before.txt"
    name="$(grep -o 'Install Security Update [^"]* tonight' "${LOG}/names-${tag}-before.txt" | head -n 1)"
    [[ -n "${name}" ]] || { echo "no Update Tonight button for the Security Update"; return 1; }
    press "${name}" || return 1
    wait_for 240 "test -L /system-update" || { echo "the update was not set up"; return 1; }
    sleep 8
    open_page
    dump "${LOG}/names-${tag}-scheduled.txt"
    shot "${tag}-scheduled"
    press "Restart Now" || return 1
    sleep 3
    # The confirmation of the restart (apps will close).
    press "Restart and Update" || return 1
    echo "restart asked at $(date +%T)"
    sleep 60
    if ! wait_ssh || ! wait_session; then echo "the VM did not come back"; return 1; fi
    sleep 45
    # /tmp is emptied by the restart.
    tools
}

failure() {
    local before reason
    before="$(vm "cat /var/lib/${OWN}/update-result 2>/dev/null | head -n 1")"
    echo "result before: ${before:-none}"
    config LastNotified ""
    vm "dpkg-query -W -f='\${Version}\n' b0-sec b0-boom" | tee "${LOG}/versions-before-failure.txt"
    schedule_and_restart failure || return 1
    vm "cat /var/lib/${OWN}/update-result" | tee "${LOG}/update-result.txt"
    grep -Eq '^Result=(rolled-back|failed)$' "${LOG}/update-result.txt" || { echo "the result is not a failure"; return 1; }
    grep -q '^Reason=.\+' "${LOG}/update-result.txt" || { echo "no Reason= in update-result"; return 1; }
    vm "cat ${NOTIFY_LOG}" > "${LOG}/notify-failure.txt"
    vm "dpkg-query -W -f='\${Version}\n' b0-sec b0-boom" | tee "${LOG}/versions-after-failure.txt"
    vm "sudo journalctl -b -1 -u packagekit-offline-update.service --no-pager" > "${LOG}/offline-update-failure.txt" 2>&1
    shot "notify-failure"
    grep -q "couldn't be installed\|non è stato possibile installare\|non è stato installato" "${LOG}/notify-failure.txt" || { echo "no failure notification"; tail -n 30 "${LOG}/notify-failure.txt"; return 1; }
    [[ "$(grep -c "couldn't be installed" "${LOG}/notify-failure.txt")" -eq 1 ]] || { echo "more than one failure notification"; return 1; }
    # The notification carries the reason written by the install.
    reason="$(sed -n 's/^Reason=//p' "${LOG}/update-result.txt" | cut -c1-40)"
    grep "couldn't be installed" "${LOG}/notify-failure.txt" | grep -qF "${reason}" || { echo "the notification does not give the reason"; return 1; }
    # Rolled back: the packages are as before.
    diff -q "${LOG}/versions-before-failure.txt" "${LOG}/versions-after-failure.txt" || { echo "the packages changed"; return 1; }
    vm "/usr/libexec/${OWN}/updates-count status" | tee "${LOG}/status-after-failure.txt"
    grep -q '^failed=\|^status=failed\|failed' "${LOG}/status-after-failure.txt" || echo "note: the status does not say failed"
    open_page
    dump "${LOG}/names-failure-after.txt"
    shot "failure-settings"
    grep -q "The last update couldn't be installed" "${LOG}/names-failure-after.txt" || { echo "no failure message in Settings"; return 1; }
}

no_ring() {
    local before
    before="$(notifications)"
    vm "sudo ls /.snapshots | grep -c '^ring-' || true" | tee "${LOG}/rings-before-no-ring.txt"
    # A btrfs that refuses to make a snapshot, like a full disk (as in the
    # 2.2.2 test). It stays until the system is back.
    vm "sudo mv /usr/bin/btrfs /usr/bin/btrfs.real && printf '#!/bin/sh\nif [ \"\$1\" = subvolume ] && [ \"\$2\" = snapshot ]; then echo \"ERROR: stub: no space left on device\" >&2; exit 1; fi\nexec /usr/bin/btrfs.real \"\$@\"\n' | sudo tee /usr/bin/btrfs >/dev/null && sudo chmod 755 /usr/bin/btrfs" || return 1
    vm "dpkg-query -W -f='\${Version}\n' b0-sec b0-boom" > "${LOG}/versions-before-no-ring.txt"
    schedule_and_restart no-ring || { vm "sudo mv -f /usr/bin/btrfs.real /usr/bin/btrfs"; return 1; }
    vm "sudo mv -f /usr/bin/btrfs.real /usr/bin/btrfs"
    vm "cat /var/lib/${OWN}/update-result" | tee "${LOG}/update-result-no-ring.txt"
    vm "sudo journalctl -b -1 -u packagekit-offline-update.service --no-pager" > "${LOG}/offline-update-no-ring.txt" 2>&1
    vm "dpkg-query -W -f='\${Version}\n' b0-sec b0-boom" > "${LOG}/versions-after-no-ring.txt"
    vm "sudo ls /.snapshots | grep -c '^ring-' || true" | tee "${LOG}/rings-after-no-ring.txt"
    vm "cat ${NOTIFY_LOG}" > "${LOG}/notify-no-ring.txt"
    grep -q '^Result=no-ring$' "${LOG}/update-result-no-ring.txt" || { echo "the result is not no-ring"; return 1; }
    diff -q "${LOG}/versions-before-no-ring.txt" "${LOG}/versions-after-no-ring.txt" || { echo "something was installed"; return 1; }
    diff -q "${LOG}/rings-before-no-ring.txt" "${LOG}/rings-after-no-ring.txt" || { echo "a Ring appeared"; return 1; }
    [[ "$(notifications)" -eq $((before + 1)) ]] || { echo "expected one notification (${before} before, $(notifications) now)"; return 1; }
    tail -n 5 "${LOG}/notify-no-ring.txt" | grep '"event": "notify"' | tail -n 1 | grep -q "couldn't be installed" || { echo "the notification is not the failure"; return 1; }
    open_page
    dump "${LOG}/names-no-ring-after.txt"
    shot "no-ring-settings"
    grep -q "The last update wasn't installed: " "${LOG}/names-no-ring-after.txt" || { echo "no no-ring message in Settings"; return 1; }
}

check setup setup
check available available
check click click
check tonight tonight
check dismissed dismissed
check failure failure
check no-ring no_ring
finish
