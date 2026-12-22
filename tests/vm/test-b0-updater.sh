#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3 Block 0 items 2 and 3: Settings > Software Update against
# apt-get full-upgrade, on a real Nightly 2.2 system with i386 multiarch and
# Steam (a reflink copy of the base; the original is never written).
#
# Modes:
#   compare   with a local repository whose update has an i386 pair, a new
#             dependency and a required removal (tests/vm/b0-demo-repo.sh)
#             on top of the pending Debian updates: apt-get -s full-upgrade
#             next to what PackageKit does with the
#             package ids the updater hands it: the ids of Nightly 2.2.1's
#             updater (every GetUpdates id but the blocked ones) and the ids
#             of the new updater (exactly the Inst lines of apt), each
#             simulated with UpdatePackages; one table per package
#             (log/compare.txt). PASS when the new ids give apt's
#             transaction, package by package, arch included
#   errors    compare, then installs the new Settings (B0_DEBS, a folder
#             with <id>-settings_*.deb) and shows each error kind of
#             Software Update in English and Italian: no network, a server
#             that does not answer, a dependency conflict, an update that
#             would remove an <id>-* package; screenshots in log/, the page
#             as a screen reader reads it in log/names-*.txt
#
# Usage (one VM slot):
#   B0_DIR=/scratch B0_BASE=/base build/scripts/vm-slot.sh tests/vm/test-b0-updater.sh compare
# B0_BASE holds disk.qcow2 and efivars.fd. Result: log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2317,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

MODE="${1:?usage: test-b0-updater.sh compare|errors}"
DIR="${B0_DIR:?B0_DIR: the scratch folder}"
BASE_DIR="${B0_BASE:?B0_BASE: folder with disk.qcow2 and efivars.fd}"
LOG="${DIR}/log"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
case "${MODE}" in
    compare) ;;
    errors) compgen -G "${B0_DEBS:-/nonexistent}/${OWN}-settings_*.deb" >/dev/null || die "B0_DEBS: a folder with ${OWN}-settings_*.deb" ;;
    *) die "unknown mode ${MODE}" ;;
esac
rm -rf "${DIR}/vm" "${LOG}"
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

# "I name:arch" / "R name:arch" per line, sorted, from apt-get -s output.
apt_set() {
    sed -nE 's/^Inst ([^ ]+) (\[[^]]*\] )?\([^)]*\[([a-z0-9]+)\]\).*$/I \1 \3/p; s/^Remv ([^ ]+).*$/R \1 -/p' "$1" |
        while read -r kind name arch; do
            if [[ "${name}" == *:* ]]; then
                printf '%s %s\n' "${kind}" "${name}"
            elif [[ "${arch}" == - ]]; then
                printf '%s %s:%s\n' "${kind}" "${name}" "$(native_or_all "${name}")"
            else
                printf '%s %s:%s\n' "${kind}" "${name}" "${arch}"
            fi
        done | sort -u
}
NATIVE=""
declare -A PKARCH=()
native_or_all() { # the arch PackageKit puts in the id of a native or all package
    printf '%s' "${PKARCH[$1]:-${NATIVE}}"
}
# The same from pk-sim.py simulate output.
pk_set() {
    awk '$1 ~ /^(installing|updating|downgrading|reinstalling)$/ {print "I " $2}
         $1 ~ /^(removing|obsoleting)$/ {print "R " $2}' "$1" | sort -u
}

# A VM of someone else on the same SSH port would get our commands.
if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
check boot wait_ssh
check session-start wait_session
[[ "${results[*]}" != *FAIL* ]] || finish
sleep 15

put() { "${DEVVM}" ssh "cat > /tmp/$1" < "${HERE}/$1"; }

