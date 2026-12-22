#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Development VM: stock Debian trixie KDE Plasma on the host QEMU with KVM.
# The display is exported over VNC on the host's Tailscale address only.
#
# Usage: devvm.sh <command> [args]
#   create          download the Debian cloud image, build the disk, first boot, provision
#   start           start the VM as a systemd user unit
#   stop            ACPI shutdown, then force stop after a timeout
#   status          show unit state, VNC and SSH endpoints
#   ssh [cmd...]    open a shell (or run a command) in the VM
#   provision       (re)run the guest provisioning over SSH
#   install DEB...  copy .deb files into the VM and install them with apt
#   screenshot FILE save a PNG of the VM display
#   screenshot-head N FILE
#                   save a PNG of display N of a card with several outputs
#   frames DIR N [S] save N screen dumps S seconds apart (boot, shutdown)
#   record OUT S    record the screen at 60 fps for S seconds or until
#                   SIGINT: OUT.mp4, OUT.npy, OUT.times (for tests)
#   pointer X Y     move the pointer to screen pixel X,Y (for tests)
#   pointer-sweep X0 Y0 X1 Y1 SECONDS
#                   move the pointer smoothly along a line (for tests)
#   drag X0 Y0 X1 Y1
#                   press at one point, move to another, release (for tests)
#   click [BUTTON]  press and release left (default), right or middle
#   key KEYS        press a key combination given as QEMU qcodes joined by
#                   '-', e.g. meta_l-spc, alt-f2, esc (for tests)
#   info            print how to connect from the Mac
#   destroy --yes   stop the VM and delete its disk
set -euo pipefail

# shellcheck source=../scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"
load_config
# build/config.env sets the display mode; DEVVM_MODE=WIDTHxHEIGHT picks
# another one for a test (the variable itself is overwritten by the file).
if [[ -n "${DEVVM_MODE:-}" ]]; then
    [[ "${DEVVM_MODE}" =~ ^[0-9]+x[0-9]+$ ]] || die "DEVVM_MODE must be WIDTHxHEIGHT, not '${DEVVM_MODE}'"
    DEVVM_RESOLUTION="${DEVVM_MODE}"
fi

# config.env sets DEVVM_RESOLUTION; DEVVM_MODE (WxH) overrides it for one
# run (the card's EDID then offers that mode as the preferred one).
[[ -z "${DEVVM_MODE:-}" ]] || DEVVM_RESOLUTION="${DEVVM_MODE}"
DEVVM_SRC="${REPO_ROOT}/build/devvm"
VM_DIR="${OUT_DIR}/devvm"
STATE="${DEV_STATE_DIR}/devvm"
UNIT="${DISTRO_ID}-devvm"
# A system installed from the ISO by make test-install (ADR-0184) is driven
# by the same commands: DEVVM_INSTANCE (uefi or bios) names it, its disk and
# firmware variables are in out/iso-test/<instance>/vm, and make smoke and
# make privacy run on it with the variable set.
if [[ -n "${DEVVM_INSTANCE:-}" ]]; then
    case "${DEVVM_INSTANCE}" in
        uefi) DEVVM_SSH_PORT=2223; DEVVM_VNC_DISPLAY=2; DEVVM_FIRMWARE=secureboot ;;
        bios) DEVVM_SSH_PORT=2224; DEVVM_VNC_DISPLAY=3; DEVVM_FIRMWARE=bios ;;
        *) die "DEVVM_INSTANCE must be uefi or bios, not '${DEVVM_INSTANCE}'" ;;
    esac
    VM_DIR="${OUT_DIR}/iso-test/${DEVVM_INSTANCE}/vm"
    STATE="${DEV_STATE_DIR}/iso-test"
    UNIT="${DISTRO_ID}-isotest-${DEVVM_INSTANCE}"
    # DEVVM_VM_DIR runs a copy of the installed system instead (a reflink
    # copy of disk.qcow2 and efivars.fd made by the caller), so tests never
    # write to the shared disk; its unit gets its own name.
    # The unit is named after the folder too: copies of other worktrees run
    # in the same slots, and a name from the slot alone let one test's
    # start, status and stop reach another test's VM.
    if [[ -n "${DEVVM_VM_DIR:-}" ]]; then
        VM_DIR="${DEVVM_VM_DIR}"
        UNIT="${UNIT}-copy-$(realpath -m "${VM_DIR}" | sha1sum | cut -c1-8)"
    fi
    # Two test VMs can run side by side (build/scripts/vm-slot.sh sets
    # DEVVM_SLOT): slot 2 gets its own SSH port, VNC display and unit.
    if [[ -n "${DEVVM_SLOT:-}" && "${DEVVM_SLOT}" != 1 ]]; then
        [[ "${DEVVM_SLOT}" =~ ^[2-5]$ ]] || die "DEVVM_SLOT must be 1 to 5"
        DEVVM_SSH_PORT=$((DEVVM_SSH_PORT + 10 * (DEVVM_SLOT - 1)))
        DEVVM_VNC_DISPLAY=$((DEVVM_VNC_DISPLAY + 10 * (DEVVM_SLOT - 1)))
        UNIT="${UNIT}-s${DEVVM_SLOT}"
    fi
    DEVVM_USER="${ISOTEST_USER:-tester}"
    DEVVM_XKB_LAYOUT="us"
    DEVVM_QEMU_KEYMAP="en-us"
    DEVVM_VNC_ADDR="${DEVVM_VNC_ADDR:-127.0.0.1}"
