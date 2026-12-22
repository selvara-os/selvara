#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Quick Look inside the window of Selvara Files, with the built packages and
# no virtual machine. The .debs are unpacked (nothing is installed) and Files
# runs in a throw-away session: its own virtual KWin, D-Bus session and XDG
# folders, never the session of whoever runs this. A probe loaded into Files
# presses the keys and saves pictures of the window
# (tests/files/quicklook-inwindow-probe.cpp). Done in dark and light, and
# once without Quick Look's module for the install offer.
#
# Usage: test-quicklook-inwindow.sh [OUT]   (default out/test-ql/run)
#
# Needs out/packages/{dolphin,distro-quicklook,distro-design}, kwin_wayland,
# ffmpeg and ImageMagick on a system that has the libraries of the packages,
# and the build container to compile the probe (BUILD_IMAGE). DESIGN_DEB names
# another design package to use.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

OUT="${1:-${OUT_DIR}/test-ql/run}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
WORK="$(mktemp -d "${OUT}/work.XXXXXX")"
image="${BUILD_IMAGE:-localhost/${DISTRO_ID}-build:${DEBIAN_SUITE}}"
multiarch="$(gcc -print-multiarch)"

unpack() {
    local dir="$1" pattern="$2" deb
    deb="${3:-}"
    [[ -n "${deb}" ]] || deb="$(find "${OUT_DIR}/packages/${dir}" -maxdepth 1 -name "${pattern}" | sort | tail -n 1)"
    [[ -n "${deb}" ]] || die "${dir} is not built"
    mkdir -p "${WORK}/${dir}"
    dpkg-deb -x "${deb}" "${WORK}/${dir}"
    log "using $(basename "${deb}")"
}
unpack dolphin "${DISTRO_ID}-files_*.deb"
unpack distro-quicklook "${DISTRO_ID}-quicklook_*.deb"
unpack distro-design "${DISTRO_ID}-design_*.deb" "${DESIGN_DEB:-}"

