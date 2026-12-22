#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Gallery of every shell component in the dark and the light theme: runs
# the smoke test in each theme (it screenshots every surface it opens) and
# writes out/gallery.html with the two side by side, followed by the
# creative assets that wait for Davide's approval (out/creative).
# Usage: tests/smoke/gallery.sh (or make gallery)
#        tests/smoke/gallery.sh --html-only   rewrite the page only
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
GALLERY="${OUT_DIR}/gallery"
SHELL_APP="${DISTRO_ID}-shell"

# Flips the theme with the Control Center's Dark Mode tile, as a user would.
toggle_theme() {
    local guest="export XDG_RUNTIME_DIR=/run/user/\$(id -u) SMOKE_SHELL_APP=${SHELL_APP}; python3 -I /tmp/${DISTRO_ID}-smoke/guest.py"
    "${DEVVM}" ssh "${guest} press 'Top Bar/Control Center' && sleep 1 && ${guest} press 'Control Center/Dark Mode'"
    "${DEVVM}" key esc
    sleep 4
}

capture() {
    local theme="$1"
    "${REPO_ROOT}/tests/smoke/smoke.sh" || log "smoke reported failures in the ${theme} theme"
    rm -rf "${GALLERY:?}/${theme}"
    install -d "${GALLERY}"
    cp -r "${OUT_DIR}/smoke" "${GALLERY}/${theme}"
}

# The profile pictures of Settings > Users (Nightly 3): our own set, drawn as
# SVG by packages/distro-artwork/tools/avatars.py, shown round as they appear
# and marked as pending until Davide approves them.
write_avatars() {
    local source="${REPO_ROOT}/packages/distro-artwork/avatar/set" file name
    compgen -G "${source}/*.svg" >/dev/null || return 0
    install -d "${GALLERY}/creative/avatars"
    printf '<h1 id="pending-avatars">Pending Davide&#39;s approval</h1>\n'
    printf '<h2>Profile pictures of Settings &gt; Users (pending approval)</h2>\n<div class="row">\n'
    for file in "${source}"/*.svg; do
        name="$(basename "${file}" .svg)"
        cp "${file}" "${GALLERY}/creative/avatars/${name}.svg"
        printf '<figure style="flex:0 0 auto"><img src="gallery/creative/avatars/%s.svg" alt="%s" style="width:96px;height:96px;border-radius:50%%"><figcaption>%s</figcaption></figure>\n' "${name}" "${name}" "${name}"
    done
    printf '</div>\n'
}

# Sounds, music and lettering made for the system (docs/brief.md 2.1): shown
# here, marked as pending, until Davide approves them.
write_creative() {
    local creative="${OUT_DIR}/creative" file name
    write_avatars
    [[ -d "${creative}" ]] || return 0
    printf '<h1 id="pending">Pending Davide&#39;s approval</h1>\n'
    printf '<p style="color:#ffd60a">Original work generated for %s. None of it is final until Davide approves it.</p>\n' "${DISTRO_NAME}"
    if compgen -G "${creative}/sounds/*.wav" >/dev/null; then
        printf '<h2>Sound set and welcome music (pending approval)</h2>\n<div class="row">\n'
        for file in "${creative}"/sounds/*.wav; do
            name="$(basename "${file}" .wav)"
            printf '<figure><figcaption>%s</figcaption><audio controls preload="none" src="creative/sounds/%s.wav"></audio></figure>\n' "${name}" "${name}"
        done
        printf '</div>\n'
    fi
    if [[ -f "${creative}/lettering/preview.html" ]]; then
        printf '<h2>Greeting lettering of the Welcome app (pending approval)</h2>\n'
        printf '<p>Letter shapes from Dancing Script (SIL Open Font License 1.1), slanted to about 12 degrees; a pen follows each word letter by letter.</p>\n'
        printf '<iframe src="creative/lettering/preview.html" title="Greeting lettering" style="width:100%%;height:420px;border:0;border-radius:10px"></iframe>\n'
    fi
}

# The consistency review (ADR-0171): the lint's result on top, then what
# to look for in each pair of screenshots, which a lint cannot see.
write_consistency() {
    local result
    result="$(python3 -I "${REPO_ROOT}/tests/lint/consistency.py" "${REPO_ROOT}" 2>&1 | tail -n 1)"
    printf '<h2>Consistency review</h2>\n<p>Design tokens: %s.</p>\n' "${result}"
    printf '<p>For every screen below: the same spacing, corner radii and type sizes as its neighbours; '
    printf 'our own dialogs and controls, never a stock one; the same words for the same thing '
    printf '(Settings, not Preferences or Configure); nothing that looks out of place next to the shell.</p>\n'
}

# Font rendering before and after ADR-0180, enlarged two times without
# smoothing so the pixels show: above Plasma's default (subpixel colour
# fringes, Hack), below grayscale antialiasing, slight hinting, stem
# darkening, JetBrains Mono. Made by hand once (out/gallery/fonts).
write_fonts() {
    local file name
    compgen -G "${OUT_DIR}/gallery/fonts/*.png" >/dev/null || return 0
    printf '<h2>Font rendering, before (above) and after (below), at 100%% and 150%%</h2>\n<div class="row">\n'
    for file in "${OUT_DIR}"/gallery/fonts/*.png; do
        name="$(basename "${file}" .png)"
        printf '<figure><img src="gallery/fonts/%s.png" alt="%s, before and after"><figcaption>%s</figcaption></figure>\n' "${name}" "${name}" "${name}"
    done
    printf '</div>\n'
}

write_html() {
    local shot name
    {
        printf '<!doctype html>\n<html lang="en"><head><meta charset="utf-8">\n'
        printf '<title>%s gallery</title>\n' "${DISTRO_NAME}"
        printf '<style>body{font-family:Inter,sans-serif;background:#1c1c1e;color:#f5f5f7;margin:24px}'
        printf 'h2{font-weight:600;margin:32px 0 8px}div.row{display:flex;gap:16px;flex-wrap:wrap}'
        printf 'figure{margin:0;flex:1 1 480px}img{width:100%%;border-radius:10px}figcaption{color:#98989d;margin-top:4px}</style>\n'
        printf '</head><body>\n<h1>%s: every component, dark and light</h1>\n' "${DISTRO_NAME}"
        write_consistency
        for shot in "${GALLERY}"/dark/*.png; do
            name="$(basename "${shot}" .png)"
            printf '<h2>%s</h2>\n<div class="row">\n' "${name}"
            printf '<figure><img src="gallery/dark/%s.png" alt="%s, dark"><figcaption>Dark</figcaption></figure>\n' "${name}" "${name}"
            if [[ -f "${GALLERY}/light/${name}.png" ]]; then
                printf '<figure><img src="gallery/light/%s.png" alt="%s, light"><figcaption>Light</figcaption></figure>\n' "${name}" "${name}"
            fi
            printf '</div>\n'
        done
        write_fonts
        write_creative
        printf '</body></html>\n'
    } > "${OUT_DIR}/gallery.html"
    log "wrote ${OUT_DIR}/gallery.html"
}

main() {
    if [[ "${1:-}" == --html-only ]]; then
        write_html
        return
    fi
    capture dark
    toggle_theme
    capture light
    toggle_theme
    write_html
}

main "$@"
