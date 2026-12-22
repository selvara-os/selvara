#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The update channels of the public repository, end to end (ADR-0420,
# ADR-0441), on a copy of a system installed from the ISO. The public
# site is mocked: the tree that build/scripts/publish-updates.sh builds
# (stable, <codename>-beta, <codename>-nightly, signed with the release
# key) is served on the host, and the APT source the system ships is
# written with only its address swapped for the mock. Then, in the VM:
#   sources-shipped      the shipped source names updates.selvaraos.org and the
#                        Beta suite
#   update-verifies      apt update verifies every signature and lists the Beta
#   install-from-updates selvara-base installed from the Beta of the mock
#   nightly-enable       selvara-nightly enable adds the nightly suite and
#                        leaves the shipped source alone
#   nightly-update       the nightly version of selvara-base is the candidate
#                        and installs
#   nightly-disable      selvara-nightly disable returns to the Beta and
#                        says the newer parts stay
#   no-downgrade         update and full upgrade keep the nightly version
#   beta-catches-up      a newer Beta replaces it
#   bad-signature-rejected  a changed InRelease makes apt update fail
# Cases (the argument; default good):
#   good               every check
#   broken-signature   the signature is left intact: bad-signature-rejected fails
#   broken-keyring     APT trusts another key: update-verifies fails
#   broken-pin         a pin over 1000 on the Beta: no-downgrade fails
#   broken-version     the nightly build is the Beta's version: nightly-update fails
# A broken case passes when it fails at the check it names, and only then.
#
# Usage: flock /path/to/out/.vm.lock tests/vm/test-nightly-channel.sh [CASE...]
#   NIGHTLY_DISK   the installed system's disk (its efivars.fd next to it);
#                  it is never written, each case boots an overlay
# Needs the packages of build/scripts/build-packages.sh build distro-base,
# the test key (build/scripts/test-key.sh: the mock site is a test site,
# ADR-0723; the guest trusts it next to the release key) and a built
# build container. Logs go to out/test/nightly-channel/.
# shellcheck disable=SC2317
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DISK="${NIGHTLY_DISK:?NIGHTLY_DISK: the disk of a system installed from the ISO}"
VARS_SOURCE="$(dirname "${DISK}")/efivars.fd"
STATE="${DEV_STATE_DIR}/iso-test"
SSH_KEY="${STATE}/id_ed25519"
USER_NAME="${ISOTEST_USER:-tester}"
SSH_PORT="${NIGHTLY_SSH_PORT:-2234}"
HTTP_PORT="${NIGHTLY_HTTP_PORT:-8645}"
CODE="${OUT_DIR}/cache/ovmf/OVMF_CODE_4M.secboot.fd"
ROOT_DIR="${OUT_DIR}/test/nightly-channel"
BETA="${DISTRO_RELEASE_CODENAME}-beta"
NIGHTLY="${DISTRO_RELEASE_CODENAME}-nightly"
MOCKHOST="10.0.2.2:${HTTP_PORT}"
MOCK="http://${MOCKHOST}/"
[[ -r "${DISK}" && -r "${VARS_SOURCE}" ]] || die "no disk or efivars.fd at ${DISK}"
[[ -r "${SSH_KEY}" ]] || die "no SSH key in ${STATE}"
[[ -r "${CODE}" ]] || "${REPO_ROOT}/tests/vm/ovmf.sh"
if podman ps --format '{{.Command}}' | grep -Eq 'build-package|lint\.sh|publish'; then
    die "a package build or a lint container is running: wait for it"
fi

WORK=""
PIDFILE=""
SERVER=""

vm() {
    timeout 600 ssh -i "${SSH_KEY}" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile="${WORK}/known_hosts" -o LogLevel=ERROR -o ConnectTimeout=5 \
        -p "${SSH_PORT}" "${USER_NAME}@127.0.0.1" "$@"
}

running() {
    [[ -n "${PIDFILE}" && -s "${PIDFILE}" ]] && kill -0 "$(cat "${PIDFILE}")" 2>/dev/null
}

