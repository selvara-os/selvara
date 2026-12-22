#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3 Block 0 items 4, 7 and 8 (Settings part) and the release label:
# Software Update on a real Nightly 2.2.1 system (a reflink copy of the
# base; the original is never written) against a local test site
# (tests/vm/b0-kinds-site.sh): a Selvara update with a signed release.json,
# a security update outside the held stack and a repository made for Ubuntu
# "jammy".
#
# Checks: apt update writes pending-release from the signed release.json
# (and drops it for a bad signature); the page lists the kinds by name with
# no package count and no Apps section; Show Details lists the packages; the
# Security Update alone is set up for the restart with only its package;
# Turn Off This Source comments out the jammy entry. Screenshots EN and IT
# in log/, the page as a screen reader reads it in log/names-*.txt.
#
# Usage (one VM slot):
#   B0_DIR=/scratch B0_BASE=/base B0_DEBS=/debs build/scripts/vm-slot.sh tests/vm/test-b0-kinds.sh
# B0_BASE holds disk.qcow2 and efivars.fd; B0_DEBS a folder with
# <id>-settings_*.deb; B0_SET (optional) the .deb files of a release to
# install first (the 2.2.1 set on a 2.2 base, so the held stack applies). Result: log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2317,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${B0_DIR:?B0_DIR: the scratch folder}"
BASE_DIR="${B0_BASE:?B0_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${B0_DEBS:?B0_DEBS: a folder with the settings package}"
LOG="${DIR}/log"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
compgen -G "${DEBS}/${OWN}-settings_*.deb" >/dev/null || die "B0_DEBS: no ${OWN}-settings_*.deb in ${DEBS}"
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
    vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1 || true
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}

# The site, made in the build container with a throwaway key.
"${REPO_ROOT}/build/scripts/container.sh" run tests/vm/b0-kinds-site.sh "$(realpath --relative-to="${REPO_ROOT}" "${DIR}")/site" "${OWN}" "${DISTRO_NAME}" \
    > "${LOG}/site.log" 2>&1 || die "the test site could not be made (log/site.log)"