fi
BASE_DIR="${VM_DIR}/base"
DISK="${VM_DIR}/disk.qcow2"
VARS="${VM_DIR}/efivars.fd"
SEED="${VM_DIR}/seed.img"
QMP_SOCK="${VM_DIR}/qmp.sock"
SERIAL_SOCK="${VM_DIR}/serial.sock"
SERIAL_LOG="${VM_DIR}/serial.log"
SSH_KEY="${STATE}/id_ed25519"
KNOWN_HOSTS="${STATE}/known_hosts${DEVVM_INSTANCE:+-${DEVVM_INSTANCE}}"
[[ -n "${DEVVM_SLOT:-}" && "${DEVVM_SLOT}" != 1 ]] && KNOWN_HOSTS="${KNOWN_HOSTS}-s${DEVVM_SLOT}"
# A copy in its own folder keeps its host key next to its disk: copies of
# different installs answer on the same port with different host keys, and
# a shared file would refuse every one but the first.
[[ -n "${DEVVM_INSTANCE:-}" && -n "${DEVVM_VM_DIR:-}" ]] && KNOWN_HOSTS="${VM_DIR}/known_hosts"
USER_PASSWORD_FILE="${STATE}/user-password"
VNC_PASSWORD_FILE="${STATE}/vnc-password"
GUEST_HOSTNAME="${DISTRO_ID}-${DEVVM_HOSTNAME_SUFFIX}"

qmp() {
    python3 -I "${DEVVM_SRC}/qmp.py" "${QMP_SOCK}" "$@"
}

ovmf_files() {
    local code vars
    # Secure Boot on, with the Microsoft keys enrolled: Debian's OVMF build,
    # which tests/vm/ovmf.sh unpacks into out/cache/ovmf.
    if [[ "${DEVVM_FIRMWARE:-uefi}" == secureboot ]]; then
        code="${OUT_DIR}/cache/ovmf/OVMF_CODE_4M.secboot.fd"
        vars="${OUT_DIR}/cache/ovmf/OVMF_VARS_4M.ms.fd"
        [[ -r "${code}" && -r "${vars}" ]] || die "no Secure Boot firmware: run tests/vm/ovmf.sh"
        printf '%s\n%s\n' "${code}" "${vars}"
        return 0
    fi
    for code in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/OVMF/OVMF_CODE_4M.fd; do
        vars="${code/CODE/VARS}"
        if [[ -r "${code}" && -r "${vars}" ]]; then
            printf '%s\n%s\n' "${code}" "${vars}"
            return 0
        fi
    done
    die "OVMF firmware not found (install edk2-ovmf on the host)"
}

vnc_address() {
    if [[ -n "${DEVVM_VNC_ADDR:-}" ]]; then
        printf '%s\n' "${DEVVM_VNC_ADDR}"
        return 0
    fi
    require_cmd tailscale
    local addr
    addr="$(tailscale ip -4 2>/dev/null | head -n1)"
    [[ -n "${addr}" ]] || die "no Tailscale IPv4 address: is tailscaled running and logged in?"
    printf '%s\n' "${addr}"
}

