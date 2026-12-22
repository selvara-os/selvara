#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks a served update site from the host, over https: the bucket's own
# address before a name points to it, or the public name after.
#   - InRelease, Release, Release.gpg, index.html and the key answer 200,
#   - InRelease and Release.gpg verify with the key <id>-base ships
#     (gpg --verify and gpgv, as apt does), and the served key is that key,
#   - Packages matches its SHA-256 in InRelease,
#   - <id>-base and the display manager package (names with "~" and "+")
#     match the size and SHA-256 of their Packages entry, also when asked
#     for with the percent-encoded name apt sends.
# With SITE_CHECK_CACHE=1 (the public name, behind the Cloudflare cache) it
# also checks cf-cache-status: the index files are never served from the
# cache (BYPASS or DYNAMIC, never HIT, and the copy is the origin's), and a
# package file asked for twice may be HIT.
# Only public addresses are read; the response headers are written to OUT.
#
# Usage: check-site.sh BASE_URL [OUT]
#   SITE_CHECK_SUITE  suite to check (default <codename>-nightly)
#   SITE_CHECK_ORIGIN with SITE_CHECK_CACHE=1, the bucket's own address: the
#                     index files served by the name must equal its copies
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

BASE="${1:?usage: check-site.sh BASE_URL [OUT]}"
BASE="${BASE%/}"
OUT="${2:-${OUT_DIR}/test/site-check.txt}"
SUITE="${SITE_CHECK_SUITE:-${DISTRO_RELEASE_CODENAME}-nightly}"
KEYS="${REPO_ROOT}/build/keys/${DISTRO_ID}-archive-keyring"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
install -d "$(dirname "${OUT}")"
exec > >(tee "${OUT}") 2>&1

failed=0
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; failed=1; }

# get PATH FILE [BASE]: prints the status; the headers go to $WORK/h.
get() {
    curl --silent --show-error --retry 3 --dump-header "${WORK}/h" \
        --output "$2" --write-out '%{http_code}' "${3:-${BASE}}/$1" || printf '000'
}
cache_status() {
    tr -d '\r' < "${WORK}/h" | awk 'tolower($1) == "cf-cache-status:" { print toupper($2) }'
}
show_headers() {
    printf '\n## GET %s -> %s\n' "$1" "$2"
    tr -d '\r' < "${WORK}/h"
}

printf '# update site check %s, %s, suite %s\n' "$(date -u +%FT%TZ)" "${BASE}" "${SUITE}"

for path in "dists/${SUITE}/InRelease" "dists/${SUITE}/Release" "dists/${SUITE}/Release.gpg" \
            index.html "${DISTRO_ID}-archive-keyring.asc"; do
    status="$(get "${path}" "${WORK}/$(basename "${path}")")"
    show_headers "${path}" "${status}"
    if [[ "${status}" == 200 ]]; then pass "${path} 200"; else fail "${path} ${status}"; fi
done

export GNUPGHOME="${WORK}/gnupg"
install -d -m 0700 "${GNUPGHOME}"
gpg --batch --quiet --import "${KEYS}.asc"
if gpg --batch --verify "${WORK}/InRelease" 2> "${WORK}/verify"; then
    pass "InRelease verifies with the shipped key (gpg --verify)"
else
    fail "InRelease signature"
fi
cat "${WORK}/verify"
if gpg --batch --verify "${WORK}/Release.gpg" "${WORK}/Release" 2> "${WORK}/verify"; then
    pass "Release.gpg verifies with the shipped key"
else
    fail "Release.gpg signature"
fi
if gpgv --keyring "${KEYS}.pgp" "${WORK}/InRelease" > /dev/null 2>&1; then
    pass "InRelease verifies with gpgv and the shipped keyring, as apt does"
else
    fail "gpgv"
fi
if cmp -s "${WORK}/${DISTRO_ID}-archive-keyring.asc" "${KEYS}.asc"; then
    pass "the served key is the shipped key"
