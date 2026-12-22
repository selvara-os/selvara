#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the live ISO of one architecture with live-build (ADR-0141).
#
# Usage: build/scripts/build-iso.sh amd64|arm64   (or make iso ARCH=...)
#
# live-build needs mounts and chroots: the build container runs privileged,
# on rootless podman as your user (ADR-0183) or on the rootful engine when
# run with sudo. Build the packages first ('make repo'); they are taken from
# out/packages/.
# Output: out/iso/<id>-<version>-<arch>.iso, its .sha256, and the log in
# out/logs/iso-<arch>.log.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
take_build_lock

ARCH="${1:-amd64}"
# A build without root leaves files owned by the user namespace's ids,
# which only 'podman unshare' can remove; a root build's are root's.
if [[ "$(id -u)" == 0 ]]; then
    WORK="${OUT_DIR}/iso-build/${ARCH}"
    remove_tree() { rm -rf "$1"; }
else
    WORK="${OUT_DIR}/iso-build-user/${ARCH}"
    remove_tree() { podman unshare rm -rf "$1"; }
fi
ISO_DIR="${OUT_DIR}/iso"
LOG="${OUT_DIR}/logs/iso-${ARCH}.log"
NAME="${DISTRO_ISO_NAME}-${ARCH}"
# The update channel the medium ships with: the suite of branding.env
# (beta), or nightly (ISO_CHANNEL=nightly, ISO_DATE=YYYY-MM-DD names the
# build). A nightly medium has the nightly source next to the shipped one,
# written by <id>-nightly itself, so an installed system is on nightly
# with no command; it is copied to the disk with the rest of the image.
ISO_CHANNEL="${ISO_CHANNEL:-${DISTRO_CHANNEL}}"
case "${ISO_CHANNEL}" in
    "${DISTRO_CHANNEL}") ;;
    nightly) NAME="${DISTRO_ID}-nightly-${ISO_DATE:-$(date +%F)}-${ARCH}" ;;
    *) die "ISO_CHANNEL must be ${DISTRO_CHANNEL} or nightly" ;;
esac

case "${ARCH}" in
    amd64) BOOTLOADERS="grub-efi syslinux" ;;
    arm64) BOOTLOADERS="grub-efi" ;;
    *) die "ARCH must be amd64 or arm64" ;;
esac

install -d "${ISO_DIR}"
iso_path="${ISO_DIR}/${NAME}.iso"
checksum_path="${iso_path}.sha256"

# Withdraw the last result before any preflight or build step can fail.
# Keep each previous image and checksum together under a free suffix.
if [[ -e "${iso_path}" || -e "${checksum_path}" ]]; then
    previous=".previous"
    number=0
    while [[ -e "${iso_path}${previous}" || -e "${checksum_path}${previous}" ]]; do
        number=$((number + 1))
        previous=".previous.${number}"
    done
    if [[ -e "${iso_path}" ]]; then
        mv -T -- "${iso_path}" "${iso_path}${previous}"
    fi
    if [[ -e "${checksum_path}" ]]; then
        mv -T -- "${checksum_path}" "${checksum_path}${previous}"
    fi
fi

compgen -G "${OUT_DIR}/packages/*/*.deb" >/dev/null || die "no packages in out/packages: run 'make repo' as your user first"

staging="$(mktemp -d "${ISO_DIR}/.${NAME}.XXXXXXXX")"
cleanup_staging() {
    if [[ ! -f "${iso_path}" ]]; then
        rm -f -- "${checksum_path}"
    fi
    rm -rf -- "${staging}"
}
trap cleanup_staging EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Values derived from branding.env, as for the packages.
export DISTRO_MAINTAINER="${DISTRO_MAINTAINER_NAME} <${DISTRO_MAINTAINER_EMAIL}>"
export DISTRO_KEYRING_NAME="${DISTRO_ID}-archive-keyring"

log "preparing ${WORK}"
remove_tree "${WORK}"
install -d "${WORK}" "${ISO_DIR}" "$(dirname "${LOG}")"
python3 -I "${REPO_ROOT}/build/scripts/render.py" "${REPO_ROOT}/build/live-build" "${WORK}"
if [[ "${ISO_CHANNEL}" == nightly ]]; then
    cat > "${WORK}/config/hooks/normal/0900-${DISTRO_ID}-nightly.hook.chroot" <<EOF
#!/bin/sh
# The nightly medium follows the nightly suite from the first boot.
set -eu
/usr/bin/${DISTRO_ID}-nightly enable
grep -q '^Suites: .*-nightly' /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources
# Off in the image like the shipped source (ADR-0202); the installer turns
# both on in the installed system after its offline update.
sed -i '/^Enabled:/d; 1a Enabled: no' /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources
EOF
    chmod 0755 "${WORK}/config/hooks/normal/0900-${DISTRO_ID}-nightly.hook.chroot"
fi

# Our packages, installed from a local repository live-build builds.
install -d "${WORK}/config/packages.chroot"
find "${OUT_DIR}/packages" -name '*.deb' ! -name '*-dbgsym_*' \
    \( -name "*_${ARCH}.deb" -o -name '*_all.deb' \) -exec cp {} "${WORK}/config/packages.chroot/" \;

