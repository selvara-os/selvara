#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The public update site (ADR-0420, ADR-0441): the signed APT tree of the
# suites stable, <codename>-beta and <codename>-nightly, packed with its
# checksum as the release asset that the workflow of selvara-os/updates
# publishes on GitHub Pages. This script never uploads anything.
#
# Usage: publish-updates.sh add SUITE [DIR]  keep the .deb files of DIR (default:
#                                            out/packages and out/extra-debs) as the
#                                            newest build of SUITE
#        publish-updates.sh drop SUITE       forget the newest build of SUITE
#                                            (a bad build: the one before returns)
#        publish-updates.sh list             the builds kept per suite
#        publish-updates.sh build            sign the tree, check the limits, run the
#                                            publish-time check (pubcheck.sh: apt full-upgrade
#                                            from 2.2 and 2.2.1; a failure blocks) and pack
#                                            out/updates/release/site.tar.gz + .sha256
# SUITE is stable, beta or nightly.
#
# Environment:
#   RELEASE_GNUPGHOME   directory of the release key (default
#                       ~/.local/share/<id>-dev/release-gnupg, outside the
#                       repository). Its key must be the one <id>-base ships
#                       (build/keys/); another key, the development key
#                       included, is refused.
#   UPDATES_STATE_DIR   where builds and the result live (default out/updates);
#                       anywhere else the site is a test site, signed with the
#                       test key (build/scripts/test-key.sh), never the release key
#   UPDATES_TEST_SITE=1 a test site also in out/updates
#   UPDATES_KEEP_BUILDS builds kept for stable and beta (default 2)
#   UPDATES_NIGHTLY_DAYS days of nightly builds kept (default 5)
#   UPDATES_DEBUG_SYMBOLS  1 (default for nightly) keeps the -dbgsym packages of
#                       our own packages in the build, so a crash report can
#                       name functions after the user asks for them; 0 leaves
#                       them out. beta and stable never carry them: the site
#                       holds one build per suite, and the symbols are about
#                       100 MB of the 900 MB limit.
# The newest build of a suite is the suite; reprepro keeps one version of
# each package per suite, so the older builds are only the way back.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

STATE="$(realpath -m "${UPDATES_STATE_DIR:-${OUT_DIR}/updates}")"
# A site built anywhere but out/updates (UPDATES_STATE_DIR, or
# UPDATES_TEST_SITE=1) is a local test site: the test key signs it, the
# release key is refused (ADR-0723).
TEST_SITE=0
if [[ "${UPDATES_TEST_SITE:-0}" == 1 || "${STATE}" != "$(realpath -m "${OUT_DIR}/updates")" ]]; then
    TEST_SITE=1
fi
KEEP_BUILDS="${UPDATES_KEEP_BUILDS:-2}"
NIGHTLY_DAYS="${UPDATES_NIGHTLY_DAYS:-5}"

suite_name() {
    case "$1" in
        stable) printf 'stable\n' ;;
        beta) printf '%s-beta\n' "${DISTRO_RELEASE_CODENAME}" ;;
        nightly) printf '%s-nightly\n' "${DISTRO_RELEASE_CODENAME}" ;;
        *) die "unknown channel '$1': stable, beta or nightly" ;;
    esac
}

builds_of() {
    local dir="${STATE}/builds/$1"
    [[ -d "${dir}" ]] || return 0
    find "${dir}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort
}

now_epoch() {
    date -u -d "${UPDATES_NOW:-now}" +%s
}

prune() {
    local channel build count keep cutoff
    for channel in stable beta nightly; do
        mapfile -t builds < <(builds_of "${channel}")
        count="${#builds[@]}"
        (( count > 0 )) || continue
        if [[ "${channel}" == nightly ]]; then
            cutoff="$(date -u -d "@$(( $(now_epoch) - NIGHTLY_DAYS * 86400 ))" +%Y%m%dT%H%M%SZ)"
            for build in "${builds[@]:0:count-1}"; do
                if [[ "${build}" < "${cutoff}" ]]; then
                    rm -rf "${STATE}/builds/${channel}/${build}"
                    log "removed nightly build ${build} (older than ${NIGHTLY_DAYS} days)"
                fi
            done
        else
            keep="${KEEP_BUILDS}"
            (( count > keep )) || continue
            for build in "${builds[@]:0:count-keep}"; do
                rm -rf "${STATE}/builds/${channel}/${build}"
                log "removed ${channel} build ${build}"
            done
        fi
    done
}