random_string() {
    local length="$1" value=""
    while (( ${#value} < length )); do
        value+="$(openssl rand -base64 48 | LC_ALL=C tr -dc 'A-Za-z0-9')"
    done
    printf '%s' "${value:0:length}"
}

ensure_state() {
    install -d -m 0700 "${STATE}"
    if [[ ! -f "${SSH_KEY}" ]]; then
        log "generating dev VM SSH key"
        ssh-keygen -q -t ed25519 -N '' -C "${UNIT}" -f "${SSH_KEY}"
    fi
    if [[ ! -f "${USER_PASSWORD_FILE}" ]]; then
        (umask 077 && random_string 16 > "${USER_PASSWORD_FILE}")
    fi
    if [[ ! -f "${VNC_PASSWORD_FILE}" ]]; then
        # The VNC protocol password is limited to 8 characters.
        (umask 077 && random_string 8 > "${VNC_PASSWORD_FILE}")
    fi
}

is_running() {
    systemctl --user --quiet is-active "${UNIT}.service"
}

# Options shared by ssh and scp (the port flag differs between them).
ssh_opts() {
    printf '%s\n' -i "${SSH_KEY}" \
        -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile="${KNOWN_HOSTS}" -o LogLevel=ERROR \
        -o ConnectTimeout=5
}

vm_ssh() {
    local opts
    mapfile -t opts < <(ssh_opts)
    ssh "${opts[@]}" -p "${DEVVM_SSH_PORT}" "${DEVVM_USER}@127.0.0.1" "$@"
}

wait_for_ssh() {
    local timeout="$1" waited=0
    log "waiting for SSH (up to ${timeout}s)"
    until vm_ssh true 2>/dev/null; do
        is_running || die "VM stopped while waiting for SSH; see ${SERIAL_LOG}"
        sleep 5
        waited=$((waited + 5))
        (( waited < timeout )) || die "SSH not reachable after ${timeout}s; see ${SERIAL_LOG}"
    done
}

render_template() {
    local src="$1" dst="$2"
    local pubkey hash
    pubkey="$(cat "${SSH_KEY}.pub")"
    hash="$(openssl passwd -6 -stdin < "${USER_PASSWORD_FILE}")"
    sed -e "s|@HOSTNAME@|${GUEST_HOSTNAME}|g" \
        -e "s|@USER@|${DEVVM_USER}|g" \
        -e "s|@PASSWORD_HASH@|${hash}|g" \
        -e "s|@SSH_PUBKEY@|${pubkey}|g" \
        -e "s|@INSTANCE_ID@|${UNIT}-$(date +%Y%m%d%H%M%S)|g" \
        "${src}" > "${dst}"
}

build_seed() {
    require_cmd mkfs.vfat mcopy openssl
    local tmp
    tmp="$(mktemp -d)"
    render_template "${DEVVM_SRC}/cloud-init/user-data.in" "${tmp}/user-data"
    render_template "${DEVVM_SRC}/cloud-init/meta-data.in" "${tmp}/meta-data"
    rm -f "${SEED}"
    mkfs.vfat -n CIDATA -C "${SEED}" 2048 >/dev/null
    mcopy -i "${SEED}" "${tmp}/user-data" "${tmp}/meta-data" ::
    rm -rf "${tmp}"
}

fetch_base_image() {
    local image="${BASE_DIR}/${DEVVM_IMAGE_NAME}"
    install -d "${BASE_DIR}"
    if [[ ! -f "${BASE_DIR}/SHA512SUMS" ]]; then
        curl -fsSL --retry 5 -o "${BASE_DIR}/SHA512SUMS" "${DEVVM_IMAGE_URL}/SHA512SUMS"
    fi
    if [[ ! -f "${image}" ]]; then
        log "downloading ${DEVVM_IMAGE_NAME}"
        curl -fSL --retry 5 -C - -o "${image}.part" "${DEVVM_IMAGE_URL}/${DEVVM_IMAGE_NAME}"
        mv "${image}.part" "${image}"
    fi
    log "verifying ${DEVVM_IMAGE_NAME}"
    (cd "${BASE_DIR}" && grep " ${DEVVM_IMAGE_NAME}\$" SHA512SUMS | sha512sum -c --quiet -) \
        || die "checksum mismatch for ${image}; delete it and retry"
}

# Start QEMU under systemd --user.
launch() {
    local code vars addr xres yres smm=""
    { read -r code; read -r vars; } < <(ovmf_files)
    [[ "${DEVVM_FIRMWARE:-uefi}" == secureboot ]] && smm=",smm=on"
    addr="$(vnc_address)"
    xres="${DEVVM_RESOLUTION%x*}"
    yres="${DEVVM_RESOLUTION#*x}"
    [[ -f "${VARS}" ]] || install -m 0644 "${vars}" "${VARS}"
    rm -f "${QMP_SOCK}" "${SERIAL_SOCK}"

    # QEMU option values are comma-separated on purpose.
    # shellcheck disable=SC2054
    local args=(
        -name "${UNIT},process=${UNIT}"
        -machine "q35,accel=kvm${smm}"
        -cpu host
        -smp "${DEVVM_CPUS}"
        -m "${DEVVM_SLOT_MEMORY_MB:-${DEVVM_MEMORY_MB}}"
        -drive "if=none,id=disk0,format=qcow2,discard=unmap,file=${DISK}"
        -device virtio-blk-pci,drive=disk0,bootindex=1
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${DEVVM_SSH_PORT}-:22"
        -device virtio-net-pci,netdev=net0
        -device virtio-rng-pci
        # A sound card without host output, so volume controls and OSDs
        # have a real device to work on.
        -audiodev none,id=audio0
        -device ich9-intel-hda
        -device hda-output,audiodev=audio0
        -device qemu-xhci
        -device usb-tablet
        -k "${DEVVM_QEMU_KEYMAP}"
        -vnc "${addr}:${DEVVM_VNC_DISPLAY},password=on"
        -qmp "unix:${QMP_SOCK},server=on,wait=off"
        # A second monitor for observers (a screen recorder), so they do not
        # hold the one that input and screenshot commands use.
        -qmp "unix:${VM_DIR}/qmp-observer.sock,server=on,wait=off"
        -chardev "socket,id=serial0,path=${SERIAL_SOCK},server=on,wait=off,logfile=${SERIAL_LOG},logappend=on"
        -serial chardev:serial0
    )
    # Graphics (ADR-0174): the software profile, a plain VGA card that the
    # guest draws on with the CPU (llvmpipe), like an old PC without 3D
    # drivers; DEVVM_GPU=virtio is virtio-gpu without 3D; DEVVM_GPU=virgl
    # gives the guest OpenGL through virgl on the host GPU, drawn off screen
    # (egl-headless) so VNC keeps working.
    case "${DEVVM_GPU:-software}" in
        software)
            # Above 2560x1600 the card gets 256 MB: at 4K with 64 MB the
            # screen dump stays black (23 Nov run).
            local vgamem=64
            (( xres * yres > 2560 * 1600 )) && vgamem=256
            args+=(-device "VGA,edid=on,xres=${xres},yres=${yres},vgamem_mb=${vgamem}") ;;
        virtio)
            # DEVVM_OUTPUTS=2: two displays on the one card, for tests
            # of a second screen (screenshot-head 1 takes the second).
            args+=(-device "virtio-vga,id=gpu0,edid=on,xres=${xres},yres=${yres},max_outputs=${DEVVM_OUTPUTS:-1}") ;;
        virgl)
            args+=(-device "virtio-vga-gl,edid=on,xres=${xres},yres=${yres}"
                   -display "egl-headless,rendernode=${DEVVM_RENDER_NODE:-/dev/dri/renderD128}") ;;
        *)
            die "DEVVM_GPU must be software, virtio or virgl, not '${DEVVM_GPU}'" ;;
    esac
    # DEVVM_SECOND_DISPLAY=1 adds a second monitor (1280x800) on its own
    # card, always connected: two displays for the guest on any profile
    # (bochs-display, a plain framebuffer; a second output of one
    # virtio-gpu stays disconnected because VNC never asks for it).
    # DEVVM_SECOND_DISPLAY=stuck puts it on a virtio-gpu card with no
    # window showing it: its page flips never complete ("Pageflip timed
    # out"), like a monitor whose driver did not come back after sleep;
    # a test case for the recovery after a wake-up.
    case "${DEVVM_SECOND_DISPLAY:-0}" in
        0) ;;
        1) args+=(-device "bochs-display,id=display2,edid=on,xres=1280,yres=800") ;;
        stuck) args+=(-device "virtio-gpu-pci,id=display2,edid=on,xres=1280,yres=800") ;;
        *) die "DEVVM_SECOND_DISPLAY must be 0, 1 or stuck" ;;
    esac
    # UEFI (OVMF) by default; DEVVM_FIRMWARE=bios starts the same disk with
    # SeaBIOS, which its BIOS boot partition supports (boot tests).
    if [[ "${DEVVM_FIRMWARE:-uefi}" == secureboot ]]; then
        # shellcheck disable=SC2054
        args+=(-global driver=cfi.pflash01,property=secure,value=on)
    fi
    if [[ "${DEVVM_FIRMWARE:-uefi}" != bios ]]; then
        args+=(
            -drive "if=pflash,format=raw,unit=0,readonly=on,file=${code}"
            -drive "if=pflash,format=raw,unit=1,file=${VARS}"
        )
    fi
    if [[ -f "${SEED}" ]]; then
        # shellcheck disable=SC2054
        args+=(-drive "if=none,id=seed,format=raw,readonly=on,file=${SEED}"
               -device virtio-blk-pci,drive=seed)
    fi

    # Extra raw disks, for tests that need other systems on the computer
    # (the Migration Assistant): DEVVM_EXTRA_DISKS="a.img b.img".
    local extra n=0 extras=()
    read -r -a extras <<< "${DEVVM_EXTRA_DISKS:-}"
    for extra in "${extras[@]}"; do
        args+=(-drive "if=none,id=extra${n},format=raw,file=${extra}"
               -device "virtio-blk-pci,drive=extra${n}")
        n=$((n + 1))
    done
    # USB sticks (removable, on the xHCI bus): DEVVM_USB_DISKS="stick.img".
    read -r -a extras <<< "${DEVVM_USB_DISKS:-}"
    for extra in "${extras[@]}"; do
        args+=(-drive "if=none,id=usb${n},format=raw,file=${extra}"
               -device "usb-storage,drive=usb${n},removable=on")
        n=$((n + 1))
    done

    systemctl --user reset-failed "${UNIT}.service" 2>/dev/null || true
    systemd-run --user --quiet --unit="${UNIT}" --collect \
        --property=KillMode=mixed --property=TimeoutStopSec=30 \
        -- qemu-system-x86_64 "${args[@]}"

    local waited=0
    until [[ -S "${QMP_SOCK}" ]]; do
        is_running || die "QEMU exited at startup: journalctl --user -u ${UNIT}"
        sleep 0.5
        waited=$((waited + 1))
        (( waited < 60 )) || die "QMP socket did not appear"
    done
    # QEMU opens its monitors before the disks, so the socket can appear
    # and QEMU still exit on a disk it cannot open.
    sleep 1
    is_running || die "QEMU exited at startup: $(journalctl --user -u "${UNIT}" -n 20 --no-pager -o cat 2>/dev/null | grep -m1 'qemu-system' || echo "journalctl --user -u ${UNIT}")"
    qmp change-vnc-password "{\"password\": \"$(cat "${VNC_PASSWORD_FILE}")\"}" >/dev/null
}

