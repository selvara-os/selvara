#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of check.sh that runs inside the corner check's image: installs
# the packages, builds the probe, then draws every Settings page and every
# panel of the corner gallery in both themes with the probe preloaded.
# Environment: DISTRO_ID, DISTRO_NAME, THEMES, PAGES, STATES, RENDER
# (opengl, software or gpu).
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
dpkg -i --force-depends --force-confnew /debs/*.deb >/dev/null 2>&1 || true
for package in design settings; do
    dpkg-query -W -f='${Status}' "${DISTRO_ID}-${package}" 2>/dev/null | grep -q 'unpacked\|installed' \
        || { echo "corner check: ${DISTRO_ID}-${package} did not install" >&2; exit 2; }
done

read -r -a qt_flags <<<"$(pkg-config --cflags --libs Qt6Quick Qt6Qml Qt6Widgets Qt6Gui Qt6Core)"
g++ -O2 -shared -fPIC -std=c++20 -o /tmp/corner-probe.so /tests/corner-probe.cpp "${qt_flags[@]}"
g++ -O2 -fPIC -std=c++20 -o /tmp/corner-gallery /tests/gallery-main.cpp "${qt_flags[@]}"

export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_RUNTIME_DIR=/tmp/xdg
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 LANGUAGE=en
export QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls" QT_FORCE_STDERR_LOGGING=1
# The platform theme of a Plasma session (plasma-integration).
export XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 QT_QPA_PLATFORMTHEME=kde

# An X server in memory: Qt Quick draws with OpenGL (Mesa's llvmpipe), the
# renderer of a real session; RENDER=software takes Qt's software renderer,
# the one of a computer without graphics acceleration.
# RENDER=gpu draws on the host's NVIDIA card, in windows of the host's
# Wayland session (check.sh mounts the driver's libraries and the socket).
if [[ "${RENDER:-opengl}" == gpu ]]; then
    export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=/run/host-wayland LD_LIBRARY_PATH=/opt/nvidia/lib \
        __EGL_VENDOR_LIBRARY_DIRS=/opt/nvidia/egl_vendor.d __EGL_EXTERNAL_PLATFORM_CONFIG_DIRS=/opt/nvidia/egl_external_platform.d \
        GBM_BACKENDS_PATH=/opt/nvidia/lib/gbm
else
    Xvfb :7 -screen 0 1600x1000x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
    xvfb=$!
    trap 'kill ${xvfb} 2>/dev/null || true' EXIT
    export DISPLAY=:7 QT_QPA_PLATFORM=xcb
    if [[ "${RENDER:-opengl}" == software ]]; then
        export QT_QUICK_BACKEND=software
    fi
    for _ in $(seq 50); do
        [[ -e /tmp/.X11-unix/X7 ]] && break
        sleep 0.1
    done
fi

if [[ "${PAGES}" == all ]]; then
    PAGES="$(find /usr/lib/*/qt6/plugins/plasma/kcms/systemsettings -name "kcm_${DISTRO_ID}_*.so" -printf '%f\n' \
        | sed "s/^kcm_${DISTRO_ID}_//; s/\.so\$//" | LC_ALL=C sort | tr '\n' ' ')"
fi
echo "corner check (${RENDER:-opengl}): pages ${PAGES:-none}; gallery ${GALLERY_PANELS:-none}"

status=0
for theme in ${THEMES}; do
    scheme="${DISTRO_NAME}Dark"
    [[ "${theme}" == light ]] && scheme="${DISTRO_NAME}Light"
    cp "/usr/share/color-schemes/${scheme}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
    # The widget style of the session (look-and-feel defaults, ADR-0350):
    # Kvantum with the theme of the colour scheme.
    printf '[KDE]\nwidgetStyle=kvantum\n' >>"${XDG_CONFIG_HOME}/kdeglobals"
    kvantum_theme="${DISTRO_NAME}-dark"
    [[ "${theme}" == light ]] && kvantum_theme="${DISTRO_NAME}"
    mkdir -p "${XDG_CONFIG_HOME}/Kvantum"
    printf '[General]\ntheme=%s\n' "${kvantum_theme}" >"${XDG_CONFIG_HOME}/Kvantum/kvantum.kvconfig"
    for page in ${PAGES}; do
        env LD_PRELOAD=/tmp/corner-probe.so PROBE_OUT="/out/${RUN:-${RENDER:-opengl}}" PROBE_TAG="settings-${page}-${theme}" \
            PROBE_STATES="${STATES}" PROBE_CROPS=2 PROBE_DELAY_MS=5000 PROBE_SIZE=1280x900 PROBE_QUIT=1 \
            timeout 600 dbus-run-session -- "${DISTRO_ID}-settings" "kcm_${DISTRO_ID}_${page}" >"/out/${RUN:-${RENDER:-opengl}}/log-settings-${page}-${theme}.txt" 2>&1 \
            || true
        grep -q '^SUMMARY' "/out/${RUN:-${RENDER:-opengl}}/settings-${page}-${theme}.txt" 2>/dev/null \
            || { echo "corner check: settings ${page} ${theme} did not finish" >&2; status=1; }
    done
    for panel in ${GALLERY_PANELS}; do
        env LD_PRELOAD=/tmp/corner-probe.so PROBE_OUT="/out/${RUN:-${RENDER:-opengl}}" PROBE_TAG="gallery-${panel}-${theme}" \
            PROBE_STATES="${STATES}" PROBE_CROPS=2 PROBE_DELAY_MS=3000 PROBE_QUIT=1 \
            timeout 600 dbus-run-session -- /tmp/corner-gallery /tests/Gallery.qml "${panel}" >"/out/${RUN:-${RENDER:-opengl}}/log-gallery-${panel}-${theme}.txt" 2>&1 \
            || true
        grep -q '^SUMMARY' "/out/${RUN:-${RENDER:-opengl}}/gallery-${panel}-${theme}.txt" 2>/dev/null \
            || { echo "corner check: gallery ${panel} ${theme} did not finish" >&2; status=1; }
    done
done
exit "${status}"
