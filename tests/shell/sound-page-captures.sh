#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of the Control Center's Sound page (ADR-0946), light and dark,
# English and Italian, in the throw-away session of app-volume-shots.sh (its
# own virtual KWin, its own bus that can start nothing, its own PipeWire)
# with the sound devices of sound-page-devices.sh: speakers, a monitor on
# HDMI stored muted at 6 percent, a USB sound card, a Bluetooth headset, two
# microphones.
#
# Usage: sound-page-captures.sh [OUT]   (default out/screens/sound-page)
# Environment:
#   DEB          the shell package (default: the newest in out/packages)
#   CC_OPEN      "x,y": a click that opens the Control Center (the status
#                capsule of the taskbar)
#   CC_OPEN_IT   the same for the Italian pictures, when the capsule stands
#                elsewhere (the date is longer)
#   SOUND_MORE   "x,y": the "Devices and apps" button on the Sound control
#                (its arrow, which stands in the same place in both languages)
#   Both come from the first two pictures, made with SURVEY=1 (the bar, and
#   what the click on CC_OPEN opened); the positions depend on the screen
#   (1366x768) and the taskbar edge (POSITION, default bottom).
#   SURVEY=1     only those two pictures, per theme and language
#   ONLY         "dark-en" or the like: one combination ("dark-en-many": the long list)
#   POSITION, RENDER, SETTLE  as in app-volume-shots.sh
# The scenario, per combination (the pictures are OUT/<theme>-<language>-*.png):
#   bar, center  the taskbar, and the Control Center with the Sound control
#   page         the Sound page, the speakers marked, the monitor muted
#   focus-hdmi   the keyboard on the second output (Tab, Down)
#   switching    0.15 s after Return: the mark on its way to the monitor
#   hdmi-on      the monitor in use: the hint that the sound is off
#   external     the sound server changes under the page (the monitor is
#                turned on, the speakers become the default again)
#   scrolled     the wheel on the page: the inputs and the apps
#   back         Escape: the Control Center, the Sound control focused
# A set of seven outputs ("many") is added once, dark and English.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${1:-${here}/../../out/screens/sound-page}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
hdmi="alsa_output.pci-0000_01_00.1.hdmi-stereo-extra2"

split() {
    # split "x,y" NAME: the two numbers as JSON words
    [[ "$1" =~ ^[0-9]+,[0-9]+$ ]] || { echo "set ${2} to \"x,y\" (see the header; SURVEY=1 shows where)" >&2; exit 2; }
    printf '%s' "${1/,/, }"
}

run() {
    # run THEME LANGUAGE DEVICE_SET
    local theme="$1" lang="$2" set_name="$3" name="$1-$2" steps
    local cc="${CC_OPEN:-}"
    [[ "${lang}" == it && -n "${CC_OPEN_IT:-}" ]] && cc="${CC_OPEN_IT}"
    [[ "${set_name}" == many ]] && name="${name}-many"
    if [[ -n "${ONLY:-}" && "${ONLY}" != "${name}" ]]; then
        return 0
    fi
    if [[ -n "${SURVEY:-}" ]]; then
        steps="[[\"grab\",\"bar\"],[\"click\",$(split "${cc}" CC_OPEN)],[\"sleep\",1.8],[\"grab\",\"center\"]]"
    else
        local open more
        open="$(split "${cc}" CC_OPEN)"
        more="$(split "${SOUND_MORE:-}" SOUND_MORE)"
        steps="[[\"grab\",\"bar\"],[\"click\",${open}],[\"sleep\",1.8],[\"grab\",\"center\"],"
        # The pointer rests on the title of the first section (nothing to hover) once the page has slid in.
        steps+="[\"click\",${more}],[\"sleep\",1.5],[\"move\",1100,150],[\"grab\",\"page\"],"
        # Tab leaves the way back for the first output; Down goes to the second.
        steps+="[\"key\",15],[\"key\",108],[\"grab\",\"focus-hdmi\"],"
        steps+="[\"key\",28,0.15],[\"grab\",\"switching\"],[\"sleep\",1.2],[\"grab\",\"hdmi-on\"],"
        steps+="[\"pactl\",\"set-sink-mute\",\"${hdmi}\",\"0\"],[\"pactl\",\"set-default-sink\",\"nullA\"],[\"sleep\",1.2],[\"grab\",\"external\"],"
        steps+="[\"wheel\",600],[\"grab\",\"scrolled\"],"
        steps+="[\"key\",1],[\"sleep\",1.2],[\"grab\",\"back\"]]"
    fi
    echo "== ${name}"
    THEME="${theme}" LANGUAGE_CODE="${lang}" PLAYERS="vlc:VLC:video discord:Discord:communication" \
        AUDIO_SETUP="${here}/sound-page-devices.sh ${set_name}" \
        "${here}/app-volume-shots.sh" "${OUT}" "${name}" "${steps}"
}

for theme in dark light; do
    for lang in en it; do
        run "${theme}" "${lang}" typical
    done
done
run dark en many
echo "pictures in ${OUT}"
