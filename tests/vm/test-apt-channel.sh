#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks that an installed system follows its update channel (ADR-0202):
# the APT source it ships names DISTRO_REPO_URL and DISTRO_REPO_SUITE, its
# key verifies the public repository built by 'make apt-public', and no
# development address is left anywhere in /etc/apt. The public URL is
# mocked: out/apt-public/ is served on the host and the guest reads the
# shipped source with only the address swapped, so the suite, the
# signature and the package versions are the real ones.
#
# With APT_TEST_URL the guest reads a real update site at that https
# address instead of the mock (for example the bucket of the update site,
# before its name points there), with fresh lists of its own, and the test
# also checks that:
#   - the InRelease of the suite is fetched over https from that address,
#   - its signature verifies with the key the system ships (no NO_PUBKEY,
#     "not signed" or Err:),
#   - apt-cache policy shows <id>-base from that address and suite,
#   - the candidate of <id>-base is newer than the installed version (or
#     is APT_TEST_VERSION when set), apt-get install --simulate would
#     install it, and the package downloads with a matching checksum.
#
# Usage: DEVVM_INSTANCE=uefi ISOTEST_USER=tester tests/vm/test-apt-channel.sh
#   APT_TEST_URL      https base address of an update site (default: the mock)
#   APT_TEST_SUITE    suite read from it (default DISTRO_REPO_SUITE)
#   APT_TEST_VERSION  the candidate version expected (default: any newer one)
#   APT_TEST_BOOT     1 starts the VM first and stops it at the end
#   APT_TEST_LOG      folder for the guest output (default out/test/apt-channel)
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

PORT="${APT_MOCK_PORT:-8643}"
PUBLIC="${OUT_DIR}/apt-public"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
URL="${APT_TEST_URL:-}"
SUITE="${APT_TEST_SUITE:-${DISTRO_REPO_SUITE}}"
LOG="${APT_TEST_LOG:-${OUT_DIR}/test/apt-channel}"
install -d "${LOG}"

