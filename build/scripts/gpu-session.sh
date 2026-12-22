#!/usr/bin/env bash
# Runs the installed system image in a container on this computer's own
# graphics card, with KWin nested in the desktop session: the place where
# motion, blur and materials are looked at and recorded (docs/beta1-spec.md,
# section 2.1). A virtual machine renders in software and is never used
# for that.
#
#   gpu-session.sh setup [ISO]   unpack the image and prepare the container
#   gpu-session.sh debs          install the packages of out/packages
#   gpu-session.sh dev DIR...    build packages/DIR from the working tree
#                                and install it into the image (CMake
#                                packages only; an incremental build)
#   gpu-session.sh start         start the nested session
#   gpu-session.sh run CMD...    run CMD in the session (as the test user)
#   gpu-session.sh root CMD...   run CMD in the container as root
#   gpu-session.sh record NAME SECONDS   record the screen to
#                                out/beta1/video/NAME.mp4
#   gpu-session.sh demo NAME SECONDS CMD...   record like "record" and run
#                                CMD in the session once the recording
#                                has really started
#   gpu-session.sh fullscreen true|false   full screen (the default) or a
#                                window on the host
#   gpu-session.sh shot NAME     save out/beta1/shots/NAME.png
#   gpu-session.sh stop          end the session
#
# The NVIDIA user-space libraries must match the kernel module of the
# host, so they are copied from the host at setup and loaded from
# /opt/nvidia inside the container.
#
# The session runs full screen on the host. As a window it flickers on an
# NVIDIA card: the dock, the top bar and the Activity Island vanish or
# fade for single frames. KWin 6.3 nested in another compositor hands
# each frame to the host after glFlush() only, the driver has no implicit
# synchronisation, and the host shows frames still being drawn; the layer
# surfaces are drawn last. It is an artifact of nesting, not of the shell
# (trace and recordings of 2026-11-13, out/REPORT-beta1.md), and it does
# not happen full screen. "fullscreen false" gives the window back, for
# anything but looking at the picture. Whether a real session is free of
# it is checked on the first session booted from USB.
#
# The session draws only while the host shows its window: with the host's
# screen locked, or the window minimised, it stops, and recordings and
# screenshots come out black. KWin's virtual backend, which needs no
# window, does not work on the NVIDIA driver in KWin 6.3 (its framebuffers
# are incomplete), so there is no way around an unlocked screen.
#
# Limit: KWin nested in another compositor shows a frame one or two
# refresh cycles after drawing it, so the session reaches 60 to 90 frames
# a second on a 180 Hz screen. Materials and choreography are judged here;
# frame pacing at the full refresh rate is measured in a session that owns
# the screen (an installed system or the live medium).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=build/scripts/lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_config

STATE="${OUT_DIR}/gpu-session"
ROOTFS="${STATE}/rootfs"
NVIDIA="${STATE}/nvidia"
NAME="${DISTRO_ID}-gpu"
USER_NAME="tester"
WIDTH="${GPU_SESSION_WIDTH:-1920}"
HEIGHT="${GPU_SESSION_HEIGHT:-1080}"
SCALE="${GPU_SESSION_SCALE:-1}"
SESSION_LANG="${GPU_SESSION_LANG:-en_US.UTF-8}"

host_socket() {
    printf '%s/%s\n' "${XDG_RUNTIME_DIR}" "${WAYLAND_DISPLAY:-wayland-0}"
}

