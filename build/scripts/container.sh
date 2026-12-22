#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Build container management.
#
# Usage: container.sh build          build the image from build/container/Containerfile
#        container.sh run CMD...     run CMD inside the image as the invoking user
#        container.sh shell          interactive shell inside the image
#
# The repository is mounted at /src, the developer state directory
# (~/.local/share/<id>-dev) at /dev-state and an APT archive cache at
# /var/cache/apt/archives. With rootless podman, root inside the container is
# the invoking user on the host, so files written to out/ belong to that user.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

ENGINE="$(container_engine)"
IMAGE="localhost/${DISTRO_ID}-build:${DEBIAN_SUITE}"
export IMAGE

image_exists() {
    "${ENGINE}" image exists "${IMAGE}" 2>/dev/null \
        || "${ENGINE}" image inspect "${IMAGE}" >/dev/null 2>&1
}

# Containers run by root use the host's network: a rootful engine routes
# them through a bridge, and a host firewall that drops forwarded traffic
# (ufw's default) cuts them off, while rootless ones are not forwarded.
root_network_flags() {
    if [[ "$(id -u)" == 0 ]]; then
        printf '%s\n' --network=host
    fi
}

cmd_build() {
    local network_flags=()
    mapfile -t network_flags < <(root_network_flags)
    log "building ${IMAGE} with ${ENGINE}"
    "${ENGINE}" build \
        "${network_flags[@]}" \
        --pull=newer \
        --build-arg "DEBIAN_SUITE=${DEBIAN_SUITE}" \
        --tag "${IMAGE}" \
        --file "${REPO_ROOT}/build/container/Containerfile" \
        "${REPO_ROOT}/build/container"
}

cmd_run() {
    (( $# > 0 )) || die "usage: container.sh run CMD..."
    image_exists || die "image ${IMAGE} not found: run 'make container' first"
    local tty_flags=()
    if [[ -t 0 && -t 1 ]]; then
        tty_flags=(--interactive --tty)
    fi
    install -d -m 0700 "${DEV_STATE_DIR}"
    # The release key is hidden from every container (an empty directory
    # over /dev-state/release-gnupg): only the publish scripts set
    # CONTAINER_RELEASE_KEY=1 (ADR-0723). Test sites use the test key
    # (build/scripts/test-key.sh).
    local release_mask=(--mount "type=tmpfs,destination=/dev-state/release-gnupg")
    # podman copies what is under a tmpfs into it unless told not to.
    [[ "${ENGINE}" != *podman* ]] || release_mask=(--mount "type=tmpfs,destination=/dev-state/release-gnupg,notmpcopyup")
    if [[ "${CONTAINER_RELEASE_KEY:-0}" == 1 ]]; then
        release_mask=()
    fi
    # CONTAINER_VOLUMES: more "host:container" mounts, space separated.
    local extra=() volume
    for volume in ${CONTAINER_VOLUMES:-}; do
        if [[ "${CONTAINER_RELEASE_KEY:-0}" != 1 && "$(realpath -m "${volume%%:*}")" == "$(realpath -m "${DEV_STATE_DIR}/release-gnupg")"* ]]; then
            die "the release key is only for the publish scripts: use the test key (build/scripts/test-key.sh) for a test site"
        fi
        extra+=(--volume "${volume}")
    done
    # apt inside the container takes ownership of partial/; only create it.
    mkdir -p "${OUT_DIR}/cache/apt-archives/partial"
    "${ENGINE}" run --rm "${tty_flags[@]}" \
        --security-opt label=disable \
        --volume "${REPO_ROOT}:/src" \
        --volume "${DEV_STATE_DIR}:/dev-state" \
        "${release_mask[@]}" \
        --volume "${OUT_DIR}/cache/apt-archives:/var/cache/apt/archives" \
        "${extra[@]}" \
        --workdir /src \
        --env HOME=/tmp \
        --env GNUPGHOME=/dev-state/gnupg \
        --env "DEB_BUILD_OPTIONS=${DEB_BUILD_OPTIONS:-}" \
        --env "DEB_CFLAGS_APPEND=${DEB_CFLAGS_APPEND:-}" \
        --env "DEB_CXXFLAGS_APPEND=${DEB_CXXFLAGS_APPEND:-}" \
        --env "DEB_LDFLAGS_APPEND=${DEB_LDFLAGS_APPEND:-}" \
        "${IMAGE}" "$@"
}

# Like run, privileged, for live-build (mounts, chroots). As root it runs
# on the rootful engine with the host's /dev (loop devices); as a user it
# runs on rootless podman, whose user namespace is enough for debootstrap,
# the chroot mounts and the ISO (ADR-0183).
cmd_run_privileged() {
    (( $# > 0 )) || die "usage: container.sh run-privileged CMD..."
    image_exists || die "image ${IMAGE} not found: run 'make container' first"
    local flags=(--rm --privileged --security-opt label=disable
                 --volume "${REPO_ROOT}:/src" --workdir /src --env HOME=/root)
    if [[ "$(id -u)" == 0 ]]; then
        flags+=(--network=host --volume /dev:/dev)
    else
        [[ "${ENGINE}" == podman ]] || die "a build without root needs podman"
    fi
    "${ENGINE}" run "${flags[@]}" "${IMAGE}" "$@"
}

main() {
    local command="${1:-}"
    (( $# > 0 )) && shift
    case "${command}" in
        build) cmd_build ;;
        run) cmd_run "$@" ;;
        run-privileged) cmd_run_privileged "$@" ;;
        shell) cmd_run bash -l ;;
        *) die "usage: container.sh build|run CMD...|run-privileged CMD...|shell" ;;
    esac
}

main "$@"
