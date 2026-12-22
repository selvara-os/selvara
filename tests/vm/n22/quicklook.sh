# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Area "quicklook" of tests/vm/test-n22.sh (sourced): item 10, Quick Look in
# Files. Runs tests/vm/test-quicklook.sh (wip/n22-quicklook) on this run's VM:
# a folder with a subfolder, a picture, a PDF, a video, a song and a Python
# file; the space bar opens Quick Look, the arrow keys move through the files,
# Escape closes it and Files has selected the file shown last; in dark and
# light; no new core dump.
#   N22_QL_ASSETS  the folder of sample files (default out/n22/quicklook-assets
#                  of the main checkout)

quicklook_checks() {
    local assets="${N22_QL_ASSETS:-${MAIN}/out/n22/quicklook-assets}"
    if [[ ! -d "${assets}" ]]; then
        echo "no sample files in ${assets}" > "${LOG}/check-quicklook.log"
        results+=("FAIL quicklook/assets")
        echo "FAIL quicklook/assets"
        return 0
    fi
    suite quicklook "${REPO_ROOT}/tests/vm/test-quicklook.sh" -- "${assets}" "${DIR}/quicklook-shots"
    set_scheme Dark
}

quicklook_grid() {
    local f
    for f in "${DIR}/quicklook-shots/${SCHEME}-"*.png; do
        [[ -r "${f}" ]] || continue
        cp "${f}" "${GRID}/${SCHEME,,}-quicklook-$(basename "${f}" .png | sed "s/^${SCHEME}-//").png"
    done
}