cmd_create() {
    require_cmd qemu-system-x86_64 qemu-img systemd-run ssh ssh-keygen python3 curl sha512sum
    [[ ! -f "${DISK}" ]] || die "${DISK} already exists (use 'destroy --yes' first)"
    if is_running; then
        die "VM unit ${UNIT} is already running"
    fi
    ensure_state
    fetch_base_image
    install -d "${VM_DIR}"
    rm -f "${KNOWN_HOSTS}" "${VARS}" "${SERIAL_LOG}"
    # Standalone copy: the VM disk does not depend on the base image file.
    qemu-img convert -O qcow2 "${BASE_DIR}/${DEVVM_IMAGE_NAME}" "${DISK}"
    qemu-img resize -q "${DISK}" "${DEVVM_DISK_GB}G"
    build_seed

    log "first boot with cloud-init seed"
    launch
    wait_for_ssh 600
    cmd_provision
}

# The Debian packages of the desktop system: the Depends of the <id>-desktop
# metapackage, so that the VM matches the shipped system. Our own packages
# are left out; they come from the local repository through vm-install.
desktop_packages() {
    python3 -I - "${REPO_ROOT}"/packages/*/debian/control <<'PY'
import re, sys
text = "\n\n".join(open(path, encoding="utf-8").read() for path in sys.argv[1:])
for stanza in text.split("\n\n"):
    if re.search(r"^Package: @DISTRO_ID@-desktop$", stanza, re.M):
        deps = re.search(r"^Depends:(.*?)(?=^\S|\Z)", stanza, re.M | re.S).group(1)
        names = [d.strip().split()[0] for d in deps.split(",") if d.strip()]
        print(" ".join(n for n in names if not n.startswith(("@", "$"))))
PY
}

cmd_provision() {
    local packages
    packages="$(desktop_packages)"
    [[ -n "${packages}" ]] || die "could not read the desktop package list"
    wait_for_ssh 300
    log "provisioning the guest (this downloads Plasma, it takes a while)"
    vm_ssh "sudo env DISTRO_ID='${DISTRO_ID}' DEVVM_USER='${DEVVM_USER}' DEVVM_XKB_LAYOUT='${DEVVM_XKB_LAYOUT}' DEVVM_DESKTOP_PACKAGES='${packages}' bash -s" \
        < "${DEVVM_SRC}/guest-provision.sh"
    rm -f "${SEED}"
    log "rebooting into Plasma"
    cmd_stop
    cmd_start
    wait_for_ssh 300
    cmd_info
}

cmd_start() {
    [[ -f "${DISK}" ]] || die "no VM disk: run 'create' first"
    if is_running; then
        log "VM already running"
        return 0
    fi
    ensure_state
    launch run
    log "VM started (unit ${UNIT})"
}

cmd_stop() {
    if ! is_running; then
        log "VM not running"
        return 0
    fi
    log "sending ACPI shutdown"
    qmp system_powerdown >/dev/null || true
    local waited=0
    while is_running && (( waited < 120 )); do
        sleep 2
        waited=$((waited + 2))
    done
    if is_running; then
        log "guest did not shut down in time, stopping QEMU"
        systemctl --user stop "${UNIT}.service"
    fi
}

cmd_status() {
    if is_running; then
        printf 'state:  running (systemd user unit %s)\n' "${UNIT}"
        if vm_ssh true 2>/dev/null; then
            printf 'ssh:    reachable on 127.0.0.1:%s\n' "${DEVVM_SSH_PORT}"
            # The loop runs in the guest shell, so it must not expand here.
            # shellcheck disable=SC2016
            vm_ssh 'loginctl list-sessions --no-legend | while read -r id _; do loginctl show-session "$id" -p Name -p Type -p Desktop -p State; done' || true
        else
            printf 'ssh:    not reachable yet\n'
        fi
    else
        printf 'state:  stopped\n'
    fi
    printf 'vnc:    %s:%s\n' "$(vnc_address)" "$((5900 + DEVVM_VNC_DISPLAY))"
}

cmd_ssh() {
    vm_ssh "$@"
}

cmd_install() {
    (( $# > 0 )) || die "usage: devvm.sh install FILE.deb..."
    local deb opts remote=()
    for deb in "$@"; do
        [[ -f "${deb}" ]] || die "not a file: ${deb}"
    done
    mapfile -t opts < <(ssh_opts)
    vm_ssh 'rm -rf /tmp/devvm-install && mkdir -p /tmp/devvm-install'
    scp -q "${opts[@]}" -P "${DEVVM_SSH_PORT}" "$@" "${DEVVM_USER}@127.0.0.1:/tmp/devvm-install/"
    for deb in "$@"; do
        remote+=("/tmp/devvm-install/$(basename "${deb}")")
    done
    vm_ssh "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends --reinstall --allow-downgrades ${remote[*]}"
    # Rebuilt packages keep the file times of their changelog date
    # (SOURCE_DATE_EPOCH), so Qt would keep using QML it compiled from an
    # earlier build of the same version: drop the user's QML caches and the
    # login screen's (SDDM's greeter runs as the sddm user).
    vm_ssh 'rm -rf ~/.cache/*/qmlcache; sudo find /var/lib/sddm/.cache -maxdepth 2 -name qmlcache -exec rm -r {} +'
}

