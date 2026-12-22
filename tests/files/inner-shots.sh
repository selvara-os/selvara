#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away image.
set -euo pipefail

dpkg -i --force-depends --force-confnew /debs/"${DISTRO_ID}"-files_*_amd64.deb >/dev/null 2>&1
# The grabber of this checkout, not the one the image was built with.
# shellcheck disable=SC2046 # pkg-config prints several flags
g++ -O2 -Wall -shared -fPIC -std=c++20 -o /usr/local/lib/grab-windows.so /gpu/grab-windows.cpp \
    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)
# The text file icon of this checkout, not the one the image has: the
# drawing is a string of the icon generator.
python3 - <<'PY'
import re
from pathlib import Path
source = Path("/app-icons.py").read_text(encoding="utf-8")
drawing = re.search(r'TEXT_FILE = """(.*?)"""', source, re.S).group(1)
for folder in ("scalable", "16", "22"):
    path = Path("/usr/share/icons/WhiteSur/mimes") / folder / "text-x-generic.svg"
    path.unlink(missing_ok=True)
    path.write_text(drawing, encoding="utf-8")
PY
export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_RUNTIME_DIR=/tmp/xdg XDG_DATA_HOME=/tmp/home/.local/share
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
cp -r /fixture/. "${HOME}/"
chmod -R u+w "${HOME}"
if [[ "${PLACES}" == old ]]; then
    mkdir -p "${XDG_DATA_HOME}"
    cat > "${XDG_DATA_HOME}/user-places.xbel" <<XBEL
<?xml version="1.0" encoding="UTF-8"?>
<xbel xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks" xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info" xmlns:kdepriv="http://www.kde.org/kdepriv">
 <info><metadata owner="http://www.kde.org"><kde_places_version>4</kde_places_version></metadata></info>
 <bookmark href="file://${HOME}">
  <title>Home</title>
  <info><metadata owner="http://freedesktop.org"><bookmark:icon name="user-home"/></metadata>
  <metadata owner="http://www.kde.org"><ID>1700000000/0</ID><isSystemItem>true</isSystemItem></metadata></info>
 </bookmark>
 <bookmark href="file://${HOME}/Documents/Projects">
  <title>My projects</title>
  <info><metadata owner="http://freedesktop.org"><bookmark:icon name="folder"/></metadata>
  <metadata owner="http://www.kde.org"><ID>1700000000/1</ID></metadata></info>
 </bookmark>
 <bookmark href="trash:/">
  <title>Trash</title>
  <info><metadata owner="http://freedesktop.org"><bookmark:icon name="user-trash"/></metadata>
  <metadata owner="http://www.kde.org"><ID>1700000000/2</ID><isSystemItem>true</isSystemItem></metadata></info>
 </bookmark>
</xbel>
XBEL
fi
cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
if [[ "${THEME}" == light ]]; then
    kvantum="SelvaraOS"
    icons=WhiteSur
else
    kvantum="SelvaraOS-dark"
    icons=WhiteSur-dark
fi
printf '[General]\ntheme=%s\n' "${kvantum}" > /tmp/kvantum.kvconfig
mkdir -p "${XDG_CONFIG_HOME}/Kvantum"
cp /tmp/kvantum.kvconfig "${XDG_CONFIG_HOME}/Kvantum/kvantum.kvconfig"
printf '\n[Icons]\nTheme=%s\n[KDE]\nwidgetStyle=kvantum\n' "${icons}" >> "${XDG_CONFIG_HOME}/kdeglobals"
printf '{"screens":[{"width":1100,"height":700}]}\n' > /tmp/offscreen.json
mkdir -p /tmp/out
chown -R 1000:1000 /tmp/home /tmp/xdg /tmp/out
export QT_QPA_PLATFORMTHEME=kde KDE_SESSION_VERSION=6 XDG_CURRENT_DESKTOP=KDE
export QT_QPA_PLATFORM=offscreen:configfile=/tmp/offscreen.json QT_FORCE_STDERR_LOGGING=1 QT_STYLE_OVERRIDE=kvantum
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
case "${FOLDER}" in .) path="${HOME}" ;; *) path="${HOME}/${FOLDER}" ;; esac
env LD_PRELOAD=/usr/local/lib/grab-windows.so GRAB_WINDOWS="/tmp/out/${NAME}-${THEME}-" GRAB_DELAY_MS=9000 \
    GRAB_SIZE="${WINDOW}" GRAB_HOLD="${HOLD}" GRAB_QUIT=1 GRAB_TITLES=1 GRAB_KEYS="${KEYS}" GRAB_KEYS_TARGET=KItemListContainerViewport GRAB_DUMP="${DUMP:-QToolButton,KSqueezedTextLabel,KDEPrivate::KUrlNavigatorDropDownButton,KDEPrivate::KUrlNavigatorButton,QSlider}" \
    setpriv --reuid=1000 --regid=1000 --clear-groups timeout 90 dbus-run-session -- dolphin --new-window "${path}" 2>&1 \
    | grep -E 'grab-windows' || true
if [[ -f "${XDG_DATA_HOME}/user-places.xbel" ]]; then
    # The sidebar as it was saved, in order.
    echo "places: $(grep -o '<title>[^<]*</title>' "${XDG_DATA_HOME}/user-places.xbel" | sed 's/<[^>]*>//g' | paste -sd, -)"
fi
cp "/tmp/out/${NAME}-${THEME}-0.png" "/shots/${NAME}-${THEME}.png" 2>/dev/null || echo "no picture was saved"
