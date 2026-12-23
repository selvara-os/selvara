#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Makes branding/slides/<id>.jpg (1280x720) from the raw pictures of
# capture.sh. Nothing in a window or panel is redrawn: they are cropped,
# scaled and laid over a wallpaper of the system, with a shadow. Panels are
# placed where they open, next to the taskbar.
#
# Usage: compose.sh WORKDIR
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "${HERE}/../../../.." && pwd)"
# shellcheck source=/dev/null
. "${REPO}/branding.env"
RAW="$(cd "$1" && pwd)/raw"
OUT="${HERE}/../../branding/slides"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

# Every picture has its corners rounded into the installer's background.
save() {
    magick -size 1280x720 "xc:#201E19" \( "$1" -alpha set \( -size 1280x720 xc:none -fill white -draw "roundrectangle 0,0 1279,719 22,22" \) \
        -compose DstIn -composite \) -compose over -composite \
        -strip -interlace none -sampling-factor 4:2:0 -quality 86 "${OUT}/$2.jpg"
}

# The window pictures' backdrop: the default wallpaper, soft and dim.
wallpaper=("/usr/share/wallpapers/${DISTRO_ID}-rings/contents/images"*/3840x2160.jpg)
magick "${wallpaper[-1]}" -resize 1280x720^ -gravity center -extent 1280x720 -blur 0x14 -modulate 80 "${TMP}/backdrop.png"

# card PICTURE WIDTH ID: the picture, WIDTH wide, with round corners and a
# shadow, centred on the backdrop.
card() {
    # What a window leaves transparent is the compositor's: filled with the
    # dark window colour.
    magick "$1" -background '#201E19' -alpha remove -alpha off -resize "$2x" "${TMP}/card.png"
    local size
    size="$(magick identify -format '%wx%h' "${TMP}/card.png")"
    magick -size "${size}" xc:none -fill white -draw "roundrectangle 0,0 $((${size%x*} - 1)),$((${size#*x} - 1)) 14,14" "${TMP}/mask.png"
    magick "${TMP}/card.png" "${TMP}/mask.png" -alpha set -compose DstIn -composite \
        -compose over \( +clone -background black -shadow 60x22+0+12 \) +swap -background none -layers merge +repage "${TMP}/shadowed.png"
    magick "${TMP}/backdrop.png" "${TMP}/shadowed.png" -gravity center -compose over -composite "${TMP}/out.png"
    save "${TMP}/out.png" "$3"
}

# desktop SCENE: the wallpaper window and the taskbar of a shell scene.
desktop() {
    magick "${RAW}/$1-shell-1.png" "${TMP}/full.png"
    # The wallpaper is the last window that fills the screen opaquely.
    local file
    for file in "${RAW}/$1"-shell-*.png; do
        [[ "$(magick "${file}" -format '%wx%h %[opaque]' info:)" == "1280x720 True" ]] && cp "${file}" "${TMP}/full.png"
    done
    magick "${TMP}/full.png" \( "${RAW}/$1-shell-0.png" \) -gravity south -compose over -composite "${TMP}/desk.png"
}

# panel SCENE X Y CROP ID: the desktop with the scene's panel (its window
# with a 24 pixel margin, or the part of a tall window that holds it) with its
# corner at X,Y; then the part CROP of the screen, at 1280x720.
panel() {
    desktop "$1"
    magick "${RAW}/$1-shell-1.png" -trim +repage "${TMP}/panel.png"
    magick "${TMP}/panel.png" \( +clone -background black -shadow 55x14+0+8 \) +swap -background none -layers merge +repage "${TMP}/shadowed.png"
    magick "${TMP}/desk.png" "${TMP}/shadowed.png" -geometry "+$(($2 - 28))+$(($3 - 20))" -compose over -composite \
        -crop "$4" +repage -filter Lanczos -resize 1280x720! "${TMP}/out.png"
    save "${TMP}/out.png" "$5"
}

# The taskbar: the desktop with a window of Files open on it.
desktop desktop
magick "${RAW}/files-0.png" -resize 720x "${TMP}/files.png"
magick "${TMP}/files.png" \( +clone -background black -shadow 60x18+0+10 \) +swap -background none -layers merge +repage "${TMP}/shadowed.png"
magick "${TMP}/desk.png" "${TMP}/shadowed.png" -geometry +250+70 -compose over -composite "${TMP}/out.png"
save "${TMP}/out.png" taskbar

panel menu 102 327 800x450+40+270 launcher
panel control 838 392 640x360+592+360 control-center
panel music 719 437 640x360+545+360 activity
panel search 260 130 808x455+236+90 search

card "${RAW}/files-0.png" 1040 files
card "${RAW}/preview-0.png" 1040 preview
card "${RAW}/editor-0.png" 1040 text-editor
card "${RAW}/welcome-0.png" 1040 welcome

# Settings pages: the page without the sidebar, larger. The pictures are
# 1560x960 (1040x640 at 1.5).
page() {
    magick "${RAW}/$1-0.png" -crop "$2" +repage "${TMP}/page.png"
    card "${TMP}/page.png" 1100 "$3"
}
page privacy 1098x618+420+15 privacy
page updates 1098x618+420+15 updates
page appearance 1098x618+420+15 appearance
page gestures 1050x378+445+215 gestures

# The Store without a connection: its sections and categories.
magick "${RAW}/store-0.png" -crop 1177x420+383+540 +repage "${TMP}/page.png"
card "${TMP}/page.png" 1120 store