# One display of a card with several (DEVVM_GPU=virtio DEVVM_OUTPUTS=2).
cmd_screenshot_head() {
    local head="${1:?usage: devvm.sh screenshot-head N FILE.png}" file="${2:?usage: devvm.sh screenshot-head N FILE.png}"
    is_running || die "VM not running"
    file="$(realpath -m "${file}")"
    qmp screendump "{\"filename\": \"${file}\", \"format\": \"png\", \"device\": \"gpu0\", \"head\": ${head}}" >/dev/null
    log "saved ${file}"
}

cmd_screenshot() {
    local file="${1:?usage: devvm.sh screenshot FILE.png}"
    is_running || die "VM not running"
    file="$(realpath -m "${file}")"
    # Move the pointer through two points and end in the middle of the
    # screen: real motion wakes a blanked screen, and the final position
    # keeps hover effects of the top bar and the dock out of the picture.
    qmp input-send-event '{"events": [{"type": "abs", "data": {"axis": "x", "value": 12000}}, {"type": "abs", "data": {"axis": "y", "value": 12000}}]}' >/dev/null
    sleep 0.3
    qmp input-send-event '{"events": [{"type": "abs", "data": {"axis": "x", "value": 16384}}, {"type": "abs", "data": {"axis": "y", "value": 16384}}]}' >/dev/null
    sleep 2
    qmp screendump "{\"filename\": \"${file}\", \"format\": \"png\"}" >/dev/null
    log "saved ${file}"
}