boot() {
    local waited=0
    running && die "a VM of this test is already running"
    ss -ltn | grep -q "127.0.0.1:${SSH_PORT} " && die "port ${SSH_PORT} is in use"
    rm -f "${PIDFILE}"
    # QEMU option values are comma-separated on purpose.
    # shellcheck disable=SC2054
    qemu-system-x86_64 -name "${DISTRO_ID}-nightlytest" \
        -machine q35,accel=kvm,smm=on -cpu host -smp 2 -m 3072 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=${CODE}" \
        -drive "if=pflash,format=raw,unit=1,file=${WORK}/efivars.fd" \
        -drive "if=none,id=disk0,format=qcow2,discard=unmap,file=${WORK}/disk.qcow2" \
        -device virtio-blk-pci,drive=disk0,bootindex=1 \
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22" \
        -device virtio-net-pci,netdev=net0 -device virtio-rng-pci \
        -device VGA,edid=on,xres=1280,yres=800 -display none \
        -serial "file:${WORK}/serial.log" \
        -daemonize -pidfile "${PIDFILE}"
    until vm true 2>/dev/null; do
        running || die "the VM stopped while starting"
        sleep 5
        waited=$((waited + 5))
        (( waited < 600 )) || die "no SSH after 600 s"
    done
    vm "timeout 300 systemctl is-system-running --wait" >/dev/null || true
}

shutdown_vm() {
    local waited=0
    running || return 0
    vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
    while running; do
        sleep 2
        waited=$((waited + 2))
        if (( waited > 120 )); then
            kill "$(cat "${PIDFILE}")" 2>/dev/null || true
            sleep 2
        fi
    done
}

cleanup() {
    if running; then
        kill "$(cat "${PIDFILE}")" 2>/dev/null || true
    fi
    if [[ -n "${SERVER}" ]]; then
        kill "${SERVER}" 2>/dev/null || true
    fi
}
trap cleanup EXIT INT TERM

# The mocked public site: the tree of publish-updates.sh in two states,
# a (Beta and nightly) and b (the Beta has caught up), served through the
# symlink www. VARIANT version makes the nightly build the Beta's version.
prepare_site() {
    local variant="$1" state nightly_debs
    state="${ROOT_DIR}/state-${variant}"
    rm -rf "${state}" "${ROOT_DIR}"/www "${ROOT_DIR}"/www-[abc]
    install -d "${ROOT_DIR}"
    "${REPO_ROOT}/build/scripts/container.sh" run tests/vm/nightly/make-debs.sh
    nightly_debs="${ROOT_DIR}/debs/nightly1"
    [[ "${variant}" == version ]] && nightly_debs="${ROOT_DIR}/debs/beta1"
    export UPDATES_STATE_DIR="${state}"
    UPDATES_STAMP=20261115T000000Z "${REPO_ROOT}/build/scripts/publish-updates.sh" add beta "${ROOT_DIR}/debs/beta1"
    UPDATES_STAMP=20261115T000001Z "${REPO_ROOT}/build/scripts/publish-updates.sh" add nightly "${nightly_debs}"
    # A mock site of made-up packages: the publish-time check is for releases.
    PUBCHECK_SKIP="test-nightly-channel.sh: mock site of test packages" "${REPO_ROOT}/build/scripts/publish-updates.sh" build
    install -d "${ROOT_DIR}/www-a"
    (cd "${state}/release" && sha256sum --check --strict site.tar.gz.sha256)
    tar -xzf "${state}/release/site.tar.gz" -C "${ROOT_DIR}/www-a"
    # The pack's files carry the time 0; a real server dates them at the
    # deployment, and APT asks for files newer than its lists.
    find "${ROOT_DIR}/www-a" -exec touch {} +
    sleep 2
    UPDATES_STAMP=20261115T000002Z "${REPO_ROOT}/build/scripts/publish-updates.sh" add beta "${ROOT_DIR}/debs/beta2"
    # The nightly suite is rebuilt too (it may not be older than the Beta).
    UPDATES_STAMP=20261115T000003Z "${REPO_ROOT}/build/scripts/publish-updates.sh" add nightly "${ROOT_DIR}/debs/beta2"
    PUBCHECK_SKIP="test-nightly-channel.sh: mock site of test packages" "${REPO_ROOT}/build/scripts/publish-updates.sh" build
    install -d "${ROOT_DIR}/www-b"
    tar -xzf "${state}/release/site.tar.gz" -C "${ROOT_DIR}/www-b"
    find "${ROOT_DIR}/www-b" -exec touch {} +
    unset UPDATES_STATE_DIR
    ln -sfn www-a "${ROOT_DIR}/www"
    python3 -I -m http.server "${HTTP_PORT}" --bind 127.0.0.1 --directory "${ROOT_DIR}/www" \
        > "${ROOT_DIR}/http.log" 2>&1 &
    SERVER=$!
    sleep 1
}