copy_nvidia() {
    local version
    version="$(cat /sys/module/nvidia/version)"
    # A running session has this directory mounted: keep it when it already
    # holds this driver's libraries.
    [[ "$(cat "${NVIDIA}/version" 2>/dev/null)" == "${version}" ]] && return 0
    rm -rf "${NVIDIA}"
    mkdir -p "${NVIDIA}/lib/gbm" "${NVIDIA}/egl_vendor.d" "${NVIDIA}/egl_external_platform.d"
    local lib
    for lib in libEGL_nvidia.so.0 libGLESv2_nvidia.so.2 libGLESv1_CM_nvidia.so.1 \
               libGLX_nvidia.so.0 libnvidia-allocator.so.1 libnvidia-egl-gbm.so.1 \
               libnvidia-egl-wayland.so.1 libnvidia-ml.so.1 \
               libcuda.so.1 libnvcuvid.so.1 libnvidia-encode.so.1 libnvidia-nvvm.so.4 \
               "libnvidia-eglcore.so.${version}" "libnvidia-glcore.so.${version}" \
               "libnvidia-glsi.so.${version}" "libnvidia-glvkspirv.so.${version}" \
               "libnvidia-gpucomp.so.${version}" "libnvidia-tls.so.${version}"; do
        cp -L "/usr/lib/${lib}" "${NVIDIA}/lib/"
    done
    cp -L /usr/lib/gbm/nvidia-drm_gbm.so "${NVIDIA}/lib/gbm/"
    cp /usr/share/glvnd/egl_vendor.d/*nvidia*.json "${NVIDIA}/egl_vendor.d/"
    cp /usr/share/egl/egl_external_platform.d/*nvidia_wayland.json \
       /usr/share/egl/egl_external_platform.d/*nvidia_gbm.json "${NVIDIA}/egl_external_platform.d/"
    if [[ -e /usr/lib/libnvidia-egl-wayland2.so.1 ]]; then
        cp -L /usr/lib/libnvidia-egl-wayland2.so.1 "${NVIDIA}/lib/"
        cp /usr/share/egl/egl_external_platform.d/*nvidia_wayland2.json "${NVIDIA}/egl_external_platform.d/"
    fi
    printf '%s\n' "${version}" > "${NVIDIA}/version"
}

in_rootfs() {
    podman run --rm --network none --security-opt label=disable \
        --volume "${OUT_DIR}:/out" --volume "${STATE}:/work" \
        --volume "${NVIDIA}:/opt/nvidia:ro" --rootfs "${ROOTFS}" "$@"
}

cmd_setup() {
    local iso="${1:-}"
    if [[ ! -d "${ROOTFS}/usr" ]]; then
        [[ -n "${iso}" ]] || die "no image unpacked yet: give the ISO to unpack"
        mkdir -p "${STATE}"
        "${SCRIPT_DIR}/container.sh" run-privileged bash -c "
            set -e
            xorriso -osirrox on -indev '/src/${iso#"${REPO_ROOT}/"}' \
                -extract /live/filesystem.squashfs /src/out/gpu-session/filesystem.squashfs
            unsquashfs -no-progress -d /src/out/gpu-session/rootfs /src/out/gpu-session/filesystem.squashfs
            rm -f /src/out/gpu-session/filesystem.squashfs"
    fi
    copy_nvidia
    in_rootfs bash -c "id ${USER_NAME} >/dev/null 2>&1 || useradd --create-home --shell /bin/bash --uid 1000 ${USER_NAME}"
    # The recorder (GStreamer with the card's encoder) and the locales of
    # the six languages, which the live system generates at boot.
    if ! in_rootfs test -x /usr/bin/gst-launch-1.0; then
        podman run --rm --security-opt label=disable --rootfs "${ROOTFS}" bash -c '
            set -e
            export DEBIAN_FRONTEND=noninteractive
            apt-get update -qq || true
            apt-get install -y -qq --no-install-recommends gstreamer1.0-tools gstreamer1.0-pipewire \
                gstreamer1.0-plugins-base gstreamer1.0-plugins-good gstreamer1.0-plugins-bad locales
            sed -i "s/^# \(\(en_US\|it_IT\|de_DE\|fr_FR\|es_ES\|nl_NL\)\.UTF-8 \)/\1/" /etc/locale.gen
            locale-gen
            ln -sf /usr/share/zoneinfo/Europe/Rome /etc/localtime'
    fi
    # The session's own tools: the pointer for scripted input and the
    # preload that makes the nested KWin finish its frames. KWin loses its
    # file capability in this image, or the loader would ignore the preload.
    # Built again when their source changed.
    if ! in_rootfs test -x /usr/local/bin/fake-pointer -a -f /usr/local/lib/finish-frames.so -a -f /usr/local/lib/grab-windows.so \
        || [[ "${REPO_ROOT}/tests/gpu/fake-pointer.c" -nt "${ROOTFS}/usr/local/bin/fake-pointer" ]] \
        || [[ "${REPO_ROOT}/tests/gpu/grab-windows.cpp" -nt "${ROOTFS}/usr/local/lib/grab-windows.so" ]]; then
        podman run --rm --security-opt label=disable --volume "${REPO_ROOT}/tests/gpu:/gpu:ro" \
            --rootfs "${ROOTFS}" bash -c '
                set -e
                export DEBIAN_FRONTEND=noninteractive
                apt-get install -y -qq --no-install-recommends gcc g++ libc6-dev pkgconf libwayland-dev libwayland-bin \
                    plasma-wayland-protocols qt6-base-dev qt6-declarative-dev
                cd "$(mktemp -d)"
                xml=/usr/share/plasma-wayland-protocols/fake-input.xml
                wayland-scanner client-header "${xml}" fake-input-client-protocol.h
                wayland-scanner private-code "${xml}" fake-input-protocol.c
                gcc -O2 -Wall -I. -o /usr/local/bin/fake-pointer /gpu/fake-pointer.c fake-input-protocol.c -lwayland-client
                gcc -O2 -Wall -shared -fPIC -o /usr/local/lib/finish-frames.so /gpu/finish-frames.c
                # Pictures of an application'"'"'s windows with no screen (grab-windows.cpp).
                g++ -O2 -Wall -shared -fPIC -std=c++20 -o /usr/local/lib/grab-windows.so /gpu/grab-windows.cpp \
                    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)
                setcap -r /usr/bin/kwin_wayland 2>/dev/null || true'
    fi
    # The recorder (tests/gpu/capture.py) captures through KWin's
    # ScreenShot2, which only answers programs a desktop file allows: here
    # the interpreter, in this test image only. The script runs in the image.
    # shellcheck disable=SC2016
    in_rootfs bash -c '
        printf "%s\n" "[Desktop Entry]" "Type=Application" "Name=Test capture" "NoDisplay=true" \
            "Exec=$(readlink -f /usr/bin/python3)" "X-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2" \
            > /usr/share/applications/selvara-test-capture.desktop'
    log "ready: NVIDIA $(cat "${NVIDIA}/version"), image in ${ROOTFS}"
}

cmd_debs() {
    in_rootfs bash -c 'dpkg -i $(ls /out/packages/*/*.deb | grep -v -- -dbgsym_) 2>&1 | tail -5'
}