compare() {
    put pk-sim.py
    put b0-demo-repo.sh
    vm "sudo bash /tmp/b0-demo-repo.sh install ${OWN}" || return 1
    vm "grep PRETTY_NAME /etc/os-release; dpkg --print-foreign-architectures; dpkg-query -W libc6:i386 libfreetype6:i386 libgd3:i386 libnghttp2-14:i386 libssl3t64:i386 kwin-wayland ${OWN}-settings" > "${LOG}/system.txt" 2>&1
    vm "sudo apt-get update -q" > "${LOG}/apt-update.txt" 2>&1 || { tail -n 20 "${LOG}/apt-update.txt"; return 1; }
    # The daemon reads the lists apt just wrote.
    vm "sudo systemctl restart packagekit; sleep 2"
    vm "LC_ALL=C apt-get -s -q full-upgrade" > "${LOG}/apt-full-upgrade.txt" 2>&1 || true
    vm "python3 -I /tmp/pk-sim.py updates" > "${LOG}/pk-updates.txt" 2>&1 || { tail -n 20 "${LOG}/pk-updates.txt"; return 1; }
    NATIVE="$(vm "dpkg --print-architecture" | tr -d '\r')"
    local name _
    while read -r _ name _ _; do
        [[ "${name}" != *:all ]] || PKARCH["${name%:*}"]=all
    done < "${LOG}/pk-updates.txt"
    apt_set "${LOG}/apt-full-upgrade.txt" > "${LOG}/set-apt.txt"
    # Nightly 2.2.1's updater: every id but the blocked ones.
    awk '$1 != "blocked" && $1 != "ERROR" {print $4}' "${LOG}/pk-updates.txt" > "${LOG}/ids-old.txt"
    # The new updater: the ids of exactly the packages apt installs or upgrades.
    awk 'NR == FNR { if ($1 == "I") want[$2] = 1; next } ($2 in want) && $1 != "blocked" {print $4}' \
        "${LOG}/set-apt.txt" "${LOG}/pk-updates.txt" | sort -u > "${LOG}/ids-new.txt"
    "${DEVVM}" ssh "cat > /tmp/ids-old.txt" < "${LOG}/ids-old.txt"
    "${DEVVM}" ssh "cat > /tmp/ids-new.txt" < "${LOG}/ids-new.txt"
    vm "python3 -I /tmp/pk-sim.py simulate /tmp/ids-old.txt" > "${LOG}/pk-sim-old.txt" 2>&1 || true
    vm "python3 -I /tmp/pk-sim.py simulate /tmp/ids-new.txt" > "${LOG}/pk-sim-new.txt" 2>&1 || true
    pk_set "${LOG}/pk-sim-old.txt" > "${LOG}/set-old.txt"
    pk_set "${LOG}/pk-sim-new.txt" > "${LOG}/set-new.txt"
    {
        printf 'apt-get -s full-upgrade: %s installs/upgrades, %s removals\n' \
            "$(grep -c '^I ' "${LOG}/set-apt.txt")" "$(grep -c '^R ' "${LOG}/set-apt.txt")"
        printf 'GetUpdates: %s\n' "$(awk '{print $1}' "${LOG}/pk-updates.txt" | sort | uniq -c | tr '\n' ' ')"
        printf '\n%-6s %-45s %-5s %-5s %-5s\n' kind package apt old new
        sort -u -k2 "${LOG}/set-apt.txt" "${LOG}/set-old.txt" "${LOG}/set-new.txt" | awk '{print $1 " " $2}' | sort -u |
            while read -r kind name; do
                printf '%-6s %-45s %-5s %-5s %-5s\n' "${kind}" "${name}" \
                    "$(grep -qx "${kind} ${name}" "${LOG}/set-apt.txt" && echo yes || echo -)" \
                    "$(grep -qx "${kind} ${name}" "${LOG}/set-old.txt" && echo yes || echo -)" \
                    "$(grep -qx "${kind} ${name}" "${LOG}/set-new.txt" && echo yes || echo -)"
            done
        printf '\nold updater differs from apt in %s lines; new updater in %s lines\n' \
            "$(comm -3 "${LOG}/set-apt.txt" "${LOG}/set-old.txt" | wc -l)" "$(comm -3 "${LOG}/set-apt.txt" "${LOG}/set-new.txt" | wc -l)"
        grep -h '^ERROR' "${LOG}/pk-sim-old.txt" | sed 's/^/old: /'
        grep -h '^ERROR' "${LOG}/pk-sim-new.txt" | sed 's/^/new: /'
    } > "${LOG}/compare.txt"
    tail -n 4 "${LOG}/compare.txt"
    grep -E '^Inst [^ ]+:i386' "${LOG}/apt-full-upgrade.txt" | head -n 10
    [[ -s "${LOG}/set-apt.txt" ]] && cmp -s "${LOG}/set-apt.txt" "${LOG}/set-new.txt"
}

