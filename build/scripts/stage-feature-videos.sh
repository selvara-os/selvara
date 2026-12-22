#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Stages the compressed feature videos for the features package.
#
# Usage: stage-feature-videos.sh [--make FEATURE SOURCE]
#
# Without arguments: for every feature of the manifest, copies
# out/videos/features/<id>/<id>.mp4 (the compressed version, ADR-0425) to
# packages/distro-features/videos/<id>.mp4, after checking that it is
# H.264, has no sound track, is at most 1280x720 and at most 4 MB. A
# feature without a video is skipped: the Welcome app and the installer
# show their placeholder for it. Rebuild the features package afterwards.
#
# With --make: compresses a master recording (any format ffmpeg reads) to
# out/videos/features/FEATURE/FEATURE.mp4 at the limits above.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

SOURCE_ROOT="${OUT_DIR}/videos/features"
TARGET="${REPO_ROOT}/packages/distro-features/videos"
MANIFEST="${REPO_ROOT}/packages/distro-features/data/manifest.json"
MAX_BYTES=$((4 * 1024 * 1024))

if [[ "${1:-}" == "--make" ]]; then
    [[ $# -eq 3 ]] || die "usage: stage-feature-videos.sh --make FEATURE SOURCE"
    feature="$2"
    source_file="$3"
    [[ "${feature}" =~ ^[a-z][a-z0-9-]*$ ]] || die "not a feature id: ${feature}"
    [[ -r "${source_file}" ]] || die "cannot read ${source_file}"
    install -d "${SOURCE_ROOT}/${feature}"
    ffmpeg -hide_banner -loglevel error -y -i "${source_file}" -an \
        -vf "scale=w=1280:h=720:force_original_aspect_ratio=decrease:force_divisible_by=2,fps=30" \
        -c:v libx264 -preset slow -crf 26 -maxrate 2500k -bufsize 5M -profile:v high -pix_fmt yuv420p \
        -movflags +faststart "${SOURCE_ROOT}/${feature}/${feature}.mp4"
    log "wrote ${SOURCE_ROOT}/${feature}/${feature}.mp4"
    exit 0
fi

command -v ffprobe >/dev/null || die "ffprobe is needed to check the videos"
mapfile -t ids < <(python3 -I -c '
import json, sys
for feature in json.load(open(sys.argv[1], encoding="utf-8"))["features"]:
    print(feature["id"])' "${MANIFEST}")

staged=0
for id in "${ids[@]}"; do
    file="${SOURCE_ROOT}/${id}/${id}.mp4"
    if [[ ! -f "${file}" ]]; then
        log "no video for ${id}: placeholder"
        continue
    fi
    info="$(ffprobe -v error -show_entries stream=codec_type,codec_name,width,height \
        -of csv=p=0 "${file}")"
    grep -q '^h264,' <<<"${info}" || die "${file}: the video must be H.264"
    ! grep -q ',audio' <<<"${info}" || die "${file}: remove the sound track"
    width="$(awk -F, '/^h264,video,/ {print $3; exit}' <<<"${info}")"
    height="$(awk -F, '/^h264,video,/ {print $4; exit}' <<<"${info}")"
    (( width <= 1280 && height <= 720 )) || die "${file}: ${width}x${height} is larger than 1280x720"
    (( $(stat -c %s "${file}") <= MAX_BYTES )) || die "${file}: larger than 4 MB"
    install -m 644 "${file}" "${TARGET}/${id}.mp4"
    staged=$((staged + 1))
done
log "staged ${staged} of ${#ids[@]} videos in ${TARGET}"
