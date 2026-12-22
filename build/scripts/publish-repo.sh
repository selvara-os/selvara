#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Signed development APT repository in out/repo/.
#
# Usage: publish-repo.sh [publish]   publish every built package (out/packages/)
#        publish-repo.sh serve       serve out/repo on 127.0.0.1 as a systemd user unit
#        publish-repo.sh serve-stop  stop serving
#
# The repository is rebuilt from scratch on each publish and signed with the
# development key from the developer state directory. Guests of the dev VM
# reach it through QEMU user networking at the URL in DISTRO_DEV_REPO_URL.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

UNIT="${DISTRO_ID}-devrepo"

repo_port() {
    local rest="${DISTRO_DEV_REPO_URL#*://}"
    rest="${rest%%/*}"
    [[ "${rest}" == *:* ]] || die "DISTRO_DEV_REPO_URL has no explicit port: ${DISTRO_DEV_REPO_URL}"
    printf '%s\n' "${rest##*:}"
}

cmd_publish() {
    take_build_lock
    "${REPO_ROOT}/build/scripts/container.sh" run build/scripts/inner/publish.sh
}

cmd_serve() {
    local port
    port="$(repo_port)"
    [[ -f "${OUT_DIR}/repo/dists/${DEBIAN_SUITE}/InRelease" ]] || die "no repository: run 'make repo'"
    if systemctl --user --quiet is-active "${UNIT}.service"; then
        log "already serving on 127.0.0.1:${port}"
        return 0
    fi
    systemctl --user reset-failed "${UNIT}.service" 2>/dev/null || true
    systemd-run --user --quiet --unit="${UNIT}" --collect \
        -- python3 -I -m http.server "${port}" --bind 127.0.0.1 --directory "${OUT_DIR}/repo"
    local tries=0
    until (exec 3<>"/dev/tcp/127.0.0.1/${port}") 2>/dev/null; do
        (( ++tries < 50 )) || die "repository server did not start: journalctl --user -u ${UNIT}"
        sleep 0.1
    done
    log "serving ${OUT_DIR}/repo on 127.0.0.1:${port} (guests: ${DISTRO_DEV_REPO_URL})"
}

cmd_serve_stop() {
    systemctl --user stop "${UNIT}.service" 2>/dev/null || true
}

case "${1:-publish}" in
    publish) cmd_publish ;;
    serve) cmd_serve ;;
    serve-stop) cmd_serve_stop ;;
    *) die "usage: publish-repo.sh [publish]|serve|serve-stop" ;;
esac