else
    fail "the served key is not the shipped key"
fi

status="$(get "dists/${SUITE}/main/binary-amd64/Packages" "${WORK}/Packages")"
show_headers "dists/${SUITE}/main/binary-amd64/Packages" "${status}"
want="$(awk '/^SHA256:/ { s = 1; next } /^[A-Za-z]/ { s = 0 } s && $3 == "main/binary-amd64/Packages" { print $1 }' "${WORK}/InRelease")"
if [[ "${status}" == 200 && "$(sha256sum < "${WORK}/Packages" | cut -d' ' -f1)" == "${want}" ]]; then
    pass "Packages matches its SHA-256 in InRelease"
else
    fail "Packages (HTTP ${status}) does not match InRelease"
fi

debs=()
for package in "${DISTRO_ID}-base" sddm; do
    entry="$(awk -v p="${package}" '/^Package: / { c = ($2 == p) } c' "${WORK}/Packages")"
    file="$(awk '/^Filename:/ { print $2; exit }' <<< "${entry}")"
    sum="$(awk '/^SHA256:/ { print $2; exit }' <<< "${entry}")"
    size="$(awk '/^Size:/ { print $2; exit }' <<< "${entry}")"
    [[ -n "${file}" ]] || { fail "no ${package} in Packages"; continue; }
    debs+=("${file}")
    status="$(get "${file}" "${WORK}/deb")"
    show_headers "${file}" "${status}"
    got="$(sha256sum < "${WORK}/deb" | cut -d' ' -f1)"
    if [[ "${status}" == 200 && "${got}" == "${sum}" && "$(stat -c %s "${WORK}/deb")" == "${size}" ]]; then
        pass "${file}: size ${size} and SHA-256 ${got} match Packages"
    else
        fail "${file} (HTTP ${status}): SHA-256 ${got}, Packages says ${sum}"
    fi
    encoded="$(sed -e 's/+/%2B/g' -e 's/~/%7E/g' <<< "${file}")"
    status="$(get "${encoded}" "${WORK}/deb2")"
    if [[ "${status}" == 200 ]] && cmp -s "${WORK}/deb" "${WORK}/deb2"; then
        pass "${encoded}: the same file"
    else
        fail "${encoded} (HTTP ${status})"
    fi
done

if [[ "${SITE_CHECK_CACHE:-0}" == 1 ]]; then
    origin="${SITE_CHECK_ORIGIN:-}"
    for path in "dists/${SUITE}/InRelease" "dists/${SUITE}/main/binary-amd64/Packages"; do
        # Twice: a second request is the one a cache would answer.
        get "${path}" "${WORK}/first" > /dev/null
        status="$(get "${path}" "${WORK}/index")"
        show_headers "${path} (second request)" "${status}"
        cache="$(cache_status)"
        case "${cache}" in
            BYPASS|DYNAMIC) pass "${path}: cf-cache-status ${cache}" ;;
            *) fail "${path}: cf-cache-status '${cache}', must be BYPASS or DYNAMIC" ;;
        esac
        if [[ -n "${origin}" ]]; then
            status="$(get "${path}" "${WORK}/origin" "${origin%/}")"
            if [[ "${status}" == 200 ]] && cmp -s "${WORK}/index" "${WORK}/origin"; then
                pass "${path}: the same as the bucket's copy"
            else
                fail "${path}: differs from the bucket's copy (HTTP ${status})"
            fi
        fi
    done
    for file in "${debs[@]}"; do
        get "${file}" "${WORK}/deb" > /dev/null
        status="$(get "${file}" "${WORK}/deb")"
        show_headers "${file} (second request)" "${status}"
        printf 'INFO %s: cf-cache-status %s on the second request\n' "${file}" "$(cache_status)"
    done
fi

printf '\n'
if (( failed )); then printf 'RESULT FAIL\n'; exit 1; fi
printf 'RESULT PASS\n'
