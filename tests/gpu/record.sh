#!/usr/bin/env bash
# record.sh FILE SECONDS [OUTPUT]: records the nested screen to FILE for
# SECONDS, encoded by the graphics card. The video has a constant frame
# rate (60 a second through ScreenShot2, 180 through the stream, unless
# RECORD_FPS says otherwise); a frame the session did not draw in time
# shows as a repeated one.
# The session manager's linking is not used: the stream is linked by hand.
set -euo pipefail
file="$1"; seconds="$2"
# The session's first screen, whatever its backend calls it.
output="${3:-$(kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | awk '/^Output:/ { print $3; exit }')}"
name="capture-$$"
# By default the screen is captured through ScreenShot2 (capture.py): KWin's
# PipeWire stream of the nested output stops after its first frames.
# RECORD_METHOD=stream uses the stream below.
if [[ "${RECORD_METHOD:-screenshot}" != stream ]]; then
    exec python3 /opt/session/tools/capture.py "${file}" "${seconds}" "${output}" "${RECORD_FPS:-60}"
fi
# A helper left by a recording that was cut short would keep its stream.
pkill -f 'screen-node\.qml' 2>/dev/null || true
node_file="$(mktemp)"
/usr/lib/qt6/bin/qml /opt/session/tools/screen-node.qml -- "${output}" > "${node_file}" 2>&1 &
helper=$!
trap 'kill ${helper} 2>/dev/null || true; rm -f "${node_file}"' EXIT
for _ in $(seq 50); do
    grep -q 'NODE [1-9]' "${node_file}" && break
    sleep 0.1
done
grep -q 'NODE [1-9]' "${node_file}" || { echo "no stream of ${output}" >&2; exit 1; }
timeout -s INT "$((seconds + 1))" gst-launch-1.0 -q -e \
    pipewiresrc autoconnect=false client-name="${name}" do-timestamp=true \
    ! videorate ! "video/x-raw,framerate=${RECORD_FPS:-180}/1" \
    ! queue max-size-buffers=32 ! nvh264enc preset=p4 rc-mode=constqp qp-const-i=16 qp-const-p=18 bframes=0 \
    ! h264parse ! mp4mux ! filesink location="${file}" &
recorder=$!
for _ in $(seq 50); do
    pw-link -i | grep -q "^${name}:" && break
    sleep 0.1
done
# KWin has other streams (the window thumbnails of the dock): link the one
# of the screen, by the node the helper was given.
node="$(sed -n 's/.*NODE \([0-9][0-9]*\).*/\1/p' "${node_file}" | tail -1)"
port_of() {
    pw-cli ls Port | awk -v node="$1" -v direction="$2" '
        /^[ \t]*id [0-9]+,/ { id = $2; sub(",", "", id) }
        /node.id = / { gsub("\"", "", $3); owner = $3 }
        /port.direction = / { gsub("\"", "", $3); if (owner == node && $3 == direction) { print id; exit } }'
}
recorder_node="$(pw-cli ls Node | awk -v name="${name}" '
    /^[ \t]*id [0-9]+,/ { id = $2; sub(",", "", id) }
    /node.name = / { gsub("\"", "", $3); if ($3 == name) { print id; exit } }')"
pw-link "$(port_of "${node}" out)" "$(port_of "${recorder_node}" in)" 2>/dev/null || true
# For whoever plays something for the recording: frames are flowing now.
: > "${file}.started"
wait "${recorder}" || true
