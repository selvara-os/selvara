#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Publish-time check (Nightly 3, A2c): before an update site is published, ask
# apt what it would do on the systems of the testers. From every supported
# previous release (2.2 and 2.2.1) it simulates apt-get full-upgrade against
# the candidate repository, on a system with i386 multiarch, Debian's Steam
# (steam-installer from contrib with its real dependency closure, read from
# the archive at each run), a program installed by hand from a .deb, and a
# third-party repository built for another distribution, with today's Debian
# archive. It FAILS on any unmet dependency, any apt error, and any removal of
# a <id>-* package, of a steam-* package or of the manual install: the 2.2.1 bug was exactly such a removal, brought by a newer
# KWin in Debian that our plugins did not match (ADR-0711).
#
# Usage: pubcheck.sh [SITE]              SITE is a site.tar.gz or an extracted site
#                                        tree (default out/updates/release/site.tar.gz)
#        pubcheck.sh --debs DIR          a folder of .deb files as the one suite
#        pubcheck.sh --gate SITE         as above, for the publish scripts: honours
#                                        PUBCHECK_SKIP and prints the blocking message
# Environment:
#   PUBCHECK_RELEASES   releases to start from (default: every folder of the fixtures)
#   PUBCHECK_STALE_DATE the time of the old Debian lists of the updater path
#                       (YYYYMMDDTHHMMSSZ, default: the build time of the oldest release)
#   PUBCHECK_UPDATER=0  the apt stage only (debugging; never for a publish)
#   PUBCHECK_KEY        public key of a test site (publish-updates.sh sets it)
#   PUBCHECK_SKIP       a reason, in words. Skips the check in --gate mode only, prints
#                       a warning, and appends date, user, site checksum and reason to
#                       out/pubcheck/skips.log. There is no other bypass.
#
# Why this way (fast path) and not a VM boot: the answer of apt depends only on
# the dpkg status, the apt configuration and the package indexes. The status
# and /etc/apt of a 2.2 and of a 2.2.1 system, with i386 libraries and Steam,
# are captured once from the VM disks of Nightly 2.2.1 by pubcheck-capture.sh
# (out/pubcheck/fixtures/<release>). A rootless build container then runs the
# real apt-get of Debian trixie on those files in about a minute, with no boot,
# no disk copy and no VM slot, so the check can sit in front of every publish.
# What it can miss: anything that happens after apt has chosen (maintainer
# scripts, a session that does not start, held-stack file regeneration by our
# postinst). Those stay with the VM tests (tests/vm/test-n221.sh apt, session).
# Re-capture the fixtures when a release is added to the supported ones:
#   build/scripts/vm-slot.sh build/scripts/pubcheck-capture.sh 2.2.1 <disk folder>
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

GATE=0
DEBS=""
SITE=""
while (( $# > 0 )); do
    case "$1" in
        --gate) GATE=1 ;;
        --debs) shift; DEBS="${1:?--debs needs a folder}" ;;
        -*) die "unknown option $1" ;;
        *) [[ -z "${SITE}" ]] || die "only one SITE"; SITE="$1" ;;
    esac
    shift
done

WORK="${OUT_DIR}/pubcheck"
install -d "${WORK}"

if (( GATE )) && [[ -n "${PUBCHECK_SKIP:-}" ]]; then
    sum="none"
    [[ ! -f "${SITE}" ]] || sum="$(sha256sum < "${SITE}" | cut -d' ' -f1)"
    printf '%s user=%s site=%s sha256=%s reason=%s\n' "$(date -u +%FT%TZ)" "$(id -un)" "${SITE}" "${sum}" "${PUBCHECK_SKIP}" \
        >> "${WORK}/skips.log"
    log "WARNING: the publish-time check is SKIPPED on request (PUBCHECK_SKIP): ${PUBCHECK_SKIP}"
    log "WARNING: logged in ${WORK}/skips.log"
    exit 0
fi

FIX="${WORK}/fixtures"
releases="${PUBCHECK_RELEASES:-}"
if [[ -z "${releases}" ]]; then
    # A missing folder must reach the message below, not end the script
    # silently through pipefail.
    releases="$(find "${FIX}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort -V | tr '\n' ' ' || true)"
fi
[[ -n "${releases// }" ]] || die "no captured systems in ${FIX}: run build/scripts/vm-slot.sh build/scripts/pubcheck-capture.sh 2.2 <disk folder>, and the same for 2.2.1"
for r in ${releases}; do
    for f in status extended_states etc-apt.tar; do
        [[ -r "${FIX}/${r}/${f}" ]] || die "${FIX}/${r}/${f} is missing: capture ${r} again with pubcheck-capture.sh"
    done
done

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
REPORT="${WORK}/report-${stamp}"
install -d "${REPORT}"
mode=site
if [[ -n "${DEBS}" ]]; then
    mode=debs
    cand="$(realpath "${DEBS}")"
    compgen -G "${cand}/*.deb" >/dev/null || die "no .deb files in ${DEBS}"
