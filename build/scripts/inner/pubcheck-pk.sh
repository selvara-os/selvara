#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container (started by build/scripts/pubcheck.sh after
# the apt stage). The same systems, through the updater's own code path: the
# real packagekitd of Debian trixie on a private system bus, driven call by
# call the way Settings > Software Update drives it (inner/pk-plan.py).
#
# Why (22 Nov): a tester on 2.2.1 could not update to 2.2.2 ("unmet
# dependencies") while apt-get full-upgrade was fine. His Debian lists were
# from before Debian 13.8, ours from after it, and the updater of 2.2.x plans
# from the lists on disk without refreshing them. So each system is checked
# twice: with today's lists, and with Debian's lists as they were on
# PC_STALE_DATE (snapshot.debian.org, before the point release) next to
# today's lists of the candidate. Each system is driven by the updater it
# runs (old: Nightly 2.2 to 2.2.2; nightly3: Nightly 3 and later), and the
# systems of the old updater are also driven by the Nightly 3 updater from
# the old lists (its refresh must bring them up to date).
#
# The container is thrown away afterwards: each case puts the captured
# system's /etc/apt, dpkg status and lists in place of the container's own.
#
# Environment (set by pubcheck.sh): PC_ID, PC_WORK, PC_REPORT, PC_RELEASES,
# PC_SUITES (space separated), PC_STALE_DATE (YYYYMMDDTHHMMSSZ).
set -uo pipefail

: "${PC_ID:?}" "${PC_WORK:?}" "${PC_REPORT:?}" "${PC_RELEASES:?}" "${PC_SUITES:?}" "${PC_STALE_DATE:?}"
FIX="${PC_WORK}/fixtures"
ROOTS="${PC_WORK}/roots"
LISTS="${PC_WORK}/lists"
STALE="${PC_WORK}/stale-${PC_STALE_DATE}"
HERE="$(dirname "${BASH_SOURCE[0]}")"
summary="${PC_REPORT}/summary-updater.txt"
: > "${summary}"

say() { printf '%s\n' "$*" | tee -a "${summary}"; }

apt-get update -qq > "${PC_REPORT}/pk-tools.txt" 2>&1
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends packagekit dbus python3-gi >> "${PC_REPORT}/pk-tools.txt" 2>&1 \
    || { say "FAIL: packagekit could not be installed in the container (${PC_REPORT}/pk-tools.txt)"; exit 2; }
PKD=/usr/libexec/packagekitd
[[ -x "${PKD}" ]] || { say "FAIL: no ${PKD}"; exit 2; }

# Debian's lists as they were at PC_STALE_DATE, fetched once from
# snapshot.debian.org for the suites and components the systems use.
fetch_stale() {
    local tmp="${PC_WORK}/stale-root" date="${PC_STALE_DATE}"
    [[ -s "${STALE}/.done" ]] && return 0
    rm -rf "${tmp}" "${STALE}"
    install -d "${tmp}/etc/apt/sources.list.d" "${tmp}/etc/apt/apt.conf.d" "${tmp}/var/lib/apt/lists/partial" "${tmp}/var/lib/dpkg" "${STALE}"
    : > "${tmp}/var/lib/dpkg/status"
    cat > "${tmp}/etc/apt/sources.list.d/snapshot.sources" <<SRC
Types: deb
URIs: http://snapshot.debian.org/archive/debian/${date}/
Suites: trixie trixie-updates trixie-backports
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.pgp
Check-Valid-Until: no

Types: deb
URIs: http://snapshot.debian.org/archive/debian-security/${date}/
Suites: trixie-security
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.pgp
Check-Valid-Until: no
SRC
    apt-get -o "Dir=${tmp}" -o "Dir::State::status=${tmp}/var/lib/dpkg/status" -o APT::Architecture=amd64 \
        -o "APT::Architectures::=amd64" -o "APT::Architectures::=i386" -o Acquire::Languages=none \
        -o APT::Sandbox::User=root -o Debug::NoLocking=1 -o Acquire::Check-Valid-Until=false \
        -o "Dir::Etc::main=/dev/null" -o "Dir::Etc::parts=${tmp}/etc/apt/apt.conf.d" update > "${PC_REPORT}/stale-update.txt" 2>&1 \
        || return 1
    local f rest
    for f in "${tmp}"/var/lib/apt/lists/snapshot.debian.org_*; do
        [[ -f "${f}" ]] || continue
        rest="${f##*/}"
        case "${rest}" in
            snapshot.debian.org_archive_debian-security_"${date}"_dists_*) cp -p "${f}" "${STALE}/security_${rest#*_"${date}"_}" ;;
            snapshot.debian.org_archive_debian_"${date}"_dists_*) cp -p "${f}" "${STALE}/debian_${rest#*_"${date}"_}" ;;
        esac
    done
    date -u > "${STALE}/.done"
}

