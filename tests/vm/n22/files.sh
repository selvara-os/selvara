# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Area "files" of tests/vm/test-n22.sh (sourced): item 7, the Migration
# Assistant's file tree (free space read fresh, the search clears back to the
# tree, order by size and by name, a big tree copied, the pictures dark and
# light). Runs tests/migration/test-vm.sh against this run's VM with the fake
# systems attached as extra disks; see combined-checks.md of wip/n22-files.

files_checks() {
    if [[ -z "${DEVVM_EXTRA_DISKS:-}" ]]; then
        echo "no fake systems (see ${LOG}/fake-system.log)" > "${LOG}/check-files.log"
        results+=("FAIL files/fake-systems")
        echo "FAIL files/fake-systems"
        return 0
    fi
    suite files "${REPO_ROOT}/tests/migration/test-vm.sh" "SHOTS=${LOG}/files-shots"
}

files_grid() {
    local f
    for f in "${LOG}/files-shots/"*-"${SCHEME,,}".png; do
        [[ -r "${f}" ]] || continue
        cp "${f}" "${GRID}/${SCHEME,,}-files-$(basename "${f}" "-${SCHEME,,}.png").png"
    done
}
