#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away image.
set -euo pipefail

# shellcheck disable=SC2046
g++ -O2 -shared -fPIC -std=c++20 -o /tmp/grab-windows.so /gpu/grab-windows.cpp \
    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)

for dir in distro-design distro-artwork distro-icons distro-fonts distro-settings distro-features; do
    debs=()
    for deb in "/packages/${dir}"/*.deb; do
        [[ -e "${deb}" && "${deb}" != *dbgsym* ]] && debs+=("${deb}")
    done
    if (( ${#debs[@]} > 0 )); then
        dpkg -i --force-depends --force-confnew "${debs[@]}" >/dev/null 2>&1 || true
    fi
done

# The helper as it will be installed (the base package is not in the image),
# and a stand-in for pkexec.
mkdir -p "/usr/libexec/${DISTRO_ID}"
cp /fake/battery-care "/usr/libexec/${DISTRO_ID}/battery-care"
chmod +x "/usr/libexec/${DISTRO_ID}/battery-care"
command -v pkexec >/dev/null || { printf '#!/bin/sh\nexec "$@"\n' > /usr/bin/pkexec; chmod +x /usr/bin/pkexec; }

# A stand-in for UPower, on the session bus: DBUS_SYSTEM_BUS_ADDRESS points
# there, and Qt's systemBus() follows it.
cat > /tmp/fake-upower.py <<'PY'
import sys
import dbus, dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib
DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
name = dbus.service.BusName("org.freedesktop.UPower", bus)
path = "/org/freedesktop/UPower/devices/battery_BAT0"
class Root(dbus.service.Object):
    @dbus.service.method("org.freedesktop.UPower", out_signature="ao")
    def EnumerateDevices(self):
        return [dbus.ObjectPath(path)]
class Device(dbus.service.Object):
    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return {"Type": dbus.UInt32(2), "PowerSupply": True, "IsPresent": True,
                "Capacity": dbus.Double(82.0), "EnergyFull": dbus.Double(41.0),
                "EnergyFullDesign": dbus.Double(50.0), "ChargeCycles": dbus.Int32(213)}
Root(bus, "/org/freedesktop/UPower")
Device(bus, path)
GLib.MainLoop().run()
PY

# Stand-ins for journalctl and systemctl: some apps closed today, some are open.
mkdir -p /tmp/bin
cat > /tmp/bin/journalctl <<'SH'
#!/bin/sh
s=1000000000
printf '{"USER_UNIT":"app-thunderbird-11111111111111111111111111111111.scope","CPU_USAGE_NSEC":"%s"}\n' $((900 * s))
printf '{"USER_UNIT":"app-org.kde.kate-22222222222222222222222222222222.scope","CPU_USAGE_NSEC":"%s"}\n' $((300 * s))
printf '{"USER_UNIT":"app-vlc-33333333333333333333333333333333.scope","CPU_USAGE_NSEC":"%s"}\n' $((420 * s))
SH
cat > /tmp/bin/systemctl <<'SH'
#!/bin/sh
now=$(cut -d. -f1 /proc/uptime)
printf 'Id=app-org.kde.dolphin-44444444444444444444444444444444.scope\nCPUUsageNSEC=%s\nActiveEnterTimestampMonotonic=%s\n\n' 120000000000 $(( (now - 600) * 1000000 ))
printf 'Id=app-Alacritty-55555555555555555555555555555555.scope\nCPUUsageNSEC=%s\nActiveEnterTimestampMonotonic=%s\n' 60000000000 $(( (now - 900) * 1000000 ))
SH
chmod +x /tmp/bin/*

export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORMTHEME=kde
export KDE_FULL_SESSION=true XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6
export QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls" XDG_MENU_PREFIX=plasma-

new_user() {
    export HOME="/tmp/home-$1" XDG_CONFIG_HOME="/tmp/home-$1/.config" XDG_DATA_HOME="/tmp/home-$1/.local/share" XDG_RUNTIME_DIR=/tmp/xdg
    rm -rf "${HOME}"
    mkdir -p "${XDG_CONFIG_HOME}" "${XDG_DATA_HOME}" "${XDG_RUNTIME_DIR}"
    chmod 700 "${XDG_RUNTIME_DIR}"
    cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
    # The application database, so the apps in the list have names and icons.
    XDG_MENU_PREFIX=plasma- kbuildsycoca6 >/dev/null 2>&1 || true
    if [[ "${THEME}" == dark ]]; then
        printf '[Icons]\nTheme=WhiteSur-dark\n' >> "${XDG_CONFIG_HOME}/kdeglobals"
    else
        printf '[Icons]\nTheme=WhiteSur\n' >> "${XDG_CONFIG_HOME}/kdeglobals"
    fi
}

log="/shots/log-${THEME}-${LANGCODE}.txt"
: > "${log}"

# run SCENARIO PREFIX COMPUTER SIZE -- command: the computer's fake /sys for
# the helper, UPower and the stand-ins on the session bus.
run() {
    local scenario="$1" prefix="$2" computer="$3" size="$4"
    shift 5
    local upower=1
    [[ "${computer}" == desktop ]] && upower=0
    BATTERY_CARE_ROOT="/fake/${computer}" BATTERY_CARE_WAIT=0 UPOWER="${upower}" PATH="/tmp/bin:${PATH}" \
        LD_PRELOAD=/tmp/grab-windows.so GRAB_WINDOWS="/shots/${prefix}-${THEME}-${LANGCODE}-" GRAB_SIZE="${size}" \
        GRAB_DELAY_MS=5000 GRAB_QUIT=1 GRAB_TRUNCATED=1 timeout 90 dbus-run-session -- bash -c '
            if [[ "${UPOWER}" == 1 ]]; then
                DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS}" python3 /tmp/fake-upower.py &
                sleep 1
            fi
            export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS}"
            exec "$@"' bash "$@" 2>&1 \
        | grep -E 'grab-windows|QML|qml:|TypeError|ReferenceError|Binding loop|Could not|Cannot' | sed "s/^/${scenario}: /" >> "${log}" || true
}

# The laptop that allows the limit, nothing chosen yet, and with 80 % chosen.
rm -rf /fake/laptop/var/lib/*
new_user laptop
run supported supported laptop 1100x1000 -- "${DISTRO_ID}-settings" "kcm_${DISTRO_ID}_battery"
BATTERY_CARE_ROOT=/fake/laptop /usr/libexec/${DISTRO_ID}/battery-care set 80 >/dev/null
run limit80 limit80 laptop 1100x1000 -- "${DISTRO_ID}-settings" "kcm_${DISTRO_ID}_battery"
rm -rf /fake/laptop/var/lib/*
# A driver that only knows 80 % and full.
mkdir -p /fake/laptop/sys/module/lg_laptop
rm -rf /fake/laptop/sys/module/thinkpad_acpi
run fixed fixed laptop 1100x1000 -- "${DISTRO_ID}-settings" "kcm_${DISTRO_ID}_battery"
mkdir -p /fake/laptop/sys/module/thinkpad_acpi
rm -rf /fake/laptop/sys/module/lg_laptop
new_user locked
run unsupported unsupported locked 1100x1000 -- "${DISTRO_ID}-settings" "kcm_${DISTRO_ID}_battery"
new_user desktop
run desktop desktop desktop 1100x700 -- "${DISTRO_ID}-settings" "kcm_${DISTRO_ID}_battery"
