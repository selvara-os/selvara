# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash
# One function per capture session. The shell's windows are saved as
# raw/<scene>-shell-<n>.png, an application's as raw/<scene>-<n>.png.

# with_shell NAME INPUT...: the shell, a few seconds to settle, the input,
# then its windows are saved.
with_shell() {
    local name="$1"
    shift
    grab "${name}-shell" 16 "$(bin "${ID}-shell")"
    pause 9
    if (( $# )); then input "$@"; fi
    pause 11
}
# window NAME PROGRAM ARG...: one application at 1040x640.
window() {
    local name="$1" program="$2"
    shift 2
    GRAB_SIZE=1040x640 grab "${name}" 10 "$(bin "${program}")" "$@"
    pause 14
}

scene_desktop() { with_shell desktop; }
scene_menu() { with_shell menu click:132,681 wait:2; }
scene_search() { with_shell search @META+SPACE wait:2 "text:15% " wait:2; }
scene_control() { with_shell control click:1003,681 wait:2; }
scene_music() {
    python3 -I "${WORK}/mpris-fake.py" "Canopy Morning" "The Sample Trio" >/dev/null 2>&1 &
    pause 1
    with_shell music click:847,681 wait:2
}
scene_files() { window files dolphin "${HOME}/Pictures"; }
scene_preview() { window preview "${ID}-preview" "${HOME}/Documents/Garden project.pdf"; }
scene_editor() { window editor "${ID}-text-editor" "${HOME}/Documents/Trip plan.md" "${HOME}/Documents/recipe.py"; }
scene_store() { window store "${ID}-store"; }
scene_welcome() { window welcome "${ID}-welcome"; }
scene_privacy() { window privacy "${ID}-settings" "kcm_${ID}_privacy"; }
scene_updates() { window updates "${ID}-settings" "kcm_${ID}_updates"; }
scene_gestures() { window gestures "${ID}-settings" "kcm_${ID}_trackpad"; }
scene_appearance() { window appearance "${ID}-settings" "kcm_${ID}_appearance"; }
