#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The login screen's PAM file (ADR-0831): fresh install, upgrade from a
# release that diverted sddm's file (sddm unpacked first, the desktop
# unpacked first, a file changed by hand), then removal and purge, each in a
# fresh build container. Uses the built out/packages/distro-base and
# out/packages/sddm.
#
# Usage: tests/packaging/test-sddm-pam.sh OLD_DESKTOP_DEB OLD_SDDM_DEB
#   the .debs of the previous release, inside the repository tree (for
#   example extracted from its site into out/)
# Writes out/test/sddm-pam/<scenario>.txt; exits 1 on any failed check.
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

rel() { # a path inside the tree as the container sees it
    local path
    path="$(realpath "$1")"
    [[ "${path}" == "${REPO_ROOT}"/* ]] || die "$1 is not inside ${REPO_ROOT}"
    printf '/src/%s\n' "${path#"${REPO_ROOT}"/}"
}

old_desktop="$(rel "${1:?usage: test-sddm-pam.sh OLD_DESKTOP_DEB OLD_SDDM_DEB}")"
old_sddm="$(rel "${2:?usage: test-sddm-pam.sh OLD_DESKTOP_DEB OLD_SDDM_DEB}")"
new_desktop="$(find "${OUT_DIR}/packages/distro-base" -name "${DISTRO_ID}-desktop_*.deb" | head -n 1)"
new_sddm="$(find "${OUT_DIR}/packages/sddm" -name 'sddm_*.deb' ! -name '*dbgsym*' | head -n 1)"
[[ -n "${new_desktop}" && -n "${new_sddm}" ]] || die "build distro-base and sddm first"
dest="${OUT_DIR}/test/sddm-pam"
install -d "${dest}"
fail=0
for scenario in fresh upgrade-sddm-first upgrade-desktop-first upgrade-modified; do
    status=0
    "${REPO_ROOT}/build/scripts/container.sh" run env PC_ID="${DISTRO_ID}" tests/packaging/inner-sddm-pam.sh \
        "${scenario}" "${old_desktop}" "${old_sddm}" "$(rel "${new_desktop}")" "$(rel "${new_sddm}")" \
        > "${dest}/${scenario}.txt" 2>&1 || status=$?
    log "${scenario}: $(grep -c '^CHECK PASS' "${dest}/${scenario}.txt") passed, $(grep -c '^CHECK FAIL' "${dest}/${scenario}.txt" || true) failed (exit ${status})"
    (( status == 0 )) || fail=1
done
grep -h '^CHECK FAIL' "${dest}"/*.txt >&2 || true
exit "${fail}"
