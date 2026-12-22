#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container for restore-screen.sh.
set -euo pipefail
id="$1"
apt-get update >/dev/null
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    plymouth plymouth-label plymouth-x11 xvfb x11-apps imagemagick >/dev/null
for deb in /src/out/packages/distro-artwork/"${id}"-artwork_*.deb; do
    dpkg-deb -x "${deb}" /
done
# The theme's script of this checkout, branded, over the installed one.
sed "s/@DISTRO_ID@/${id}/g" "/src/packages/distro-artwork/plymouth/@DISTRO_ID@.script" > "/usr/share/plymouth/themes/${id}/${id}.script"
mkdir -p /usr/share/fonts/truetype/geist
cp /src/packages/distro-fonts/fonts/*.ttf /usr/share/fonts/truetype/geist/
fc-cache >/dev/null
plymouth-set-default-theme "${id}"
out=/src/out/test/plymouth
mkdir -p /run/plymouth

run() {
    local tag="$1" text="$2"
    Xvfb :5 -screen 0 1920x1080x24 >/dev/null 2>&1 &
    local xvfb=$!
    sleep 1
    DISPLAY=:5 plymouthd --no-daemon --mode=shutdown --pid-file=/run/plymouth/pid >/dev/null 2>&1 &
    local daemon=$!
    sleep 1
    plymouth show-splash
    sleep 2
    plymouth display-message --text="${id}-restore:${text}"
    sleep 3
    xwd -root -display :5 -silent | convert xwd:- -resize 1280x720 "${out}/restore-${tag}.png"
    plymouth quit || true
    kill "${daemon}" 2>/dev/null || true
    kill "${xvfb}" 2>/dev/null || true
    wait 2>/dev/null || true
}

run en "The system is going back to how it was on 2026-12-11 23:51. Don't turn off your computer."
run it "Il sistema torna a come era il 2026-12-11 23:51. Non spegnere il computer."
ls "${out}"