# Software Update in one language, driven through the accessibility tree.
IT_PO="${REPO_ROOT}/packages/distro-settings/po/it/kcm_@DISTRO_ID@_updates.po"
label() { # label LANG ENGLISH: the button text in that language
    if [[ "$1" == it ]]; then
        grep -A1 -x "msgid \"$2\"" "${IT_PO}" | sed -n 's/^msgstr "\(.*\)"$/\1/p' | head -n 1
    else
        printf '%s' "$2"
    fi
}
settings_app="${OWN}-settings"
press() { session "python3 -I /tmp/atspi-press.py ${settings_app} '$1'"; }
open_page() { # open_page LANG
    local locale=en_US.UTF-8
    [[ "$1" == it ]] && locale=it_IT.UTF-8
    # The process name is cut to 15 characters: match the command line.
    vm "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-settings( |\$)'" >/dev/null 2>&1 || true
    sleep 2
    session "systemd-run --user --quiet --collect --setenv=LANGUAGE=$1 --setenv=LANG=${locale} --setenv=LC_MESSAGES=${locale} ${OWN}-settings kcm_${OWN}_updates" >/dev/null 2>&1
    sleep 12
}
error_shots() { # error_shots NAME LANG [WAIT]: the message, then the details open
    sleep "${3:-40}"
    [[ -e "${LOG}/${1}-${2}.png" ]] || shot "${1}-${2}"
    session "python3 -I /tmp/atspi-press.py ${settings_app} --dump" > "${LOG}/names-${1}-${2}.txt" 2>&1 || true
    press "$(label "$2" "Show Details")" >/dev/null 2>&1 && { sleep 3; shot "${1}-${2}-details"; press "$(label "$2" "Hide Details")" >/dev/null 2>&1; }
    grep -q . "${LOG}/names-${1}-${2}.txt"
}
e_server() { # a server of updates that does not answer
    vm "printf 'Types: deb\nURIs: http://127.0.0.1:9/debian\nSuites: trixie\nComponents: main\nTrusted: yes\n' | sudo tee /etc/apt/sources.list.d/b0-dead.sources >/dev/null"
    press "$(label "$1" "Check Now")" || return 1
    error_shots server "$1"
    vm "sudo rm -f /etc/apt/sources.list.d/b0-dead.sources"
}
e_network() { # no connection at all: NetworkManager off for a minute
    # SSH goes away with the network: a system unit presses the button
    # and brings the network back; the screenshot goes through QMP.
    local uid
    uid="$(vm "id -u ${ISOTEST_USER}" | tr -d '\r')"
    vm "sudo systemd-run --quiet --collect --unit=b0-offline bash -c 'nmcli networking off; sleep 6; runuser -u ${ISOTEST_USER} -- env XDG_RUNTIME_DIR=/run/user/${uid} DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/${uid}/bus python3 -I /tmp/atspi-press.py ${settings_app} \"$(label "$1" "Check Now")\"; sleep 50; nmcli networking on'" || return 1
    sleep 35
    shot "network-${1}"
    sleep 30
    wait_ssh || return 1
    # The wallet asks for its password when the connection comes back.
    session "python3 -I /tmp/atspi-press.py kwalletd6 Cancel" >/dev/null 2>&1 || true
    error_shots network "$1" 2
}
# press_tonight LANG: the Update Tonight button of the first update. Its
# accessible name names the update ("Install <update> tonight"); after an
# error the list is empty until the next check.
press_tonight() {
    local pattern='^Install .* tonight$' names="${LOG}/names-tonight-$1.txt" name
    [[ "$1" == it ]] && pattern='^Installa .* stanotte$'
    session "python3 -I /tmp/atspi-press.py ${settings_app} --dump" > "${names}" 2>&1
    name="$(sed -n 's/^button\t//p' "${names}" | grep -E "${pattern}" | head -n 1)"
    if [[ -z "${name}" ]]; then
        press "$(label "$1" "Check Now")" >/dev/null 2>&1 || true
        sleep 40
        session "python3 -I /tmp/atspi-press.py ${settings_app} --dump" > "${names}" 2>&1
        name="$(sed -n 's/^button\t//p' "${names}" | grep -E "${pattern}" | head -n 1)"
    fi
    [[ -n "${name}" ]] || { echo "no Update Tonight button"; return 1; }
    press "${name}"
}
e_conflict() { # packages that do not fit together
    vm "sudo bash /tmp/b0-demo-repo.sh broken ${OWN}" || return 1
    press_tonight "$1" || return 1
    error_shots conflict "$1" 25
    vm "sudo bash /tmp/b0-demo-repo.sh unbroken ${OWN}"
}
e_own() { # an update that would take away a part of the system
    press_tonight "$1" || return 1
    error_shots removes-own "$1" 40
}
errors() {
    local deb
    for deb in "${B0_DEBS}/${OWN}-settings_"*.deb; do
        "${DEVVM}" ssh "cat > /tmp/$(basename "${deb}")" < "${deb}"
    done
    vm "sudo dpkg -i /tmp/${OWN}-settings_*.deb && dpkg-query -W ${OWN}-settings" > "${LOG}/install-settings.txt" 2>&1 || return 1
    put atspi-press.py
    vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1 || true
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1 || true
    vm "grep -q '^it_IT.UTF-8' /etc/locale.gen 2>/dev/null && locale -a | grep -qi it_IT || { echo 'it_IT.UTF-8 UTF-8' | sudo tee -a /etc/locale.gen >/dev/null; sudo locale-gen >/dev/null; }"
}

case "${MODE}" in
    compare) check compare compare ;;
    errors)
        check compare compare
        check install-settings errors
        for lang in en it; do
            open_page "${lang}"
            shot "page-${lang}"
            check "server-${lang}" e_server "${lang}"
            check "network-${lang}" e_network "${lang}"
            check "conflict-${lang}" e_conflict "${lang}"
        done
        # The demo's next version also takes away an <id>-* package.
        vm "sudo bash /tmp/b0-demo-repo.sh own ${OWN} && sudo apt-get update -q >/dev/null && sudo systemctl restart packagekit"
        for lang in en it; do
            open_page "${lang}"
            check "removes-own-${lang}" e_own "${lang}"
        done
        ;;
esac
finish
