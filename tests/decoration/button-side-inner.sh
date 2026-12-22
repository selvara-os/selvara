#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Inside a throw-away overlay of the system image (button-side.sh): sets
# the side of the window buttons to the right and back to the left with
# Appearance, and records for each side what KWin, GTK and the decoration
# get. /results/<side>/ receives kwinrc.txt, gtk3.txt, gtk4.txt,
# gsettings.txt and the decoration's title bar drawn from that kwinrc
# (cells.txt, the buttons' places).
set -euo pipefail

if [[ -z "${OLD:-}" ]]; then
    dpkg -i /packages/*.deb > /dev/null
fi

export HOME=/tmp/home
export XDG_CONFIG_HOME="${HOME}/.config"
export QT_QPA_PLATFORM=offscreen
install -d "${XDG_CONFIG_HOME}" /tmp/fakebin
# A gsettings that only records what it is asked to set.
cat > /tmp/fakebin/gsettings <<'EOF'
#!/bin/sh
echo "$*" >> /tmp/gsettings.log
EOF
chmod +x /tmp/fakebin/gsettings
export PATH="/tmp/fakebin:${PATH}"

for side in right left; do
    : > /tmp/gsettings.log
    qml6 /tests/set-side.qml -- "${side}" > "/tmp/qml-${side}.log" 2>&1 || true
    out="/results/${side}"
    install -d "${out}"
    {
        echo "ButtonsOnLeft=$(kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnLeft)"
        echo "ButtonsOnRight=$(kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnRight)"
    } > "${out}/kwinrc.txt"
    for version in 3 4; do
        grep -s '^gtk-decoration-layout=' "${XDG_CONFIG_HOME}/gtk-${version}.0/settings.ini" > "${out}/gtk${version}.txt" || true
    done
    cp /tmp/gsettings.log "${out}/gsettings.txt"
    cp "/tmp/qml-${side}.log" "${out}/qml.log"
    # The decoration with the buttons this kwinrc names.
    XDG_DATA_DIRS=/decoration/data RENDER_KWINRC="${XDG_CONFIG_HOME}/kwinrc" \
        /decoration/bin/render-decoration "/decoration/bin/org.kde.kdecoration3/org.${DISTRO_ID}.decoration.so" "${out}" \
        > "${out}/render.log" 2>&1 || true
done
