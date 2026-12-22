#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the Debian source packages in packages/ and forks/ inside the build
# container.
#
# Usage: build-packages.sh [build] [DIR...]   build all packages, or the named
#                                             source directories (e.g. distro-base,
#                                             or dolphin for forks/dolphin)
#        build-packages.sh lint [DIR...]      run lintian on the built packages
#        build-packages.sh vm-install DIR     install the built .debs of DIR in the dev VM
#
# Each source directory is rendered with branding substitutions into
# out/build/src/<dir>/ (see render.py), built with dpkg-buildpackage and
# collected into out/packages/<dir>/. Logs go to out/logs/.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
take_build_lock

CONTAINER="${REPO_ROOT}/build/scripts/container.sh"
PACKAGES_DIR="${REPO_ROOT}/packages"
# Forks of upstream applications: a release tarball plus a patch series
# (docs/brief.md 5.11), built like the packages. Their directory names
# never repeat a name in packages/.
FORKS_DIR="${REPO_ROOT}/forks"
RENDER_ROOT="${OUT_DIR}/build/src"
RESULT_ROOT="${OUT_DIR}/packages"
LOG_DIR="${OUT_DIR}/logs"
KEYRING_DIR="${OUT_DIR}/build/keyring"

# Values derived from branding.env, available to templates as @NAME@ tokens.
export_derived() {
    DISTRO_MAINTAINER="${DISTRO_MAINTAINER_NAME} <${DISTRO_MAINTAINER_EMAIL}>"
    DISTRO_KEYRING_NAME="${DISTRO_ID}-archive-keyring"
    # The KWin of the held stack (the pin <id>-base ships): <id>-desktop needs
    # exactly it, like the KWin plugins (ADR-0722).
    DISTRO_HELD_KWIN_VERSION="$(awk '/^Package: src:kwin:any$/ { k = 1; next } k && /^Pin: version / { print $3; exit }' \
        "${PACKAGES_DIR}/distro-base/apt/@DISTRO_ID@-held-stack.pref" 2>/dev/null || true)"
    [[ -n "${DISTRO_HELD_KWIN_VERSION}" ]] || die "no src:kwin version in packages/distro-base/apt/@DISTRO_ID@-held-stack.pref"
    export DISTRO_MAINTAINER DISTRO_KEYRING_NAME DISTRO_HELD_KWIN_VERSION
}

# The source directory of a package name: packages/<name> or forks/<name>.
source_path() {
    local dir="$1" base
    for base in "${PACKAGES_DIR}" "${FORKS_DIR}"; do
        if [[ -f "${base}/${dir}/debian/control" ]]; then
            printf '%s\n' "${base}/${dir}"
            return 0
        fi
    done
    return 1
}

