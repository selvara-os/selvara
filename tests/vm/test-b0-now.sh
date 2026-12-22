#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3 Block 0 item 7: a Quick Fix and a Security Update install right
# away from Settings > Software Update, with a Ring first, progress and
# errors on the page, and a restart asked for only when a part of the running
# session was replaced.
#
# A reflink copy of a Nightly 2.2.1 system (the base is never written) gets
# the built packages of this branch (base, settings, shell), restarts, and is
# pointed at a local test site (tests/vm/b0-kinds-site.sh with a Quick Fix:
# the built shell once more, one version higher, and a Security Update
# outside the held stack).
#
# Checks:
#   ring-failure   the Ring cannot be made (a btrfs that refuses snapshots,
#                  as in the 2.2.2 test): nothing is installed, no Ring, the
#                  page says "Nothing was changed"
#   password-prompt the administrator's password can be asked for (pkcheck on
#                  the Settings process); the test then stands in for it
#   security-now   the Security Update installs through the page, a Ring
#                  appears (exactly one: the apt hook makes no second), the version
#                  changes, no restart is asked
#   quickfix-now   the Quick Fix (the shell) installs through the page, a Ring
#                  appears, the version changes, the page says it is installed
#                  and offers Restart Now; the running shell was not stopped
#   italian        the same page in Italian
# Screenshots (software GPU) and the page as a screen reader reads it are in
# log/.
#
# Usage (one VM slot):
#   B0_DIR=/scratch B0_BASE=/base B0_DEBS=/debs build/scripts/vm-slot.sh tests/vm/test-b0-now.sh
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
SHELL_DEB="$(find "${DEBS}" -maxdepth 1 -name "${OWN}-shell_*.deb" | head -n 1)"
rm -rf "${DIR}/vm" "${LOG}" "${DIR}/site"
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
# wait_for SECONDS COMMAND...: the command (run in the guest) succeeds
wait_for() {
    local seconds="$1" _
    shift
    for _ in $(seq $((seconds / 5))); do
        vm "$*" >/dev/null 2>&1 && return 0
        sleep 5
    done
    return 1
}

# The site, made in the build container with a throwaway key.
"${REPO_ROOT}/build/scripts/container.sh" run tests/vm/b0-kinds-site.sh "$(realpath --relative-to="${REPO_ROOT}" "${DIR}")/site" "${OWN}" "${DISTRO_NAME}" \
    "$(realpath --relative-to="${REPO_ROOT}" "${SHELL_DEB}")" > "${LOG}/site.log" 2>&1 || die "the test site could not be made (log/site.log)"

if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
check boot wait_ssh
check session-start wait_session
[[ "${results[*]}" != *FAIL* ]] || finish
sleep 15

subst() { sed -e "s/@DISTRO_ID@/${DISTRO_ID}/g" -e "s/@DISTRO_NAME@/${DISTRO_NAME}/g" -e "s/@DISTRO_MAINTAINER@/${DISTRO_MAINTAINER_NAME}/g" "$1"; }
rings() { vm "sudo ls /.snapshots | grep -c '^ring-[0-9-]*\$'"; }
version() { vm "dpkg-query -W -f='\${Version}' $1"; }

