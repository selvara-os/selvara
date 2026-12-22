# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# Rings (ADR-0464, ADR-0465): the shared logic of the system's rings, sourced
# by /usr/libexec/@DISTRO_ID@/rings and by offline-update (ADR-0380).
#
# A ring is a read-only Btrfs snapshot of the system subvolume (@) in the
# snapshot subvolume (@snapshots, mounted at /.snapshots), named
# ring-YYYYmmdd-HHMMSS; the update snapshots of ADR-0380 (update-...) are
# rings too. Beside each ring, <name>.ring holds what is known about it
# (key=value lines). Everything here works on the top level of the file
# system (subvolid=5), mounted by the caller with rings_mount_top, so it
# works the same from the installed system and from a ring started from
# the boot menu. The home folders (@home), logs (@log), caches (@cache)
# and the swap file (@swap) are never touched.

# shellcheck disable=SC2034  # the callers read these
RINGS_SNAPSHOTS=/.snapshots
RINGS_NAME_RE='^(ring|update)-[0-9]{8}-[0-9]{6}$'
RINGS_STATE_DIR=/var/lib/@DISTRO_ID@
# Where the boot hook leaves the ring a computer was started from: the
# read-only ring (lower), the memory layer and the ring's own fstab.
RINGS_BOOT_DIR=/run/@DISTRO_ID@-ring
# The ring offline-update made for the update it is installing, so the apt
# hook does not make a second one.
RINGS_TAKEN_FILE=/run/@DISTRO_ID@/rings/taken
# GRUB's platform folders: their modules must match the boot code in the
# disk's boot area or on the EFI partition, which going back does not
# change.
RINGS_GRUB_PLATFORMS="i386-pc x86_64-efi i386-efi arm64-efi"

rings_log() {
    printf 'rings: %s\n' "$*" >&2
}

rings_valid_name() {
    [[ "$1" =~ ${RINGS_NAME_RE} ]]
}

# The ring the running system was started from (the boot menu's entries),
# empty otherwise.
rings_booted() {
    local word
    for word in $(cat /proc/cmdline 2>/dev/null); do
        case "${word}" in
            @DISTRO_ID@.ring=*)
                word="${word#@DISTRO_ID@.ring=}"
                rings_valid_name "${word}" && printf '%s\n' "${word}"
                return 0
                ;;
        esac
    done
    return 0
}

