#!/usr/bin/env bash
# The inside of gpu-session.sh: the environment of the test session and
# its start. "session" starts KWin nested in the host's Wayland session
# with the shell and the session services; "run CMD..." runs a command in
# that session.
set -euo pipefail

export XDG_RUNTIME_DIR=/run/user/1000
HOME="/home/$(id -un)"
export HOME
export LANG="${GPU_SESSION_LANG:-en_US.UTF-8}"
export XDG_SESSION_TYPE=wayland
export XDG_CURRENT_DESKTOP=KDE
export XDG_SESSION_DESKTOP=KDE
export DESKTOP_SESSION=selvara
export KDE_FULL_SESSION=true
export KDE_SESSION_VERSION=6
export QT_QPA_PLATFORM=wayland
# What startplasma sets for a session: KDE's platform theme (the colour
# scheme, fonts and icons) and the applications menu.
export QT_QPA_PLATFORMTHEME=kde
export XDG_MENU_PREFIX=plasma-

LOGS=/opt/session/logs
BUS_FILE="${XDG_RUNTIME_DIR}/session-bus"

case "${1:-}" in
    boot)
        # As root, before the session. The host's NVIDIA libraries go
        # where the system looks by default: KWin carries a file
        # capability, so the loader and libglvnd ignore the environment
        # variables that would point at them.
        multiarch="/usr/lib/$(dpkg-architecture -qDEB_HOST_MULTIARCH 2>/dev/null || echo x86_64-linux-gnu)"
        echo /opt/nvidia/lib > /etc/ld.so.conf.d/zz-host-nvidia.conf
        ldconfig
        install -d /usr/share/glvnd/egl_vendor.d /usr/share/egl/egl_external_platform.d "${multiarch}/gbm"
        ln -sf /opt/nvidia/egl_vendor.d/*.json /usr/share/glvnd/egl_vendor.d/
        ln -sf /opt/nvidia/egl_external_platform.d/*.json /usr/share/egl/egl_external_platform.d/
        ln -sf /opt/nvidia/lib/gbm/nvidia-drm_gbm.so "${multiarch}/gbm/"
        install -d -m 1777 /tmp/.X11-unix
        install -d -m 0700 -o "$2" -g "$2" /run/user/1000
        install -d /run/dbus
        dbus-daemon --system --fork
        exec runuser -u "$2" -- "$0" session
        ;;
    session)
        cd "${HOME}"
        exec dbus-run-session -- "$0" inside
        ;;
    inside)
        printf '%s\n' "${DBUS_SESSION_BUS_ADDRESS}" > "${BUS_FILE}"
        # A real session gets the window decoration (the coloured buttons)
        # and the other defaults of the global theme from startplasma,
        # which this session does not run: set the decoration the same way
        # when the user has not chosen one.
        if [[ -z "$(kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key library)" ]]; then
            variant=light
            [[ "$(kreadconfig6 --file kdeglobals --group General --key ColorScheme)" == *Dark ]] && variant=dark
            kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key library org.kde.kwin.aurorae
            kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key theme "__aurorae__svg__selvara-${variant}"
        fi
        # Before KWin, which connects to PipeWire once, at its start.
        pipewire > "${LOGS}/pipewire.log" 2>&1 &
        wireplumber >> "${LOGS}/pipewire.log" 2>&1 &
        sleep 0.5
        # The capture and input tools of the tests are plain scripts with no
        # desktop file of their own, so the nested KWin skips the check.
        # finish-frames.so (tests/gpu/finish-frames.c) makes the nested KWin
        # finish drawing a frame before the host shows it. Off unless
        # GPU_SESSION_FINISH_FRAMES=1: it did not stop the flicker of the
        # windowed session, and full screen has none.
        finish=/usr/local/lib/finish-frames.so
        [[ -f "${finish}" && "${GPU_SESSION_FINISH_FRAMES:-0}" == 1 ]] || finish=""
        WAYLAND_DISPLAY=/run/host-wayland KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 LD_PRELOAD="${finish}" kwin_wayland --socket wayland-0 \
            --width "${GPU_SESSION_WIDTH:-1920}" --height "${GPU_SESSION_HEIGHT:-1080}" \
            --scale "${GPU_SESSION_SCALE:-1}" --xwayland --no-lockscreen \
            > "${LOGS}/kwin.log" 2>&1 &
        kwin=$!
        for _ in $(seq 100); do
            [[ -S "${XDG_RUNTIME_DIR}/wayland-0" ]] && break
            sleep 0.1
        done
        export WAYLAND_DISPLAY=wayland-0
        dbus-update-activation-environment --all
        kcminit_startup > "${LOGS}/kcminit.log" 2>&1 || true
        kded6 > "${LOGS}/kded.log" 2>&1 &
        # GPU_SESSION_SHELL_ENV: extra NAME=value words for the shell.
        # shellcheck disable=SC2086
        env ${GPU_SESSION_SHELL_ENV:-} "/usr/bin/${GPU_SESSION_SHELL:-selvara-shell}" > "${LOGS}/shell.log" 2>&1 &
        wait "${kwin}"
        ;;
    run)
        shift
        export WAYLAND_DISPLAY=wayland-0
        DBUS_SESSION_BUS_ADDRESS="$(cat "${BUS_FILE}")"
        export DBUS_SESSION_BUS_ADDRESS
        exec "$@"
        ;;
    *)
        echo "usage: $0 session|run CMD..." >&2
        exit 2
        ;;
esac
