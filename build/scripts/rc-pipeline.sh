#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Release-candidate pipeline (ADR-0832). One command per step, each writing
# its evidence under out/rc/. It never publishes, never signs with the
# release key and never touches r2.env or out/updates (it only reads the
# published site's package index).
#
# Usage: build/scripts/rc-pipeline.sh STEP
#   build     a release build of EVERY source directory of the tree (one
#             heavy slot): NIGHTLY_NUMBER is required, so the lockstep
#             dependencies are in the packages (ADR-0722), and every part,
#             the three KWin plugins included, is rebuilt at one stamp
#             against the KWin of the build container (ADR-0711)
#   gather    the .debs of that build into out/rc/debs, then `check`
#   check     rc-check.py on out/rc/debs: one version per package, every
#             package of the tree, the lockstep Depends on every part, the
#             plugins at the release version on the desktop's KWin, no
#             published version reused (fails the pipeline otherwise)
#   base      the parts of the suspend fix inside the built base package
#   pubcheck  pubcheck.sh --debs out/rc/debs: every fixture release, the
#             apt simulations and the updater paths, stale and fresh lists
#   soak      the accelerated soak with suspend cycles on a 2 GB VM, on a
#             reflink copy of RC_SOAK_BASE (a folder with disk.qcow2 and
#             efivars.fd, a clean base; never a disk that was tested on)
#   all       build, gather, base, pubcheck
#
# Environment:
#   NIGHTLY_NUMBER   required by build for a nightly (its number, e.g. 3)
#   RC_FINAL         1 builds the release itself ("Canopy Beta 1", no nightly
#                    number); NIGHTLY_NUMBER must then be unset
#   NIGHTLY_LABEL    optional (e.g. 3.1), see lib.sh
#   STAMP            the release stamp, YYYYMMDDHHMM (default: now, UTC);
#                    build writes it to out/rc/build.env for the later steps
#   RC_PUBLISHED     the published site to compare with (default
#                    out/updates/release/site.tar.gz when it exists; "none"
#                    to skip)
#   RC_SOAK_BASE     required by soak
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

RC="${OUT_DIR}/rc"
ENV_FILE="${RC}/build.env"

saved() { # the value of KEY written by the build step
    [[ -r "${ENV_FILE}" ]] || die "no ${ENV_FILE}: run the build step first"
    sed -n "s/^$1=//p" "${ENV_FILE}"
}

step_build() {
    [[ "${RELEASE_LOCKSTEP:-}" != 0 ]] || die "RELEASE_LOCKSTEP=0 turns the lockstep off: not allowed for an RC"
    if [[ "${RC_FINAL:-}" == 1 ]]; then
        # The public release carries no nightly number in its name (ADR-0973).
        [[ -z "${NIGHTLY_NUMBER:-}${NIGHTLY_LABEL:-}" ]] \
            || die "RC_FINAL=1 builds the release itself: unset NIGHTLY_NUMBER and NIGHTLY_LABEL"
        export RELEASE_LOCKSTEP=1
    else
        [[ -n "${NIGHTLY_NUMBER:-}" ]] \
            || die "set NIGHTLY_NUMBER for a nightly or RC_FINAL=1 for the release (the lockstep dependencies come only with one of them)"
    fi
    local stamp="${STAMP:-${NIGHTLY_STAMP:-$(date -u +%Y%m%d%H%M)}}" base_version="${DISTRO_VERSION%%+n*}"
    [[ "${stamp}" =~ ^[0-9]{12}$ ]] || die "STAMP '${stamp}' is not YYYYMMDDHHMM"
    install -d "${RC}"
    local head
    head="$(git -C "${REPO_ROOT}" rev-parse HEAD)"
    git -C "${REPO_ROOT}" diff --quiet HEAD -- packages forks build \
        || die "uncommitted changes in packages/, forks/ or build/: an RC is built from a commit"
    {
        printf 'HEAD=%s\n' "${head}"
        printf 'STAMP=%s\n' "${stamp}"
        printf 'NIGHTLY_NUMBER=%s\n' "${NIGHTLY_NUMBER:-}"
        printf 'NIGHTLY_LABEL=%s\n' "${NIGHTLY_LABEL:-}"
        printf 'VERSION=%s+n%s\n' "${base_version}" "${stamp}"
    } > "${ENV_FILE}"
    log "release build of ${head:0:12} at ${stamp} (${DISTRO_PRETTY_NAME}): every source directory"
    local status=0
    # No directory names: build-packages.sh builds every directory of
    # packages/ and forks/, so no part (and no KWin plugin) can be left out.
    NIGHTLY_STAMP="${stamp}" "${REPO_ROOT}/build/scripts/heavy-slot.sh" \
        "${REPO_ROOT}/build/scripts/build-packages.sh" build 2>&1 | tee "${RC}/build-${stamp}.log" || status=$?
    (( status == 0 )) || die "the release build failed (exit ${status}): ${RC}/build-${stamp}.log"
    grep -q "lockstep: .* need ${DISTRO_ID}-desktop (>= ${base_version}+n${stamp})" "${RC}/build-${stamp}.log" \
        || die "the build log shows no lockstep dependency: not a release build"
}