# rings_layout: whether this system has the layout rings need, and where
# things are. Sets RINGS_DEVICE, RINGS_UUID, RINGS_ROOT_SV (the system's
# subvolume, "@"), RINGS_SNAP_SV ("@snapshots") and RINGS_REASON when it
# returns 1 ("live", "chroot", "layout").
rings_layout() {
    local options sv="" root_uuid fstab
    RINGS_REASON=""
    if grep -qw 'boot=live' /proc/cmdline 2>/dev/null; then
        RINGS_REASON=live
        return 1
    fi
    if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --quiet --chroot; then
        RINGS_REASON=chroot
        return 1
    fi
    RINGS_REASON=layout
    command -v btrfs >/dev/null 2>&1 || return 1
    [[ "$(findmnt -nvo FSTYPE --mountpoint "${RINGS_SNAPSHOTS}" 2>/dev/null)" == btrfs ]] || return 1
    RINGS_DEVICE="$(findmnt -nvo SOURCE --mountpoint "${RINGS_SNAPSHOTS}")"
    RINGS_UUID="$(findmnt -nvo UUID --mountpoint "${RINGS_SNAPSHOTS}")"
    RINGS_SNAP_SV="$(findmnt -nvo FSROOT --mountpoint "${RINGS_SNAPSHOTS}")"
    RINGS_SNAP_SV="${RINGS_SNAP_SV#/}"
    # The system's subvolume is the one fstab mounts at /. When the computer
    # was started from a ring, the root is the ring's overlay and its fstab
    # has no root line; the boot hook kept the ring's own fstab.
    fstab=/etc/fstab
    if [[ -n "$(rings_booted)" && -r "${RINGS_BOOT_DIR}/fstab" ]]; then
        fstab="${RINGS_BOOT_DIR}/fstab"
    fi
    options="$(findmnt --tab-file "${fstab}" -nvo OPTIONS --mountpoint / 2>/dev/null | head -n 1)"
    sv="$(printf '%s\n' "${options}" | tr ',' '\n' | sed -n 's/^subvol=//p' | head -n 1)"
    if [[ -z "${sv}" && "$(findmnt -nvo FSTYPE --mountpoint /)" == btrfs ]]; then
        sv="$(findmnt -nvo FSROOT --mountpoint /)"
    fi
    sv="${sv#/}"
    RINGS_ROOT_SV="${sv}"
    [[ -n "${RINGS_DEVICE}" && -n "${RINGS_UUID}" && -n "${RINGS_SNAP_SV}" ]] || return 1
    [[ "${RINGS_ROOT_SV}" =~ ^[A-Za-z0-9@._-]+$ && "${RINGS_SNAP_SV}" =~ ^[A-Za-z0-9@._-]+$ ]] || return 1
    [[ "${RINGS_ROOT_SV}" != "${RINGS_SNAP_SV}" ]] || return 1
    # The same file system as the system.
    if [[ -z "$(rings_booted)" ]]; then
        root_uuid="$(findmnt -nvo UUID --mountpoint /)"
        [[ "${root_uuid}" == "${RINGS_UUID}" ]] || return 1
    fi
    RINGS_REASON=""
    return 0
}

# rings_mount_top: the top level of the file system at RINGS_TOP. Callers
# run in a private mount namespace (unshare), so nobody else sees it.
rings_mount_top() {
    RINGS_TOP="$(mktemp -d /run/@DISTRO_ID@-rings-top.XXXXXX)" || return 1
    if ! mount -o subvolid=5,nodev,nosuid "${RINGS_DEVICE}" "${RINGS_TOP}"; then
        rmdir "${RINGS_TOP}"
        RINGS_TOP=""
        return 1
    fi
}

rings_umount_top() {
    [[ -n "${RINGS_TOP:-}" ]] || return 0
    umount "${RINGS_TOP}" 2>/dev/null || umount -l "${RINGS_TOP}" 2>/dev/null || true
    rmdir "${RINGS_TOP}" 2>/dev/null || true
    RINGS_TOP=""
}

# rings_meta_write DIR NAME KIND NOTE FROM TIME
rings_meta_write() {
    local dir="$1" name="$2" kind="$3" note="$4" from="$5" time="$6"
    # One line, no control characters, at most 200 characters.
    note="$(printf '%s' "${note}" | tr -d '\000-\037\177')"
    note="${note:0:200}"
    printf 'kind=%s\ntime=%s\nnote=%s\nfrom=%s\n' "${kind}" "${time}" "${note}" "${from}" > "${dir}/${name}.ring.new"
    chmod 0600 "${dir}/${name}.ring.new"
    mv "${dir}/${name}.ring.new" "${dir}/${name}.ring"
}

# rings_take TOP KIND NOTE FROM: a read-only snapshot of the system as it
# is now; prints its name.
rings_take() {
    local top="$1" kind="$2" note="$3" from="$4" time name dir
    dir="${top}/${RINGS_SNAP_SV}"
    time="$(date +%s)"
    name="ring-$(date -d "@${time}" +%Y%m%d-%H%M%S)"
    while [[ -e "${dir}/${name}" ]]; do
        time=$((time + 1))
        name="ring-$(date -d "@${time}" +%Y%m%d-%H%M%S)"
    done
    btrfs subvolume snapshot -r "${top}/${RINGS_ROOT_SV}" "${dir}/${name}" >/dev/null || return 1
    if ! rings_meta_write "${dir}" "${name}" "${kind}" "${note}" "${from}" "${time}"; then
        rings_log "the ring ${name} was made, but what it is could not be written"
    fi
    printf '%s\n' "${name}"
}