# Screen dumps at a fixed pace, without moving the pointer: for the boot,
# the splash and shutdown, whose stages last a second or two.
cmd_frames() {
    local dir="${1:?usage: devvm.sh frames DIR COUNT [SECONDS]}" count="${2:?usage: devvm.sh frames DIR COUNT [SECONDS]}" pace="${3:-0.3}" i
    install -d "${dir}"
    dir="$(realpath "${dir}")"
    for ((i = 0; i < count; i++)); do
        qmp screendump "{\"filename\": \"$(printf '%s/frame-%03d.png' "${dir}" "${i}")\", \"format\": \"png\"}" >/dev/null 2>&1 || true
        sleep "${pace}"
    done
    log "saved ${count} frames in ${dir}"
}

# Records the screen as the user sees it, at 60 frames a second, on the
# observer monitor (record.py), until SECONDS or SIGINT.
cmd_record() {
    local out="${1:?usage: devvm.sh record OUT SECONDS}" seconds="${2:?usage: devvm.sh record OUT SECONDS}"
    is_running || die "VM not running"
    exec python3 -I "${DEVVM_SRC}/record.py" "${VM_DIR}/qmp-observer.sock" "${out}" "${seconds}"
}

# The USB tablet takes absolute coordinates in 0..32767 on each axis.
cmd_pointer() {
    local x="${1:?usage: devvm.sh pointer X Y}" y="${2:?usage: devvm.sh pointer X Y}"
    local width="${DEVVM_RESOLUTION%x*}" height="${DEVVM_RESOLUTION#*x}"
    is_running || die "VM not running"
    qmp input-send-event "{\"events\": [{\"type\": \"abs\", \"data\": {\"axis\": \"x\", \"value\": $((x * 32767 / width))}}, {\"type\": \"abs\", \"data\": {\"axis\": \"y\", \"value\": $((y * 32767 / height))}}]}" >/dev/null
}