# The kind of the release this build is (Nightly 3 Block 0 item 7,
# docs/update-classification.md): a label with three or more numbers
# (NIGHTLY_LABEL=2.2.1) is a Selvara Quick Fix, any other a Selvara Update.
release_kind() {
    if [[ "${NIGHTLY_LABEL:-}" =~ ^[0-9]+(\.[0-9]+){2,}$ ]]; then
        echo quickfix
    else
        echo update
    fi
}

# release.json of a build: its name as os-release VERSION and its short
# notes in every language of the release notes. The build step of the
# site puts it next to InRelease, signed, for Software Update to name the
# release.
write_release() {
    local notes="${REPO_ROOT}/packages/distro-base/release-notes"
    local -a po=()
    mapfile -t po < <(find "${notes}/po" -name '*.po' 2>/dev/null | sort)
    python3 "${REPO_ROOT}/build/scripts/release-notes.py" release "${notes}/current.json" \
        "${DISTRO_VERSION_NAME}" "$(release_kind)" "${po[@]}" > "$1"
    # The notes are left out when their title does not name this release
    # (NIGHTLY_NUMBER or NIGHTLY_LABEL missing from the environment, or the
    # notes of another release): Software Update would then show the release
    # without a word about it. Refused unless UPDATES_NO_NOTES=1 says so.
    if ! grep -q '"en"' "$1" && [[ "${UPDATES_NO_NOTES:-0}" != 1 ]]; then
        rm -rf "$(dirname "$1")"
        die "the release notes are not for '${DISTRO_VERSION_NAME}' (NIGHTLY_NUMBER=${NIGHTLY_NUMBER:-unset}): set NIGHTLY_NUMBER/NIGHTLY_LABEL, or UPDATES_NO_NOTES=1 to publish without notes"
    fi
}