setup() {
    local deb
    tar -C "${DIR}" -cf - site | vm "sudo rm -rf /srv/b0-now && sudo mkdir -p /srv/b0-now && sudo tar -C /srv/b0-now --strip-components=1 -xf - && sudo chmod -R a+rX /srv/b0-now" || return 1
    vm "mkdir -p /tmp/b0debs"
    for deb in "${DEBS}"/*.deb; do
        "${DEVVM}" ssh "cat > /tmp/b0debs/$(basename "${deb}")" < "${deb}"
    done
    vm "sudo apt-get update -q >/dev/null 2>&1; sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/b0debs/*.deb /srv/b0-now/debs/*.deb" > "${LOG}/install-built.txt" 2>&1 || { tail -n 15 "${LOG}/install-built.txt"; return 1; }
    vm "dpkg-query -W ${OWN}-base ${OWN}-settings ${OWN}-shell b0-sec ${OWN}-b0-probe"
    vm "cd /etc/apt/sources.list.d && for f in ${OWN}.sources ${OWN}-nightly.sources ${OWN}-stable.sources; do [ -f \$f ] || continue; sudo sed -i -e 's|^URIs:.*|URIs: file:/srv/b0-now/selvara|' -e 's|^Signed-By:.*|Signed-By: /srv/b0-now/key.pgp|' \$f; done; grep -H '^\(URIs\|Suites\|Enabled\)' ${OWN}*.sources"
    vm "printf 'Types: deb\nURIs: file:/srv/b0-now/security\nSuites: trixie-security\nComponents: main\nSigned-By: /srv/b0-now/key.pgp\n' | sudo tee /etc/apt/sources.list.d/b0-security.sources >/dev/null"
    vm "grep -q '^it_IT.UTF-8' /etc/locale.gen 2>/dev/null && locale -a | grep -qi it_IT || { echo 'it_IT.UTF-8 UTF-8' | sudo tee -a /etc/locale.gen >/dev/null; sudo locale-gen >/dev/null; }"
    "${DEVVM}" ssh "cat > /tmp/atspi-press.py" < "${HERE}/atspi-press.py"
    # The built session code (shell, settings) runs from the next login:
    # restart the VM, and wait for the new session.
    vm "sudo systemctl reboot" >/dev/null 2>&1
    sleep 30
    wait_ssh && wait_session || return 1
    sleep 20
    "${DEVVM}" ssh "cat > /tmp/atspi-press.py" < "${HERE}/atspi-press.py"
    vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    return 0
}

updates_listed() {
    vm "sudo rm -f /var/lib/${OWN}/pending-release; sudo apt-get update -q" > "${LOG}/apt-update.txt" 2>&1 || { tail -n 15 "${LOG}/apt-update.txt"; return 1; }
    vm "LC_ALL=C apt-get -s -q full-upgrade" > "${LOG}/apt-full-upgrade.txt" 2>&1
    grep -E "^Inst (${OWN}-shell|${OWN}-b0-probe|b0-sec) " "${LOG}/apt-full-upgrade.txt" | tee "${LOG}/planned.txt"
    [[ "$(wc -l < "${LOG}/planned.txt")" -eq 3 ]] && ! grep -q '^Remv' "${LOG}/apt-full-upgrade.txt"
}

press() { session "python3 -I /tmp/atspi-press.py ${OWN}-settings '$1'"; }
dump() { session "python3 -I /tmp/atspi-press.py ${OWN}-settings --dump" > "$1" 2>&1; }
open_page() { # open_page LANG
    local locale=en_US.UTF-8
    [[ "$1" == it ]] && locale=it_IT.UTF-8
    vm "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-settings( |\$)'" >/dev/null 2>&1
    sleep 2
    session "systemd-run --user --quiet --collect --setenv=LANGUAGE=$1 --setenv=LANG=${locale} --setenv=LC_MESSAGES=${locale} ${OWN}-settings kcm_${OWN}_updates" >/dev/null 2>&1
    sleep 15
}
# The accessible name of the Install Now button of a kind (English page).
button() { # button security|quickfix
    local file="${LOG}/names-buttons.txt" pattern='Install Security Update [^"]* now'
    [[ "$1" == quickfix ]] && pattern='Install [^"]*Quick Fix now'
    dump "${file}"
    grep -o "${pattern}" "${file}" | head -n 1
}

# What polkit and PackageKit say, for a failed install through the page.
diag() { # diag NAME
    {
        echo "== polkit processes"; vm "pgrep -af 'polkit' || true"
        echo "== policy of the PackageKit actions"
        vm "for a in system-update package-install package-update trigger-offline-update; do pkaction --verbose --action-id org.freedesktop.packagekit.\$a 2>&1 | grep -E 'action id|implicit' | tr '\n' ' '; echo; done"
        echo "== PackageKit journal"; vm "sudo journalctl -b -u packagekit --no-pager | tail -n 25"
        echo "== polkit journal"; vm "sudo journalctl -b -u polkit --no-pager | tail -n 15"
        echo "== sessions"; vm "loginctl list-sessions --no-legend; loginctl show-session \$(loginctl list-sessions --no-legend | awk '/tester/ {print \$1; exit}') -p Active -p State -p Type"
        echo "== the page's technical details"
    } > "${LOG}/diag-$1.txt" 2>&1
    press "Show Details" >> "${LOG}/diag-$1.txt" 2>&1
    sleep 2
    dump "${LOG}/diag-$1-page.txt"
    grep -A8 'Technical details' "${LOG}/diag-$1-page.txt" >> "${LOG}/diag-$1.txt"
}

# Installing in the running session needs the administrator's password
# (PackageKit's system-update action: auth_admin_keep for the active
# session). The page must be able to ask for it: with user interaction
# allowed, pkcheck for the Settings process waits for the password dialog of
# the session's agent (it is stopped by the timeout, exit 124); without a
# usable agent it would return at once (exit 2 or 3).
password_prompt() {
    local pid rc
    open_page en
    pid="$(vm "pgrep -u ${ISOTEST_USER} -o -f '^(/usr/bin/)?${OWN}-settings( |\$)'")"
    [[ -n "${pid}" ]] || { echo "Settings is not running"; return 1; }
    vm "timeout 10 pkcheck --allow-user-interaction --action-id org.freedesktop.packagekit.system-update --process ${pid}; echo rc=\$?" 2>&1 | tee "${LOG}/pkcheck-settings.txt"
    shot "polkit-password-dialog"
    rc="$(sed -n 's/^rc=//p' "${LOG}/pkcheck-settings.txt")"
    [[ "${rc}" == 124 ]] || { echo "polkit does not wait for a password for Settings (exit ${rc})"; return 1; }
    # From here the test stands in for the person typing the password.
    vm "printf 'polkit.addRule(function(action, subject) {\n    if (action.id == \"org.freedesktop.packagekit.system-update\" && subject.user == \"${ISOTEST_USER}\") {\n        return polkit.Result.YES;\n    }\n});\n' | sudo tee /etc/polkit-1/rules.d/49-b0-test.rules >/dev/null"
    sleep 3
    vm "pkcheck --action-id org.freedesktop.packagekit.system-update --process ${pid}; echo rc=\$?" | tee -a "${LOG}/pkcheck-settings.txt"
    [[ "$(tail -n 1 "${LOG}/pkcheck-settings.txt")" == rc=0 ]]
}

ring_failure() {
    local before name
    # A btrfs that refuses to make a snapshot, like a full disk.
    vm "sudo mv /usr/bin/btrfs /usr/bin/btrfs.real && printf '#!/bin/sh\nif [ \"\$1\" = subvolume ] && [ \"\$2\" = snapshot ]; then echo \"ERROR: stub: no space left on device\" >&2; exit 1; fi\nexec /usr/bin/btrfs.real \"\$@\"\n' | sudo tee /usr/bin/btrfs >/dev/null && sudo chmod 755 /usr/bin/btrfs" || return 1
    before="$(rings)"
    open_page en
    name="$(button security)"
    [[ -n "${name}" ]] || { echo "no Install Now button for the Security Update"; return 1; }
    shot "now-cards-en"
    press "${name}" || return 1
    sleep 25
    shot "now-ring-failed-en"
    dump "${LOG}/names-ring-failed.txt"
    vm "sudo mv -f /usr/bin/btrfs.real /usr/bin/btrfs"
    grep -q 'Nothing was changed: a Ring could not be made' "${LOG}/names-ring-failed.txt" || { echo "no message on the page"; return 1; }
    [[ "$(version b0-sec)" == 1 ]] || { echo "the package changed: $(version b0-sec)"; return 1; }
    [[ "$(rings)" == "${before}" ]] || { echo "a Ring appeared"; return 1; }
    echo "rings ${before} -> $(rings), b0-sec $(version b0-sec)"
}

security_now() {
    local before name
    before="$(rings)"
    open_page en
    name="$(button security)"
    [[ -n "${name}" ]] || { echo "no Install Now button for the Security Update"; return 1; }
    press "${name}" || return 1
    sleep 3
    shot "now-security-progress-en"
    wait_for 240 "test \"\$(dpkg-query -W -f='\${Version}' b0-sec)\" = 2" || { echo "b0-sec stays at $(version b0-sec)"; dump "${LOG}/names-security-stuck.txt"; diag security; return 1; }
    sleep 8
    shot "now-security-done-en"
    dump "${LOG}/names-security-done.txt"
    vm "sudo ls /.snapshots | grep '^ring-[0-9-]*\$' | tail -n 3" | tee "${LOG}/rings-after-security.txt"
    [[ "$(rings)" -eq $((before + 1)) ]] || { echo "not exactly one Ring for this install (${before} -> $(rings))"; return 1; }
    # The dump lists hidden buttons too: a restart is asked for only when the
    # page says that the update is installed and waits for it.
    if grep -q 'is installed' "${LOG}/names-security-done.txt"; then echo "a restart is asked for"; return 1; fi
    grep -q 'Security Update' "${LOG}/names-security-done.txt" || { echo "the history does not name the update"; return 1; }
    vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null
}

quickfix_now() {
    local before name old
    old="$(version "${OWN}-shell")"
    before="$(rings)"
    open_page en
    name="$(button quickfix)"
    [[ -n "${name}" ]] || { echo "no Install Now button for the Quick Fix"; return 1; }
    press "${name}" || return 1
    sleep 3
    shot "now-quickfix-progress-en"
    wait_for 300 "test \"\$(dpkg-query -W -f='\${Version}' ${OWN}-shell)\" != '${old}'" || { echo "the shell stays at ${old}"; dump "${LOG}/names-quickfix-stuck.txt"; diag quickfix; return 1; }
    sleep 10
    shot "now-quickfix-done-en"
    dump "${LOG}/names-quickfix-done.txt"
    echo "shell ${old} -> $(version "${OWN}-shell")"
    [[ "$(rings)" -eq $((before + 1)) ]] || { echo "not exactly one Ring for this install (${before} -> $(rings))"; return 1; }
    grep -q 'is installed' "${LOG}/names-quickfix-done.txt" || { echo "the page does not say it is installed"; return 1; }
    grep -q 'Restart Now' "${LOG}/names-quickfix-done.txt" || { echo "no Restart Now"; return 1; }
    # The running shell was not stopped by its own update.
    vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null
}

italian() {
    open_page it
    shot "now-restart-due-it"
    dump "${LOG}/names-restart-due-it.txt"
    grep -q 'è installato' "${LOG}/names-restart-due-it.txt" && grep -q 'Riavvia ora' "${LOG}/names-restart-due-it.txt"
}

check setup setup
check updates-listed updates_listed
check ring-failure ring_failure
check password-prompt password_prompt
check security-now security_now
check quickfix-now quickfix_now
check italian italian
finish