if [[ -n "${B0_SET:-}" ]]; then
    install -d "${DIR}/site/set"
    cp "${B0_SET}"/*.deb "${DIR}/site/set/"
fi

if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
check boot wait_ssh
check session-start wait_session
[[ "${results[*]}" != *FAIL* ]] || finish
sleep 15

subst() { sed -e "s/@DISTRO_ID@/${DISTRO_ID}/g" -e "s/@DISTRO_NAME@/${DISTRO_NAME}/g" -e "s/@DISTRO_MAINTAINER@/${DISTRO_MAINTAINER_NAME}/g" "$1"; }

setup() {
    local deb
    tar -C "${DIR}" -cf - site | vm "sudo rm -rf /srv/b0-kinds && sudo mkdir -p /srv/b0-kinds && sudo tar -C /srv/b0-kinds --strip-components=1 -xf - && sudo chmod -R a+rX /srv/b0-kinds" || return 1
    for deb in "${DEBS}/${OWN}-settings_"*.deb; do
        "${DEVVM}" ssh "cat > /tmp/$(basename "${deb}")" < "${deb}"
    done
    if [[ -n "${B0_SET:-}" ]]; then
        vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /srv/b0-kinds/set/*.deb" > "${LOG}/install-set.txt" 2>&1 || { tail -n 15 "${LOG}/install-set.txt"; return 1; }
        vm "grep ^VERSION= /etc/os-release"
    fi
    # The base's new helpers of this branch, as the package installs them.
    subst "${REPO_ROOT}/packages/distro-base/updates/release-label" | vm "sudo tee /usr/libexec/${OWN}/release-label >/dev/null && sudo chmod 755 /usr/libexec/${OWN}/release-label"
    subst "${REPO_ROOT}/packages/distro-base/updates/updates-count" | vm "sudo tee /usr/libexec/${OWN}/updates-count >/dev/null && sudo chmod 755 /usr/libexec/${OWN}/updates-count"
    subst "${REPO_ROOT}/packages/distro-base/updates/auto-updates" | vm "sudo tee /usr/libexec/${OWN}/auto-updates >/dev/null && sudo chmod 755 /usr/libexec/${OWN}/auto-updates"
    subst "${REPO_ROOT}/packages/distro-base/updates/60-@DISTRO_ID@-release-label" | vm "sudo tee /etc/apt/apt.conf.d/60-${OWN}-release-label >/dev/null"
    vm "sudo dpkg -i /tmp/${OWN}-settings_*.deb /srv/b0-kinds/debs/*.deb && dpkg-query -W ${OWN}-settings ${OWN}-b0-probe b0-sec b0-jammy" || return 1
    # Our sources point at the test site; the Debian ones stay.
    vm "cd /etc/apt/sources.list.d && for f in ${OWN}.sources ${OWN}-nightly.sources ${OWN}-stable.sources; do [ -f \$f ] || continue; sudo sed -i -e 's|^URIs:.*|URIs: file:/srv/b0-kinds/selvara|' -e 's|^Signed-By:.*|Signed-By: /srv/b0-kinds/key.pgp|' \$f; done; grep -H '^\(URIs\|Suites\|Enabled\)' ${OWN}*.sources"
    vm "printf 'Types: deb\nURIs: file:/srv/b0-kinds/security\nSuites: trixie-security\nComponents: main\nSigned-By: /srv/b0-kinds/key.pgp\n' | sudo tee /etc/apt/sources.list.d/b0-security.sources >/dev/null"
    vm "printf 'deb [arch=amd64 signed-by=/srv/b0-kinds/key.pgp] file:/srv/b0-kinds/jammy jammy main\n' | sudo tee /etc/apt/sources.list.d/freedownloadmanager.list >/dev/null"
    vm "grep -q '^it_IT.UTF-8' /etc/locale.gen 2>/dev/null && locale -a | grep -qi it_IT || { echo 'it_IT.UTF-8 UTF-8' | sudo tee -a /etc/locale.gen >/dev/null; sudo locale-gen >/dev/null; }"
    "${DEVVM}" ssh "cat > /tmp/atspi-press.py" < "${HERE}/atspi-press.py"
    vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1 || true
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1 || true
}

label_file() {
    vm "sudo rm -f /var/lib/${OWN}/pending-release; sudo apt-get update -q" > "${LOG}/apt-update.txt" 2>&1 || { tail -n 15 "${LOG}/apt-update.txt"; return 1; }
    vm "LC_ALL=C apt-get -s -q full-upgrade" > "${LOG}/apt-full-upgrade.txt" 2>&1
    vm "cat /var/lib/${OWN}/pending-release" | tee "${LOG}/pending-release.txt"
    grep -qx 'Label=Canopy Beta 1 Nightly 3' "${LOG}/pending-release.txt" && grep -q '^Notes\[it\]=' "${LOG}/pending-release.txt" || return 1
    grep -E "^Inst (${OWN}-b0-probe|b0-sec|b0-jammy) " "${LOG}/apt-full-upgrade.txt"
    vm "/usr/libexec/${OWN}/updates-count status" | tee "${LOG}/updates-count.txt"
    grep -qx 'label=Canopy Beta 1 Nightly 3' "${LOG}/updates-count.txt"
}

bad_signature() { # a release.json that does not verify is not believed
    vm "cd /srv/b0-kinds/selvara/dists && for d in *; do sudo cp \$d/release.json /tmp/rj-\$d; sudo sed -i 's/Nightly 3/Nightly 9/' \$d/release.json; done; sudo apt-get update -q >/dev/null 2>&1; test ! -e /var/lib/${OWN}/pending-release; r=\$?; for d in *; do sudo cp /tmp/rj-\$d \$d/release.json; done; sudo apt-get update -q >/dev/null 2>&1; grep Label= /var/lib/${OWN}/pending-release; exit \$r"
}

IT_PO="${REPO_ROOT}/packages/distro-settings/po/it/kcm_@DISTRO_ID@_updates.po"
label() { # label LANG ENGLISH: the text in that language
    if [[ "$1" == it ]]; then
        grep -A1 -x "msgid \"$2\"" "${IT_PO}" | sed -n 's/^msgstr "\(.*\)"$/\1/p' | head -n 1
    else
        printf '%s' "$2"
    fi
}
press() { session "python3 -I /tmp/atspi-press.py ${OWN}-settings '$1'"; }
open_page() { # open_page LANG
    local locale=en_US.UTF-8
    [[ "$1" == it ]] && locale=it_IT.UTF-8
    vm "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-settings( |\$)'" >/dev/null 2>&1 || true
    sleep 2
    session "systemd-run --user --quiet --collect --setenv=LANGUAGE=$1 --setenv=LANG=${locale} --setenv=LC_MESSAGES=${locale} ${OWN}-settings kcm_${OWN}_updates" >/dev/null 2>&1
    sleep 15
}

page() { # page LANG: the kinds by name, no count, no Apps, details
    local names="${LOG}/names-page-$1.txt" security
    open_page "$1"
    shot "page-$1"
    session "python3 -I /tmp/atspi-press.py ${OWN}-settings --dump" > "${names}" 2>&1
    grep -q "${DISTRO_NAME} Canopy Beta 1 Nightly 3" "${names}" || { echo "no release name"; return 1; }
    grep -q "$( [[ "$1" == it ]] && echo 'Disattiva la sorgente' || echo 'Turn off the source')" "${names}" || { echo "no jammy warning"; return 1; }
    grep -q 'freedownloadmanager\|/srv/b0-kinds/jammy' "${names}" || { echo "the warning does not name the source"; return 1; }
    if grep -Eiq '[0-9]+ (updates|aggiornamenti|apps|app )' "${names}"; then echo "a count is shown"; return 1; fi
    if grep -q "$(label "$1" "Update Apps")" "${names}"; then echo "the Apps section is still there"; return 1; fi
    security="$(grep -o "$( [[ "$1" == it ]] && echo 'Mostra le parti di Aggiornamento di sicurezza [^"]*' || echo 'Show the parts of Security Update [^"]*')" "${names}" | head -n 1)"
    [[ -n "${security}" ]] || { echo "no Show Details for the Security Update"; return 1; }
    press "${security}" && sleep 3 && shot "page-$1-details"
    session "python3 -I /tmp/atspi-press.py ${OWN}-settings --dump" > "${LOG}/names-details-$1.txt" 2>&1
    grep -q 'b0-sec 1 → 2' "${LOG}/names-details-$1.txt"
}

separately() { # only the Security Update is set up for the restart
    local name
    name="$(grep -o 'Install Security Update [^"]* tonight' "${LOG}/names-page-en.txt" | head -n 1)"
    # What apt does with exactly the Security Update's packages.
    grep -E '^Inst ' "${LOG}/apt-full-upgrade.txt" | grep -v -E "^Inst (${OWN}-b0-probe|b0-jammy) " |
        sed -nE 's/^Inst ([^ ]+) (\[[^]]*\] )?\(([^ ]+) .*$/\1=\3/p' > "${LOG}/security-specs.txt"
    vm "LC_ALL=C apt-get -s -q install $(tr '\n' ' ' < "${LOG}/security-specs.txt")" > "${LOG}/apt-security-only.txt" 2>&1
    grep -E '^(Remv|E:)' "${LOG}/apt-security-only.txt" | head -n 20
    open_page en
    press "${name}" || return 1
    for _ in $(seq 40); do vm "test -L /system-update" 2>/dev/null && break; sleep 5; done
    sleep 5
    shot "tonight-en"
    vm "readlink /system-update; sudo cat /var/lib/PackageKit/prepared-update" | tee "${LOG}/prepared.txt"
    grep -q 'b0-sec;2;' "${LOG}/prepared.txt" && ! grep -q "${OWN}-b0-probe;2" "${LOG}/prepared.txt" || return 1
    session "python3 -I /tmp/atspi-press.py ${OWN}-settings --dump" > "${LOG}/names-tonight-en.txt" 2>&1
    grep -q 'Security Update' "${LOG}/names-tonight-en.txt"
    press "Cancel Update" >/dev/null 2>&1 || true
}

turn_off() { # Turn Off This Source, in Italian
    open_page it
    press "Disattiva la sorgente file:/srv/b0-kinds/jammy" || return 1
    sleep 8
    shot "turned-off-it"
    vm "cat /etc/apt/sources.list.d/freedownloadmanager.list" | tee "${LOG}/jammy-after.txt"
    grep -q '^# deb .*jammy' "${LOG}/jammy-after.txt" && ! grep -q '^deb ' "${LOG}/jammy-after.txt"
}

check setup setup
check label-file label_file
check bad-signature bad_signature
check page-en page en
check page-it page it
check separately separately
check turn-off-it turn_off
finish
