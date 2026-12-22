#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Frame times of Quick Look's open, close and arrow animations, with the built
# packages and no virtual machine. The .debs are unpacked (nothing is
# installed) and the programs run in a throw-away session: its own virtual
# KWin, D-Bus session without service folders and XDG folders, never the
# session of whoever runs this.
#
# A Qt generic plugin (quicklook-frames-probe.cpp) loaded into the program
# presses the keys and records, for every frame the panel draws: the time since
# the frame before, the processor time of the main thread since then, and the
# panel's animated values. Two programs are measured:
#   files    Quick Look inside the window of Files (a QQuickWidget): the way
#            Space works in Files;
#   program  the Quick Look program of the desktop and of the file dialogs (a
#            layer-shell surface), started on a folder of 5000 files.
# The Wayland requests of the program are counted too (WAYLAND_DEBUG): blur
# regions sent, surface resizes, input and opaque regions, commits per phase.
#
# The virtual KWin draws at 60 Hz and with software rendering (Mesa llvmpipe),
# which has no blur: the frame cost in milliseconds is what carries over to a
# faster display and a graphics card, the display's own pacing is not measured.
#
# Usage: quicklook-frames.sh OUT [files|program|both]
# Environment: QL_DEB, DESIGN_DEB, FILES_DEB (packages to use, default the
#   newest in out/packages), SHOTS=1 (pictures of each frame, slows the run),
#   LOOP (Qt Quick render loop, default basic: the loop of NVIDIA's driver),
#   WLDEBUG=1 (log the Wayland requests too and count them; slows the run),
#   COUNT (entries in the folder, default 5000), SIZE (WIDTHxHEIGHT of the
#   screen, default 1920x1080).
# Needs kwin_wayland, ImageMagick and the build container image (BUILD_IMAGE)
# to compile the probe.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

OUT="${1:?usage: $0 OUT [files|program|both]}"
WHICH="${2:-both}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
WORK="$(mktemp -d "${OUT}/work.XXXXXX")"
image="${BUILD_IMAGE:-localhost/${DISTRO_ID}-build:${DEBIAN_SUITE}}"
multiarch="$(gcc -print-multiarch)"
LOOP="${LOOP:-basic}"
COUNT="${COUNT:-5000}"
SIZE="${SIZE:-1920x1080}"
SHOTS="${SHOTS:-0}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

newest() {
    find "${OUT_DIR}/packages/$1" -maxdepth 1 -name "$2" | sort | tail -n 1
}
unpack() {
    local dir="$1" deb="$2"
    [[ -n "${deb}" && -f "${deb}" ]] || die "no package for ${dir}"
    mkdir -p "${WORK}/${dir}"
    dpkg-deb -x "${deb}" "${WORK}/${dir}"
    log "using $(basename "${deb}")"
}
unpack distro-quicklook "${QL_DEB:-$(newest distro-quicklook "${DISTRO_ID}-quicklook_*.deb")}"
unpack distro-design "${DESIGN_DEB:-$(newest distro-design "${DISTRO_ID}-design_*.deb")}"
if [[ "${WHICH}" != program ]]; then
    unpack dolphin "${FILES_DEB:-$(newest dolphin "${DISTRO_ID}-files_*.deb")}"
fi

