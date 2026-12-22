#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The window motion in a private virtual KWin: minimise and restore of a
# window with the title bar's glass. It fails when KWin logs a blur
# framebuffer error, when the effect never withholds the blur from the area
# too small for it, or when the window was not minimised and restored.
# Nothing of the running desktop is used or changed. The run's folders are
# left for a look.
#
# Usage: test-minimize-blur.sh WORKDIR [PLUGIN_ROOT]
# WORKDIR must not exist yet. PLUGIN_ROOT is an unpacked window motion
# package; without it the installed one runs.
set -euo pipefail

work="${1:?usage: test-minimize-blur.sh WORKDIR [PLUGIN_ROOT]}"
plugins="${2:-}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir "${work}"
# A short path: a Wayland socket's name is limited to 108 bytes.
runtime="$(mktemp -d "${XDG_RUNTIME_DIR:?}/motion-test.XXXXXX")"
# A bus that starts no services of the desktop.
cat > "${work}/bus.conf" <<EOC
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=${runtime}</listen>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOC
mkdir "${work}/config" "${work}/cache" "${work}/data"
# A copy carries no file capability, so Qt reads the plugin path.
cp /usr/bin/kwin_wayland "${work}/kwin_wayland"

cat > "${work}/config/kwinrc" <<EOC
[Plugins]
selvara_window_motionEnabled=true
scaleEnabled=false
magiclampEnabled=false
blurEnabled=true

[Effect-blur]
BlurStrength=6

[org.kde.kdecoration2]
library=org.selvara.decoration
EOC

export XDG_RUNTIME_DIR="${runtime}" XDG_CONFIG_HOME="${work}/config"
export XDG_CACHE_HOME="${work}/cache" XDG_DATA_HOME="${work}/data"
export QT_LOGGING_RULES="selvara.windowmotion.blur.debug=true;kwin_scripting.debug=true;js.debug=true"
export QT_FORCE_STDERR_LOGGING=1 KWIN_WAYLAND_NO_PERMISSION_CHECKS=1
unset WAYLAND_DISPLAY DISPLAY QT_QPA_PLATFORM
[[ -z "${plugins}" ]] || export QT_PLUGIN_PATH="${plugins}/usr/lib/x86_64-linux-gnu/qt6/plugins"

dbus-run-session --config-file="${work}/bus.conf" -- bash -s "${work}" "${here}" <<'EOS'
set -euo pipefail
work="$1" here="$2"
: > "${work}/kwin.log"
"${work}/kwin_wayland" --virtual --socket selvara-test --width 1920 --height 1080 --no-lockscreen >> "${work}/kwin.log" 2>&1 &
kwin=$!
trap 'kill "${kwin}" 2>/dev/null || true; wait "${kwin}" 2>/dev/null || true' EXIT
for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/selvara-test" ]] && break; sleep 0.1; done
sleep 2
export WAYLAND_DISPLAY=selvara-test
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadedEffects > "${work}/effects.txt"
python3 -I "${here}/motion-client.py" 8 > "${work}/client.log" &
client=$!
sleep 1.5
printf 'const w = workspace.stackingOrder.filter(c => c.caption === "Motion probe")[0];\nif (w) { w.minimized = !w.minimized; if (!w.minimized) workspace.activeWindow = w; print("probe minimised", w.minimized); } else { print("probe missing"); }\n' > "${work}/toggle.js"
for i in $(seq 8); do
    id="$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "${work}/toggle.js" "toggle${i}")"
    qdbus6 org.kde.KWin "/Scripting/Script${id}" org.kde.kwin.Script.run
    sleep 0.7
done
wait "${client}" || true
EOS
errors="$(grep -c 'Failed to create an offscreen framebuffer' "${work}/kwin.log" || true)"
withheld="$(grep -c 'blur withheld' "${work}/kwin.log" || true)"
toggles="$(grep -c 'probe minimised' "${work}/kwin.log" || true)"
echo "blur framebuffer errors: ${errors}"
echo "blur withheld at sizes KWin cannot blur: ${withheld}"
echo "minimise and restore steps: ${toggles} of 8"
[[ "${errors}" -eq 0 && "${withheld}" -gt 0 && "${toggles}" -eq 8 ]] || { echo "FAIL"; exit 1; }
echo "PASS"
