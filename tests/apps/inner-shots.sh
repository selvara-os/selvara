#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away image.
set -euo pipefail

# The grabbing preload of this checkout, with the widget listings.
# shellcheck disable=SC2046
g++ -O2 -shared -fPIC -std=c++20 -o /tmp/grab-windows.so /gpu/grab-windows.cpp \
    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)

# The packages of this checkout, else the fallback ones (dpkg ignores the
# dependencies: the image has them).
for dir in distro-design distro-artwork distro-icons distro-fonts distro-texteditor distro-preview distro-store distro-welcome; do
    for root in /packages /fallback; do
        debs=()
        for deb in "${root}/${dir}"/*.deb; do
            [[ -e "${deb}" && "${deb}" != *dbgsym* ]] && debs+=("${deb}")
        done
        if (( ${#debs[@]} > 0 )); then
            dpkg -i --force-depends --force-confnew "${debs[@]}" >/dev/null 2>&1 || true
            break
        fi
    done
done
[[ -d /override ]] && export PATH="/override:${PATH}"

export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORMTHEME=kde
export KDE_FULL_SESSION=true XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6
export QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls"

# A fresh user for each run: the theme the way the session sets it.
new_user() {
    export HOME="/tmp/home-$1" XDG_CONFIG_HOME="/tmp/home-$1/.config" XDG_DATA_HOME="/tmp/home-$1/.local/share" XDG_RUNTIME_DIR=/tmp/xdg
    rm -rf "${HOME}"
    mkdir -p "${XDG_CONFIG_HOME}/Kvantum" "${XDG_DATA_HOME}" "${XDG_RUNTIME_DIR}"
    chmod 700 "${XDG_RUNTIME_DIR}"
    cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
    if [[ "${THEME}" == dark ]]; then
        printf '[Icons]\nTheme=WhiteSur-dark\n[KDE]\nwidgetStyle=kvantum\n' >> "${XDG_CONFIG_HOME}/kdeglobals"
        printf '[General]\ntheme=%s-dark\n' "${DISTRO_NAME}" > "${XDG_CONFIG_HOME}/Kvantum/kvantum.kvconfig"
    else
        printf '[Icons]\nTheme=WhiteSur\n[KDE]\nwidgetStyle=kvantum\n' >> "${XDG_CONFIG_HOME}/kdeglobals"
        printf '[General]\ntheme=%s\n' "${DISTRO_NAME}" > "${XDG_CONFIG_HOME}/Kvantum/kvantum.kvconfig"
    fi
}

log="/shots/log-apps-${THEME}-${LANGCODE}.txt"
: > "${log}"

# run SCENARIO PREFIX [ENV=VALUE...] -- COMMAND...: one program under its own
# session bus, its pictures and listing lines in the log.
run() {
    local scenario="$1" prefix="$2"
    shift 2
    local envs=()
    while [[ "$1" != -- ]]; do envs+=("$1"); shift; done
    shift
    env "${envs[@]}" LD_PRELOAD=/tmp/grab-windows.so GRAB_WINDOWS="/shots/${prefix}-${THEME}-${LANGCODE}-" \
        GRAB_DELAY_MS=5000 GRAB_QUIT=1 timeout 90 dbus-run-session -- "$@" 2>&1 \
        | grep -E 'grab-windows|QML|qml:|TypeError|ReferenceError|Binding loop|Could not|Cannot' | sed "s/^/${scenario}: /" >> "${log}" || true
}

for app in ${APPS}; do
    case "${app}" in
    text-editor)
        printf 'Monday meeting\n\n- Review the quarterly plan\n- Prepare the slides for Thursday\n- Call the supplier\n' > /tmp/notes.txt
        printf 'import os\n\n\ndef main():\n    print(os.getcwd())\n' > /tmp/code.py
        editor_env=(GRAB_TABS=1 GRAB_TEXTS=1 GRAB_WIDGETS=KateIconBorder GRAB_SIZE=960x640)

        new_user te-plain
        run plain te-plain "${editor_env[@]}" -- selvara-text-editor /tmp/notes.txt

        new_user te-blank
        mkdir -p "${XDG_DATA_HOME}/${DISTRO_ID}/text-editor/drafts"
        printf '\n   \n' > "${XDG_DATA_HOME}/${DISTRO_ID}/text-editor/drafts/blank.txt"
        run blank-draft te-blank "${editor_env[@]}" -- selvara-text-editor /tmp/notes.txt

        new_user te-draft
        mkdir -p "${XDG_DATA_HOME}/${DISTRO_ID}/text-editor/drafts"
        printf 'Shopping list\nmilk\n' > "${XDG_DATA_HOME}/${DISTRO_ID}/text-editor/drafts/list.txt"
        run kept-draft te-draft "${editor_env[@]}" -- selvara-text-editor /tmp/notes.txt

        new_user te-code
        run code te-code "${editor_env[@]}" -- selvara-text-editor /tmp/code.py

        new_user te-none
        run no-file te-none "${editor_env[@]}" -- selvara-text-editor
        ;;
    preview)
        python3 - <<'PY'
import struct, zlib
w, h = 1200, 700
rows = []
for y in range(h):
    row = bytearray([0])
    for x in range(w):
        row += bytes((40 + x * 200 // w, 90 + y * 120 // h, 160, 255))
    rows.append(bytes(row))
raw = zlib.compress(b"".join(rows))
def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data))
open("/tmp/picture.png", "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", raw) + chunk(b"IEND", b""))
PY
        for size in 1100x760 1101x757 900x641; do
            new_user pv-bands
            run "bands-${size}" "pv-bands-${size}" GRAB_TEXTS=1 GRAB_ITEMS=picture,viewArea,windowMenuBar GRAB_SIZE="${size}" -- selvara-preview /tmp/picture.png
        done

        # The menus are in the window.
        new_user pv-window
        run window pv-window GRAB_ITEMS=picture,windowMenuBar -- selvara-preview /tmp/picture.png
        ;;
    store)
        new_user store
        run store store GRAB_SIZE=1120x760 GRAB_TEXTS=1 -- selvara-store
        ;;
    app-icons)
        # The icons of the Store alone, with a stand-in for the catalog.
        new_user icons
        mkdir -p /tmp/qml/StorePrivate
        cp /tests/stub/StorePrivate/* /tmp/qml/StorePrivate/
        sed "s/@DISTRO_ID@/${DISTRO_ID}/g" /storeqml/AppIcon.qml > /tmp/qml/AppIcon.qml
        cp /tests/app-icons-demo.qml /tmp/qml/main.qml
        sed -i "s/org.selvara.design/org.${DISTRO_ID}.design/" /tmp/qml/main.qml
        run icons icons -- qml6 -I /tmp/qml /tmp/qml/main.qml
        ;;
    welcome)
        new_user welcome
        run welcome welcome GRAB_SIZE=1280x800 GRAB_TEXTS=1 -- selvara-welcome
        ;;
    *) echo "unknown app ${app}" >&2; exit 2 ;;
    esac
done