# The probe, a generic Qt plugin (rebuilt when its source changed).
probe="${OUT}/probe"
if [[ ! -f "${probe}/generic/libqlframes.so" || "${HERE}/quicklook-frames-probe.cpp" -nt "${probe}/generic/libqlframes.so" ]]; then
    mkdir -p "${probe}/generic"
    podman run --rm --security-opt label=disable -v "${probe}:/w" -v "${HERE}:/t:ro" "${image}" bash -c '
        set -e
        apt-get update -q >/dev/null
        apt-get install -y -q --no-install-recommends qt6-base-dev qt6-declarative-dev pkgconf >/dev/null
        /usr/lib/qt6/libexec/moc -I/t $(pkg-config --cflags-only-I Qt6Gui) /t/quicklook-frames-probe.cpp -o /w/quicklook-frames-probe.moc
        g++ -O1 -Wall -shared -fPIC -std=c++20 -I/w \
            -o /w/generic/libqlframes.so /t/quicklook-frames-probe.cpp \
            $(pkg-config --cflags --libs Qt6Core Qt6Gui Qt6Widgets Qt6Qml Qt6Quick Qt6QuickWidgets Qt6Test)
        cp -L /usr/lib/*/libQt6Test.so.6 /w/'
fi

# A folder of COUNT entries: pictures of three shapes, a long text file and a
# PDF in turn, so that each arrow press changes the panel's shape. Hard links:
# the entries differ in name only.
files="${WORK}/files"
mkdir -p "${files}/templates"
magick -size 1600x1000 gradient:'#2FAE85-#1C1C1E' "${files}/templates/land.png"
magick -size 800x1200 gradient:'#E07B53-#1C1C1E' "${files}/templates/port.png"
magick -size 1000x1000 gradient:'#4F6FDD-#1C1C1E' "${files}/templates/square.png"
for i in $(seq 1 400); do printf 'def function_%d(value):\n    """Return the value doubled."""\n    return value * 2  # line %d\n' "${i}" "${i}"; done > "${files}/templates/code.py"
magick -size 600x800 xc:white -fill '#1C1C1E' -draw 'rectangle 60,60 540,120' "${files}/templates/doc.pdf"
mkdir -p "${files}/all"
kinds=(land.png port.png square.png code.py doc.pdf)
for i in $(seq 1 "${COUNT}"); do
    k="${kinds[$(( (i - 1) % 5 ))]}"
    ln "${files}/templates/${k}" "$(printf '%s/all/f%05d-%s' "${files}" "${i}" "${k}")"
done
find "${files}/all" -type f | sort > "${WORK}/list.txt"

mesa=(__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1)
width="${SIZE%x*}"
height="${SIZE#*x}"

# session NAME MODE: runs the program of MODE in its own session.
session() {
    local name="$1" mode="$2" home runtime qml
    home="${WORK}/${name}"
    mkdir -p "${home}/config" "${home}/cache" "${home}/data" "${home}/state" "${OUT}/${name}"
    cp /usr/share/color-schemes/${DISTRO_NAME}Dark.colors "${home}/config/kdeglobals"
    runtime="$(mktemp -d "/run/user/$(id -u)/qlf.XXXXXX")"
    qml="${WORK}/distro-quicklook/usr/lib/${multiarch}/qt6/qml:${WORK}/distro-design/usr/lib/${multiarch}/qt6/qml"
    # shellcheck disable=SC2016 # expanded by the shell of the session
    env -i HOME="${home}" PATH=/usr/bin:/bin LANG=C.UTF-8 \
        XDG_RUNTIME_DIR="${runtime}" XDG_CONFIG_HOME="${home}/config" XDG_CACHE_HOME="${home}/cache" \
        XDG_DATA_HOME="${home}/data" XDG_STATE_HOME="${home}/state" \
        XDG_CONFIG_DIRS="${WORK}/distro-design/etc/xdg:/etc/xdg" \
        XDG_DATA_DIRS="${WORK}/dolphin/usr/share:${WORK}/distro-quicklook/usr/share:${WORK}/distro-design/usr/share:/usr/share" \
        XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6 QT_QPA_PLATFORMTHEME=kde \
        KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 "${mesa[@]}" \
        dbus-run-session --config-file="${REPO_ROOT}/tests/files/quicklook-inwindow-bus.conf" -- bash -c '
            set -u
            work="$1" out="$2" qml="$3" mode="$4" multiarch="$5" id="$6" size="$7" loop="$8" shots="$9" probe="${10}" list="${11}" name="${12}" wldebug="${13}"
            kwin_wayland --virtual --no-lockscreen --socket ql --width "${size%x*}" --height "${size#*x}" > "${out}/kwin.log" 2>&1 &
            kwin=$!
            for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/ql" ]] && break; sleep 0.2; done
            sleep 2
            common=(WAYLAND_DISPLAY=ql QT_QPA_PLATFORM=wayland QT_FORCE_STDERR_LOGGING=1 QSG_RENDER_LOOP="${loop}"
                QT_QUICK_CONTROLS_STYLE="org.${id}.controls" QML_IMPORT_PATH="${qml}"
                QT_PLUGIN_PATH="${probe}:${work}/dolphin/usr/lib/${multiarch}/qt6/plugins"
                QT_QPA_GENERIC_PLUGINS=qlframes QLF_OUT="${out}" QLF_SHOTS="${shots}"
                ${wldebug:+WAYLAND_DEBUG=client})
            if [[ "${mode}" == program ]]; then
                first="$(sed -n 1p "${list}")"
                env "${common[@]}" QLF_MODE=program LD_LIBRARY_PATH="${probe}" \
                    QT_LOGGING_RULES="org.${id}.quicklook.timing.info=true;qt.scenegraph.time.renderloop=true" \
                    timeout 60 "${work}/distro-quicklook/usr/bin/${id}-quicklook" --list-from-stdin --origin "780,420,112,112" "${first}" \
                    < "${list}" > "${out}/stdout.log" 2> "${out}/program.log"
                echo "exit $?" >> "${out}/program.log"
            else
                env "${common[@]}" QLF_MODE=files QLF_DIR="${work}/files/all" \
                    LD_LIBRARY_PATH="${work}/dolphin/usr/lib/${multiarch}:${probe}" \
                    QT_LOGGING_RULES="qt.scenegraph.time.renderloop=true" \
                    timeout 120 "${work}/dolphin/usr/bin/dolphin" --new-window "${work}/files/all" > "${out}/stdout.log" 2> "${out}/program.log"
                echo "exit $?" >> "${out}/program.log"
            fi
            kill "${kwin}" 2>/dev/null
            wait "${kwin}" 2>/dev/null
            true' _ "${WORK}" "${OUT}/${name}" "${qml}" "${mode}" "${multiarch}" "${DISTRO_ID}" "${SIZE}" "${LOOP}" "${SHOTS}" "${probe}" "${WORK}/list.txt" "${name}" "${WLDEBUG:-}" \
        || log "${name}: the session ended badly"
    find "${runtime}" -delete 2>/dev/null || log "left behind: ${runtime}"
    grep -E '^qlf:' "${OUT}/${name}/program.log" | grep -E 'summary|window found' || true
    python3 -I "${HERE}/quicklook-frames-report.py" "${OUT}/${name}" "${mode}" > "${OUT}/${name}/report.txt" || true
    cat "${OUT}/${name}/report.txt"
}

[[ "${WHICH}" == files || "${WHICH}" == both ]] && session files files
[[ "${WHICH}" == program || "${WHICH}" == both ]] && session program program
log "results in ${OUT} (width ${width}, height ${height}, loop ${LOOP})"
