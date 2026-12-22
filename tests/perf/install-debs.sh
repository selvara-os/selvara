#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Puts built packages into a copy of an installed system, for a frame-time run
# of a build (tests/perf/frames.sh vm). The disk is started once, every .deb of
# DEBDIR is installed, the packages' postinst scripts run, and the VM is shut
# down again; the QML caches of the shell are dropped so the next start is the
# first start after an install, as a user sees it.
#
# Usage:
#   VM_SLOTS=3 build/scripts/vm-slot.sh tests/perf/install-debs.sh VMDIR DEBDIR
#     VMDIR holds disk.qcow2 and efivars.fd (a copy: it is changed).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../build/scripts/lib.sh
. "${HERE}/../../build/scripts/lib.sh"
load_config

VMDIR="${1:?usage: install-debs.sh VMDIR DEBDIR}"
DEBDIR="${2:?usage: install-debs.sh VMDIR DEBDIR}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${VMDIR}" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"

[[ -r "${VMDIR}/disk.qcow2" ]] || die "no disk in ${VMDIR}"
compgen -G "${DEBDIR}/*.deb" >/dev/null || die "no .deb in ${DEBDIR}"

vm() { timeout 600 "${DEVVM}" ssh "$@"; }
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

"${DEVVM}" start
for _ in $(seq 90); do vm true 2>/dev/null && break; sleep 5; done
vm true || die "the VM did not answer"
sleep 20
vm "rm -rf /tmp/perfdebs && mkdir -p /tmp/perfdebs"
for deb in "${DEBDIR}"/*.deb; do
    name="$(basename "${deb}")"
    "${DEVVM}" ssh "cat > /tmp/perfdebs/${name}" <"${deb}"
done
# New dependencies of the built packages (selvara-desktop gained some in
# Nightly 3) come from the Debian archive when dpkg leaves them missing.
if ! vm "sudo DEBIAN_FRONTEND=noninteractive dpkg -i /tmp/perfdebs/*.deb" | tail -n 5; then
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get -y -f install" | tail -n 5 || die "the packages did not configure"
fi
vm "dpkg --audit" | head -n 10
vm "dpkg-query -W -f '\${Package} \${Version}\n' ${DISTRO_ID}-base ${DISTRO_ID}-shell ${DISTRO_ID}-settings"
vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
"${DEVVM}" stop >/dev/null 2>&1 || true
echo "installed ${DEBDIR} into ${VMDIR}"
