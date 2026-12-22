#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of the Control Center's power mode (ADR-0945) and media card
# cover (ADR-0948), in the throw-away session of app-volume-shots.sh: its own
# virtual KWin, its own buses that can start nothing, and a stand-in
# power-profiles-daemon (fake-power-profiles.py) on a system bus of its own.
# The real daemon is never asked and never changed.
#
# Usage: power-mode-captures.sh [OUT]   (default out/screens/power-profile)
# Environment: DEB, RENDER, SETTLE as in app-volume-shots.sh; ONLY a name
# ("dark-en", "light-it", "refused", "cover-good", ...) for one run.
# The positions are those of a 1366x768 screen with the taskbar at the bottom:
# the status capsule (1070,729) opens the Control Center, whose power mode
# choice is at y=431 with Power saver at x=975, Balanced 1068, Performance 1163.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${1:-${here}/../../out/screens/power-profile}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
state="${OUT}/state.json"
open='["click",1070,729],["sleep",3]'
saver='["click",975,431]'
balanced='["click",1068,431]'
performance='["click",1163,431]'

run() { # name theme language art steps
    local name="$1" theme="$2" lang="$3" art="$4" steps="$5" reject="${6:-false}"
    [[ -z "${ONLY:-}" || "${ONLY}" == "${name}" ]] || return 0
    printf '{"active":"balanced","profiles":["power-saver","balanced","performance"],"degraded":"","inhibited":"","reject":%s}\n' "${reject}" > "${state}"
    PLAYERS="" FAKE_PROFILES="${state}" AUDIO_SETUP="${here}/power-mode-setup.sh" MPRIS_ART="${art}" THEME="${theme}" LANGUAGE_CODE="${lang}" \
        "${here}/app-volume-shots.sh" "${OUT}" "${name}" "${steps}" | tail -1
}

main() { # a full tour of the three modes and the notes
    echo "[${open}, [\"grab\",\"1-balanced\"], ${saver}, [\"sleep\",1.5], [\"grab\",\"2-saver\"],
      [\"profilestate\",{\"active\":\"balanced\"}], [\"sleep\",1.5], [\"grab\",\"3-changed-elsewhere\"],
      ${performance}, [\"sleep\",1.5], [\"grab\",\"4-performance\"],
      [\"profilestate\",{\"degraded\":\"lap-detected\"}], [\"sleep\",1.5], [\"grab\",\"5-limited-lap\"],
      [\"profilestate\",{\"degraded\":\"high-operating-temperature\"}], [\"sleep\",1.5], [\"grab\",\"6-limited-hot\"]]"
}
short() {
    echo "[${open}, [\"grab\",\"1-balanced\"], ${saver}, [\"sleep\",1.5], [\"grab\",\"2-saver\"],
      [\"profilestate\",{\"active\":\"performance\",\"degraded\":\"lap-detected\"}], [\"sleep\",1.5], [\"grab\",\"3-limited\"]]"
}
run dark-en dark en none "$(main)"
run light-en light en none "$(short)"
run dark-it dark it none "$(main)"
run light-it light it none "$(short)"
# The daemon refuses the change.
run refused dark en none "[${open}, ${saver}, [\"sleep\",1.5], [\"grab\",\"refused\"]]" true
# The cover of the media card: a picture, none, and one that is not there.
for art in good none broken; do
    run "cover-${art}" dark en "${art}" "[${open}, [\"grab\",\"cover\"]]"
done