# Moves the pointer smoothly from one point to another in SECONDS.
cmd_pointer_sweep() {
    local x0="${1:?usage: devvm.sh pointer-sweep X0 Y0 X1 Y1 SECONDS}" y0="${2:?}" x1="${3:?}" y1="${4:?}" seconds="${5:?}"
    local width="${DEVVM_RESOLUTION%x*}" height="${DEVVM_RESOLUTION#*x}"
    is_running || die "VM not running"
    qmp pointer-sweep "{\"from\": [${x0}, ${y0}], \"to\": [${x1}, ${y1}], \"seconds\": ${seconds}, \"screen\": [${width}, ${height}]}" >/dev/null
}

# Presses the left button at one point, moves smoothly to another and
# releases there.
cmd_drag() {
    local x0="${1:?usage: devvm.sh drag X0 Y0 X1 Y1}" y0="${2:?}" x1="${3:?}" y1="${4:?}"
    is_running || die "VM not running"
    cmd_pointer "${x0}" "${y0}"
    qmp input-send-event '{"events": [{"type": "btn", "data": {"down": true, "button": "left"}}]}' >/dev/null
    sleep 0.3
    cmd_pointer_sweep "${x0}" "${y0}" "${x1}" "${y1}" 0.8
    sleep 0.5
    qmp input-send-event '{"events": [{"type": "btn", "data": {"down": false, "button": "left"}}]}' >/dev/null
}

