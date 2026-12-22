#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Run inside the throw-away session of app-volume-shots.sh (AUDIO_SETUP):
# starts a silent fake media player (fake-mpris.py) for the media card's
# pictures. MPRIS_ART is "good" (a generated cover), "none" or "broken".
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
art="${MPRIS_ART:-none}"
if [[ "${art}" == good ]]; then
    cover="${WORK}/cover.png"
    magick -size 300x300 gradient:'#e9a23b-#2f6f4e' -swirl 60 "${cover}"
    art="${cover}"
fi
# The two outputs the default session has.
for sink in "Speakers:nullA" "Headphones:nullB"; do
    pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=${sink#*:} node.description=\"${sink%%:*}\" media.class=Audio/Sink object.linger=true audio.position=[FL FR] }" > /dev/null
done
sleep 1
pactl set-default-sink nullA
# Ends by itself in case the session is left behind.
timeout 900 python3 -I "${here}/fake-mpris.py" "${art}" > "${OUTDIR}/${NAME}-fake-mpris.log" 2>&1 &
sleep 1