server=""
cleanup() {
    [[ -z "${server}" ]] || kill "${server}" 2>/dev/null || true
    if [[ "${APT_TEST_BOOT:-0}" == 1 ]]; then
        "${DEVVM}" stop >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT

if [[ -n "${URL}" ]]; then
    [[ "${URL}" == https://* ]] || die "APT_TEST_URL must be an https address"
    [[ "${URL}" == */ ]] || URL+="/"
else
    [[ -f "${PUBLIC}/dists/${DISTRO_REPO_SUITE}/InRelease" ]] || die "no public repository: run 'make apt-public'"
    python3 -I -m http.server "${PORT}" --bind 127.0.0.1 --directory "${PUBLIC}" >/dev/null 2>&1 &
    server=$!
    sleep 1
fi

if [[ "${APT_TEST_BOOT:-0}" == 1 ]]; then
    "${DEVVM}" start
    for _ in $(seq 90); do "${DEVVM}" ssh true 2>/dev/null && break; sleep 5; done
    "${DEVVM}" ssh true
fi

# The shipped source, unchanged.
"${DEVVM}" ssh "set -euo pipefail
    src=/etc/apt/sources.list.d/${DISTRO_ID}.sources
    grep -qx 'URIs: ${DISTRO_REPO_URL}' \"\${src}\"
    grep -qx 'Suites: ${DISTRO_REPO_SUITE}' \"\${src}\"
    ! grep -q '^Enabled: no' \"\${src}\"
    ! sudo grep -rqs '10\\.0\\.2\\.2' /etc/apt
"

if [[ -z "${URL}" ]]; then
    "${DEVVM}" ssh "set -euo pipefail
        src=/etc/apt/sources.list.d/${DISTRO_ID}.sources
        mock=\$(mktemp -d)
        sed 's#^URIs: .*#URIs: http://10.0.2.2:${PORT}/#' \"\${src}\" > \"\${mock}/${DISTRO_ID}.sources\"
        sudo apt-get update -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=\"\${mock}\" -o APT::Get::List-Cleanup=0 2>&1 | tail -n 3
        sudo apt-get update -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=\"\${mock}\" -o APT::Get::List-Cleanup=0 2>&1 | grep -qiE 'NO_PUBKEY|not signed|Err:' && exit 1
        apt-cache -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=\"\${mock}\" policy ${DISTRO_ID}-base | tee /dev/stderr | grep -q ' ${DISTRO_REPO_SUITE}/main '
    "
    log "the installed system follows ${DISTRO_REPO_SUITE} at ${DISTRO_REPO_URL}"
    exit 0
fi

# The shipped source with the address and suite of the site under test,
# next to the system's other sources (the new packages may need Debian
# ones). The lists are a copy of the system's without any of ours, so the
# site's index is fetched fresh and nothing cached from earlier counts.
host="${URL#https://}"
host="${host%%/*}"
"${DEVVM}" ssh "set -euo pipefail
    src=/etc/apt/sources.list.d/${DISTRO_ID}.sources
    work=/var/tmp/apt-url-test
    sudo rm -rf \"\${work}\"
    sudo install -d \"\${work}/parts\" \"\${work}/lists/partial\" \"\${work}/cache/archives/partial\" \"\${work}/download\"
    sudo find /etc/apt/sources.list.d -maxdepth 1 -type f \\( -name '*.list' -o -name '*.sources' \\) \\
        ! -name '${DISTRO_ID}*' -exec cp -t \"\${work}/parts\" {} +
    sed -e 's#^URIs: .*#URIs: ${URL}#' -e 's#^Suites: .*#Suites: ${SUITE}#' -e '/^Enabled:/d' \"\${src}\" \\
        | sudo tee \"\${work}/parts/${DISTRO_ID}.sources\" >/dev/null
    sudo find /var/lib/apt/lists -maxdepth 1 -type f ! -name lock \\
        ! -name '*updates.selvaraos.org*' ! -name '*10.0.2.2*' ! -name '*${host}*' -exec cp -p -t \"\${work}/lists\" {} +
    printf '%s\\n' \\
        'Dir::Etc::sourceparts \"/var/tmp/apt-url-test/parts\";' \\
        'Dir::State::Lists \"/var/tmp/apt-url-test/lists\";' \\
        'Dir::Cache \"/var/tmp/apt-url-test/cache\";' \\
        | sudo tee \"\${work}/apt.conf\" >/dev/null
    sudo chmod -R a+rX \"\${work}\"
    ls \"\${work}/parts\" \"\${work}/lists\"
" > "${LOG}/setup.txt" 2>&1
APT="APT_CONFIG=/var/tmp/apt-url-test/apt.conf"

failed=0
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.txt" 2>&1; then
        printf 'PASS %s\n' "${name}"
    else
        printf 'FAIL %s\n' "${name}"
        sed 's/^/    /' "${LOG}/check-${name}.txt" | tail -n 15
        failed=1
    fi
}

"${DEVVM}" ssh "cat /var/tmp/apt-url-test/parts/${DISTRO_ID}.sources" > "${LOG}/source.txt"
"${DEVVM}" ssh "sudo ${APT} apt-get update 2>&1" > "${LOG}/apt-update.txt" 2>&1 || true

fetched_https() {
    cat "${LOG}/apt-update.txt"
    grep -E "^Get:[0-9]+ ${URL%/} ${SUITE} InRelease" "${LOG}/apt-update.txt"
    "${DEVVM}" ssh "ls /var/tmp/apt-url-test/lists/ | grep -F '${host}_' | grep '_InRelease\$'"
}
check inrelease-https fetched_https

# Only the lines about the site count: a Debian mirror that is slow to
# answer is not the site's fault.
signature_ok() {
    grep -F "${host}" "${LOG}/apt-update.txt"
    ! grep -F "${host}" "${LOG}/apt-update.txt" | grep -qiE 'NO_PUBKEY|not signed|Err:|EXPKEYSIG|BADSIG|is not valid|GPG error'
}
check signature signature_ok

"${DEVVM}" ssh "${APT} apt-cache policy ${DISTRO_ID}-base" > "${LOG}/policy.txt" 2>&1 || true
"${DEVVM}" ssh "dpkg-query -W -f='\${Version}' ${DISTRO_ID}-base" > "${LOG}/installed.txt" 2>&1 || true
policy_from_url() {
    cat "${LOG}/policy.txt"
    grep -F " ${URL%/} ${SUITE}/main " "${LOG}/policy.txt"
}
check policy policy_from_url

candidate="$(awk '/Candidate:/ {print $2}' "${LOG}/policy.txt")"
installed="$(cat "${LOG}/installed.txt")"
candidate_new() {
    echo "installed ${installed}, candidate ${candidate}"
    [[ -n "${candidate}" && "${candidate}" != "(none)" ]]
    if [[ -n "${APT_TEST_VERSION:-}" ]]; then
        [[ "${candidate}" == "${APT_TEST_VERSION}" ]]
    else
        # The host is not Debian: the guest compares.
        "${DEVVM}" ssh "dpkg --compare-versions '${candidate}' gt '${installed}'"
    fi
}
check candidate candidate_new

simulate() {
    "${DEVVM}" ssh "sudo ${APT} apt-get install --simulate --yes ${DISTRO_ID}-base 2>&1" | tee "${LOG}/simulate.txt"
    grep -E "^Inst ${DISTRO_ID}-base .*\(${candidate//+/\\+} .*${SUITE}" "${LOG}/simulate.txt"
}
check simulate simulate
# Recorded, not checked: what a full update from these sources would do.
"${DEVVM}" ssh "sudo ${APT} apt-get full-upgrade --simulate 2>&1" > "${LOG}/full-upgrade-simulate.txt" 2>&1 || true

# The pool file itself, whose name has the characters "~" and "+": apt
# checks its size and SHA-256 against the signed index.
download() {
    "${DEVVM}" ssh "cd /var/tmp/apt-url-test/download && sudo ${APT} apt-get download ${DISTRO_ID}-base=${candidate} 2>&1 && ls -l && dpkg-deb -f ${DISTRO_ID}-base_*.deb Version"
    "${DEVVM}" ssh "dpkg-deb -f /var/tmp/apt-url-test/download/${DISTRO_ID}-base_*.deb Version" | grep -qxF "${candidate}"
}
check download download

"${DEVVM}" ssh "sudo rm -rf /var/tmp/apt-url-test" || true
(( failed == 0 )) || die "the installed system does not read ${SUITE} at ${URL} correctly (logs in ${LOG})"
log "the installed system reads ${SUITE} at ${URL}: signature, policy, candidate ${candidate} and download all good"
