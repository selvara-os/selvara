#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The update from Settings > Software Update with package
# lists that are out of date (Davide, 22 Nov: a tester on 2.2.1 could not
# update to 2.2.2, "unmet dependencies", until he ran "sudo apt update").
#
# The base is a real installed system (a reflink copy; the original is
# never written). A local copy of the update site is served to it; with
# T_STALE=1 only our own list is downloaded again, so Debian's lists stay
# the ones on the disk (or the ones of T_STALE_LISTS, a tar of Debian list
# files from before Debian 13.8): our new packages are known, the Debian
# versions they were built against are not. Then the update is started
# from the screen like a person (Check Now first only with T_CHECK_FIRST=1),
# and the run records either the restart and the installed system (version,
# result, Ring, removals, the session with its KWin effects) or the
# message the page shows instead.
#
# Usage (one big VM slot):
#   T_DIR=/scratch T_BASE=/folder/with/disk.qcow2 T_SITE=/path/site.tar.gz \
#     VM_SIZE=big build/scripts/vm-slot.sh tests/vm/test-n223.sh
#   T_NEW            the selvara-base version expected after the update; empty:
#                    the update is expected not to install (a reproduction)
#   T_STALE=1        download only our list again, keep Debian's as they are
#   T_STALE_LISTS    tar of /var/lib/apt/lists Debian files to put back first
#   T_SAVE_LISTS     write the guest's Debian list files to this tar first
#   T_CHECK_FIRST=1  press Check Now before Restart and Update
#   T_DEBS           folder of .deb files (and helper scripts) copied to the guest
#                    (T_DEBS_INSTALL=0: only copied to /tmp/stale-debs, for T_PRE)
#   T_PRE            a command run as root in the guest before the run
#   T_KEEP=1         leave the VM disk in T_DIR/vm (for a next run)
#   T_BLOCK_FIRST    host names made unreachable for a first attempt, whose
#                    refresh must fail with its own message; then unblocked
#   T_RETRY_WITH_CHECK=1  after a message, press Check Now and try again
#   T_LOCKSTEP_FIRST=1  first the old updater with the out-of-date lists: none
#                    of ours may move; then apt-get update and the real attempt
#   T_CONFLICT=1     after the update, a part of ours that cannot move: the
#                    page must name it and what it needs
#   T_TEST_KEY=0     the site is signed with the release key (default: the
#                    test key of build/scripts/test-key.sh, trusted by the guest)
# Result: T_DIR/log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${T_DIR:?T_DIR: the scratch folder}"
BASE_DIR="${T_BASE:?T_BASE: the folder with disk.qcow2 and efivars.fd}"
SITE="${T_SITE:?T_SITE: the site.tar.gz to serve}"
NEW="${T_NEW:-}"
LOG="${DIR}/log"
HTTP_PORT=$((8670 + ${DEVVM_SLOT:-1}))
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_MEMORY_MB="${DEVVM_SLOT_MEMORY_MB:-4096}" DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
UPD="${REPO_ROOT}/tests/vm/update"
# shellcheck source=update/test-key.sh
. "${UPD}/test-key.sh"
ID="${DISTRO_ID}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
[[ -r "${SITE}" ]] || die "no site ${SITE}"
rm -rf "${DIR}/vm" "${LOG}" "${DIR}/www"
install -d "${DIR}/vm" "${LOG}" "${DIR}/www"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
START="$(date +%s)"

