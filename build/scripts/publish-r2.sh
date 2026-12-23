#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Uploads the update site (the tree that publish-updates.sh build packs into
# out/updates/release/site.tar.gz) to a Cloudflare R2 bucket through its S3
# API, signed with curl's own AWS SigV4 support.
#
# Usage: publish-r2.sh [--dry-run] [--delete-stale] [SITE]
#   SITE            the site tree, or a site.tar.gz (checked against its
#                   .sha256 when present and unpacked into a new temporary
#                   folder); default out/updates/release/site.tar.gz
#   --dry-run       compare with the bucket, upload and delete nothing
#   --delete-stale  after the index files are up, delete the objects under
#                   pool/ and dists/ that are not in the tree (default off;
#                   nothing outside those two prefixes is ever deleted)
#
# Order, so that a client in the middle of an update never reads an index
# that names files not there yet: pool/ and every other file first, then
# dists/ (by-hash first, then the per-component files), and last the signed index
# of each suite: Release, Release.gpg, InRelease.
# An object whose size and MD5 (the ETag of a single-part upload) already
# match is skipped, so uploading the same site again is quick.
#
# Environment:
#   R2_ENV       file with R2_ACCOUNT_ID, R2_ACCESS_KEY_ID,
#                R2_SECRET_ACCESS_KEY and R2_BUCKET (default
#                ~/.local/share/<id>-dev/r2.env, mode 0600, outside the
#                repository). It is sourced, never printed.
#   R2_ENDPOINT  S3 endpoint (default https://<account>.r2.cloudflarestorage.com)
#   R2_TRIES     attempts per request (default 6, waits 2, 4, 8, 16, 32 s)
#
# The credentials reach curl only through its standard input (-K -), never
# on a command line, and are not exported to other programs.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

DRY_RUN=0
DELETE_STALE=0
SITE=""
while (( $# > 0 )); do
    case "$1" in
        --dry-run) DRY_RUN=1 ;;
        --delete-stale) DELETE_STALE=1 ;;
        -*) die "unknown option $1" ;;
        *) [[ -z "${SITE}" ]] || die "only one SITE"; SITE="$1" ;;
    esac
    shift
done
SITE="${SITE:-${OUT_DIR}/updates/release/site.tar.gz}"
TRIES="${R2_TRIES:-6}"

ENV_FILE="${R2_ENV:-${DEV_STATE_DIR}/r2.env}"
[[ -r "${ENV_FILE}" ]] || die "no ${ENV_FILE}"
[[ "$(stat -c %a "${ENV_FILE}")" == 600 ]] || die "${ENV_FILE} must have mode 0600"
# shellcheck source=/dev/null
. "${ENV_FILE}"
export -n R2_ACCOUNT_ID R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY R2_BUCKET R2_PUBLIC_URL 2>/dev/null || true
for name in R2_ACCOUNT_ID R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY R2_BUCKET; do
    [[ -n "${!name:-}" ]] || die "${name} is not set in ${ENV_FILE}"
