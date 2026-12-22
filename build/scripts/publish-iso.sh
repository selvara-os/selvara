#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Uploads a release ISO and its .sha256 to the iso/ folder of the R2 bucket
# that serves the update site, in two steps: the parts of a multipart upload
# can be read by nobody until `complete`, so a long upload can run while the
# last tests do.
#
# Usage: publish-iso.sh upload ISO     send the parts; run it again to resume
#        publish-iso.sh complete ISO   check the ISO again, put it online with
#                                      its .sha256 and compare the object
#        publish-iso.sh abort ISO      throw the parts away
#
# The state (upload id, ETag of each part, no secret) is kept in
# out/rc/iso-upload/. publish-r2.sh never deletes anything under iso/.
#
# Environment: ISO_JOBS parts at a time (default 4); R2_ENV and R2_ENDPOINT as
# in publish-r2.sh. The credentials
# reach curl only through its standard input.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

command="${1:?usage: publish-iso.sh upload|complete|abort ISO}"
ISO="$(realpath -e -- "${2:?ISO path required}")"
SUM_FILE="${ISO}.sha256"
[[ -r "${SUM_FILE}" ]] || die "no ${SUM_FILE}"
NAME="$(basename "${ISO}")"
[[ "${NAME}" =~ ^[a-z0-9.-]+\.iso$ ]] || die "unexpected file name ${NAME}"

ENV_FILE="${R2_ENV:-${DEV_STATE_DIR}/r2.env}"
[[ -r "${ENV_FILE}" && "$(stat -c %a "${ENV_FILE}")" == 600 ]] || die "${ENV_FILE} must exist with mode 0600"
# shellcheck source=/dev/null
. "${ENV_FILE}"
export -n R2_ACCOUNT_ID R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY R2_BUCKET R2_PUBLIC_URL 2>/dev/null || true
for name in R2_ACCOUNT_ID R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY; do
    [[ "${!name:-}" =~ ^[A-Za-z0-9]+$ ]] || die "${name} is missing or has unexpected characters"
done
[[ "${R2_BUCKET:-}" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "R2_BUCKET is missing or has unexpected characters"
BASE="${R2_ENDPOINT:-https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com}"
BASE="${BASE%/}/${R2_BUCKET}/iso"

PART_BYTES=$(( 64 * 1024 * 1024 ))
JOBS="${ISO_JOBS:-4}"
SHA="$(cut -d' ' -f1 "${SUM_FILE}")"
[[ "${SHA}" =~ ^[0-9a-f]{64}$ ]] || die "no SHA-256 in ${SUM_FILE}"
SIZE="$(stat -c %s "${ISO}")"
COUNT=$(( (SIZE + PART_BYTES - 1) / PART_BYTES ))
STATE="${OUT_DIR}/rc/iso-upload/${SHA:0:16}"

creds() {
    printf 'user = "%s:%s"\n' "${R2_ACCESS_KEY_ID}" "${R2_SECRET_ACCESS_KEY}"
}

# One signed request: HTTP status on stdout, headers in $1.headers, body in $1.body.
request() {
    local out="$1" attempt status wait=2
    shift
    for attempt in 1 2 3 4 5 6; do
        status="$(creds | curl -K - --silent --show-error --aws-sigv4 "aws:amz:auto:s3" \
            --connect-timeout 20 --max-time 1800 --dump-header "${out}.headers" \
            --output "${out}.body" --write-out '%{http_code}' "$@")" || status="000"
        case "${status}" in
            000|429|5??) ;;
            *) break ;;
        esac
        (( attempt == 6 )) || sleep "${wait}"
        wait=$(( wait * 2 ))
    done
    printf '%s\n' "${status}"
}

etag_of() {
    awk '{ sub(/\r$/, "") } tolower($1) == "etag:" { gsub(/"/, "", $2); print $2 }' "$1"
}

# Hexadecimal text to bytes.
unhex() {
    python3 -I -c 'import sys; sys.stdout.buffer.write(bytes.fromhex(sys.stdin.read()))'
}

send_part() {
    local number="$1" part="${STATE}/part-$1" md5 status etag
    [[ -s "${STATE}/etag-${number}" ]] && return 0
    dd if="${ISO}" of="${part}" bs="${PART_BYTES}" skip="$(( number - 1 ))" count=1 status=none
    md5="$(md5sum < "${part}" | cut -d' ' -f1)"
    status="$(request "${STATE}/reply-${number}" --upload-file "${part}" \
        --header "Content-MD5: $(openssl dgst -md5 -binary "${part}" | base64)" \
        --header "x-amz-content-sha256: $(sha256sum < "${part}" | cut -d' ' -f1)" \
        "${BASE}/${NAME}?partNumber=${number}&uploadId=${UPLOAD_ID}")"
    rm -f "${part}"
    [[ "${status}" == 200 ]] || die "part ${number}: HTTP ${status}"
    etag="$(etag_of "${STATE}/reply-${number}.headers")"
    [[ "${etag}" == "${md5}" ]] || die "part ${number} arrived different"
    printf '%s\n' "${etag}" > "${STATE}/etag-${number}"
    log "part ${number}/${COUNT}"
}

