#!/usr/bin/env bash
# Runs in the guest as the test user: a system Flatpak, a user Flatpak, a .deb,
# an AppImage and cache data, all made here, so that the Storage page has apps
# to remove. No network.
set -euo pipefail
rm -rf /tmp/fapp /tmp/frepo
runtime="$(flatpak list --runtime --columns=ref | grep '^org.freedesktop.Platform/x86_64/' | head -n 1)"
[[ -n "${runtime}" ]] || { echo "no freedesktop runtime"; exit 1; }
for spec in "org.nighttest.SysApp:Night System App" "org.nighttest.UserApp:Night User App"; do
    id="${spec%%:*}"; name="${spec#*:}"
    rm -rf /tmp/fapp; mkdir -p /tmp/fapp/files/bin /tmp/fapp/export/share/applications
    printf '#!/bin/sh\nexit 0\n' > /tmp/fapp/files/bin/nt; chmod 755 /tmp/fapp/files/bin/nt
    head -c 20000000 /dev/urandom > /tmp/fapp/files/data.bin
    printf '[Application]\nname=%s\nruntime=%s\nsdk=%s\ncommand=nt\n' "${id}" "${runtime}" "${runtime/Platform/Sdk}" > /tmp/fapp/metadata
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=nt\nIcon=%s\n' "${name}" "${id}" > "/tmp/fapp/export/share/applications/${id}.desktop"
    flatpak build-export --no-update-summary /tmp/frepo /tmp/fapp stable
done
flatpak build-update-repo /tmp/frepo
sudo flatpak remote-add --system --no-gpg-verify --if-not-exists nighttest file:///tmp/frepo
sudo flatpak install -y --system --noninteractive --no-deps --no-related nighttest org.nighttest.SysApp
flatpak remote-add --user --no-gpg-verify --if-not-exists nighttest file:///tmp/frepo
flatpak install -y --user --noninteractive --no-deps --no-related nighttest org.nighttest.UserApp
# cache and data
mkdir -p ~/.var/app/org.nighttest.UserApp/cache ~/.var/app/org.nighttest.UserApp/data
head -c 30000000 /dev/urandom > ~/.var/app/org.nighttest.UserApp/cache/blob
head -c 5000000 /dev/urandom > ~/.var/app/org.nighttest.UserApp/data/keep
# a .deb
rm -rf /tmp/ntdeb; mkdir -p /tmp/ntdeb/DEBIAN /tmp/ntdeb/usr/share/applications /tmp/ntdeb/usr/share/nightdeb /tmp/ntdeb/usr/bin
printf 'Package: nightdeb\nVersion: 1.0\nArchitecture: all\nMaintainer: test <t@example.invalid>\nInstalled-Size: 15000\nDescription: Night test app\n' > /tmp/ntdeb/DEBIAN/control
printf '[Desktop Entry]\nType=Application\nName=Night Deb App\nExec=nightdeb\nIcon=utilities-terminal\nCategories=Utility;\n' > /tmp/ntdeb/usr/share/applications/nightdeb.desktop
printf '#!/bin/sh\nexit 0\n' > /tmp/ntdeb/usr/bin/nightdeb; chmod 755 /tmp/ntdeb/usr/bin/nightdeb
head -c 15000000 /dev/urandom > /tmp/ntdeb/usr/share/nightdeb/data.bin
dpkg-deb --build /tmp/ntdeb /tmp/nightdeb.deb >/dev/null
sudo dpkg -i /tmp/nightdeb.deb
# an AppImage and its menu entry
mkdir -p ~/Applications ~/.local/share/applications
head -c 8000000 /dev/urandom > ~/Applications/NightImage.AppImage; chmod 755 ~/Applications/NightImage.AppImage
printf '[Desktop Entry]\nType=Application\nName=Night Image\nExec=%s/Applications/NightImage.AppImage\nIcon=utilities-terminal\n' "${HOME}" > ~/.local/share/applications/nightimage.desktop
mkdir -p ~/.cache/NightImage ~/.cache/nightimage; head -c 10000000 /dev/urandom > ~/.cache/NightImage/blob; head -c 1000000 /dev/urandom > ~/.cache/nightimage/blob
update-desktop-database ~/.local/share/applications 2>/dev/null || true
kbuildsycoca6 >/dev/null 2>&1 || true
echo fixtures done
