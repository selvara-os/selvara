#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs as root inside a test VM (tests/vm/test-b0-updater.sh). A small local
# repository whose update needs everything apt-get full-upgrade can do, so
# the updater can be compared with it package by package:
#   b0-lib      amd64 and i386, Multi-Arch: same, 1 installed, 2 offered:
#               the two architectures must move together
#   b0-app      1 installed; 2 depends on b0-lib (>= 2) and on b0-newdep
#               (a new dependency) and breaks b0-old (a required removal)
#   b0-old      1 installed, nothing newer
# Stages:
#   install     builds version 1, installs it, adds the repository with version 2
#   own         adds b0-app 3, which also breaks <id>-b0-probe (installed
#               here): an update that would take away a part of the system
#   broken      installs b0-broken, whose dependency does not exist, with
#               --force-depends: a system whose packages do not fit together
#   unbroken    removes b0-broken again
# Usage: b0-demo-repo.sh STAGE OWN_ID
set -euo pipefail

STAGE="${1:?usage: b0-demo-repo.sh install|own|broken|unbroken OWN_ID}"
OWN="${2:?usage: b0-demo-repo.sh STAGE OWN_ID}"
ROOT=/srv/b0-demo
POOL="${ROOT}/pool"
NATIVE="$(dpkg --print-architecture)"

deb() { # deb NAME VERSION ARCH [CONTROL LINES...]
    local name="$1" version="$2" arch="$3" dir
    shift 3
    dir="$(mktemp -d)"
    install -d "${dir}/DEBIAN" "${dir}/usr/share/doc/${name}"
    {
        printf 'Package: %s\nVersion: %s\nArchitecture: %s\n' "${name}" "${version}" "${arch}"
        printf 'Maintainer: Test <test@localhost>\nSection: misc\nPriority: optional\n'
        local line
        for line in "$@"; do
            printf '%s\n' "${line}"
        done
        printf 'Description: Block 0 test package\n Used only by tests/vm/test-b0-updater.sh.\n'
    } > "${dir}/DEBIAN/control"
    printf '%s %s\n' "${name}" "${version}" > "${dir}/usr/share/doc/${name}/version-${arch}"
    install -d "${POOL}"
    dpkg-deb --root-owner-group -Zxz -b "${dir}" "${POOL}/${name}_${version}_${arch}.deb" >/dev/null
    rm -rf "${dir}"
}

index() {
    python3 -I - "${ROOT}" <<'PY'
import hashlib, os, subprocess, sys
root = sys.argv[1]
out = []
for name in sorted(os.listdir(os.path.join(root, "pool"))):
    path = os.path.join(root, "pool", name)
    control = subprocess.run(["dpkg-deb", "-f", path], check=True, capture_output=True, text=True).stdout.rstrip("\n")
    data = open(path, "rb").read()
    out.append(control + "\nFilename: pool/%s\nSize: %d\nSHA256: %s\n" % (name, len(data), hashlib.sha256(data).hexdigest()))
open(os.path.join(root, "Packages"), "w").write("\n".join(out))
PY
}

case "${STAGE}" in
    install)
        rm -rf "${ROOT}"
        deb b0-lib 1 "${NATIVE}" "Multi-Arch: same"
        deb b0-lib 1 i386 "Multi-Arch: same"
        deb b0-app 1 "${NATIVE}" "Depends: b0-lib (>= 1)"
        deb b0-old 1 all
        dpkg -i "${POOL}"/b0-lib_1_*.deb "${POOL}"/b0-app_1_*.deb "${POOL}"/b0-old_1_all.deb >/dev/null
        rm -f "${POOL}"/*_1_*.deb
        deb b0-lib 2 "${NATIVE}" "Multi-Arch: same"
        deb b0-lib 2 i386 "Multi-Arch: same"
        deb b0-newdep 1 all
        deb b0-app 2 "${NATIVE}" "Depends: b0-lib (>= 2), b0-newdep" "Breaks: b0-old"
        index
        printf 'Types: deb\nURIs: file:%s\nSuites: ./\nTrusted: yes\n' "${ROOT}" > /etc/apt/sources.list.d/b0-demo.sources
        ;;
    own)
        deb "${OWN}-b0-probe" 1 all
        dpkg -i "${POOL}/${OWN}-b0-probe_1_all.deb" >/dev/null
        rm -f "${POOL}/${OWN}-b0-probe_1_all.deb"
        deb b0-app 3 "${NATIVE}" "Depends: b0-lib (>= 2), b0-newdep" "Breaks: b0-old, ${OWN}-b0-probe"
        index
        ;;
    broken)
        deb b0-broken 1 all "Depends: b0-missing"
        dpkg -i --force-depends "${POOL}/b0-broken_1_all.deb" >/dev/null 2>&1 || true
        rm -f "${POOL}/b0-broken_1_all.deb"
        ;;
    unbroken)
        dpkg -r b0-broken >/dev/null
        ;;
    *)
        echo "unknown stage ${STAGE}" >&2
        exit 2
        ;;
esac
