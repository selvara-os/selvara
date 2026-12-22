#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the development VM as root (devvm.sh provision pipes it over SSH).
# Turns the Debian cloud image into the Debian trixie desktop system of the
# distribution (without our own packages) with Wayland autologin. Idempotent.
set -euo pipefail

: "${DEVVM_USER:?DEVVM_USER is required}"
: "${DISTRO_ID:?DISTRO_ID is required}"
: "${DEVVM_XKB_LAYOUT:?DEVVM_XKB_LAYOUT is required}"
: "${DEVVM_DESKTOP_PACKAGES:?DEVVM_DESKTOP_PACKAGES is required}"

export DEBIAN_FRONTEND=noninteractive
APT_OPTS=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

log() { printf '[guest] %s\n' "$*" >&2; }

if command -v cloud-init >/dev/null 2>&1 && [[ ! -e /etc/cloud/cloud-init.disabled ]]; then
    log "waiting for cloud-init to finish"
    cloud-init status --wait >/dev/null || true
fi

# unattended-upgrades holds the dpkg lock at random times; the dev VM is
# updated explicitly instead.
if dpkg-query -W -f='${Status}' unattended-upgrades 2>/dev/null | grep -q 'ok installed'; then
    log "removing unattended-upgrades"
    apt-get "${APT_OPTS[@]}" purge unattended-upgrades
fi

log "upgrading the base system"
apt-get update
apt-get "${APT_OPTS[@]}" full-upgrade

# The desktop set comes from the <id>-desktop metapackage (devvm.sh reads
# it) and is installed without recommendations, as on the shipped system.
log "installing the desktop system and development and smoke test helpers"
read -r -a desktop_packages <<< "${DEVVM_DESKTOP_PACKAGES}"
apt-get "${APT_OPTS[@]}" install --no-install-recommends \
    "${desktop_packages[@]}" \
    locales keyboard-configuration \
    gir1.2-atspi-2.0 python3-dbus qdbus-qt6 rsync wl-clipboard

log "configuring locales"
sed -i -E 's/^# *(en_US\.UTF-8 UTF-8)/\1/; s/^# *(it_IT\.UTF-8 UTF-8)/\1/' /etc/locale.gen
locale-gen
update-locale LANG=en_US.UTF-8

log "configuring keyboard layout ${DEVVM_XKB_LAYOUT}"
sed -i -E "s/^XKBLAYOUT=.*/XKBLAYOUT=\"${DEVVM_XKB_LAYOUT}\"/" /etc/default/keyboard
user_home="$(getent passwd "${DEVVM_USER}" | cut -d: -f6)"
install -d -o "${DEVVM_USER}" -g "${DEVVM_USER}" "${user_home}/.config"
cat > "${user_home}/.config/kxkbrc" <<EOF
[Layout]
LayoutList=${DEVVM_XKB_LAYOUT}
Use=true
EOF
chown "${DEVVM_USER}:${DEVVM_USER}" "${user_home}/.config/kxkbrc"

# The dev VM is watched over VNC: no automatic screen locking
# (kscreenlocker 6.3 kscreenlockerrc [Daemon] Autolock, LockOnResume).
cat > "${user_home}/.config/kscreenlockerrc" <<EOF
[Daemon]
Autolock=false
LockOnResume=false
EOF
chown "${DEVVM_USER}:${DEVVM_USER}" "${user_home}/.config/kscreenlockerrc"

log "configuring SDDM autologin into Plasma (Wayland)"
install -d /etc/sddm.conf.d
cat > /etc/sddm.conf.d/10-devvm-autologin.conf <<EOF
[Autologin]
User=${DEVVM_USER}
Session=plasma.desktop
EOF
systemctl enable sddm.service
systemctl set-default graphical.target

# The cloud image logs to the serial port (console=ttyS0), and Plymouth
# falls back to its text view whenever a serial console exists; the dev VM
# shows the real boot splash on its screen (ADR-0164).
cat > /etc/default/grub.d/99-devvm-plymouth.cfg <<'EOF'
GRUB_CMDLINE_LINUX="$GRUB_CMDLINE_LINUX plymouth.ignore-serial-consoles"
EOF
update-grub

# A suspended guest stops answering VNC and SSH; the dev VM never sleeps.
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target

log "handing networking to NetworkManager"
rm -f /etc/netplan/50-cloud-init.yaml
systemctl disable systemd-networkd.service systemd-networkd.socket systemd-networkd-wait-online.service 2>/dev/null || true
systemctl enable NetworkManager.service

log "allowing SSH through the firewall of <id>-base (ADR-0191)"
install -d "/etc/${DISTRO_ID}/firewall.d"
echo "tcp dport 22 accept" > "/etc/${DISTRO_ID}/firewall.d/devvm-ssh.nft"
systemctl reload "${DISTRO_ID}-firewall.service" 2>/dev/null || true

log "disabling cloud-init for later boots"
touch /etc/cloud/cloud-init.disabled

log "provisioning complete"