step_gather() {
    local stamp f dir
    stamp="$(saved STAMP)"
    rm -rf "${RC}/debs"
    install -d "${RC}/debs"
    # build-packages.sh empties out/packages/<dir> before it builds <dir>,
    # so after a full build every folder holds that build's files only.
    for dir in "${OUT_DIR}"/packages/*/; do
        for f in "${dir}"*.deb; do
            [[ -e "${f}" ]] || continue
            case "$(basename "${f}")" in *-dbgsym_*) continue ;; esac
            cp --reflink=auto "${f}" "${RC}/debs/"
        done
    done
    find "${RC}/debs" -name '*.deb' -printf '%f\n' | sort > "${RC}/debs.txt"
    log "$(wc -l < "${RC}/debs.txt") .deb files in ${RC}/debs (stamp ${stamp})"
    step_check
}

step_check() {
    local version published="${RC_PUBLISHED:-${OUT_DIR}/updates/release/site.tar.gz}" indexes=() index
    version="$(saved VERSION)"
    if [[ "${published}" != none && -f "${published}" ]]; then
        # Read only: the index of the published suites, extracted to out/rc.
        rm -rf "${RC}/published"
        install -d "${RC}/published"
        tar -xzf "${published}" -C "${RC}/published" --wildcards './dists/*/main/binary-*/Packages' 2>/dev/null || true
        while IFS= read -r index; do
            indexes+=("${index#"${REPO_ROOT}"/}")
        done < <(find "${RC}/published" -name Packages -path '*binary-amd64*' | sort)
        log "compared with ${published}: ${#indexes[@]} package indexes"
    else
        log "no published site to compare with (${published})"
    fi
    local status=0
    "${REPO_ROOT}/build/scripts/container.sh" run python3 build/scripts/inner/rc-check.py \
        "${DISTRO_ID}" "out/rc/debs" /src "${version}" "${indexes[@]}" 2>&1 | tee "${RC}/check.txt" || status=$?
    (( status == 0 )) || die "the set is not a complete release set: ${RC}/check.txt"
}

step_base() {
    local deb dir="${RC}/base-x"
    deb="$(find "${RC}/debs" -name "${DISTRO_ID}-base_*.deb" | head -n 1)"
    [[ -n "${deb}" ]] || die "no ${DISTRO_ID}-base .deb in ${RC}/debs"
    rm -rf "${dir}"
    install -d "${dir}"
    "${REPO_ROOT}/build/scripts/container.sh" run sh -c \
        "dpkg-deb -x '${deb#"${REPO_ROOT}"/}' out/rc/base-x/x && dpkg-deb -e '${deb#"${REPO_ROOT}"/}' out/rc/base-x/c"
    {
        echo "== ${deb##*/}"
        echo '-- display restore after resume'
        if grep -q 'output config failed\|atomic commit failed' "${dir}/x/usr/libexec/${DISTRO_ID}/wake-check" 2>/dev/null; then
            echo 'PRESENT: wake-check looks for the output-config failure'
        else
            echo 'MISSING: wake-check does not look for the output-config failure'
        fi
        echo '-- initramfs rebuild (maintainer scripts)'
        if grep -rl 'update-initramfs' "${dir}/c" >/dev/null 2>&1; then
            echo "PRESENT: $(grep -rl 'update-initramfs' "${dir}/c" | xargs -n1 basename | tr '\n' ' ')"
        else
            echo 'MISSING: no update-initramfs in the maintainer scripts'
        fi
        echo '-- NVIDIA video memory path'
        if grep -rq 'TemporaryFilePath' "${dir}/x/usr/lib/modprobe.d/" 2>/dev/null; then
            grep -rh 'TemporaryFilePath' "${dir}/x/usr/lib/modprobe.d/" | head -n 2
        else
            echo 'MISSING: no NVreg_TemporaryFilePath in /usr/lib/modprobe.d'
        fi
    } | tee "${RC}/base-check.txt"
    rm -rf "${dir}"
    ! grep -q '^MISSING' "${RC}/base-check.txt" || die "a part of the suspend fix is missing: ${RC}/base-check.txt"
}

step_pubcheck() {
    [[ -d "${RC}/debs" ]] || die "no ${RC}/debs: run the gather step first"
    local status=0
    "${REPO_ROOT}/build/scripts/pubcheck.sh" --debs "${RC}/debs" 2>&1 | tee "${RC}/pubcheck-$(date +%H%M).log" || status=$?
    (( status == 0 )) || die "pubcheck failed: ${RC}/pubcheck-*.log"
}

step_soak() {
    local base="${RC_SOAK_BASE:?RC_SOAK_BASE: a folder with a clean base disk.qcow2 and efivars.fd}"
    [[ -r "${base}/disk.qcow2" ]] || die "no ${base}/disk.qcow2"
    [[ -d "${RC}/debs" ]] || die "no ${RC}/debs: run the gather step first"
    install -d "${GATE_OUT:-${RC}/soak}"
    df -h /home | tail -n 1
    GATE_DISK="${base}/disk.qcow2" \
    GATE_DEBS="$(printf "%s " "${RC}"/debs/*.deb)" \
    GATE_STEPS="${GATE_STEPS:-soak suspend}" \
    GATE_GPUS="${GATE_GPUS:-software}" \
    GATE_SOAK_MINUTES="${GATE_SOAK_MINUTES:-60}" \
    GATE_SUSPENDS="${GATE_SUSPENDS:-4}" \
    GATE_OUT="${GATE_OUT:-${RC}/soak}" \
    VM_SIZE="${VM_SIZE:-small}" \
        "${REPO_ROOT}/build/scripts/vm-slot.sh" "${REPO_ROOT}/tests/vm/gate.sh" 2>&1 \
        | tee "${GATE_OUT:-${RC}/soak}/soak-$(date +%H%M).log"
}

case "${1:-}" in
    build | gather | check | base | pubcheck | soak) "step_$1" ;;
    all) step_build; step_gather; step_base; step_pubcheck ;;
    *) sed -n '3,38p' "${BASH_SOURCE[0]}"; exit 2 ;;
esac