cmd_click() {
    local button="${1:-left}"
    is_running || die "VM not running"
    qmp input-send-event "{\"events\": [{\"type\": \"btn\", \"data\": {\"down\": true, \"button\": \"${button}\"}}]}" >/dev/null
    sleep 0.1
    qmp input-send-event "{\"events\": [{\"type\": \"btn\", \"data\": {\"down\": false, \"button\": \"${button}\"}}]}" >/dev/null
}

cmd_key() {
    local combo="${1:?usage: devvm.sh key KEYS (QEMU qcodes joined by -, e.g. meta_l-spc)}"
    local key keys=() parts=()
    is_running || die "VM not running"
    IFS=- read -r -a parts <<<"${combo}"
    for key in "${parts[@]}"; do
        [[ "${key}" =~ ^[a-z0-9_]+$ ]] || die "not a QEMU qcode: ${key}"
        keys+=("{\"type\": \"qcode\", \"data\": \"${key}\"}")
    done
    local joined
    joined="$(IFS=,; printf '%s' "${keys[*]}")"
    qmp send-key "{\"keys\": [${joined}]}" >/dev/null
}

cmd_info() {
    local addr port
    addr="$(vnc_address)"
    port="$((5900 + DEVVM_VNC_DISPLAY))"
    cat <<EOF
Dev VM ${UNIT}
  VNC (from the Mac, over Tailscale): vnc://${addr}:${port}
  VNC password:         ${VNC_PASSWORD_FILE}
  Guest user:           ${DEVVM_USER}
  Guest user password:  ${USER_PASSWORD_FILE}
  SSH from this host:   make vm-ssh
  Serial log:           ${SERIAL_LOG}
EOF
}

cmd_destroy() {
    [[ "${1:-}" == --yes ]] || die "this deletes ${DISK}; run 'destroy --yes' to confirm"
    cmd_stop
    rm -f "${DISK}" "${VARS}" "${SEED}" "${QMP_SOCK}" "${SERIAL_SOCK}" "${KNOWN_HOSTS}"
    log "VM disk removed (base image and credentials kept)"
}

main() {
    local command="${1:-}"
    (( $# > 0 )) && shift
    case "${command}" in
        create) cmd_create ;;
        start) cmd_start ;;
        stop) cmd_stop ;;
        status) cmd_status ;;
        ssh) cmd_ssh "$@" ;;
        provision) cmd_provision ;;
        install) cmd_install "$@" ;;
        screenshot) cmd_screenshot "$@" ;;
        screenshot-head) cmd_screenshot_head "$@" ;;
        frames) cmd_frames "$@" ;;
        record) cmd_record "$@" ;;
        pointer) cmd_pointer "$@" ;;
        pointer-sweep) cmd_pointer_sweep "$@" ;;
        drag) cmd_drag "$@" ;;
        click) cmd_click "$@" ;;
        key) cmd_key "$@" ;;
        info) cmd_info ;;
        destroy) cmd_destroy "$@" ;;
        *) sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//' >&2; exit 2 ;;
    esac
}

main "$@"
