#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container for update-screen.sh.
set -euo pipefail
id="$1"
apt-get update >/dev/null
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    plymouth plymouth-label plymouth-x11 xvfb x11-apps imagemagick gettext-base locales >/dev/null
sed -i 's/^# *\(it_IT.UTF-8\)/\1/' /etc/locale.gen && locale-gen >/dev/null
for deb in /src/out/packages/distro-artwork/"${id}"-artwork_*.deb /src/out/packages/distro-base/"${id}"-base_*.deb; do
    dpkg-deb -x "${deb}" /
done
# Geist, as the fonts package installs it.
mkdir -p /usr/share/fonts/truetype/geist
cp /src/packages/distro-fonts/fonts/*.ttf /usr/share/fonts/truetype/geist/
fc-cache >/dev/null
plymouth-set-default-theme "${id}"
out=/src/out/test/plymouth
mkdir -p /run/plymouth

shot() {
    xwd -root -display :5 -silent | convert xwd:- -resize 1280x720 "${out}/$1.png"
}

# The helper's texts, translated the way the helper does it.
messages() {
    local lang="$1" many
    unset LC_ALL LC_MESSAGES LANGUAGE
    export LANG="${lang}" TEXTDOMAIN="${id}-update" TEXTDOMAINDIR=/usr/share/locale
    many="$(gettext "Installing update. About %1 minutes remaining.")"
    plymouth display-message --text="${id}-update:start:$(gettext "Installing update.")"
    plymouth display-message --text="${id}-update:one:$(gettext "Installing update. About 1 minute remaining.")"
    plymouth display-message --text="${id}-update:many-before:${many%%%1*}"
    plymouth display-message --text="${id}-update:many-after:${many#*%1}"
    plymouth display-message --text="${id}-update:note:$(gettext "Don't turn off your computer.")"
}

run() {
    local lang="$1" tag="$2"
    Xvfb :5 -screen 0 1920x1080x24 >/dev/null 2>&1 &
    local xvfb=$!
    sleep 1
    DISPLAY=:5 plymouthd --no-daemon --mode=boot --pid-file=/run/plymouth/pid >/dev/null 2>&1 &
    local daemon=$!
    sleep 1
    plymouth show-splash
    plymouth change-mode --updates
    messages "${lang}"
    sleep 1
    shot "${tag}-start"
    for percent in 5 10 20 30 40; do
        plymouth system-update --progress="${percent}"
        sleep 4
    done
    # The estimate needs 15 s of progress and refreshes every 5 s.
    sleep 6
    shot "${tag}-progress"
    if [[ "${tag}" == en ]]; then
        plymouth display-message --text="${id}-update:failed:$(gettext "The update couldn't be installed. Your computer wasn't changed. We'll try again later.")"
        sleep 1
        shot "${tag}-failed"
    fi
    plymouth quit || true
    kill "${daemon}" 2>/dev/null || true
    kill "${xvfb}" 2>/dev/null || true
    wait 2>/dev/null || true
}

run C.UTF-8 en
run it_IT.UTF-8 it
ls "${out}"
