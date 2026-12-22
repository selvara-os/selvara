# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Common shell library for the build, dev VM and test scripts.
# Source it from a bash script: . "$(dirname "$0")/../scripts/lib.sh"
# shellcheck shell=bash

if [[ -n "${DISTRO_LIB_LOADED:-}" ]]; then
    return 0
fi
DISTRO_LIB_LOADED=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${REPO_ROOT}/out"
# The main checkout: the one place that holds the shared out/ (golden VM
# disks, fixtures, slot locks) for every worktree. Equal to REPO_ROOT when
# the script runs from the main checkout itself.
MAIN_ROOT="$(dirname "$(git -C "${REPO_ROOT}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)")"
[[ -d "${MAIN_ROOT}/out" ]] || MAIN_ROOT="${REPO_ROOT}"
export REPO_ROOT OUT_DIR MAIN_ROOT

log() {
    printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" >&2
}

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

# Load branding.env and build/config.env into the environment.
# One build at a time (packages, repositories, ISO): they share the
# container's apt cache, and parallel runs fail on its lock. The lock is
# held until the calling script exits. With BUILD_LOCK_NOWAIT=1 a busy
# lock makes the script exit at once with status 75, so the caller can do
# something else and try again later instead of waiting.
take_build_lock() {
    local lock="${OUT_DIR}/.build.lock"
    mkdir -p "${OUT_DIR}"
    exec 9>"${lock}"
    if [[ -n "${BUILD_LOCK_NOWAIT:-}" ]]; then
        flock -n 9 || { log "another build is running; try again later"; exit 75; }
    elif ! flock -n 9; then
        log "waiting for the build running before this one"
        flock 9
    fi
}

load_config() {
    local file
    for file in "${REPO_ROOT}/branding.env" "${REPO_ROOT}/build/config.env"; do
        [[ -r "${file}" ]] || die "missing ${file}"
        set -a
        # shellcheck disable=SC1090
        . "${file}"
        set +a
    done

    [[ "${DISTRO_ID}" =~ ^[a-z][a-z0-9-]*[a-z0-9]$ ]] \
        || die "DISTRO_ID '${DISTRO_ID}' must match ^[a-z][a-z0-9-]*[a-z0-9]$"
    [[ "${DISTRO_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(~[a-z0-9]+(\.[0-9]+)?)?$ ]] \
        || die "DISTRO_VERSION '${DISTRO_VERSION}' is not MAJOR.MINOR.PATCH with an optional ~prerelease"
    # A nightly build (NIGHTLY_STAMP=YYYYMMDDHHMM, UTC) gets a version above
    # the release it follows and below the next one (0.1.0~beta1 <
    # 0.1.0~beta1+n202611151830 < 0.1.0~beta2), so every night is an update
    # for testers and the next Beta catches up with them (ADR-0441).
    if [[ -n "${NIGHTLY_STAMP:-}" ]]; then
        [[ "${NIGHTLY_STAMP}" =~ ^[0-9]{12}$ ]] || die "NIGHTLY_STAMP '${NIGHTLY_STAMP}' is not YYYYMMDDHHMM"
        DISTRO_VERSION="${DISTRO_VERSION}+n${NIGHTLY_STAMP}"
        export DISTRO_VERSION
    fi
    # A test build for Davide's own computer (ADR-0861): the stamp of the build
    # and a ~dev suffix (NIGHTLY_DEV=n4dev1), so it is above the release it
    # follows and below the next published one: 0.1.0~beta1+n202611231844 <
    # 0.1.0~beta1+n202611251830~n4dev1 < 0.1.0~beta1+n202611271200. The
    # published release then replaces it through the normal upgrade.
    if [[ -n "${NIGHTLY_DEV:-}" ]]; then
        [[ -n "${NIGHTLY_STAMP:-}" ]] || die "NIGHTLY_DEV needs NIGHTLY_STAMP"
        [[ "${NIGHTLY_DEV}" =~ ^[a-z0-9]+$ ]] || die "NIGHTLY_DEV '${NIGHTLY_DEV}' is lower case letters and digits"
        DISTRO_VERSION="${DISTRO_VERSION}~${NIGHTLY_DEV}"
        export DISTRO_VERSION
    fi
    # A numbered nightly (NIGHTLY_NUMBER=2) names itself in os-release, About
    # and crash reports: "SelvaraOS Canopy Beta 1 Nightly 2" (Davide, Nightly 2).
    # A point release of a nightly names itself with NIGHTLY_LABEL instead
    # (NIGHTLY_LABEL=2.2.1: "... Nightly 2.2.1"); it starts with the number.
    if [[ -n "${NIGHTLY_NUMBER:-}" ]]; then
        [[ "${NIGHTLY_NUMBER}" =~ ^[0-9]+$ ]] || die "NIGHTLY_NUMBER '${NIGHTLY_NUMBER}' is not a number"
        if [[ -n "${NIGHTLY_LABEL:-}" ]]; then
            [[ "${NIGHTLY_LABEL}" =~ ^${NIGHTLY_NUMBER}(\.[0-9]+)+$ ]] \
                || die "NIGHTLY_LABEL '${NIGHTLY_LABEL}' is not ${NIGHTLY_NUMBER}.N[.N]"
        fi
        DISTRO_VERSION_NAME="${DISTRO_VERSION_NAME} Nightly ${NIGHTLY_LABEL:-${NIGHTLY_NUMBER}}"
        export DISTRO_VERSION_NAME
    fi
    [[ -n "${DISTRO_VERSION_NAME}" ]] || die "DISTRO_VERSION_NAME is empty"

    # Derived names (ADR-0193): "SelvaraOS Canopy Beta 1", the codename
    # "canopy", and the ISO's base name "selvaraos-canopy-beta-1".
    DISTRO_PRETTY_NAME="${DISTRO_NAME} ${DISTRO_VERSION_NAME}"
    DISTRO_RELEASE_CODENAME="${DISTRO_RELEASE_NAME,,}"
    DISTRO_ISO_NAME="$(printf '%s %s' "${DISTRO_NAME}" "${DISTRO_VERSION_NAME}" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/-$//')"
    export DISTRO_PRETTY_NAME DISTRO_RELEASE_CODENAME DISTRO_ISO_NAME
    [[ -n "${DISTRO_NAME}" ]] || die "DISTRO_NAME is empty"

    # Per-user state that must never live in the repository tree:
    # development signing key, dev VM SSH key and passwords.
    DEV_STATE_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/${DISTRO_ID}-dev"
    export DEV_STATE_DIR
}

# Pick the container engine: $CONTAINER_ENGINE, else podman, else docker.
container_engine() {
    if [[ -n "${CONTAINER_ENGINE:-}" ]]; then
        command -v "${CONTAINER_ENGINE}" >/dev/null 2>&1 \
            || die "CONTAINER_ENGINE=${CONTAINER_ENGINE} is not installed"
        printf '%s\n' "${CONTAINER_ENGINE}"
    elif command -v podman >/dev/null 2>&1; then
        printf 'podman\n'
    elif command -v docker >/dev/null 2>&1; then
        printf 'docker\n'
    else
        die "no container engine found: install podman (recommended) or docker"
    fi
}

require_cmd() {
    local cmd
    for cmd in "$@"; do
        command -v "${cmd}" >/dev/null 2>&1 || die "required command not found: ${cmd}"
    done
}
