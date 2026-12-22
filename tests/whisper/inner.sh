#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of run.sh that runs inside the image.
set -euo pipefail

cmake -S /shell -B /build -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON >/build/configure.log 2>&1 \
    || { tail -30 /build/configure.log >&2; exit 1; }
cmake --build /build --target appaudiomatchtest appaudiotest mixerrowstest -- -j3 >/build/build.log 2>&1 \
    || { grep -E "error|Error" /build/build.log | head -30 >&2; exit 1; }

if [[ "${MODE}" == unit ]]; then
    /build/bin/mixerrowstest
    exec /build/bin/appaudiomatchtest
fi

# A session of its own: PipeWire, WirePlumber with the file the shell
# installs, and the PulseAudio server of PipeWire.
install -d /etc/wireplumber/wireplumber.conf.d
if [[ -z "${WHISPER_NO_DROPIN:-}" ]]; then
    cp /shell/data/wireplumber/*-whisper.conf /usr/share/wireplumber/wireplumber.conf.d/
fi
cat > /tmp/session.sh <<'EOS'
set -euo pipefail
export HOME=/tmp/home XDG_RUNTIME_DIR=/tmp/xdg
mkdir -p "${HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
pipewire >/tmp/pipewire.log 2>&1 &
sleep 1
wireplumber >/tmp/wireplumber.log 2>&1 &
sleep 1
pipewire-pulse >/tmp/pipewire-pulse.log 2>&1 &
sleep 1
for name in "Speakers:nullA" "Headphones:nullB"; do
    pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=${name#*:} node.description=\"${name%%:*}\" media.class=Audio/Sink object.linger=true audio.position=[FL FR] }" >/dev/null
done
sleep 1
pactl set-default-sink nullA
for _ in $(seq "${WHISPER_REPEAT:-1}"); do
    /build/bin/appaudiotest ${WHISPER_TEST_ARGS:-}
done
EOS
exec dbus-run-session -- env WHISPER_REPEAT="${WHISPER_REPEAT:-1}" WHISPER_TEST_ARGS="${WHISPER_TEST_ARGS:-}" bash /tmp/session.sh
