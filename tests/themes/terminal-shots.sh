#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures and start times of the Terminal (kitty, ADR-0942) in a throw-away
# session, with nothing installed: the files of packages/distro-base/kitty are
# put in a folder (terminal_stage.py), kitty is the program at $KITTY (an
# unpacked Debian package is enough), and everything runs in its own virtual
# KWin (a window of an X server in memory in a container, drawn by Mesa's
# llvmpipe: software drawing, no blur), its own D-Bus bus with no service
# folders (so no desktop service is ever started), a home folder, and
# configuration, cache and data folders of its own. Nothing of the session of
# whoever runs this is read or changed.
#
# Usage: terminal-shots.sh OUT NAME
# Environment: KITTY (kitty binary, required), THEME (dark|light), ACCENT
# ("r,g,b"; default the brand's), SCHEME (linux|macos), REDUCE (1 for Reduce
# transparency), MODE (shots: pictures; timing: start times; default shots),
# ALACRITTY (the other terminal, for timing; default the one in PATH).
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

OUT="${1:?usage: $0 OUT NAME}"
NAME="${2:?name}"
KITTY="${KITTY:?set KITTY to a kitty 0.41 binary}"
THEME="${THEME:-dark}"
SCHEME="${SCHEME:-linux}"
MODE="${MODE:-shots}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"

work="$(mktemp -d "${TMPDIR:-/tmp}/termshots.XXXXXX")"
mkdir -p "${work}"/{config,cache,data,state,home,x11}
python3 "${REPO_ROOT}/tests/themes/terminal_stage.py" "${work}/stage" > /dev/null
colour_scheme="${DISTRO_NAME}Dark"
[[ "${THEME}" == light ]] && colour_scheme="${DISTRO_NAME}Light"
{
    printf '[General]\nColorScheme=%s\n' "${colour_scheme}"
    [[ -n "${ACCENT:-}" ]] && printf 'AccentColor=%s\n' "${ACCENT}"
} > "${work}/config/kdeglobals"
{
    printf '[Appearance]\nAnimationLevel=Full\n'
    [[ -n "${REDUCE:-}" ]] && printf 'ReduceTransparency=true\n'
    printf '\n[Input]\nShortcutScheme=%s\n' "${SCHEME}"
} > "${work}/config/${DISTRO_ID}rc"
# What a new person's home folder holds: the bash files of /etc/skel and the
# greeting of the base package.
cp /etc/skel/.bashrc /etc/skel/.profile "${work}/home/"
sed "s/@DISTRO_ID@/${DISTRO_ID}/g" "${REPO_ROOT}/packages/distro-base/skel/.bash_aliases" > "${work}/home/.bash_aliases"
printf '<busconfig><type>session</type><listen>unix:dir=/tmp</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>\n' > "${work}/bus.conf"
run="$(mktemp -d "/run/user/$(id -u)/termshots.XXXXXX")"

podman run --rm -d --name "termshots-xvfb-$$" --network none --security-opt label=disable \
    --volume "${work}/x11:/tmp/.X11-unix" localhost/selvara-corners:trixie \
    Xvfb :7 -screen 0 1366x768x24 -nolisten tcp -nolisten inet6 > /dev/null
trap 'podman stop "termshots-xvfb-$$" > /dev/null 2>&1 || true' EXIT
for _ in $(seq 50); do [[ -S "${work}/x11/X7" ]] && break; sleep 0.2; done

status=0
setsid --wait env -i PATH="$(dirname "${KITTY}"):${PATH}" LANG=C.UTF-8 HOME="${work}/home" \
    XDG_CONFIG_HOME="${work}/config" XDG_CACHE_HOME="${work}/cache" XDG_DATA_HOME="${work}/data" XDG_STATE_HOME="${work}/state" \
    XDG_DATA_DIRS="/usr/local/share:/usr/share" XDG_RUNTIME_DIR="${run}" XDG_CURRENT_DESKTOP=KDE XDG_SESSION_TYPE=wayland \
    KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1 MESA_LOADER_DRIVER_OVERRIDE=swrast \
    GALLIUM_DRIVER=llvmpipe LIBGL_DRI3_DISABLE=1 QT_X11_NO_MITSHM=1 \
    XDISPLAY="unix:${work}/x11/X7" WORK="${work}" OUTDIR="${OUT}" NAME="${NAME}" MODE="${MODE}" KITTY="${KITTY}" \
    ALACRITTY="${ALACRITTY:-$(command -v alacritty || true)}" DRIVER="${REPO_ROOT}/tests/themes/terminal-driver.py" \
    dbus-run-session --config-file="${work}/bus.conf" -- bash -c '
        set -u
        cd "${OUTDIR}"
        env -u QT_QPA_PLATFORM DISPLAY="${XDISPLAY}" kwin_wayland --x11-display "${XDISPLAY}" --no-lockscreen --socket term --width 1366 --height 768 \
            > "${OUTDIR}/${NAME}-kwin.log" 2>&1 &
        kwin=$!
        export WAYLAND_DISPLAY=term
        for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/term" ]] && break; sleep 0.2; done
        sleep 3
        python3 -I "${DRIVER}" "${OUTDIR}" "${NAME}" "${MODE}"
        status=$?
        kill "${kwin}" 2>/dev/null
        wait 2>/dev/null
        exit "${status}"' || status=$?
find "${run}" -maxdepth 1 -mindepth 1 -type s -delete 2>/dev/null || true
echo "exit ${status}; session files: ${work}"
exit "${status}"