# Builds a package's CMake project straight from the working tree and
# installs it into the image: the quick loop for looking at a change on
# the real graphics card, without building the .deb or an ISO.
cmd_dev() {
    (( $# > 0 )) || die "usage: gpu-session.sh dev DIR..."
    local dir
    DISTRO_MAINTAINER="${DISTRO_MAINTAINER_NAME} <${DISTRO_MAINTAINER_EMAIL}>"
    DISTRO_KEYRING_NAME="${DISTRO_ID}-archive-keyring"
    export DISTRO_MAINTAINER DISTRO_KEYRING_NAME
    for dir in "$@"; do
        [[ -f "${REPO_ROOT}/packages/${dir}/CMakeLists.txt" ]] || die "packages/${dir} is not a CMake package"
        rm -rf "${STATE}/src/${dir}"
        install -d "${STATE}/src" "${STATE}/build/${dir}"
        python3 -I "${SCRIPT_DIR}/render.py" "${REPO_ROOT}/packages/${dir}" "${STATE}/src/${dir}"
        # Build dependencies need the network; the session has none.
        if [[ ! -f "${STATE}/build/${dir}/.deps" ]]; then
            podman run --rm --security-opt label=disable --volume "${STATE}:/work" \
                --volume "${NVIDIA}:/opt/nvidia:ro" --rootfs "${ROOTFS}" bash -c "
                    set -e
                    export DEBIAN_FRONTEND=noninteractive
                    apt-get update -qq || true
                    cd /work/src/${dir} && apt-get build-dep -y -qq --no-install-recommends ./ \
                        && apt-get install -y -qq --no-install-recommends ninja-build" \
                | tail -n 2
            touch "${STATE}/build/${dir}/.deps"
        fi
        cmd_root bash -c "
            set -e
            cd /work/build/${dir}
            [[ -f build.ninja ]] || cmake -G Ninja -S /work/src/${dir} -B . \
                -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_INSTALL_PREFIX=/usr \
                -DCMAKE_INSTALL_LIBDIR=lib/\$(dpkg-architecture -qDEB_HOST_MULTIARCH) \
                -DKDE_INSTALL_USE_QT_SYS_PATHS=ON -DCMAKE_INSTALL_SYSCONFDIR=/etc \
                -DBUILD_TESTING=OFF > configure.log 2>&1 || { tail -n 30 configure.log; exit 1; }
            ninja -j6 2>&1 | grep -E 'error' | grep -v -e missing-include-dirs -e '^cd ' | cut -c1-240 | head -n 12 || true
            ninja install > install.log 2>&1 || { tail -n 20 install.log; exit 1; }"
        log "installed ${dir}"
    done
}

running() {
    [[ "$(podman inspect --format '{{.State.Running}}' "${NAME}" 2>/dev/null)" == true ]]
}

cmd_start() {
    [[ -d "${ROOTFS}/usr" && -f "${NVIDIA}/version" ]] || die "run 'gpu-session.sh setup' first"
    [[ "$(cat "${NVIDIA}/version")" == "$(cat /sys/module/nvidia/version)" ]] \
        || die "the host's NVIDIA driver changed: run 'gpu-session.sh setup' again"
    running && die "already running: 'gpu-session.sh stop' first"
    podman rm -f "${NAME}" >/dev/null 2>&1 || true

    # The test user of the container is a subordinate user id on the host;
    # it needs to reach this session's Wayland socket, which sits in a
    # directory no other user of the host can enter.
    local subuid_start
    subuid_start="$(awk -F: -v user="$(id -un)" '$1 == user { print $2; exit }' /etc/subuid)"
    setfacl -m "u:$((subuid_start + 999)):rw" "$(host_socket)"

    local devices=() device
    for device in /dev/dri/card* /dev/dri/renderD* /dev/nvidia0 /dev/nvidiactl /dev/nvidia-modeset /dev/nvidia-uvm; do
        [[ -e "${device}" ]] && devices+=(--device "${device}")
    done
    install -d -m 1777 "${STATE}/session/logs"
    install -d -m 1777 "${STATE}/session/video"
    install -d "${STATE}/session/tools"
    install -m 0755 "${SCRIPT_DIR}/gpu-session-inner.sh" "${STATE}/session/start"
    install -m 0755 "${REPO_ROOT}/tests/gpu/record.sh" "${STATE}/session/tools/record.sh"
    install -m 0755 "${REPO_ROOT}/tests/gpu/capture.py" "${STATE}/session/tools/capture.py"
    install -m 0644 "${REPO_ROOT}/tests/gpu/screen-node.qml" "${STATE}/session/tools/screen-node.qml"
    podman run --detach --name "${NAME}" --network none --security-opt label=disable \
        --cap-add SYS_NICE --tmpfs /run --tmpfs /tmp --shm-size 2g "${devices[@]}" \
        --volume "${NVIDIA}:/opt/nvidia:ro" \
        --volume "${STATE}/session:/opt/session" \
        --volume "${OUT_DIR}:/out" \
        --volume "${STATE}:/work" \
        --volume "$(host_socket):/run/host-wayland" \
        --env "GPU_SESSION_WIDTH=${WIDTH}" --env "GPU_SESSION_HEIGHT=${HEIGHT}" \
        --env "GPU_SESSION_SCALE=${SCALE}" --env "GPU_SESSION_LANG=${SESSION_LANG}" \
        --env "GPU_SESSION_SHELL_ENV=${GPU_SESSION_SHELL_ENV:-}" \
        --env "GPU_SESSION_FINISH_FRAMES=${GPU_SESSION_FINISH_FRAMES:-0}" \
        --rootfs "${ROOTFS}" \
        /opt/session/start boot "${USER_NAME}" >/dev/null
    # Full screen once the window is there (see the note at the top).
    if [[ "${GPU_SESSION_WINDOWED:-0}" == 0 ]]; then
        sleep 4
        host_fullscreen true true
    fi
    log "started: logs in ${STATE}/session/logs/"
}

cmd_run() {
    running || die "not running"
    podman exec --user "${USER_NAME}" "${NAME}" /opt/session/start run "$@"
}

cmd_root() {
    if running; then
        podman exec "${NAME}" "$@"
    else
        in_rootfs "$@"
    fi
}

# Full screen (true) or a normal window (false) on the host's desktop.
host_fullscreen() {
    local script="${STATE}/session/host-fullscreen.js" id
    sed -e "s/FULLSCREEN/$1/g" -e "s/RAISE/${2:-false}/g" "${REPO_ROOT}/tests/gpu/host-fullscreen.js" > "${script}"
    id="$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "${script}" "${NAME}-$$-$1")"
    qdbus6 org.kde.KWin "/Scripting/Script${id}" org.kde.kwin.Script.run
    sleep 0.4
    qdbus6 org.kde.KWin "/Scripting/Script${id}" org.kde.kwin.Script.stop > /dev/null
}

cmd_fullscreen() {
    host_fullscreen "${1:-true}" "${1:-true}"
}

cmd_record() {
    (( $# == 2 )) || die "usage: gpu-session.sh record NAME SECONDS"
    running || die "not running"
    local name="$1" seconds="$2" target="${OUT_DIR}/beta1/video/$1.mp4"
    mkdir -p "$(dirname "${target}")"
    [[ "$(qdbus6 org.freedesktop.ScreenSaver /ScreenSaver org.freedesktop.ScreenSaver.GetActive 2>/dev/null)" != true ]] \
        || die "the host's screen is locked: the session is not drawing"
    # On top of the host's other windows, or the session hardly draws.
    host_fullscreen true true
    sleep 0.6
    podman exec --user "${USER_NAME}" "${NAME}" /opt/session/start run \
        /opt/session/tools/record.sh "/opt/session/video/${name##*/}.mp4" "${seconds}" 2>&1 \
        | grep -v -e libEGL -e qt.qml || true
    mv "${STATE}/session/video/${name##*/}.mp4" "${target}"
    log "recorded ${target}"
}

cmd_demo() {
    (( $# >= 3 )) || die "usage: gpu-session.sh demo NAME SECONDS CMD..."
    local name="$1" seconds="$2" marker
    shift 2
    marker="${STATE}/session/video/${name##*/}.mp4.started"
    rm -f "${marker}"
    cmd_record "${name}" "${seconds}" &
    local recorder=$! waited=0
    until [[ -e "${marker}" ]] || (( waited++ > 100 )); do
        sleep 0.1
    done
    sleep 0.5
    podman exec --user "${USER_NAME}" "${NAME}" /opt/session/start run "$@" > /dev/null 2>&1 || true
    wait "${recorder}"
    rm -f "${marker}"
}

cmd_shot() {
    (( $# == 1 )) || die "usage: gpu-session.sh shot NAME"
    running || die "not running"
    local target="${OUT_DIR}/beta1/shots/$1.png" clip="shot-$$.mp4"
    mkdir -p "$(dirname "${target}")"
    # A frame of the session's own picture: exactly its screen, whatever
    # the host shows around the window.
    host_fullscreen true true
    sleep 0.4
    podman exec --user "${USER_NAME}" "${NAME}" /opt/session/start run \
        /opt/session/tools/record.sh "/opt/session/video/${clip}" 1 2>&1 | grep -v -e libEGL -e qt.qml || true
    # The last frame, or the only one when nothing moved.
    ffmpeg -v error -y -sseof -0.2 -i "${STATE}/session/video/${clip}" -frames:v 1 -update 1 "${target}" 2>/dev/null \
        || ffmpeg -v error -y -i "${STATE}/session/video/${clip}" -frames:v 1 -update 1 "${target}"
    rm -f "${STATE}/session/video/${clip}"
    log "saved ${target}"
}

cmd_stop() {
    podman rm -f --time 3 "${NAME}" >/dev/null 2>&1 || true
}

main() {
    local command="${1:-}"
    (( $# > 0 )) && shift
    case "${command}" in
        setup) cmd_setup "$@" ;;
        debs) cmd_debs ;;
        dev) cmd_dev "$@" ;;
        start) cmd_start ;;
        run) cmd_run "$@" ;;
        root) cmd_root "$@" ;;
        record) cmd_record "$@" ;;
        demo) cmd_demo "$@" ;;
        shot) cmd_shot "$@" ;;
        fullscreen) cmd_fullscreen "$@" ;;
        stop) cmd_stop ;;
        *) die "usage: gpu-session.sh setup [ISO]|debs|start|run CMD...|root CMD...|record NAME SECONDS|shot NAME|fullscreen true\|false|stop" ;;
    esac
}

main "$@"