done
# Only plain characters: the values go into a curl config line and a URL.
[[ "${R2_ACCOUNT_ID}" =~ ^[A-Za-z0-9]+$ ]] || die "R2_ACCOUNT_ID has unexpected characters"
[[ "${R2_ACCESS_KEY_ID}" =~ ^[A-Za-z0-9]+$ ]] || die "R2_ACCESS_KEY_ID has unexpected characters"
[[ "${R2_SECRET_ACCESS_KEY}" =~ ^[A-Za-z0-9]+$ ]] || die "R2_SECRET_ACCESS_KEY has unexpected characters"
[[ "${R2_BUCKET}" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "R2_BUCKET has unexpected characters"
ENDPOINT="${R2_ENDPOINT:-https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com}"
BASE="${ENDPOINT%/}/${R2_BUCKET}"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/publish-r2.XXXXXX")"
trap 'rm -rf "${WORK}"' EXIT

if [[ -f "${SITE}" ]]; then
    if [[ -r "${SITE}.sha256" ]]; then
        [[ "$(sha256sum < "${SITE}" | cut -d' ' -f1)" == "$(cut -d' ' -f1 "${SITE}.sha256")" ]] \
            || die "${SITE} does not match ${SITE}.sha256"
    fi
    install -d "${WORK}/site"
    tar -xzf "${SITE}" -C "${WORK}/site" --no-same-owner --no-same-permissions
    TREE="${WORK}/site"
elif [[ -d "${SITE}" ]]; then
    TREE="$(realpath "${SITE}")"
else
    die "no site ${SITE}"
fi
[[ -f "${TREE}/dists/${DISTRO_RELEASE_CODENAME}-nightly/InRelease" ]] \
    || die "${SITE} is not an update site: no dists/${DISTRO_RELEASE_CODENAME}-nightly/InRelease"

# Only a site signed with the release key that <id>-base ships goes up: a
# test site (test key, ADR-0723) is refused here.
cmp -s "${TREE}/${DISTRO_ID}-archive-keyring.pgp" "${REPO_ROOT}/build/keys/${DISTRO_ID}-archive-keyring.pgp" \
    || die "${SITE} is not signed with the release key (a test site?): nothing was uploaded"

# The publish-time check blocks the upload when apt on a supported release
# would remove one of our packages or hit an unmet dependency (pubcheck.sh).
"${REPO_ROOT}/build/scripts/pubcheck.sh" --gate "${SITE}" || die "upload blocked by the publish-time check"

# The credentials, given to curl on its standard input by a shell builtin.
creds() {
    printf 'user = "%s:%s"\n' "${R2_ACCESS_KEY_ID}" "${R2_SECRET_ACCESS_KEY}"
}

# Percent-encodes an object key for the URL; "/" separates segments.
encode_key() {
    local LC_ALL=C key="$1" out="" char i
    for (( i = 0; i < ${#key}; i++ )); do
        char="${key:i:1}"
        case "${char}" in
            [A-Za-z0-9._~/-]) out+="${char}" ;;
            *) printf -v char '%%%02X' "'${char}"; out+="${char}" ;;
        esac
    done
    printf '%s' "${out}"
}

# One signed request, retried with a growing wait on network errors, 429
# and 5xx. Prints the HTTP status; response headers go to $WORK/headers and
# the body to $WORK/body.
request() {
    local attempt status wait=2
    for (( attempt = 1; attempt <= TRIES; attempt++ )); do
        status="$(creds | curl -K - --silent --show-error \
            --aws-sigv4 "aws:amz:auto:s3" \
            --connect-timeout 20 --max-time 1800 \
            --dump-header "${WORK}/headers" --output "${WORK}/body" \
            --write-out '%{http_code}' "$@")" || status="000"
        case "${status}" in
            000|429|5??) ;;
            *) printf '%s\n' "${status}"; return 0 ;;
        esac
        if (( attempt < TRIES )); then
            log "request failed (HTTP ${status}), trying again in ${wait} s"
            sleep "${wait}"
            wait=$(( wait * 2 ))
        fi
    done
    printf '%s\n' "${status}"
}

header_value() {
    awk -v name="$1" '{ sub(/\r$/, "") }
        tolower($0) ~ "^" tolower(name) ":" { sub(/^[^:]*:[ \t]*/, ""); value = $0 }
        END { print value }' "${WORK}/headers"
}

content_type() {
    case "$1" in
        *.html) printf 'text/html; charset=utf-8\n' ;;
        *.css) printf 'text/css; charset=utf-8\n' ;;
        *.js) printf 'text/javascript; charset=utf-8\n' ;;
        *.svg) printf 'image/svg+xml\n' ;;
        *.png) printf 'image/png\n' ;;
        *.json) printf 'application/json\n' ;;
        *.asc) printf 'application/pgp-keys\n' ;;
        *.gpg) printf 'application/pgp-signature\n' ;;
        *) printf 'application/octet-stream\n' ;;
    esac
}