# Commands of the VM side: the mock sources are only the selvara ones
# currently in /etc/apt/sources.list.d, so a change by selvara-nightly shows.
read -r -d '' PRELUDE <<'REMOTE' || true
mock() { sudo rm -rf /tmp/mock; mkdir -p /tmp/mock; cp /etc/apt/sources.list.d/selvara*.sources /tmp/mock/; }
aptm() { mock; sudo DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=/tmp/mock -o APT::Get::List-Cleanup=0 -o Dpkg::Options::=--force-confold "$@"; }
polm() { mock; apt-cache -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=/tmp/mock "$@"; }
installed() { dpkg-query -W -f='${Version}' selvara-base; }
candidate() { polm policy selvara-base | sed -n 's/^ *Candidate: //p'; }
never() { if "$@"; then return 1; fi; }
REMOTE

on_vm() {
    vm "${PRELUDE}
set -euo pipefail
$*"
}

# check NAME COMMAND...: the commands run on the VM; a failure names the
# check and stops the case.
check() {
    local name="$1"
    shift
    if on_vm "$@" > "${WORK}/check-${name}.log" 2>&1; then
        printf 'PASS %s\n' "${name}"
    else
        sed 's/^/    /' "${WORK}/check-${name}.log" | tail -n 25
        printf 'FAIL %s\n' "${name}"
        return 1
    fi
}

# The container sees the repository at its working directory, not at the
# host path: give dpkg-deb the path relative to the repository.
version_of() {
    "${REPO_ROOT}/build/scripts/container.sh" run dpkg-deb -f "${1#"${REPO_ROOT}/"}" Version
}

