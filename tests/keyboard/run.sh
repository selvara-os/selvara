#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Drives the on-screen keyboard in a private virtual KWin session. Never the
# owner's session: private XDG directories and D-Bus. Run it inside a
# container that has the installed keyboard and its build dependencies, plus
# kwin-wayland, xwayland, xvfb, ImageMagick,
# Mesa, kscreen-doctor (for a SCALE other than 1) and dbus-daemon.
#
# Usage: run.sh OUT [light|dark] [WIDTH HEIGHT SCALE]
# WIDTH and HEIGHT are the screen's pixels; SCALE is applied to the output.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
out="$(realpath -m "${1:?usage: run.sh OUT [light|dark] [WIDTH HEIGHT SCALE]}")"
theme="${2:-light}"
width="${3:-1366}"
height="${4:-768}"
scale="${5:-1}"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
rm -rf "${out}"
mkdir -p "${out}" "${work}"/{bin,config,data,cache,runtime}
chmod 700 "${work}/runtime"

wayland-scanner client-header /usr/share/plasma-wayland-protocols/fake-input.xml "${work}/wayland-fake-input-client-protocol.h"
wayland-scanner private-code /usr/share/plasma-wayland-protocols/fake-input.xml "${work}/fake-input.c"
gcc -c "${work}/fake-input.c" -o "${work}/fake-input.o"
# shellcheck disable=SC2046
g++ -std=c++20 -fPIC "${here}/harness.cpp" "${work}/fake-input.o" -I"${work}" -o "${work}/bin/harness" \
    $(pkg-config --cflags --libs Qt6Widgets wayland-client) \
    -I/usr/include/LayerShellQt -lLayerShellQtInterface
install -d /usr/share/applications
# The test's own pointer is granted fake input the way the keyboard is.
cat > /usr/share/applications/keyboard-test-pointer.desktop <<DESKTOP
[Desktop Entry]
Type=Application
Name=keyboard-test-pointer
NoDisplay=true
Exec=${work}/bin/harness
X-KDE-Wayland-Interfaces=org_kde_kwin_fake_input
DESKTOP

install -d "${work}/config/menus"
printf '<!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN" "http://www.freedesktop.org/standards/menu-spec/menu-1.0.dtd">\n<Menu><Name>Applications</Name><DefaultAppDirs/><Include><All/></Include></Menu>\n' > "${work}/config/menus/applications.menu"
printf '[Layout]\nUse=true\nLayoutList=it,us\n' > "${work}/config/kxkbrc"
colors=BreezeLight
[[ "${theme}" == dark ]] && colors=BreezeDark
if [[ -f "/usr/share/color-schemes/${colors}.colors" ]]; then
    cat "/usr/share/color-schemes/${colors}.colors" > "${work}/config/kdeglobals"
fi

export PATH="${work}/bin:${PATH}"
export XDG_CONFIG_HOME="${work}/config" XDG_DATA_HOME="${work}/data" XDG_CACHE_HOME="${work}/cache"
export XDG_RUNTIME_DIR="${work}/runtime" XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true KDE_SESSION_VERSION=6
export KB_SCALE="${scale}" LANG=C.UTF-8
unset WAYLAND_DISPLAY DISPLAY
# KWin as a window of an X server in memory: no graphics card is needed,
# and the pictures are taken from that X server.
Xvfb :7 -screen 0 "${width}x${height}x24" -nolisten tcp > "${out}/xvfb.log" 2>&1 &
xvfb=$!
trap 'kill "${xvfb}" 2>/dev/null || true; rm -rf "${work}"' EXIT
sleep 1
export LIBGL_ALWAYS_SOFTWARE=1 MESA_LOADER_DRIVER_OVERRIDE=swrast GALLIUM_DRIVER=llvmpipe LIBGL_DRI3_DISABLE=1 QT_X11_NO_MITSHM=1
dbus-run-session -- timeout 240 kwin_wayland --x11-display :7 --width "${width}" --height "${height}" \
    --xwayland --no-lockscreen --exit-with-session="${here}/session.sh ${out} ${width} ${height}" \
    > "${out}/kwin.log" 2>&1 || true
cat "${out}/session.log"
[[ "$(cat "${out}/result.txt" 2>/dev/null)" == OK ]]
