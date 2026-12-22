# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Helper of tests/vm/test-n22.sh (sourced): runs an item agent's own test
# script against the VM of this run and folds its PASS/FAIL lines into ours.
#
#   suite NAME SCRIPT [VAR=value...] [-- ARGUMENT...]
#     Runs SCRIPT with N22_DIR=<run>/suites/NAME (a folder with an env.sh
#     that points the script at this run's VM, the way the agents' holder
#     scripts did) and the given variables. The script's own results file
#     (log/results.txt, or results.txt) gives one PASS or FAIL per line;
#     each becomes "NAME/check" in our results. A script that has no results
#     file but prints "PASS  text" / "FAIL  text" lines is read from its
#     output (spaces of the text become underscores). A missing script or no
#     results at all is one FAIL "NAME".
suite() {
    local name="$1" script="$2"
    shift 2
    local vars=() args=()
    while (($#)); do
        [[ "$1" == -- ]] && { shift; args=("$@"); break; }
        vars+=("$1")
        shift
    done
    local sdir="${DIR}/suites/${name}"
    rm -rf "${sdir}"
    install -d "${sdir}/log"
    cat > "${sdir}/env.sh" <<ENV
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" DEVVM_SLOT="${DEVVM_SLOT:-1}" ISOTEST_USER="${ISOTEST_USER}"
ENV
    if [[ ! -r "${script}" ]]; then
        echo "no script ${script}" > "${LOG}/check-${name}.log"
        results+=("FAIL ${name}")
        printf 'FAIL %s (no %s)\n' "${name}" "${script}"
        return 1
    fi
    env "N22_DIR=${sdir}" "${vars[@]}" bash "${script}" "${args[@]}" > "${LOG}/suite-${name}.log" 2>&1
    local file line
    for file in "${sdir}/log/results.txt" "${sdir}/results.txt"; do [[ -s "${file}" ]] && break; done
    if [[ ! -s "${file}" ]]; then
        # No results file: the script prints "PASS  text" and "FAIL  text".
        file="${sdir}/stdout-results.txt"
        sed -E 's/^\[[0-9:]+\] //' "${LOG}/suite-${name}.log" | grep -E '^(PASS|FAIL) +' | sed -E 's/^(PASS|FAIL) +/\1 /; s/ /_/2g' > "${file}" || true
    fi
    if [[ ! -s "${file}" ]]; then
        tail -n 20 "${LOG}/suite-${name}.log" > "${LOG}/check-${name}.log"
        results+=("FAIL ${name}")
        printf 'FAIL %s (no results)\n' "${name}"
        return 1
    fi
    while read -r line; do
        [[ "${line}" == PASS\ * || "${line}" == FAIL\ * ]] || continue
        results+=("${line%% *} ${name}/${line#* }")
        printf '%s %s/%s\n' "${line%% *}" "${name}" "${line#* }"
    done < "${file}"
    cp "${sdir}"/log/*.png "${LOG}/" 2>/dev/null || true
}