else
    SITE="$(realpath "${SITE:-${OUT_DIR}/updates/release/site.tar.gz}")"
    if [[ -f "${SITE}" ]]; then
        cand="${WORK}/candidate-site"
        rm -rf "${cand}"
        install -d "${cand}"
        tar -xzf "${SITE}" -C "${cand}" --no-same-owner --no-same-permissions
    elif [[ -d "${SITE}" ]]; then
        cand="${SITE}"
    else
        die "no site ${SITE}"
    fi
fi

# The key the candidate is signed with: the release key the base ships, or
# PUBCHECK_KEY (a host path) for a test site signed with the test key.
pc_key="/src/build/keys/${DISTRO_ID}-archive-keyring.pgp"
if [[ -n "${PUBCHECK_KEY:-}" ]]; then
    [[ -r "${PUBCHECK_KEY}" ]] || die "PUBCHECK_KEY ${PUBCHECK_KEY} cannot be read"
    pc_key="$(realpath "${PUBCHECK_KEY}")"
fi
# The candidate must be visible at the same path inside the container.
mounts="${WORK}:${WORK}"
[[ "${pc_key}" == /src/* ]] || mounts+=" ${pc_key}:${pc_key}:ro"
if [[ "${cand}" != "${WORK}"/* ]]; then
    mounts+=" ${cand}:${cand}:ro"
fi
log "publish-time check: releases ${releases}; candidate ${cand} (${mode})"
rc=0
CONTAINER_VOLUMES="${mounts}" "${REPO_ROOT}/build/scripts/container.sh" run \
    env PC_ID="${DISTRO_ID}" PC_MODE="${mode}" PC_CAND="${cand}" PC_RELEASES="${releases}" \
        PC_KEY="${pc_key}" PC_WORK="${WORK}" PC_REPORT="${REPORT}" \
        build/scripts/inner/pubcheck.sh || rc=$?

# The updater's own code path (inner/pubcheck-pk.sh): the same systems
# through PackageKit as Settings > Software Update drives it, with today's
# lists and with Debian's lists of PUBCHECK_STALE_DATE (before the last
# point release the candidate was built against). Only when the apt stage
# passed: the roots and lists it made are reused.
if (( rc == 0 )) && [[ "${PUBCHECK_UPDATER:-1}" != 0 ]]; then
    stale="${PUBCHECK_STALE_DATE:-}"
    if [[ -z "${stale}" ]]; then
        # The build time of the oldest captured release, from its VERSION_ID
        # (0.1.0~beta1+nYYYYMMDDHHMM): its lists can be that old.
        for r in ${releases}; do
            stamp_r="$(sed -n 's/^VERSION_ID=.*+n\([0-9]\{12\}\).*/\1/p' "${FIX}/${r}/info.txt" 2>/dev/null | head -n 1)"
            if [[ -n "${stamp_r}" ]] && { [[ -z "${stale}" ]] || [[ "${stamp_r}" < "${stale}" ]]; }; then stale="${stamp_r}"; fi
        done
        [[ -n "${stale}" ]] || die "no release in ${FIX} names its build time: set PUBCHECK_STALE_DATE=YYYYMMDDTHHMMSSZ"
        stale="${stale:0:8}T${stale:8:4}00Z"
    fi
    [[ "${stale}" =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || die "PUBCHECK_STALE_DATE '${stale}' is not YYYYMMDDTHHMMSSZ"
    suites=pubcheck
    if [[ "${mode}" == site ]]; then
        suites=""
        for d in "${cand}"/dists/*/; do
            if grep -q '^Package:' "${d}main/binary-amd64/Packages" 2>/dev/null; then suites+="$(basename "${d}") "; fi
        done
    fi
    log "updater path: the same systems through PackageKit, today's lists and Debian's of ${stale}"
    CONTAINER_VOLUMES="${mounts}" "${REPO_ROOT}/build/scripts/container.sh" run \
        env PC_ID="${DISTRO_ID}" PC_WORK="${WORK}" PC_REPORT="${REPORT}" PC_RELEASES="${releases}" \
            PC_SUITES="${suites}" PC_STALE_DATE="${stale}" \
            build/scripts/inner/pubcheck-pk.sh || rc=$?
fi

if (( rc != 0 )); then
    {
        printf '\nPUBLISH BLOCKED: the publish-time check failed (exit %s). The details are in %s.\n' "${rc}" "${REPORT}"
        printf 'A system of a supported release would hit a problem with apt-get full-upgrade: fix the packages\n'
        printf 'and run this check again. Nothing was uploaded.\n'
        if (( GATE )); then
            printf 'Only if you must publish anyway: PUBCHECK_SKIP="<reason in words>" repeats the command; the reason is logged.\n'
        fi
    } >&2
    exit "${rc}"
fi
log "publish-time check passed (${REPORT})"
