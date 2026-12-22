#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Real device nodes for a chroot built without root (ADR-0974).
#
# Usage: chroot-devices.sh mount|umount CHROOT
#
# A user namespace cannot create device nodes, so debootstrap binds the
# container's ones only while it runs and leaves empty regular files behind.
# live-build then installs every package with /dev/null as an ordinary file:
# what one script throws away, the next one copies as an "empty" file
# (install /dev/null FILE). One such file kept every AppArmor profile from
# loading.
set -euo pipefail

action="${1:?mount or umount}"
chroot="${2:?chroot directory}"

for node in null zero full random urandom tty; do
    target="${chroot}/dev/${node}"
    case "${action}" in
        mount)
            [[ -c "${target}" ]] && continue
            rm -f "${target}"
            : > "${target}"
            mount --bind "/dev/${node}" "${target}"
            ;;
        umount)
            if mountpoint -q "${target}"; then
                umount "${target}"
            fi
            ;;
        *)
            echo "usage: chroot-devices.sh mount|umount CHROOT" >&2
            exit 2
            ;;
    esac
done