case "${command}" in
    upload)
        install -d -m 0700 "${STATE}"
        [[ "$(sha256sum < "${ISO}" | cut -d' ' -f1)" == "${SHA}" ]] || die "${NAME} does not match its .sha256"
        if [[ ! -s "${STATE}/upload-id" ]]; then
            status="$(request "${STATE}/create" --request POST --data '' \
                --header 'Content-Type: application/x-iso9660-image' \
                --header 'Cache-Control: public, max-age=3600' "${BASE}/${NAME}?uploads=")"
            [[ "${status}" == 200 ]] || die "starting the upload: HTTP ${status}"
            grep -o '<UploadId>[^<]*' "${STATE}/create.body" | cut -d'>' -f2 > "${STATE}/upload-id"
        fi
        UPLOAD_ID="$(cat "${STATE}/upload-id")"
        [[ "${UPLOAD_ID}" =~ ^[A-Za-z0-9_.~-]+$ ]] || die "unexpected upload id"
        failed=0
        for (( number = 1; number <= COUNT; number++ )); do
            while (( $(jobs -rp | wc -l) >= JOBS )); do wait -n || failed=1; done
            (( failed == 0 )) || break
            send_part "${number}" &
        done
        while (( $(jobs -p | wc -l) > 0 )); do wait -n || failed=1; done
        for (( number = 1; number <= COUNT; number++ )); do
            [[ -s "${STATE}/etag-${number}" ]] || failed=1
        done
        (( failed == 0 )) || die "some parts are missing: run the same command again"
        log "all ${COUNT} parts are up; nothing is online until: publish-iso.sh complete ${ISO}"
        ;;
    complete)
        [[ "$(sha256sum < "${ISO}" | cut -d' ' -f1)" == "${SHA}" ]] || die "${NAME} does not match its .sha256"
        UPLOAD_ID="$(cat "${STATE}/upload-id")"
        : > "${STATE}/md5s"
        {
            printf '<CompleteMultipartUpload>'
            for (( number = 1; number <= COUNT; number++ )); do
                etag="$(cat "${STATE}/etag-${number}")"
                printf '%s' "${etag}" >> "${STATE}/md5s"
                printf '<Part><PartNumber>%d</PartNumber><ETag>"%s"</ETag></Part>' "${number}" "${etag}"
            done
            printf '</CompleteMultipartUpload>'
        } > "${STATE}/complete.xml"
        status="$(request "${STATE}/complete" --request POST --data-binary "@${STATE}/complete.xml" \
            --header 'Content-Type: application/xml' "${BASE}/${NAME}?uploadId=${UPLOAD_ID}")"
        if [[ "${status}" != 200 ]] || ! grep -q '<CompleteMultipartUploadResult' "${STATE}/complete.body"; then
            die "completing the upload: HTTP ${status}"
        fi
        status="$(request "${STATE}/sum" --upload-file "${SUM_FILE}" \
            --header 'Content-Type: text/plain; charset=utf-8' --header 'Cache-Control: no-cache' \
            --header "x-amz-content-sha256: $(sha256sum < "${SUM_FILE}" | cut -d' ' -f1)" "${BASE}/${NAME}.sha256")"
        [[ "${status}" == 200 ]] || die "uploading the .sha256: HTTP ${status}"
        status="$(request "${STATE}/head" --head "${BASE}/${NAME}")"
        length="$(awk '{ sub(/\r$/, "") } tolower($1) == "content-length:" { print $2 }' "${STATE}/head.headers")"
        expected="$(unhex < "${STATE}/md5s" | md5sum | cut -d' ' -f1)-${COUNT}"
        [[ "${status}" == 200 && "${length}" == "${SIZE}" && "$(etag_of "${STATE}/head.headers")" == "${expected}" ]] \
            || die "the object online is not the ISO (HTTP ${status}, ${length} bytes)"
        log "online: iso/${NAME} (${SIZE} bytes) and iso/${NAME}.sha256"
        ;;
    abort)
        UPLOAD_ID="$(cat "${STATE}/upload-id")"
        status="$(request "${STATE}/abort" --request DELETE "${BASE}/${NAME}?uploadId=${UPLOAD_ID}")"
        [[ "${status}" == 204 ]] || die "aborting the upload: HTTP ${status}"
        rm -r -- "${STATE:?}"
        log "the parts were thrown away"
        ;;
    *) die "usage: publish-iso.sh upload|complete|abort ISO" ;;
esac