# The probe, a generic Qt plugin.
mkdir -p "${WORK}/probe/generic"
podman run --rm --security-opt label=disable -e DISTRO_ID="${DISTRO_ID}" -v "${WORK}/probe:/w" -v "${REPO_ROOT}/tests/files:/t:ro" "${image}" bash -c '
    set -e
    apt-get update -q >/dev/null
    apt-get install -y -q --no-install-recommends qt6-base-dev qt6-declarative-dev pkgconf >/dev/null
    /usr/lib/qt6/libexec/moc -I/t $(pkg-config --cflags-only-I Qt6Gui) /t/quicklook-inwindow-probe.cpp -o /w/quicklook-inwindow-probe.moc
    g++ -O1 -Wall -shared -fPIC -std=c++20 -DDISTRO_ID="\"${DISTRO_ID}\"" -I/w \
        -o /w/generic/libqlprobe.so /t/quicklook-inwindow-probe.cpp \
        $(pkg-config --cflags --libs Qt6Core Qt6Gui Qt6Widgets Qt6Qml Qt6Quick Qt6QuickWidgets Qt6Test)
    # A system without the test library gets the one of the container.
    cp -L /usr/lib/*/libQt6Test.so.6 /w/'

# The files Files shows, in name order.
files="${WORK}/files"
mkdir -p "${files}/a-folder"
echo "one" > "${files}/a-folder/inside.txt"
magick -size 1200x800 gradient:'#2FAE85-#1C1C1E' "${files}/b-picture.png"
magick -size 600x800 xc:white -fill '#1C1C1E' -draw 'rectangle 60,60 540,120' "${files}/c-document.pdf"
ffmpeg -loglevel error -f lavfi -i testsrc=size=640x360:rate=30 -t 30 -pix_fmt yuv420p "${files}/d-video.mp4"
ffmpeg -loglevel error -f lavfi -i sine=frequency=440 -t 30 "${files}/e-song.ogg"
printf 'def hello(name):\n    """Say hello."""\n    return f"hello {name}"\n' > "${files}/f-code.py"

failures=0
# Mesa's software OpenGL for the compositor and the programs, so the panel is
# drawn as with a graphics card whatever driver the system has.
mesa=(__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1)

# run NAME SCHEME MODE MODULES [VARIABLE=VALUE...]
run() {
    local name="$1" scheme="$2" mode="$3" modules="$4" home runtime qml
    shift 4
    home="${WORK}/${name}"
    mkdir -p "${home}/config" "${home}/cache" "${home}/data" "${home}/state" "${OUT}/${name}"
    # Each run has its own copy of the files.
    cp -r "${files}" "${home}/files"
    cp "/usr/share/color-schemes/${scheme}.colors" "${home}/config/kdeglobals"
    # The widget style and icons of the system, in the same theme.
    local icons=WhiteSur-dark kvantum="${DISTRO_NAME}-dark"
    if [[ "${scheme}" == *Light ]]; then
        icons=WhiteSur
        kvantum="${DISTRO_NAME}"
    fi
    mkdir -p "${home}/config/Kvantum"
    printf '[General]\ntheme=%s\n' "${kvantum}" > "${home}/config/Kvantum/kvantum.kvconfig"
    printf '\n[Icons]\nTheme=%s\n[KDE]\nwidgetStyle=kvantum\n' "${icons}" >> "${home}/config/kdeglobals"
    # Short: the Wayland and D-Bus sockets live here.
    runtime="$(mktemp -d "/run/user/$(id -u)/ql.XXXXXX")"
    qml="${WORK}/distro-design/usr/lib/${multiarch}/qt6/qml"
    if [[ "${modules}" == with ]]; then
        qml="${WORK}/distro-quicklook/usr/lib/${multiarch}/qt6/qml:${qml}"
    fi
    # shellcheck disable=SC2016 # expanded by the shell of the session
    env -i HOME="${home}" PATH=/usr/bin:/bin LANG=C.UTF-8 \
        XDG_RUNTIME_DIR="${runtime}" XDG_CONFIG_HOME="${home}/config" XDG_CACHE_HOME="${home}/cache" \
        XDG_DATA_HOME="${home}/data" XDG_STATE_HOME="${home}/state" \
        XDG_CONFIG_DIRS="${WORK}/distro-design/etc/xdg:/etc/xdg" \
        XDG_DATA_DIRS="${WORK}/dolphin/usr/share:${WORK}/distro-quicklook/usr/share:${WORK}/distro-design/usr/share:/usr/share" \
        XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6 QT_QPA_PLATFORMTHEME=kde \
        KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 "$@" \
        dbus-run-session --config-file="${REPO_ROOT}/tests/files/quicklook-inwindow-bus.conf" -- bash -c '
            set -u
            work="$1" out="$2" qml="$3" mode="$4" multiarch="$5" id="$6" files="$7"
            kwin_wayland --virtual --no-lockscreen --socket ql --width 1366 --height 768 > "${out}/kwin.log" 2>&1 &
            kwin=$!
            for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/ql" ]] && break; sleep 0.2; done
            sleep 2
            env WAYLAND_DISPLAY=ql QT_QPA_PLATFORM=wayland QT_FORCE_STDERR_LOGGING=1 \
                QT_QUICK_CONTROLS_STYLE="org.${id}.controls" \
                QT_LOGGING_RULES="org.${id}.files.quicklook.info=true" \
                LD_LIBRARY_PATH="${work}/dolphin/usr/lib/${multiarch}:${work}/probe" \
                QT_PLUGIN_PATH="${work}/probe:${work}/dolphin/usr/lib/${multiarch}/qt6/plugins" \
                QML_IMPORT_PATH="${qml}" QT_QPA_GENERIC_PLUGINS=qlprobe \
                QLPROBE_DIR="${files}" QLPROBE_OUT="${out}" QLPROBE_MODE="${mode}" \
                timeout 150 "${work}/dolphin/usr/bin/dolphin" --new-window "${files}" > "${out}/files.log" 2>&1
            echo "files exit: $?" >> "${out}/files.log"
            kill "${kwin}"
            wait "${kwin}" 2>/dev/null
            true' _ "${WORK}" "${OUT}/${name}" "${qml}" "${mode}" "${multiarch}" "${DISTRO_ID}" "${home}/files" || log "${name}: the session ended badly"
    find "${runtime}" -delete 2>/dev/null || log "left behind: ${runtime}"
    grep -E '^probe:|^files exit' "${OUT}/${name}/files.log" || true
    if ! grep -q '^probe: done, failures 0$' "${OUT}/${name}/files.log" || ! grep -q '^files exit: 0$' "${OUT}/${name}/files.log"; then
        log "FAIL ${name}"
        failures=$((failures + 1))
    fi
}

# The Quick Look program of the desktop, which shows the same panel on its
# own surface: started on a picture and on a text file, and left open until
# it is ended (exit 124).
desktop() {
    local home runtime qml
    home="${WORK}/desktop"
    mkdir -p "${home}/config" "${home}/cache" "${home}/data" "${home}/state" "${OUT}/desktop"
    runtime="$(mktemp -d "/run/user/$(id -u)/ql.XXXXXX")"
    qml="${WORK}/distro-quicklook/usr/lib/${multiarch}/qt6/qml:${WORK}/distro-design/usr/lib/${multiarch}/qt6/qml"
    # shellcheck disable=SC2016 # expanded by the shell of the session
    env -i HOME="${home}" PATH=/usr/bin:/bin LANG=C.UTF-8 \
        XDG_RUNTIME_DIR="${runtime}" XDG_CONFIG_HOME="${home}/config" XDG_CACHE_HOME="${home}/cache" \
        XDG_DATA_HOME="${home}/data" XDG_STATE_HOME="${home}/state" \
        XDG_CONFIG_DIRS="${WORK}/distro-design/etc/xdg:/etc/xdg" \
        XDG_DATA_DIRS="${WORK}/distro-quicklook/usr/share:${WORK}/distro-design/usr/share:/usr/share" \
        XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6 QT_QPA_PLATFORMTHEME=kde \
        KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 "${mesa[@]}" \
        dbus-run-session --config-file="${REPO_ROOT}/tests/files/quicklook-inwindow-bus.conf" -- bash -c '
            set -u
            work="$1" out="$2" qml="$3" id="$4"
            kwin_wayland --virtual --no-lockscreen --socket ql --width 1366 --height 768 > "${out}/kwin.log" 2>&1 &
            kwin=$!
            for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/ql" ]] && break; sleep 0.2; done
            sleep 2
            for file in b-picture.png f-code.py; do
                echo "show ${file}" >> "${out}/quicklook.log"
                env WAYLAND_DISPLAY=ql QT_QPA_PLATFORM=wayland QT_FORCE_STDERR_LOGGING=1 \
                    QT_QUICK_CONTROLS_STYLE="org.${id}.controls" \
                    QT_LOGGING_RULES="org.${id}.quicklook.timing.info=true" \
                    QML_IMPORT_PATH="${qml}" \
                    timeout 6 "${work}/distro-quicklook/usr/bin/${id}-quicklook" "${work}/files/${file}" >> "${out}/quicklook.log" 2>&1
                echo "exit $?" >> "${out}/quicklook.log"
            done
            kill "${kwin}" 2>/dev/null
            wait 2>/dev/null
            true' _ "${WORK}" "${OUT}/desktop" "${qml}" "${DISTRO_ID}" || log "desktop: the session ended badly"
    find "${runtime}" -delete 2>/dev/null || log "left behind: ${runtime}"
    grep -v ffmpeg "${OUT}/desktop/quicklook.log"
    if [[ "$(grep -c 'first frame' "${OUT}/desktop/quicklook.log")" != 2 ]] \
        || [[ "$(grep -c '^exit 124$' "${OUT}/desktop/quicklook.log")" != 2 ]] \
        || grep -q -E 'TypeError|ReferenceError|is not a type|is not installed|failed to load' "${OUT}/desktop/quicklook.log"; then
        log "FAIL desktop"
        failures=$((failures + 1))
    fi
}

run dark "${DISTRO_NAME}Dark" full with "${mesa[@]}"
run light "${DISTRO_NAME}Light" full with "${mesa[@]}"
run software "${DISTRO_NAME}Dark" full with "${mesa[@]}" QT_QUICK_BACKEND=software
run missing "${DISTRO_NAME}Dark" missing without "${mesa[@]}"
desktop
log "failed runs: ${failures}"
exit "${failures}"
