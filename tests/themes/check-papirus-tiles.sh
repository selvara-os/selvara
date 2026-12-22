#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Our apps' icons keep their dark tile with Papirus chosen in the dark theme
# (ADR-0457).
#
# Usage: check-papirus-tiles.sh [ICONS_DIR [DESIGN_DIR [WELCOME_DIR]]]
#
# Draws the icons the way the icons package does at build time (app-icons.py),
# puts the themes it makes in a throw-away overlay of an installed system
# image, GPU_ROOTFS (default out/gpu-session/rootfs, read only here), reads
# which icon theme Appearance and the Welcome app select for Papirus in the
# dark theme and in the light one, and asks Qt for the icon of each of our
# apps in them: a dark tile in the dark theme, a light one in the light.
# ICONS_DIR, DESIGN_DIR and WELCOME_DIR are the sources to check (default
# packages/distro-icons/debian, packages/distro-design/src and
# packages/distro-welcome/src of this checkout; older ones show the test
# failing). No virtual machine, no network.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ICONS="$(cd "${1:-${REPO_ROOT}/packages/distro-icons/debian}" && pwd)"
DESIGN="$(cd "${2:-${REPO_ROOT}/packages/distro-design/src}" && pwd)"
WELCOME="$(cd "${3:-${REPO_ROOT}/packages/distro-welcome/src}" && pwd)"
ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"

podman run --rm --interactive --security-opt label=disable --network none \
    --volume "${ICONS}:/icons:ro" --volume "${DESIGN}:/design:ro" --volume "${WELCOME}:/welcome:ro" \
    --env "DISTRO_ID=${DISTRO_ID}" --env "DISTRO_NAME=${DISTRO_NAME}" --env LC_ALL=C.UTF-8 \
    --rootfs "${ROOTFS}:O" bash -s <<'INNER'
set -u
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

sed "s/@DISTRO_ID@/${DISTRO_ID}/g; s/@DISTRO_NAME@/${DISTRO_NAME}/g" /icons/app-icons.py > /tmp/app-icons.py
python3 /tmp/app-icons.py /tmp/themes
for theme in /tmp/themes/*/; do
    name=$(basename "${theme}")
    [[ "${name}" == hicolor ]] && continue
    [[ -f "${theme}/index.theme" ]] && cp -r "${theme}" /usr/share/icons/
done
cp /tmp/themes/hicolor/scalable/apps/*.svg /usr/share/icons/hicolor/scalable/apps/

# The theme each place selects for Papirus.
theme_of() {  # file, dark|light
    sed "s/@DISTRO_ID@/${DISTRO_ID}/g; s/@DISTRO_NAME@/${DISTRO_NAME}/g" "$1" |
        grep -E 'u"Papirus[A-Za-z-]*"_s' | grep -E 'dark \?|theme = dark' |
        sed -E 's/.*dark \? u"([^"]*)"_s : u"([^"]*)"_s.*/\1 \2/' | head -1
}
appearance=$(theme_of /design/appearance.cpp)
welcome=$(theme_of /welcome/welcomebackend.cpp)
read -r dark_theme light_theme <<< "${appearance}"
echo "Appearance selects ${dark_theme} (dark) and ${light_theme} (light) for Papirus"
if [[ "${appearance}" != "${welcome}" ]]; then fail "the Welcome app selects \"${welcome}\", Appearance \"${appearance}\""; fi

cat > /tmp/tile.cpp <<'CPP'
#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <cstdio>
// The luminance of the tile of an icon, beside its symbol, as 0 to 100.
int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    QIcon::setThemeSearchPaths({QStringLiteral("/usr/share/icons")});
    QIcon::setThemeName(QString::fromLocal8Bit(argv[1]));
    const QImage image = QIcon::fromTheme(QString::fromLocal8Bit(argv[2])).pixmap(128, 128).toImage();
    if (image.isNull()) {
        std::puts("-1");
        return 0;
    }
    const QColor c = image.pixelColor(20, 64);
    std::printf("%d\n", int(100 * (0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF())));
    return 0;
}
CPP
g++ -O1 -std=c++20 -fPIC -o /tmp/tile /tmp/tile.cpp $(pkg-config --cflags --libs Qt6Gui) 2>&1 | head -5
export QT_QPA_PLATFORM=offscreen

for icon in "${DISTRO_ID}-store" "${DISTRO_ID}-settings" "${DISTRO_ID}-preview" "${DISTRO_ID}-text-editor" system-file-manager Alacritty; do
    dark=$(/tmp/tile "${dark_theme}" "${icon}" 2>/dev/null)
    light=$(/tmp/tile "${light_theme}" "${icon}" 2>/dev/null)
    stock=$(/tmp/tile Papirus-Dark "${icon}" 2>/dev/null)
    printf '%-24s dark theme %3s (stock Papirus-Dark %3s), light theme %3s\n' "${icon}" "${dark}" "${stock}" "${light}"
    # Alacritty and the file manager have Papirus icons of their own: the
    # light theme keeps those; only our own apps are ours in both.
    if [[ "${dark}" -lt 0 || "${dark}" -gt 35 ]]; then fail "${icon}: tile in the dark theme is not dark (${dark})"; fi
    if [[ "${icon}" == "${DISTRO_ID}"-* ]] && { [[ "${light}" -lt 75 ]]; }; then fail "${icon}: tile in the light theme is not light (${light})"; fi
done
exit $((failures > 0))
INNER