# NVIDIA's 470 driver for Kepler cards on the amd64 medium, outside the
# live system, for the installer (ADR-0310): the packages of
# nvidia-470-pool.list from out/extra-debs/ (fetch-nvidia-470.sh verified
# them against Debian's signed index), indexed by the driver-pool hook.
if [[ "${ARCH}" == amd64 ]]; then
    pool="${WORK}/config/includes.binary/pool/non-free/n/nvidia-graphics-drivers-tesla-470"
    install -d "${pool}"
    while read -r package; do
        [[ -z "${package}" || "${package}" == \#* ]] && continue
        deb="$(compgen -G "${OUT_DIR}/extra-debs/${package}_*_amd64.deb" | sort -V | tail -n1 || true)"
        [[ -n "${deb}" ]] || die "no ${package} in out/extra-debs: run build/scripts/fetch-nvidia-470.sh"
        cp "${deb}" "${pool}/"
    done < "${REPO_ROOT}/build/live-build/nvidia-470-pool.list"
fi

# An ISO 9660 volume label holds 32 characters: a numbered nightly's name is
# longer, so its release name goes first.
ISO_VOLUME="${DISTRO_PRETTY_NAME}"
(( ${#ISO_VOLUME} <= 32 )) || ISO_VOLUME="${DISTRO_NAME} ${ISO_VOLUME#"${DISTRO_NAME}" * }"
ISO_VOLUME="${ISO_VOLUME:0:32}"

# The dpkg path exclusions of <id>-base must exist before the first
# package is unpacked (ADR-0126).
install -d "${WORK}/config/includes.chroot_before_packages/etc/dpkg/dpkg.cfg.d"
python3 -I "${REPO_ROOT}/build/scripts/render.py" \
    "${REPO_ROOT}/packages/distro-base/dpkg" "${WORK}/excludes"
cp "${WORK}/excludes/${DISTRO_ID}-excludes" "${WORK}/config/includes.chroot_before_packages/etc/dpkg/dpkg.cfg.d/"
rm -rf "${WORK}/excludes"

# The kernel the image installs (ADR-0938): the preference of <id>-base that
# takes the kernel meta packages from trixie-backports, in place while the
# image's packages are installed (live-build removes it afterwards; the
# installed system gets it from <id>-base).
python3 -I "${REPO_ROOT}/build/scripts/render.py" \
    "${REPO_ROOT}/packages/distro-base/apt" "${WORK}/kernel-apt"
install -D -m 0644 "${WORK}/kernel-apt/${DISTRO_ID}-kernel.pref" \
    "${WORK}/config/archives/${DISTRO_ID}-kernel.pref.chroot"
rm -rf "${WORK}/kernel-apt"

# Boot parameters: the same silent boot into the splash as the installed
# system (ADR-0164); the serial console, for the boot test, comes before
# tty0 so that the console the splash draws on stays the screen (ADR-0182).
relative="${WORK#"${REPO_ROOT}"/}"
log "building ${NAME}.iso (log: ${LOG})"
"${REPO_ROOT}/build/scripts/container.sh" run-privileged bash -c "
    set -euo pipefail
    cd '/src/${relative}'
    lb config \
        --mode debian \
        --distribution '${DEBIAN_SUITE}' \
        --architecture '${ARCH}' \
        --archive-areas 'main contrib non-free non-free-firmware' \
        --backports true \
        --updates true \
        --security true \
        --apt-recommends false \
        --firmware-chroot true \
        --firmware-binary true \
        --bootloaders '${BOOTLOADERS}' \
        --uefi-secure-boot enable \
        --debian-installer none \
        --initramfs live-boot \
        --chroot-squashfs-compression-type zstd \
        --chroot-squashfs-compression-level 19 \
        --bootappend-live 'boot=live components quiet splash plymouth.ignore-serial-consoles loglevel=3 udev.log_level=3 rd.udev.log_level=3 systemd.show_status=no vt.global_cursor_default=0 console=ttyS0,115200 console=tty0' \
        --iso-application '${DISTRO_NAME}' \
        --iso-publisher '${DISTRO_NAME}' \
        --iso-volume '${ISO_VOLUME}' \
        --image-name '${NAME}' \
        --checksums sha256 \
        --memtest none
    # lb build, one stage at a time: packages are installed with real device
    # nodes in the chroot (ADR-0974).
    lb bootstrap
    /src/build/scripts/inner/chroot-devices.sh mount chroot
    lb chroot
    /src/build/scripts/inner/chroot-devices.sh umount chroot
    lb installer
    lb binary
    lb source
" > "${LOG}" 2>&1 || { tail -n 40 "${LOG}" >&2; die "live-build failed, full log: ${LOG}"; }

shopt -s nullglob
images=("${WORK}"/*.iso)
(( ${#images[@]} == 1 )) || die "live-build must produce exactly one ISO, see ${LOG}"
[[ -s "${images[0]}" ]] || die "live-build produced an empty ISO, see ${LOG}"
mv -- "${images[0]}" "${staging}/${NAME}.iso"
(cd "${staging}" && sha256sum "${NAME}.iso" > "${NAME}.iso.sha256")
# Give the results back to the user who ran sudo.
if [[ -n "${SUDO_UID:-}" ]]; then
    chown -R "${SUDO_UID}:${SUDO_GID:-${SUDO_UID}}" "${staging}" "${LOG}" "${WORK}"
    chown "${SUDO_UID}:${SUDO_GID:-${SUDO_UID}}" "${ISO_DIR}"
fi
# Rename on the destination filesystem. The final ISO appears only after
# its checksum is complete and in place.
mv -T -- "${staging}/${NAME}.iso.sha256" "${checksum_path}"
mv -T -- "${staging}/${NAME}.iso" "${iso_path}"
log "done: ${iso_path}"