run_checks() {
    local case_name="$1" base nightly update
    base="$(version_of "${ROOT_DIR}"/debs/beta1/"${DISTRO_ID}"-base_*_all.deb)"
    nightly="${base}+nightly1"
    update="${base}+update3"
    [[ "${case_name}" == broken-version ]] && nightly="${base}"

    vm "rm -rf /tmp/nt && mkdir /tmp/nt"
    vm "cat > /tmp/nt/apt-source.deb" < "${ROOT_DIR}"/debs/beta1/"${DISTRO_ID}"-apt-source_*_all.deb
    # A system with the sources as the package ships them.
    on_vm "sudo dpkg --force-confnew -i /tmp/nt/apt-source.deb >/dev/null; sudo rm -f /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources"
    # The mock site is signed with the test key (ADR-0723): the guest trusts
    # it in the keyring the shipped source names, next to the release key.
    vm "sudo tee -a /usr/share/keyrings/${DISTRO_ID}-archive-keyring.pgp >/dev/null" < "$("${REPO_ROOT}/build/scripts/test-key.sh" public)"
    if [[ "${case_name}" == broken-keyring ]]; then
        # APT trusts another key than the one that signs the site.
        on_vm "install -d -m 0700 /tmp/nt/other
               gpg --homedir /tmp/nt/other --batch --passphrase '' --quick-gen-key other@example.invalid ed25519 sign never
               gpg --homedir /tmp/nt/other --batch --export | sudo tee /usr/share/keyrings/${DISTRO_ID}-archive-keyring.pgp >/dev/null"
    fi

    check sources-shipped "
        src=/etc/apt/sources.list.d/${DISTRO_ID}.sources
        grep -qx 'URIs: https://updates.selvaraos.org/' \"\${src}\"
        grep -qx 'Suites: ${BETA}' \"\${src}\"
        never grep -q '^Enabled: no' \"\${src}\"
        sudo sed -i 's#^URIs: .*#URIs: ${MOCK}#' \"\${src}\"
        sha256sum \"\${src}\" > /tmp/nt/shipped.sha256"

    check update-verifies "
        out=\$(aptm update 2>&1) || { echo \"\${out}\"; exit 1; }
        echo \"\${out}\"
        grep -q '${BETA} InRelease' <<<\"\${out}\"
        never grep -Eiq 'Err:|NO_PUBKEY|BADSIG|not signed|^W:' <<<\"\${out}\"
        table=\$(polm policy ${DISTRO_ID}-base)
        grep -q 'http://${MOCKHOST} ${BETA}/main' <<<\"\${table}\""

    check install-from-updates "
        aptm install -y -q --reinstall --allow-downgrades ${DISTRO_ID}-base >/dev/null
        test \"\$(installed)\" = '${base}'
        table=\$(polm policy ${DISTRO_ID}-base | awk '/^ \\*\\*\\* /{p=1;next} /^     [0-9]/{p=0} p')
        grep -q 'http://${MOCKHOST} ${BETA}/main' <<<\"\${table}\""

    check nightly-enable "
        out=\$(${DISTRO_ID}-nightly enable)
        echo \"\${out}\"
        echo \"\${out}\" | grep -q 'Nightly updates are on.'
        st=\$(${DISTRO_ID}-nightly status)
        grep -q 'You are on the Nightly channel.' <<<\"\${st}\"
        grep -qx 'Suites: ${NIGHTLY}' /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources
        grep -qx 'URIs: ${MOCK}' /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources
        sha256sum --check --status /tmp/nt/shipped.sha256"

    check nightly-update "
        out=\$(aptm update 2>&1)
        grep -q '${NIGHTLY} InRelease' <<<\"\${out}\"
        test \"\$(candidate)\" = '${nightly}'
        aptm install -y -q ${DISTRO_ID}-base >/dev/null
        test \"\$(installed)\" = '${nightly}'
        test \"\$(installed)\" != '${base}'"

    if [[ "${case_name}" == broken-pin ]]; then
        # A pin over 1000 is the one thing that makes APT downgrade.
        on_vm "printf 'Package: ${DISTRO_ID}-*\nPin: release n=${BETA}\nPin-Priority: 1001\n' | sudo tee /etc/apt/preferences.d/zz-nightly-test >/dev/null"
    fi

    check nightly-disable "
        out=\$(${DISTRO_ID}-nightly disable)
        echo \"\${out}\"
        echo \"\${out}\" | grep -q 'Your computer follows the Beta again.'
        echo \"\${out}\" | grep -Eq 'stays? as (they are|it is)'
        never test -e /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources
        st=\$(${DISTRO_ID}-nightly status)
        echo \"\${st}\"
        echo \"\${st}\" | grep -q 'You are on the Beta channel.'
        echo \"\${st}\" | grep -q 'newer than the Beta'"

    check no-downgrade "
        aptm update 2>&1 | tail -n 5
        # With the installed version above every offered one, APT names the
        # installed version as the candidate: the Beta's is in the table.
        table=\$(polm policy ${DISTRO_ID}-base)
        echo \"\${table}\"
        grep -Fq '     ${base} 500' <<<\"\${table}\"
        simulation=\$(aptm -s full-upgrade 2>&1)
        echo \"\${simulation}\"
        never grep -q '^Inst ${DISTRO_ID}-base' <<<\"\${simulation}\"
        aptm full-upgrade -y -q >/dev/null 2>&1
        test \"\$(installed)\" = '${nightly}'"

    if [[ "${case_name}" == broken-pin ]]; then
        return 0
    fi
    on_vm "sudo rm -f /etc/apt/preferences.d/zz-nightly-test"

    ln -sfn www-b "${ROOT_DIR}/www"
    check beta-catches-up "
        aptm update 2>&1 | tail -n 3
        test \"\$(candidate)\" = '${update}'
        aptm full-upgrade -y -q >/dev/null 2>&1
        test \"\$(installed)\" = '${update}'"

    if [[ "${case_name}" != broken-signature ]]; then
        # The Beta's InRelease is changed after it was signed.
        rm -rf "${ROOT_DIR}/www-c"
        cp -a "${ROOT_DIR}/www-b" "${ROOT_DIR}/www-c"
        sed -i "s/^Suite: ${BETA}\$/Suite: ${BETA}-changed/" "${ROOT_DIR}/www-c/dists/${BETA}/InRelease"
        cmp -s "${ROOT_DIR}/www-b/dists/${BETA}/InRelease" "${ROOT_DIR}/www-c/dists/${BETA}/InRelease" && die "the test could not change the InRelease"
        ln -sfn www-c "${ROOT_DIR}/www"
    fi
    # With lists from an earlier update APT keeps them and only warns; with
    # none, it fails. Neither may take the changed content.
    check bad-signature-rejected "
        out=\$(aptm update 2>&1 || true)
        echo \"\${out}\"
        grep -Eiq 'manipulated|BADSIG|not signed|signature verification failed' <<<\"\${out}\"
        never grep -rq '${BETA}-changed' /var/lib/apt/lists/
        sudo rm -f /var/lib/apt/lists/*${BETA}*
        if out=\$(aptm update 2>&1); then
            echo \"\${out}\"
            echo 'apt update accepted a changed InRelease'
            exit 1
        fi
        echo \"\${out}\"
        grep -q '^E:' <<<\"\${out}\"
        never grep -rq '${BETA}-changed' /var/lib/apt/lists/"
}

expected_failure() {
    case "$1" in
        broken-signature) echo bad-signature-rejected ;;
        broken-keyring) echo update-verifies ;;
        broken-pin) echo no-downgrade ;;
        broken-version) echo nightly-update ;;
        *) echo "" ;;
    esac
}

run_case() {
    local name="$1" status=0 expected variant=normal
    expected="$(expected_failure "${name}")"
    [[ "${name}" == broken-version ]] && variant=version
    WORK="${ROOT_DIR}/${name}"
    PIDFILE="${WORK}/qemu.pid"
    prepare_site "${variant}"
    rm -rf "${WORK}"
    install -d "${WORK}"
    qemu-img create -q -f qcow2 -b "${DISK}" -F qcow2 "${WORK}/disk.qcow2"
    cp "${VARS_SOURCE}" "${WORK}/efivars.fd"
    log "${name}: starting"
    boot
    set +e
    (set -e; run_checks "${name}") 2>&1 | tee "${WORK}/case.log"
    status="${PIPESTATUS[0]}"
    set -e
    shutdown_vm
    kill "${SERVER}" 2>/dev/null || true
    SERVER=""
    local failed
    failed="$(sed -n 's/^FAIL //p' "${WORK}/case.log" | tail -n1)"
    if [[ -z "${expected}" ]]; then
        (( status == 0 )) || { printf 'FAIL %s (%s)\n' "${name}" "${failed}" | tee -a "${ROOT_DIR}/report.txt"; return 1; }
        printf 'ok   %s\n' "${name}" | tee -a "${ROOT_DIR}/report.txt"
    else
        if (( status != 0 )) && [[ "${failed}" == "${expected}" ]]; then
            printf 'ok   %s (failed at %s, as it must)\n' "${name}" "${failed}" | tee -a "${ROOT_DIR}/report.txt"
        else
            printf 'FAIL %s (expected a failure at %s, got "%s")\n' "${name}" "${expected}" "${failed:-none}" | tee -a "${ROOT_DIR}/report.txt"
            return 1
        fi
    fi
    rm -f "${WORK}/disk.qcow2" "${WORK}/efivars.fd"
}

main() {
    local cases=("$@")
    (( ${#cases[@]} > 0 )) || cases=(good)
    if [[ "${cases[0]}" == all ]]; then
        cases=(good broken-signature broken-keyring broken-pin broken-version)
    fi
    local name
    for name in "${cases[@]}"; do
        case "${name}" in
            good|broken-signature|broken-keyring|broken-pin|broken-version) run_case "${name}" ;;
            *) die "unknown case ${name}" ;;
        esac
    done
}

main "$@"