# lists_for ROOT stale|fresh: the lists of the case in /var/lib/apt/lists.
# Stale: every Debian list of today replaced by the one of PC_STALE_DATE
# (the same suite and component), the others (the candidate, the
# third-party source) as today.
lists_for() {
    local kind="$1" f name rest stale
    rm -rf /var/lib/apt/lists
    install -d /var/lib/apt/lists/partial
    cp -a "${LISTS}"/. /var/lib/apt/lists/
    rm -rf /var/lib/apt/lists/lock /var/cache/apt/*.bin
    [[ "${kind}" == stale ]] || return 0
    for f in /var/lib/apt/lists/*; do
        name="${f##*/}"
        case "${name}" in
            security.debian.org_dists_* | security.debian.org_debian-security_dists_* | deb.debian.org_debian-security_dists_*)
                rest="dists_${name#*_dists_}"; stale="${STALE}/security_${rest}" ;;
            deb.debian.org_debian_dists_*)
                rest="dists_${name#*_dists_}"; stale="${STALE}/debian_${rest}" ;;
            *) continue ;;
        esac
        if [[ -f "${stale}" ]]; then
            cp -p "${stale}" "${f}"
        else
            rm -f "${f}"
        fi
    done
}

start_pk() {
    pkill -x packagekitd 2>/dev/null || true
    pkill -x dbus-daemon 2>/dev/null || true
    sleep 1
    rm -f /run/dbus/system_bus_socket /run/dbus/pid
    install -d /run/dbus
    dbus-daemon --system --fork || return 1
    "${PKD}" > "$1" 2>&1 &
    for _ in $(seq 30); do
        gdbus introspect --system --dest org.freedesktop.PackageKit --object-path /org/freedesktop/PackageKit >/dev/null 2>&1 && return 0
        sleep 1
    done
    return 1
}

# use_root ROOT: the captured system in place of the container's own.
use_root() {
    local root="$1" release="$2"
    rm -rf /etc/apt
    cp -a "${root}/etc/apt" /etc/apt
    cp "${root}/var/lib/dpkg/status" /var/lib/dpkg/status
    cp "${root}/var/lib/apt/extended_states" /var/lib/apt/extended_states
    # The foreign architectures of the release (i386 for Steam).
    : > /var/lib/dpkg/arch
    if [[ -r "${FIX}/${release}/arch" ]]; then
        cp "${FIX}/${release}/arch" /var/lib/dpkg/arch
    fi
}

updater_of() { # the updater a release runs
    case "$1" in
        # Nightly 1 (fixture "1") plans like 2.2.x: no refresh before the
        # update, every id GetUpdates does not block.
        1 | 1-* | 2.2 | 2.2.*) echo old ;;
        *) echo nightly3 ;;
    esac
}

fail=0
if ! fetch_stale; then
    say "FAIL: Debian's lists of ${PC_STALE_DATE} could not be fetched from snapshot.debian.org (${PC_REPORT}/stale-update.txt)"
    exit 2
fi
for release in ${PC_RELEASES}; do
    for suite in ${PC_SUITES}; do
        id="${release}-${suite}"
        root="${ROOTS}/${id}"
        [[ -d "${root}" ]] || continue
        own="$(updater_of "${release}")"
        cases="${own}:fresh ${own}:stale"
        [[ "${own}" == nightly3 ]] || cases+=" nightly3:stale"
        for c in ${cases}; do
            mode="${c%%:*}"
            lists="${c#*:}"
            out="${PC_REPORT}/${id}.pk-${mode}-${lists}.txt"
            use_root "${root}" "${release}"
            lists_for "${lists}"
            # The candidate's own list for this suite: the shared lists hold
            # only the suite the apt stage fetched last, and without it the
            # case would run with no candidate at all.
            if [[ -e /etc/apt/sources.list.d/pubcheck-candidate.sources ]]; then
                apt-get update -q -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/pubcheck-candidate.sources \
                    -o Dir::Etc::sourceparts=/nonexistent -o APT::Get::List-Cleanup=0 >> "${PC_REPORT}/pk-tools.txt" 2>&1 \
                    || { say "FAIL ${id}: the candidate's list could not be read"; fail=1; continue; }
            fi
            if ! start_pk "${out%.txt}.daemon.txt"; then
                say "FAIL ${id} ${mode} updater, ${lists} lists: packagekitd did not start"
                fail=1
                continue
            fi
            timeout 2400 python3 "${HERE}/pk-plan.py" "${mode}" "${PC_ID}" > "${out}" 2>&1
            status=$?
            line="$(grep '^RESULT ' "${out}" | tail -n 1)"
            [[ -n "${line}" ]] || line="RESULT FAIL no result (exit ${status})"
            verdict="$(cut -d' ' -f2 <<< "${line}")"
            say "${verdict} ${id} through the ${mode} updater, ${lists} Debian lists: $(cut -d' ' -f3- <<< "${line}")"
            [[ "${verdict}" == PASS ]] || fail=1
        done
    done
done
pkill -x packagekitd 2>/dev/null || true
exit "${fail}"