cmd_add() {
    local channel="${1:?usage: publish-updates.sh add SUITE [DIR]}" source="${2:-}" suite stamp target file
    suite="$(suite_name "${channel}")"
    local files=() symbols=()
    if [[ "${channel}" == nightly && "${UPDATES_DEBUG_SYMBOLS:-1}" == 1 ]]; then
        # Only the project's own packages: the symbols of the third-party
        # builds (display manager, forks) are not the testers' to need.
        symbols=(-name "${DISTRO_ID}-*-dbgsym_*")
    fi
    local filter=(-name '*.deb' -not -name '*-dbgsym_*')
    if (( ${#symbols[@]} > 0 )); then
        filter=(-name '*.deb' '(' -not -name '*-dbgsym_*' -o "${symbols[@]}" ')')
    fi
    if [[ -n "${source}" ]]; then
        [[ -d "${source}" ]] || die "no directory ${source}"
        while IFS= read -r -d '' file; do files+=("${file}"); done \
            < <(find "${source}" "${filter[@]}" -print0 | sort -z)
    else
        # The same set as make apt-public: our binary packages without
        # debug symbols (nightly keeps those of our own packages), and the
        # third-party ones published unchanged.
        while IFS= read -r -d '' file; do files+=("${file}"); done \
            < <(find "${OUT_DIR}/packages" "${OUT_DIR}/extra-debs" "${filter[@]}" -print0 2>/dev/null | sort -z)
    fi
    (( ${#files[@]} > 0 )) || die "no .deb files to add to ${suite}"
    stamp="${UPDATES_STAMP:-$(date -u -d "${UPDATES_NOW:-now}" +%Y%m%dT%H%M%SZ)}"
    target="${STATE}/builds/${channel}/${stamp}"
    [[ ! -e "${target}" ]] || die "build ${stamp} of ${suite} exists already"
    install -d "${target}"
    cp -- "${files[@]}" "${target}/"
    write_release "${target}/release.json"
    log "${suite}: build ${stamp} with ${#files[@]} files ($(release_kind) ${DISTRO_VERSION_NAME})"
    prune
}

cmd_drop() {
    local channel="${1:?usage: publish-updates.sh drop SUITE}" newest
    suite_name "${channel}" >/dev/null
    newest="$(builds_of "${channel}" | tail -n1)"
    [[ -n "${newest}" ]] || die "no build of ${channel}"
    rm -rf "${STATE}/builds/${channel}/${newest}"
    log "dropped ${channel} build ${newest}"
}

cmd_list() {
    local channel build
    for channel in stable beta nightly; do
        printf '%s:\n' "$(suite_name "${channel}")"
        while IFS= read -r build; do
            [[ -n "${build}" ]] || continue
            printf '  %s  %s files\n' "${build}" "$(find "${STATE}/builds/${channel}/${build}" -name '*.deb' | wc -l)"
        done < <(builds_of "${channel}")
    done
}

cmd_build() {
    local key test_pub=""
    if (( TEST_SITE )); then
        # A local test site (ADR-0723): signed with the test key, never with
        # the release key, and checked against the test key.
        "${REPO_ROOT}/build/scripts/test-key.sh" ensure >/dev/null
        key="${DEV_STATE_DIR}/test-gnupg"
        test_pub="${DEV_STATE_DIR}/test-key/${DISTRO_ID}-archive-keyring.pgp"
        [[ -z "${RELEASE_GNUPGHOME:-}" ]] || die "RELEASE_GNUPGHOME is set for a test site: test sites are signed only with the test key"
    else
        key="${RELEASE_GNUPGHOME:-${DEV_STATE_DIR}/release-gnupg}"
    fi
    [[ -d "${key}" ]] || die "no signing key directory ${key}: set RELEASE_GNUPGHOME"
    key="$(realpath "${key}")"
    [[ "${key}" != "$(realpath -m "${DEV_STATE_DIR}/gnupg")" ]] \
        || die "${key} is the development key: only the release key signs the public tree"
    install -d "${STATE}/builds" "${STATE}/release"
    take_build_lock
    prune
    local signing=release
    (( TEST_SITE )) && signing="test"
    CONTAINER_RELEASE_KEY="$(( TEST_SITE ? 0 : 1 ))" CONTAINER_VOLUMES="${key}:/release-gnupg ${STATE}:/updates-state" \
        "${REPO_ROOT}/build/scripts/container.sh" run \
        env RELEASE_GNUPGHOME=/release-gnupg UPDATES_STATE_DIR=/updates-state UPDATES_SIGNING="${signing}" \
            UPDATES_TEST_KEY="${test_pub:+/dev-state/test-key/${DISTRO_ID}-archive-keyring.pgp}" \
            UPDATES_CODENAME="${DISTRO_RELEASE_CODENAME}" \
            UPDATES_MAX_SITE_BYTES="${UPDATES_MAX_SITE_BYTES:-900000000}" \
            UPDATES_MAX_FILE_BYTES="${UPDATES_MAX_FILE_BYTES:-95000000}" \
            build/scripts/inner/publish-updates.sh
    # The publish-time check (pubcheck.sh): a site that would break apt on a
    # supported release is not handed on. The failed pack is set aside.
    if ! PUBCHECK_KEY="${test_pub}" "${REPO_ROOT}/build/scripts/pubcheck.sh" --gate "${STATE}/release/site.tar.gz"; then
        mv -f "${STATE}/release/site.tar.gz" "${STATE}/release/site.tar.gz.blocked"
        rm -f "${STATE}/release/site.tar.gz.sha256"
        die "the update site was NOT packed for upload: the publish-time check failed (site.tar.gz.blocked kept for inspection)"
    fi
    if (( TEST_SITE )); then
        log "test site, signed with the test key, never to be uploaded: ${STATE}/release/site.tar.gz"
    else
        log "ready to upload as release assets of selvara-os/updates: ${STATE}/release/site.tar.gz and site.tar.gz.sha256"
    fi
}

case "${1:-}" in
    add) shift; cmd_add "$@" ;;
    drop) shift; cmd_drop "$@" ;;
    list) cmd_list ;;
    build) cmd_build ;;
    *) die "usage: publish-updates.sh add SUITE [DIR] | drop SUITE | list | build" ;;
esac