# Package files never change under the same name; the index files do, and
# must be read fresh.
cache_control() {
    case "$1" in
        pool/*) printf 'public, max-age=86400\n' ;;
        *) printf 'no-cache\n' ;;
    esac
}

uploaded_bytes=0
uploaded=0
skipped=0

upload() {
    local key="$1" file="${TREE}/$1" url size md5 etag status length
    url="${BASE}/$(encode_key "${key}")"
    size="$(stat -c %s "${file}")"
    md5="$(md5sum < "${file}" | cut -d' ' -f1)"
    status="$(request --head "${url}")"
    if [[ "${status}" == 200 ]]; then
        etag="$(header_value ETag)"
        etag="${etag//\"/}"
        length="$(header_value Content-Length)"
        if [[ "${etag}" == "${md5}" && "${length}" == "${size}" ]]; then
            skipped=$(( skipped + 1 ))
            return 0
        fi
    elif [[ "${status}" != 404 ]]; then
        die "HEAD ${key}: HTTP ${status}"
    fi
    if (( DRY_RUN )); then
        log "would upload ${key} (${size} bytes)"
        return 0
    fi
    status="$(request --upload-file "${file}" \
        --header "Content-Type: $(content_type "${key}")" \
        --header "Cache-Control: $(cache_control "${key}")" \
        --header "Content-MD5: $(openssl dgst -md5 -binary "${file}" | base64)" \
        --header "x-amz-content-sha256: $(sha256sum < "${file}" | cut -d' ' -f1)" \
        "${url}")"
    [[ "${status}" == 200 ]] || { sed 's/^/    /' "${WORK}/body" >&2; die "PUT ${key}: HTTP ${status}"; }
    etag="$(header_value ETag)"
    etag="${etag//\"/}"
    [[ "${etag}" == "${md5}" ]] || die "PUT ${key}: the bucket stored MD5 ${etag}, the file has ${md5}"
    uploaded=$(( uploaded + 1 ))
    uploaded_bytes=$(( uploaded_bytes + size ))
    log "uploaded ${key} (${size} bytes)"
}

# The tree in upload order.
mapfile -t all < <(cd "${TREE}" && find . -type f -printf '%P\n' | LC_ALL=C sort)
first=() byhash=() middle=() last=()
for key in "${all[@]}"; do
    case "${key}" in
        dists/*/by-hash/*) byhash+=("${key}") ;;
        dists/*/*/*) middle+=("${key}") ;;
        dists/*/Release|dists/*/Release.gpg) last+=("${key}") ;;
        dists/*/InRelease) ;;
        dists/*) middle+=("${key}") ;;
        *) first+=("${key}") ;;
    esac
done
# InRelease after Release and Release.gpg of every suite.
for key in "${all[@]}"; do
    [[ "${key}" == dists/*/InRelease && "${key}" != dists/*/*/InRelease ]] && last+=("${key}")
done

start="$(date +%s)"
total_bytes="$(cd "${TREE}" && du -cb --apparent-size -- "${all[@]}" | tail -n1 | cut -f1)"
log "site: ${#all[@]} files, ${total_bytes} bytes, to bucket ${R2_BUCKET}"
for key in "${first[@]}" "${byhash[@]}" "${middle[@]}" "${last[@]}"; do
    upload "${key}"
done

deleted=0
if (( DELETE_STALE )); then
    declare -A wanted=()
    for key in "${all[@]}"; do wanted["${key}"]=1; done
    token=""
    stale=()
    while :; do
        query="list-type=2&max-keys=${R2_LIST_MAX_KEYS:-1000}"
        [[ -z "${token}" ]] || query+="&continuation-token=$(encode_key "${token}" | sed 's#/#%2F#g')"
        status="$(request "${BASE}?${query}")"
        [[ "${status}" == 200 ]] || { sed 's/^/    /' "${WORK}/body" >&2; die "list: HTTP ${status}"; }
        mapfile -t page < <(python3 -I -c '
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
ns = root.tag.split("}")[0] + "}" if root.tag.startswith("{") else ""
for item in root.iter(ns + "Contents"):
    print("K" + item.find(ns + "Key").text)
truncated = root.find(ns + "IsTruncated")
token = root.find(ns + "NextContinuationToken")
if truncated is not None and truncated.text == "true" and token is not None:
    print("T" + token.text)
' "${WORK}/body")
        token=""
        for line in "${page[@]}"; do
            case "${line}" in
                K*) key="${line#K}"
                    case "${key}" in
                        pool/*|dists/*) [[ -n "${wanted[${key}]:-}" ]] || stale+=("${key}") ;;
                    esac ;;
                T*) token="${line#T}" ;;
            esac
        done
        [[ -n "${token}" ]] || break
    done
    for key in "${stale[@]}"; do
        if (( DRY_RUN )); then
            log "would delete ${key}"
            continue
        fi
        status="$(request --request DELETE "${BASE}/$(encode_key "${key}")")"
        [[ "${status}" == 204 || "${status}" == 200 ]] || die "DELETE ${key}: HTTP ${status}"
        deleted=$(( deleted + 1 ))
        log "deleted ${key}"
    done
fi

seconds=$(( $(date +%s) - start ))
log "done in ${seconds} s: ${uploaded} uploaded (${uploaded_bytes} bytes), ${skipped} already there, ${deleted} deleted"