# rings_replace_root TOP NAME: the system subvolume becomes a writable copy
# of the ring NAME. The running system's subvolume is renamed (a mounted
# subvolume can be renamed; its mount follows it) to RINGS_REPLACED, which
# the cleanup unit deletes at the next start. Nothing has changed when it
# returns 1.
rings_replace_root() {
    local top="$1" name="$2" root ring replaced path rel dest kept platform
    root="${top}/${RINGS_ROOT_SV}"
    ring="${top}/${RINGS_SNAP_SV}/${name}"
    RINGS_REPLACED=""
    [[ -d "${ring}" && -d "${root}" ]] || return 1
    replaced="${RINGS_ROOT_SV}-replaced-$(date +%Y%m%d-%H%M%S)"
    [[ ! -e "${top}/${replaced}" ]] || return 1
    mv "${top}/${RINGS_ROOT_SV}" "${top}/${replaced}" || return 1
    if ! btrfs subvolume snapshot "${ring}" "${root}" >/dev/null; then
        # Leave the system as it is rather than without a root.
        mv "${top}/${replaced}" "${top}/${RINGS_ROOT_SV}" || true
        return 1
    fi
    RINGS_REPLACED="${replaced}"

    # Subvolumes inside the old system (containers, machines) move into
    # the new one at the same place, so their data is never deleted with
    # the replaced system. Where the place is taken, they are kept at the
    # top level instead.
    while IFS= read -r path; do
        [[ "${path}" == "${replaced}/"* ]] || continue
        rel="${path#"${replaced}"/}"
        dest="${root}/${rel}"
        if [[ -d "${dest}" ]]; then
            rmdir "${dest}" 2>/dev/null || true
        fi
        if [[ ! -e "${dest}" ]] && mkdir -p "$(dirname "${dest}")" && mv "${top}/${path}" "${dest}"; then
            rings_log "kept the subvolume /${rel} in the system"
        else
            kept="${RINGS_ROOT_SV}-kept-$(printf '%s' "${rel}" | tr '/' '-')-$(date +%Y%m%d-%H%M%S)"
            if mv "${top}/${path}" "${top}/${kept}"; then
                rings_log "kept the subvolume /${rel} at the top level as ${kept}"
            else
                rings_log "could not move the subvolume /${rel}; the replaced system is not deleted"
                RINGS_REPLACED=""
            fi
        fi
    done < <(btrfs subvolume list -o "${top}/${replaced}" 2>/dev/null | sed -n 's/^.* path //p')

    for platform in ${RINGS_GRUB_PLATFORMS}; do
        [[ -d "${top}/${replaced}/boot/grub/${platform}" ]] || continue
        rm -rf "${root}/boot/grub/${platform}.rings-new"
        if cp -a "${top}/${replaced}/boot/grub/${platform}" "${root}/boot/grub/${platform}.rings-new"; then
            rm -rf "${root}/boot/grub/${platform}"
            mv "${root}/boot/grub/${platform}.rings-new" "${root}/boot/grub/${platform}"
        else
            rings_log "could not keep the boot menu's ${platform} modules"
        fi
    done

    # A copy taken while an update waited for the restart (or during it)
    # would install that update again at the next start.
    if [[ -L "${root}/system-update" ]]; then
        rm -f "${root}/system-update"
    fi
    rm -f "${root}/var/lib/PackageKit/prepared-update" "${root}/var/lib/PackageKit/offline-update-action"

    if [[ -n "${RINGS_REPLACED}" ]]; then
        install -d -m 0755 "${root}${RINGS_STATE_DIR}"
        printf '/%s\n' "${RINGS_REPLACED}" > "${root}${RINGS_STATE_DIR}/rollback-cleanup"
    fi
    return 0
}