vm() { timeout 300 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
press() { session "python3 -I /tmp/ui-test/press.py '*' '$1' ${2:-60}"; }
names() { session "python3 -I /tmp/ui-test/names.py '*'" 2>/dev/null; }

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
cleanup() {
    "${DEVVM}" stop >/dev/null 2>&1 || true
    kill "${SERVER:-0}" 2>/dev/null || true
    [[ "${T_KEEP:-0}" == 1 ]] || rm -f "${DIR}/vm/disk.qcow2"
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    cleanup
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap cleanup EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_down() { for _ in $(seq 150); do vm true 2>/dev/null || return 0; sleep 2; done; return 1; }
wait_session() {
    for _ in $(seq 80); do
        vm "pgrep -u ${ISOTEST_USER} -x ${ID}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
push_helpers() {
    vm "mkdir -p /tmp/ui-test"
    local f
    for f in press.py names.py; do vm "cat > /tmp/ui-test/${f}" < "${UPD}/${f}"; done
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
}
# The versions that matter, what apt knows of KWin and how old Debian's
# lists are.
state() {
    vm "grep ^VERSION= /etc/os-release; cat /var/lib/${ID}/update-result 2>/dev/null | head -n 1
        dpkg-query -W ${ID}-base ${ID}-desktop ${ID}-settings ${ID}-decoration ${ID}-rounded-corners ${ID}-window-motion ${ID}-quicklook kwin-wayland 2>&1
        apt-cache policy kwin-wayland | head -n 8
        for f in /var/lib/apt/lists/*_InRelease; do printf '%s %s\n' \"\$(sed -n 's/^Date: //p' \"\$f\" | head -n 1)\" \"\${f##*/}\"; done
        sudo ls /.snapshots 2>/dev/null | grep '^ring-' | tail -n 3"
}

# probe_repo: two parts of ours at version 1 (installed by T_CONFLICT) and a
# flat repository with version 2 of both, the first needing a KWin that no
# server has; served next to the site.
probe_repo() {
    "${REPO_ROOT}/build/scripts/container.sh" run bash -c "set -e; w=\$(mktemp -d); out=/src/${DIR#"${REPO_ROOT}"/}/www/probe; mkdir -p \"\${out}\" /src/${DIR#"${REPO_ROOT}"/}/probe1
        mk() { mkdir -p \"\$w/\$1-\$2/DEBIAN\"; printf 'Package: %s\nVersion: %s\nArchitecture: all\nMaintainer: Test <nobody@example.invalid>\n%sDescription: test part\n test part of the stale-lists test\n' \"\$1\" \"\$2\" \"\$3\" > \"\$w/\$1-\$2/DEBIAN/control\"; dpkg-deb --root-owner-group -b \"\$w/\$1-\$2\" \"\$4/\$1_\$2_all.deb\" >/dev/null; }
        mk ${ID}-conflictprobe 1 '' /src/${DIR#"${REPO_ROOT}"/}/probe1
        mk ${ID}-conflictprobe-two 1 '' /src/${DIR#"${REPO_ROOT}"/}/probe1
        mk ${ID}-conflictprobe 2 'Depends: kwin-wayland (= 9:9)\n' \"\${out}\"
        mk ${ID}-conflictprobe-two 2 '' \"\${out}\"
        cd \"\${out}\" && apt-ftparchive packages . > Packages && apt-ftparchive release . > Release" > "${LOG}/probe-repo.txt" 2>&1
    vm 'rm -rf /tmp/stale-probe && mkdir -p /tmp/stale-probe'
    local deb
    for deb in "${DIR}"/probe1/*.deb; do vm "cat > /tmp/stale-probe/${deb##*/}" < "${deb}"; done
}

# ---- the site --------------------------------------------------------------
tar -xzf "${SITE}" -C "${DIR}/www"
find "${DIR}/www" -exec touch {} +
python3 -I -m http.server "${HTTP_PORT}" --bind 127.0.0.1 --directory "${DIR}/www" > "${LOG}/http.log" 2>&1 &
SERVER=$!
sleep 1
REPO_URL="http://10.0.2.2:${HTTP_PORT}/"

"${DEVVM}" start
check boot wait_ssh
check session wait_session
if [[ "${results[*]}" == *FAIL* ]]; then finish; fi
sleep 20
push_helpers
T0="$(vm "date '+%Y-%m-%d %H:%M:%S'")"

if [[ -n "${T_SAVE_LISTS:-}" ]]; then
    vm 'cd /var/lib/apt/lists && sudo tar -cf - $(ls | grep -E "^deb\.debian\.org_")' > "${T_SAVE_LISTS}"
fi
if [[ -n "${T_STALE_LISTS:-}" ]]; then
    vm 'cd /var/lib/apt/lists && sudo rm -f deb.debian.org_* && sudo tar -xf - && sudo rm -f /var/cache/apt/*.bin' < "${T_STALE_LISTS}"
fi
if [[ "${T_OWN_SOURCES:-0}" == 1 ]]; then
    # The system's own sources as they are (a Nightly 1 install follows the
    # Beta suite only), each pointed at the local copy of the site.
    vm "for f in /etc/apt/sources.list.d/${ID}.sources /etc/apt/sources.list.d/${ID}-nightly.sources; do [ -e \"\$f\" ] && sudo sed -i 's#^URIs: .*#URIs: ${REPO_URL}#' \"\$f\"; done
        head -n 50 /etc/apt/sources.list.d/${ID}*.sources" > "${LOG}/sources.txt" 2>&1
else
# Our site at the local copy, nightly channel, as tests/vm/test-n22.sh.
vm "sudo ${ID}-nightly enable >/dev/null; sudo sed -i 's#^URIs: .*#URIs: ${REPO_URL}#' /etc/apt/sources.list.d/${ID}-nightly.sources
    grep -q '^Enabled' /etc/apt/sources.list.d/${ID}.sources || echo 'Enabled: no' | sudo tee -a /etc/apt/sources.list.d/${ID}.sources >/dev/null
    cat /etc/apt/sources.list.d/${ID}-nightly.sources" > "${LOG}/sources.txt" 2>&1
fi
if [[ "${T_TEST_KEY:-1}" == 1 ]]; then
    trust_test_key vm > "${LOG}/test-key.txt" 2>&1
fi
if [[ "${T_STALE:-0}" == 1 ]]; then
    # Only our list: Debian's stay as they are.
    vm "sudo apt-get update -q -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/${ID}-nightly.sources -o Dir::Etc::sourceparts=/nonexistent -o APT::Get::List-Cleanup=0" > "${LOG}/apt-update.txt" 2>&1 || true
else
    vm "sudo apt-get update -q" > "${LOG}/apt-update.txt" 2>&1 || true
fi
if [[ -n "${T_DEBS:-}" ]]; then
    vm 'rm -rf /tmp/stale-debs && mkdir -p /tmp/stale-debs'
    for deb in "${T_DEBS}"/*; do vm "cat > /tmp/stale-debs/${deb##*/}" < "${deb}"; done
    if [[ "${T_DEBS_INSTALL:-1}" == 1 ]]; then
        vm 'sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-download /tmp/stale-debs/*.deb; rm -rf ~/.cache/*/qmlcache' > "${LOG}/debs.txt" 2>&1
    fi
fi
if [[ -n "${T_PRE:-}" ]]; then
    vm "sudo bash -c $(printf '%q' "${T_PRE}")" > "${LOG}/pre.txt" 2>&1 || true
fi
state > "${LOG}/state-before.txt" 2>&1
vm 'LC_ALL=C apt-get -s full-upgrade 2>&1 | grep -E "^(Inst|Remv)|upgraded|unmet|^E:|kept back" ' > "${LOG}/sim-before.txt" 2>&1

# ---- the update, from the screen -------------------------------------------
# T_FROM_DOCK=1: opened the way a person does, from the dock's update item
# and its list entry; otherwise started directly.
if [[ "${T_FROM_DOCK:-0}" == 1 ]]; then
    { press "Security Update" && sleep 2 && { session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' 'Settings, Selvara Update available' 10" || session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' 'Settings, Security Update available' 10"; }; } > "${LOG}/press-dock.txt" 2>&1 \
        || session "systemd-run --user --quiet --collect --unit=stale-updates ${ID}-settings kcm_${ID}_updates"
else
    session "systemd-run --user --quiet --collect --unit=stale-updates ${ID}-settings kcm_${ID}_updates"
fi
sleep 12
shot settings-open
names > "${LOG}/settings-open-names.txt" 2>&1 || true
if [[ "${T_CHECK_FIRST:-0}" == 1 ]]; then
    press "Check Now" > "${LOG}/press-check.txt" 2>&1 || true
    sleep 5
fi
found() {
    for _ in $(seq 60); do
        names > "${LOG}/settings-names.txt" || true
        grep -q $'^button\tRestart and Update$' "${LOG}/settings-names.txt" && return 0
        sleep 3
    done
    return 1
}
# attempt TAG: Restart and Update (and its confirmation); sets outcome to
# "restart" (the computer restarts), "message" (the page says why not) or
# "none". Evidence: TAG-*.
attempt() {
    local tag="$1" i
    check "found-${tag}" found
    if [[ "${results[-1]}" == "FAIL found-${tag}" ]]; then shot "${tag}-no-button"; outcome=none; return; fi
    shot "${tag}-ready"
    session "python3 -I /tmp/ui-test/names.py '*' 600 0.5" > "${LOG}/${tag}-progress.txt" 2>&1 &
    PROGRESS=$!
    press "Restart and Update" > "${LOG}/${tag}-press-1.txt" 2>&1
    sleep 3
    shot "${tag}-confirm"
    press "Restart and Update" > "${LOG}/${tag}-press-2.txt" 2>&1
    outcome=none
    for i in $(seq "${ATTEMPT_POLLS:-200}"); do
        if ! vm true 2>/dev/null; then outcome=restart; break; fi
        if (( i % 10 == 0 )); then shot "${tag}-wait-$(printf '%03d' "${i}")"; fi
        if names 2>/dev/null | grep -v $'^button\t' | grep -qiE "can't be installed|could not be|couldn't be|not be reached|connected to the internet|unmet|Nothing was installed"; then
            outcome=message
            break
        fi
        sleep 3
    done
    kill "${PROGRESS}" 2>/dev/null || true
    echo "${tag} outcome: ${outcome}" | tee -a "${LOG}/outcome.txt"
    if [[ "${outcome}" == message ]]; then
        sleep 2
        shot "${tag}-message"
        names > "${LOG}/${tag}-message-names.txt"
        vm "journalctl -o short-iso --no-pager --since '${T0}' -u packagekit.service" > "${LOG}/${tag}-packagekit-journal.txt" 2>&1
        vm 'sudo cat /var/lib/PackageKit/prepared-update 2>/dev/null; ls -l /system-update 2>&1' > "${LOG}/${tag}-prepared.txt" 2>&1
        # Show Details, for the whole report on the screen.
        press "Show Details" 10 > /dev/null 2>&1 && { sleep 2; shot "${tag}-details"; names > "${LOG}/${tag}-details-names.txt"; }
    fi
}
outcome=none
if [[ -n "${T_BLOCK_FIRST:-}" ]]; then
    # The servers of T_BLOCK_FIRST do not answer (a refused proxy for them): the
    # refresh before the update fails, and the page must say so.
    vm "for h in ${T_BLOCK_FIRST}; do printf 'Acquire::http::Proxy::%s \"http://127.0.0.1:9\";\n' \"\$h\"; done | sudo tee /etc/apt/apt.conf.d/99stale-block" > "${LOG}/block.txt" 2>&1
    attempt blocked
    blocked_message() {
        [[ "${outcome}" == message ]] || { echo "outcome ${outcome}"; return 1; }
        grep -v '^button' "${LOG}/blocked-message-names.txt" | grep -E "Nothing was installed|Non è stato installato nulla"
        ! vm 'test -L /system-update'
    }
    check refresh-failure-shown blocked_message
    vm "sudo rm -f /etc/apt/apt.conf.d/99stale-block" >> "${LOG}/block.txt" 2>&1
    if [[ "${outcome}" == restart ]]; then finish; fi
    session "systemctl --user stop stale-updates.service" >/dev/null 2>&1
    sleep 2
    session "systemd-run --user --quiet --collect --unit=stale-updates ${ID}-settings kcm_${ID}_updates"
    sleep 12
fi
if [[ "${T_LOCKSTEP_FIRST:-0}" == 1 ]]; then
    # The old updater with out-of-date lists and a release in lockstep
    # (ADR-0722): it may install Debian's updates, but no part of ours
    # moves, and the desktop keeps working. Then the lists are refreshed
    # (what apt's daily timer or Check Now does) and the update goes in.
    own_versions() { vm "dpkg-query -W '${ID}-*' 2>/dev/null | sort"; }
    own_versions > "${LOG}/lockstep-own-before.txt"
    ATTEMPT_POLLS=60 attempt lockstep
    # Nothing to press is also an answer: nothing is offered.
    for i in "${!results[@]}"; do
        [[ "${results[$i]}" != "FAIL found-lockstep" ]] || results[i]="PASS found-lockstep (nothing offered)"
    done
    if [[ "${outcome}" == restart ]]; then
        for _ in $(seq 300); do vm true 2>/dev/null && break; sleep 3; done
        wait_session
        sleep 30
        push_helpers
    fi
    own_versions > "${LOG}/lockstep-own-after.txt"
    none_moved() { diff "${LOG}/lockstep-own-before.txt" "${LOG}/lockstep-own-after.txt"; }
    check lockstep-none-moved none_moved
    lockstep_session() {
        vm "pgrep -a ${ID}-shell | head -n 1" || return 1
        session "qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadedEffects 2>/dev/null | tr '\n' ' '" | grep -q 'shapecorners'
    }
    check lockstep-session-works lockstep_session
    shot lockstep-desktop
    vm "sudo apt-get update -q" > "${LOG}/lockstep-refresh.txt" 2>&1
    session "systemctl --user stop stale-updates.service" >/dev/null 2>&1
    sleep 2
    session "systemd-run --user --quiet --collect --unit=stale-updates ${ID}-settings kcm_${ID}_updates"
    sleep 12
fi
attempt first
if [[ "${outcome}" == message && "${T_RETRY_WITH_CHECK:-0}" == 1 ]]; then
    # What a tester can do on an updater that does not refresh by itself.
    press "Check Now" > "${LOG}/press-check-retry.txt" 2>&1 || true
    sleep 20
    shot after-check-now
    attempt second
fi
state > "${LOG}/state-mid.txt" 2>&1 || true

if [[ "${outcome}" == restart ]]; then
    n=0
    for _ in $(seq 300); do
        n=$((n + 1))
        (( n % 4 )) || "${DEVVM}" screenshot "${LOG}/restart-$(printf '%03d' "${n}").png" >/dev/null 2>&1 || true
        vm true 2>/dev/null && break
        sleep 3
    done
    check back wait_session
    sleep 30
    push_helpers
    state > "${LOG}/state-after.txt" 2>&1
    # The first start after the update (ADR-0570): a normal one, on Wayland,
    # with What's new shown.
    vm "cat /proc/cmdline; loginctl show-session \$(loginctl list-sessions --no-legend | awk '\$3 == \"${ISOTEST_USER}\" { print \$1; exit }') -p Type; sudo grub-editenv /boot/efi/EFI/${ID}/grubenv list; sudo journalctl -b -1 -o cat --no-pager | grep -a -i -E 'boot-ok|boot_pending' | tail -n 20" > "${LOG}/first-start.txt" 2>&1
    names > "${LOG}/first-start-names.txt" 2>&1 || true
    shot first-start
    check first-start-normal bash -c "! grep -qw nomodeset '${LOG}/first-start.txt' && grep -qx 'Type=wayland' '${LOG}/first-start.txt'"
    # What's new is the Welcome app's window at the first login.
    check first-start-whatsnew vm "pgrep -u ${ISOTEST_USER} -x ${ID}-welcome"
    vm "sudo journalctl -b -1 -o cat --no-pager | grep -E 'offline-update:|pk-offline-update|rings'" > "${LOG}/offline-journal.txt" 2>&1
    vm "grep -h ' remove \| purge ' /var/log/dpkg.log | awk -v t='${T0}' '\$1\" \"\$2 >= t'" > "${LOG}/removals.txt" 2>&1
    vm 'LC_ALL=C apt-get -s full-upgrade 2>&1 | grep -E "^(Inst|Remv)|upgraded|unmet|^E:"' > "${LOG}/sim-after.txt" 2>&1
fi

if [[ -n "${NEW}" ]]; then
    on_new() {
        [[ "${outcome}" == restart ]] || { echo "no restart: ${outcome}"; cat "${LOG}"/*-message-names.txt 2>/dev/null | grep -v '^button' | tail -n 15; return 1; }
        local v
        v="$(vm "dpkg-query -W -f='\${Version}' ${ID}-base")"
        [[ "${v}" == "${NEW}" ]] || { echo "${ID}-base is ${v}, not ${NEW}"; return 1; }
        vm "grep -qx 'Result=installed' /var/lib/${ID}/update-result"
    }
    check installed on_new
    nothing_removed() {
        [[ -s "${LOG}/removals.txt" ]] && { cat "${LOG}/removals.txt"; return 1; }
        # Every own package is at the newest version the site has.
        vm "LC_ALL=C apt list --upgradable 2>/dev/null | grep '^${ID}' && exit 1 || exit 0"
    }
    check nothing-removed nothing_removed
    ring_made() {
        grep -q 'made the ring' "${LOG}/offline-journal.txt" 2>/dev/null && return 0
        # Installed in the session (Install Now): a new Ring in the list.
        [[ "$(grep -c '^ring-' "${LOG}/state-after.txt")" -gt "$(grep -c '^ring-' "${LOG}/state-before.txt")" ]] \
            || ! diff <(grep '^ring-' "${LOG}/state-before.txt") <(grep '^ring-' "${LOG}/state-after.txt") >/dev/null \
            || { cat "${LOG}/offline-journal.txt" 2>/dev/null; return 1; }
    }
    check ring ring_made
    session_works() {
        local effects
        effects="$(session "qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadedEffects 2>/dev/null | tr '\n' ' '")"
        echo "effects: ${effects}"
        vm "dpkg-query -W ${ID}-decoration ${ID}-rounded-corners ${ID}-window-motion kwin-wayland"
        session "qdbus6 org.kde.KWin /KWin org.kde.KWin.supportInformation 2>/dev/null | grep -iE 'decoration|plugin:' | head -n 6"
        vm "pgrep -a ${ID}-shell | head -n 1" || return 1
        grep -q 'roundedcorners\|shapecorners' <<< "${effects}" || { echo "rounded corners effect not loaded"; return 1; }
        grep -qi "${ID}" <<< "${effects}" || { echo "no ${ID} effect loaded"; return 1; }
    }
    check session-after session_works
    session "systemd-run --user --quiet --collect --unit=stale-about ${ID}-settings kcm_${ID}_about" >/dev/null 2>&1
    sleep 10
    shot after-about
    names > "${LOG}/about-names.txt" 2>&1
    session "systemctl --user stop stale-about.service" >/dev/null 2>&1
    shot after-desktop
    if [[ "${T_CONFLICT:-0}" == 1 && "${outcome}" == restart ]]; then
        # A part of ours whose newer version needs what no server has: the
        # update must stop with the parts named in words (ADR-0722).
        probe_repo
        vm "echo 'deb [trusted=yes] ${REPO_URL}probe ./' | sudo tee /etc/apt/sources.list.d/stale-probe.list >/dev/null
            sudo dpkg -i /tmp/stale-probe/${ID}-conflictprobe_1_all.deb /tmp/stale-probe/${ID}-conflictprobe-two_1_all.deb" > "${LOG}/probe-install.txt" 2>&1
        session "systemctl --user stop stale-updates.service" >/dev/null 2>&1
        session "systemd-run --user --quiet --collect --unit=stale-updates ${ID}-settings kcm_${ID}_updates"
        sleep 12
        # The Nightly 3 updater with Debian's servers unreachable: Check Now
        # must say which server did not answer (ADR-0722).
        # (A refused proxy per host: /etc/hosts does not win over the
        # resolver on this system.)
        vm "printf 'Acquire::http::Proxy::%s \"http://127.0.0.1:9\";\n' deb.debian.org security.debian.org | sudo tee /etc/apt/apt.conf.d/99stale-block >/dev/null"
        press "Check Now" > "${LOG}/blocked-check.txt" 2>&1 || true
        sleep 25
        shot blocked-check
        names > "${LOG}/blocked-check-names.txt" 2>&1
        blocked_named() { grep -v '^button' "${LOG}/blocked-check-names.txt" | grep -E "could not be downloaded from .*deb\.debian\.org"; }
        check refresh-failure-named blocked_named
        vm "sudo rm -f /etc/apt/apt.conf.d/99stale-block"
        press "Check Now" > "${LOG}/probe-check.txt" 2>&1 || true
        sleep 20
        attempt conflict
        conflict_named() {
            [[ "${outcome}" == message ]] || { echo "outcome ${outcome}"; return 1; }
            grep -v '^button' "${LOG}/conflict-message-names.txt" | grep -F "${ID}-conflictprobe needs kwin-wayland version 9:9"
            ! vm 'test -L /system-update'
        }
        check conflict-parts-named conflict_named
    fi
else
    reproduced() {
        [[ "${outcome}" == message ]] || { echo "outcome ${outcome}"; return 1; }
        cat "${LOG}"/*-message-names.txt | grep -v '^button' | grep -iE "can't|could|couldn't|reached|unmet"
    }
    check reproduced reproduced
fi
finish