source_dirs() {
    local dir
    if (( $# > 0 )); then
        for dir in "$@"; do
            source_path "${dir}" >/dev/null \
                || die "not a package source directory: packages/${dir} or forks/${dir}"
            printf '%s\n' "${dir}"
        done
    else
        for dir in "${PACKAGES_DIR}"/*/ "${FORKS_DIR}"/*/; do
            [[ -f "${dir}debian/control" ]] && basename "${dir}"
        done
    fi
}

# The archive public key for packages that ship it: the release signing
# key in build/keys/ (ADR-0202), or the development key in a checkout
# without one.
prepare_keyring() {
    install -d "${KEYRING_DIR}"
    local release="${REPO_ROOT}/build/keys/${DISTRO_KEYRING_NAME}.pgp"
    if [[ -f "${release}" ]]; then
        cp "${release}" "${KEYRING_DIR}/${DISTRO_KEYRING_NAME}.pgp"
        return
    fi
    log "no release key in build/keys/: shipping the development archive key"
    "${CONTAINER}" run build/scripts/inner/devkey.sh export "/src/out/build/keyring"
}

# A package that packages third-party files declares them in
# debian/upstream-tarball.conf (URL, SHA256): the tarball is downloaded
# once into out/cache/upstream/, verified, and unpacked into upstream/ of the
# rendered tree, outside the branding substitutions (ADR-0132).
fetch_upstream() {
    local dir="$1" conf url sha256 tarball
    conf="$(source_path "${dir}")/debian/upstream-tarball.conf"
    [[ -f "${conf}" ]] || return 0
    url="$(sed -n 's/^URL=//p' "${conf}")"
    sha256="$(sed -n 's/^SHA256=//p' "${conf}")"
    [[ -n "${url}" && "${sha256}" =~ ^[0-9a-f]{64}$ ]] || die "${conf}: URL and SHA256 are required"
    tarball="${OUT_DIR}/cache/upstream/${sha256}-$(basename "${url}")"
    if [[ ! -f "${tarball}" ]]; then
        install -d "${OUT_DIR}/cache/upstream"
        log "downloading ${url}"
        curl -fsSL --retry 3 -o "${tarball}.part" "${url}"
        mv "${tarball}.part" "${tarball}"
    fi
    echo "${sha256}  ${tarball}" | sha256sum -c --quiet - || die "checksum mismatch for ${url}"
    rm -rf "${RENDER_ROOT}/${dir}/upstream"
    install -d "${RENDER_ROOT}/${dir}/upstream"
    tar -xf "${tarball}" -C "${RENDER_ROOT}/${dir}/upstream" --strip-components=1
}

render() {
    local dir="$1"
    install -d "${RENDER_ROOT}"
    python3 -I "${REPO_ROOT}/build/scripts/render.py" \
        "$(source_path "${dir}")" "${RENDER_ROOT}/${dir}"
    fetch_upstream "${dir}"
    # A release build (NIGHTLY_NUMBER set, or RELEASE_LOCKSTEP=1; never with
    # RELEASE_LOCKSTEP=0): every part of the release needs the desktop of the
    # release, so no updater can install half of it (lockstep.py, ADR-0722).
    # Development builds stay installable one by one.
    if [[ "${RELEASE_LOCKSTEP:-}" == 1 || ( -n "${NIGHTLY_NUMBER:-}" && "${RELEASE_LOCKSTEP:-}" != 0 ) ]]; then
        local parts
        parts="$(python3 -I "${REPO_ROOT}/build/scripts/lockstep.py" "${RENDER_ROOT}/${dir}/debian/control" "${DISTRO_ID}" "${DISTRO_VERSION}")"
        [[ -z "${parts}" ]] || log "lockstep: ${parts} need ${DISTRO_ID}-desktop (>= ${DISTRO_VERSION})"
    fi
    # A fork's version is written in its changelog: a ~dev build puts the
    # suffix there (ADR-0861), so the release of that version replaces it.
    if [[ -n "${NIGHTLY_DEV:-}" && -f "${FORKS_DIR}/${dir}/debian/control" ]]; then
        sed -i "1s/^\([^ ]* (\)\([^)]*\))/\1\2~${NIGHTLY_DEV})/" "${RENDER_ROOT}/${dir}/debian/changelog"
        log "${dir}: $(head -n 1 "${RENDER_ROOT}/${dir}/debian/changelog")"
    fi
    # A package that ships the archive key declares a debian/keyring/ directory.
    if [[ -d "${RENDER_ROOT}/${dir}/debian/keyring" ]]; then
        cp "${KEYRING_DIR}/${DISTRO_KEYRING_NAME}.pgp" "${RENDER_ROOT}/${dir}/debian/keyring/"
    fi
}

cmd_build() {
    local dirs dir log
    mapfile -t dirs < <(source_dirs "$@")
    (( ${#dirs[@]} > 0 )) || die "no packages found in packages/"
    export_derived
    install -d "${LOG_DIR}" "${RESULT_ROOT}"
    prepare_keyring
    for dir in "${dirs[@]}"; do
        log "building ${dir}"
        render "${dir}"
        log="${LOG_DIR}/package-${dir}.log"
        rm -rf "${RESULT_ROOT:?}/${dir}"
        if ! nice -n 15 ionice -c 3 "${CONTAINER}" run build/scripts/inner/build-package.sh \
                "/src/out/build/src/${dir}" "/src/out/packages/${dir}" > "${log}" 2>&1; then
            tail -n 40 "${log}" >&2
            die "build of ${dir} failed, full log: ${log}"
        fi
        log "built ${dir}: $(find "${RESULT_ROOT}/${dir}" -maxdepth 1 -name '*.deb' -printf '%f ')"
    done
}

cmd_lint() {
    local dirs dir
    mapfile -t dirs < <(source_dirs "$@")
    for dir in "${dirs[@]}"; do
        [[ -d "${RESULT_ROOT}/${dir}" ]] || die "${dir} is not built: run 'make packages'"
        log "lintian ${dir}"
        "${CONTAINER}" run build/scripts/inner/lint.sh "/src/out/packages/${dir}"
    done
}

cmd_vm_install() {
    local dir="${1:?usage: build-packages.sh vm-install DIR}"
    local debs=()
    [[ -d "${RESULT_ROOT}/${dir}" ]] || die "${dir} is not built: run 'make packages'"
    mapfile -t debs < <(find "${RESULT_ROOT}/${dir}" -maxdepth 1 -name '*.deb' | sort)
    (( ${#debs[@]} > 0 )) || die "no .deb files in ${RESULT_ROOT}/${dir}"
    "${REPO_ROOT}/build/devvm/devvm.sh" install "${debs[@]}"
    # Optional per-package step after installing, e.g. reloading the shell.
    local hook="${REPO_ROOT}/build/devvm/hooks/${dir}.sh"
    if [[ -x "${hook}" ]]; then
        log "running dev VM hook for ${dir}"
        "${hook}"
    fi
}

main() {
    local command="build"
    case "${1:-}" in
        build|lint|vm-install) command="$1"; shift ;;
    esac
    case "${command}" in
        build) cmd_build "$@" ;;
        lint) cmd_lint "$@" ;;
        vm-install) cmd_vm_install "$@" ;;
    esac
}

main "$@"
